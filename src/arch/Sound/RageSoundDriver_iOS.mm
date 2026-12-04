#include "global.h"
#include "RageSoundDriver_iOS.h"
#include "RageLog.h"
#include "PrefsManager.h"

#include <cstdint>
#include <mach/mach_time.h>
#include <pthread.h>
#include <pthread/qos.h>

#import <AVFoundation/AVFoundation.h>

REGISTER_SOUND_DRIVER_CLASS2( iOS, iOS );

static const UInt32 kChannelsPerFrame = 2;
static const UInt32 kBitsPerChannel = 32;
static const UInt32 kBytesPerFrame = kChannelsPerFrame * kBitsPerChannel / 8;

static double HostTicksPerSecond()
{
	mach_timebase_info_data_t tb;
	mach_timebase_info( &tb );
	return 1e9 * double(tb.denom) / double(tb.numer);
}

RageSoundDriver_iOS::RageSoundDriver_iOS(): m_TimeScale(0), m_OutputUnit(nullptr), m_iSampleRate(0),
	m_bDone(false), m_bStarted(false), m_pIOThread(nullptr), m_Semaphore("Sound"),
	m_pInterruptionObserver(nullptr)
{
}

RString RageSoundDriver_iOS::Init()
{
	AVAudioSession *session = [AVAudioSession sharedInstance];
	NSError *err = nil;
	// Plays over the silent switch like other rhythm games, mixes with nothing.
	if( ![session setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:0 error:&err] )
		LOG->Warn( "AVAudioSession setCategory: %s", [[err localizedDescription] UTF8String] );

	double rate = PREFSMAN->m_iSoundPreferredSampleRate;
	if( rate <= 0 )
		rate = 48000; // native rate of iPhone hardware
	[session setPreferredSampleRate:rate error:nil];
	// Small buffers = low latency between a tap and the sound/judgment.
	[session setPreferredIOBufferDuration:0.005 error:nil];
	if( ![session setActive:YES error:&err] )
		return ssprintf( "Couldn't activate the audio session: %s", [[err localizedDescription] UTF8String] );
	rate = session.sampleRate > 0 ? session.sampleRate : rate;

	AudioComponentDescription desc = {};
	desc.componentType = kAudioUnitType_Output;
	desc.componentSubType = kAudioUnitSubType_RemoteIO;
	desc.componentManufacturer = kAudioUnitManufacturer_Apple;
	AudioComponent comp = AudioComponentFindNext( nullptr, &desc );
	if( comp == nullptr )
		return "Couldn't find the RemoteIO audio unit.";
	OSStatus error = AudioComponentInstanceNew( comp, &m_OutputUnit );
	if( error != noErr || m_OutputUnit == nullptr )
		return ssprintf( "Couldn't open RemoteIO (%d)", int(error) );

	AURenderCallbackStruct input;
	input.inputProc = Render;
	input.inputProcRefCon = this;
	error = AudioUnitSetProperty( m_OutputUnit, kAudioUnitProperty_SetRenderCallback,
		kAudioUnitScope_Input, 0, &input, sizeof(input) );
	if( error != noErr )
		return ssprintf( "Couldn't set the render callback (%d)", int(error) );

	AudioStreamBasicDescription fmt = {};
	fmt.mSampleRate = rate;
	fmt.mFormatID = kAudioFormatLinearPCM;
	fmt.mFormatFlags = kAudioFormatFlagsNativeFloatPacked;
	fmt.mBytesPerPacket = kBytesPerFrame;
	fmt.mFramesPerPacket = 1;
	fmt.mBytesPerFrame = kBytesPerFrame;
	fmt.mChannelsPerFrame = kChannelsPerFrame;
	fmt.mBitsPerChannel = kBitsPerChannel;
	error = AudioUnitSetProperty( m_OutputUnit, kAudioUnitProperty_StreamFormat,
		kAudioUnitScope_Input, 0, &fmt, sizeof(fmt) );
	if( error != noErr )
		return ssprintf( "Couldn't set the stream format (%d)", int(error) );

	m_iSampleRate = int( rate );
	m_TimeScale = rate / HostTicksPerSecond();

	if( (error = AudioUnitInitialize(m_OutputUnit)) != noErr )
		return ssprintf( "Couldn't initialize RemoteIO (%d)", int(error) );

	StartDecodeThread();

	if( (error = AudioOutputUnitStart(m_OutputUnit)) != noErr )
		return ssprintf( "Couldn't start RemoteIO (%d)", int(error) );
	m_bStarted = true;

	// Resume after phone calls, Siri, alarms...
	AudioUnit unit = m_OutputUnit;
	id observer = [[NSNotificationCenter defaultCenter]
		addObserverForName:AVAudioSessionInterruptionNotification object:session
		queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
			NSUInteger type = [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
			if( type == AVAudioSessionInterruptionTypeEnded )
			{
				[[AVAudioSession sharedInstance] setActive:YES error:nil];
				AudioOutputUnitStart( unit );
			}
		}];
	m_pInterruptionObserver = (__bridge_retained void *)observer;

	LOG->Info( "iOS sound: %d Hz, IO buffer %.1f ms, output latency %.1f ms",
		m_iSampleRate, session.IOBufferDuration * 1000, session.outputLatency * 1000 );
	return RString();
}

RageSoundDriver_iOS::~RageSoundDriver_iOS()
{
	if( m_pInterruptionObserver )
	{
		id observer = (__bridge_transfer id)m_pInterruptionObserver;
		[[NSNotificationCenter defaultCenter] removeObserver:observer];
		m_pInterruptionObserver = nullptr;
	}
	if( !m_OutputUnit )
		return;
	if( m_bStarted )
	{
		m_bDone = true;
		m_Semaphore.Wait();
	}
	AudioUnitUninitialize( m_OutputUnit );
	AudioComponentInstanceDispose( m_OutputUnit );
	delete m_pIOThread;
}

std::int64_t RageSoundDriver_iOS::GetPosition() const
{
	return std::int64_t( m_TimeScale * double(mach_absolute_time()) );
}

void RageSoundDriver_iOS::SetupDecodingThread()
{
	pthread_set_qos_class_self_np( QOS_CLASS_USER_INTERACTIVE, 0 );
}

float RageSoundDriver_iOS::GetPlayLatency() const
{
	AVAudioSession *session = [AVAudioSession sharedInstance];
	return float( session.outputLatency + session.IOBufferDuration );
}

OSStatus RageSoundDriver_iOS::Render( void *inRefCon, AudioUnitRenderActionFlags *ioActionFlags,
	const AudioTimeStamp *inTimeStamp, UInt32 inBusNumber, UInt32 inNumberFrames,
	AudioBufferList *ioData )
{
	RageSoundDriver_iOS *This = (RageSoundDriver_iOS *)inRefCon;
	if( unlikely(This->m_pIOThread == nullptr) )
		This->m_pIOThread = new RageThreadRegister( "RemoteIO thread" );

	AudioBuffer &buf = ioData->mBuffers[0];
	const std::int64_t now = std::int64_t( This->m_TimeScale * double(mach_absolute_time()) );
	const std::int64_t next = std::int64_t( This->m_TimeScale * double(inTimeStamp->mHostTime) );

	This->Mix( (float *)buf.mData, inNumberFrames, next, now );
	if( unlikely(This->m_bDone) )
	{
		AudioOutputUnitStop( This->m_OutputUnit );
		This->m_Semaphore.Post();
	}
	return noErr;
}

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
