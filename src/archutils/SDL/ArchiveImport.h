/* ArchiveImport - unpack song archives (.zip, .rar, .smzip) into Songs.
 *
 * Songs are not played straight out of an archive: StepMania would have to
 * decompress whole music and movie files into memory to seek in them.
 * Instead each archive is unpacked once, and its folders are rearranged into
 * the Songs/<Pack>/<Song>/ layout StepMania expects, whatever layout the
 * archive used:
 *   Pack/Song/song.sm   -> Songs/Pack/Song/
 *   Song/song.sm        -> Songs/<archive name>/Song/
 *   song.sm             -> Songs/Imported/<archive name>/
 *   Songs/Pack/Song/... -> Songs/Pack/Song/
 * Files next to the song folders (pack banners) go into the pack folder. */

#ifndef ARCHIVE_IMPORT_H
#define ARCHIVE_IMPORT_H

#include <functional>
#include <string>
#include <vector>

namespace ArchiveImport
{
	typedef std::function<void( const std::string &sStatus )> Progress;

	/* False when the build has no archive support. */
	bool IsAvailable();
	bool IsArchive( const std::string &sPath );

	struct Result
	{
		int iSongs = 0;
		std::vector<std::string> vPacks;
		std::string sError; // empty on success
	};

	/* Unpack one archive into sSongsDir (a real filesystem path). */
	Result ImportArchive( const std::string &sArchive, const std::string &sSongsDir, const Progress &progress );

	/* Import every archive found directly in vScanDirs (and one folder level
	 * below each), then move it to sDoneDir so it isn't imported again.
	 * Returns the number of songs added. */
	int ImportFolders( const std::vector<std::string> &vScanDirs, const std::string &sSongsDir,
		const std::string &sDoneDir, const Progress &progress, std::vector<std::string> *pErrors = nullptr );
}

#endif

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
