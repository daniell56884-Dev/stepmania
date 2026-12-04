#ifndef RAGE_SOUND_DRIVER_IOS_H
#define RAGE_SOUND_DRIVER_IOS_H

#include "RageSoundDriver.h"
#include "RageThreads.h"

#include <cstdint>

#include <AudioUnit/AudioUnit.h>

/* Low-latency output through the RemoteIO audio unit. Frame positions are
 * derived from the host clock like the macOS AudioUnit driver, which keeps
 * note timing stable. */
class RageSoundDriver_iOS: public RageSoundDriver
{
public:
	RageSoundDriver_iOS();
	~RageSoundDriver_iOS();
	RString Init();
	float GetPlayLatency() const;
	int GetSampleRate() const { return m_iSampleRate; }
	std::int64_t GetPosition() const;

protected:
	void SetupDecodingThread();

private:
	static OSStatus Render( void *inRefCon, AudioUnitRenderActionFlags *ioActionFlags,
		const AudioTimeStamp *inTimeStamp, UInt32 inBusNumber, UInt32 inNumberFrames,
		AudioBufferList *ioData );

	double m_TimeScale;
	AudioUnit m_OutputUnit;
	int m_iSampleRate;
	bool m_bDone;
	bool m_bStarted;
	RageThreadRegister *m_pIOThread;
	RageSemaphore m_Semaphore;
	void *m_pInterruptionObserver;
};

#endif

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
