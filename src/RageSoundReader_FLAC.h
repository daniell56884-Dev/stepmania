/* RageSoundReader_FLAC - FLAC reader, using dr_flac (extern/dr_libs). */

#ifndef RAGE_SOUND_READER_FLAC_H
#define RAGE_SOUND_READER_FLAC_H

#include "RageSoundReader_FileReader.h"

#include <vector>

class RageSoundReader_FLAC: public RageSoundReader_FileReader
{
public:
	RageSoundReader_FLAC();
	~RageSoundReader_FLAC();
	RageSoundReader_FLAC( const RageSoundReader_FLAC & ) = delete;
	RageSoundReader_FLAC &operator=( const RageSoundReader_FLAC & ) = delete;

	OpenResult Open( RageFileBasic *pFile );
	int GetLength() const;
	int SetPosition( int iFrame );
	int Read( float *pBuf, int iFrames );
	int GetSampleRate() const { return m_iSampleRate; }
	unsigned GetNumChannels() const { return m_iChannels; }
	int GetNextSourceFrame() const;
	RageSoundReader_FLAC *Copy() const;

private:
	void Close();

	void *m_pFlac; // drflac *
	int m_iSampleRate;
	unsigned m_iChannels;
	bool m_bEOF;
};

#endif

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
