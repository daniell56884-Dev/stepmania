#include "global.h"
#include "RageSoundReader_FLAC.h"
#include "RageFileBasic.h"
#include "RageLog.h"

#include <cstdint>
#include <cstdio>

#define DR_FLAC_IMPLEMENTATION
#define DR_FLAC_NO_STDIO
#define DR_FLAC_NO_WCHAR
#include "dr_flac.h"

namespace
{
	size_t OnRead( void *pUser, void *pBuffer, size_t iBytes )
	{
		RageFileBasic *f = static_cast<RageFileBasic *>( pUser );
		const int n = f->Read( pBuffer, iBytes );
		return n > 0 ? size_t(n) : 0;
	}

	drflac_bool32 OnSeek( void *pUser, int iOffset, drflac_seek_origin origin )
	{
		RageFileBasic *f = static_cast<RageFileBasic *>( pUser );
		int whence = SEEK_SET;
		if( origin == DRFLAC_SEEK_CUR )
			whence = SEEK_CUR;
		else if( origin == DRFLAC_SEEK_END )
			whence = SEEK_END;
		return f->Seek( iOffset, whence ) >= 0 ? DRFLAC_TRUE : DRFLAC_FALSE;
	}

	drflac_bool32 OnTell( void *pUser, drflac_int64 *pCursor )
	{
		RageFileBasic *f = static_cast<RageFileBasic *>( pUser );
		const int iPos = f->Tell();
		if( iPos < 0 )
			return DRFLAC_FALSE;
		*pCursor = iPos;
		return DRFLAC_TRUE;
	}

	drflac *Get( void *p ) { return static_cast<drflac *>( p ); }
}

RageSoundReader_FLAC::RageSoundReader_FLAC():
	m_pFlac(nullptr), m_iSampleRate(0), m_iChannels(0), m_bEOF(false)
{
}

RageSoundReader_FLAC::~RageSoundReader_FLAC()
{
	Close();
}

void RageSoundReader_FLAC::Close()
{
	if( m_pFlac != nullptr )
		drflac_close( Get(m_pFlac) );
	m_pFlac = nullptr;
}

RageSoundReader_FileReader::OpenResult RageSoundReader_FLAC::Open( RageFileBasic *pFile )
{
	m_pFile = pFile;
	Close();

	m_pFlac = drflac_open( OnRead, OnSeek, OnTell, &*m_pFile, nullptr );
	if( m_pFlac == nullptr )
	{
		SetError( "not a FLAC file" );
		return OPEN_UNKNOWN_FILE_FORMAT;
	}
	m_iSampleRate = int( Get(m_pFlac)->sampleRate );
	m_iChannels = Get(m_pFlac)->channels;
	m_bEOF = false;
	if( m_iSampleRate <= 0 || m_iChannels == 0 )
	{
		Close();
		SetError( "FLAC: bad stream info" );
		return OPEN_FATAL_ERROR;
	}
	return OPEN_OK;
}

int RageSoundReader_FLAC::GetLength() const
{
	const drflac_uint64 iFrames = Get(m_pFlac)->totalPCMFrameCount;
	if( iFrames == 0 )
		return 0;
	return int( iFrames * 1000 / drflac_uint64(m_iSampleRate) );
}

int RageSoundReader_FLAC::SetPosition( int iFrame )
{
	m_bEOF = false;
	const drflac_uint64 iTotal = Get(m_pFlac)->totalPCMFrameCount;
	if( iTotal != 0 && drflac_uint64(iFrame) >= iTotal )
	{
		m_bEOF = true;
		return 0;
	}
	if( !drflac_seek_to_pcm_frame( Get(m_pFlac), drflac_uint64(std::max(iFrame, 0)) ) )
	{
		SetError( "FLAC: SetPosition failed" );
		return -1;
	}
	return 1;
}

int RageSoundReader_FLAC::Read( float *pBuf, int iFrames )
{
	if( m_bEOF )
		return END_OF_FILE;
	const drflac_uint64 iRead = drflac_read_pcm_frames_f32( Get(m_pFlac), drflac_uint64(iFrames), pBuf );
	if( iRead == 0 )
	{
		m_bEOF = true;
		return END_OF_FILE;
	}
	return int( iRead );
}

int RageSoundReader_FLAC::GetNextSourceFrame() const
{
	return int( Get(m_pFlac)->currentPCMFrame );
}

RageSoundReader_FLAC *RageSoundReader_FLAC::Copy() const
{
	RageSoundReader_FLAC *ret = new RageSoundReader_FLAC;
	RageFileBasic *pFile = m_pFile->Copy();
	pFile->Seek( 0 );
	ret->Open( pFile );
	return ret;
}

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
