/* See ArchiveImport.h. Plain C++17 + libarchive (no StepMania headers), so it
 * can be tested on its own. */

#include "ArchiveImport.h"

#include <algorithm>
#include <cctype>
#include <cstdio>
#include <filesystem>
#include <map>
#include <set>
#include <system_error>

#if defined(HAVE_LIBARCHIVE)
#include <archive.h>
#include <archive_entry.h>
#endif

namespace fs = std::filesystem;

namespace
{
	std::string Lower( std::string s )
	{
		std::transform( s.begin(), s.end(), s.begin(), []( unsigned char c ) { return char(std::tolower(c)); } );
		return s;
	}

	std::string Extension( const std::string &sPath )
	{
		const size_t iSlash = sPath.find_last_of( '/' );
		const size_t iDot = sPath.find_last_of( '.' );
		if( iDot == std::string::npos || (iSlash != std::string::npos && iDot < iSlash) )
			return std::string();
		return Lower( sPath.substr(iDot + 1) );
	}

	std::vector<std::string> Split( const std::string &sPath )
	{
		std::vector<std::string> v;
		size_t i = 0;
		while( i <= sPath.size() )
		{
			size_t j = sPath.find( '/', i );
			if( j == std::string::npos )
				j = sPath.size();
			if( j > i )
				v.push_back( sPath.substr(i, j - i) );
			i = j + 1;
		}
		return v;
	}

	std::string Join( const std::vector<std::string> &v, size_t iCount )
	{
		std::string s;
		for( size_t i = 0; i < iCount && i < v.size(); ++i )
		{
			if( i )
				s += '/';
			s += v[i];
		}
		return s;
	}

	bool IsChartFile( const std::string &sPath )
	{
		static const std::set<std::string> exts = { "sm", "ssc", "dwi", "sma", "bms", "bme", "bml", "ksf" };
		return exts.count( Extension(sPath) ) != 0;
	}

	/* Clean up an entry name; empty if it should be skipped. */
	std::string NormalizeEntry( std::string s )
	{
		std::replace( s.begin(), s.end(), '\\', '/' );
		std::vector<std::string> parts = Split( s );
		std::vector<std::string> out;
		for( const std::string &p : parts )
		{
			if( p == "." )
				continue;
			if( p == ".." )
				return std::string(); // never write outside the target
			if( p == "__MACOSX" || p == ".DS_Store" )
				return std::string();
			out.push_back( p );
		}
		if( out.empty() )
			return std::string();
		if( out.back().compare(0, 2, "._") == 0 || out.back() == "Thumbs.db" || out.back() == "desktop.ini" )
			return std::string();
		return Join( out, out.size() );
	}

	std::string SafeName( std::string s )
	{
		for( char &c : s )
			if( c == '/' || c == '\\' || c == ':' || static_cast<unsigned char>(c) < 32 )
				c = '_';
		while( !s.empty() && (s.back() == '.' || s.back() == ' ') )
			s.pop_back();
		return s.empty() ? std::string("Imported") : s;
	}

	std::string Stem( const std::string &sArchive )
	{
		std::string s = fs::path( sArchive ).filename().string();
		const size_t iDot = s.find_last_of( '.' );
		if( iDot != std::string::npos && iDot > 0 )
			s = s.substr( 0, iDot );
		return SafeName( s );
	}

	/* Where each file of the archive goes, relative to Songs. */
	struct Plan
	{
		std::map<std::string, std::string> dest; // entry name -> relative destination
		std::set<std::string> songs;             // "Pack/Song"
		std::set<std::string> packs;
		long long iTotalBytes = 0;
	};

	Plan MakePlan( const std::vector<std::pair<std::string, long long>> &vEntries, const std::string &sStem )
	{
		Plan plan;
		std::set<std::string> songDirs;
		for( const auto &e : vEntries )
			if( IsChartFile(e.first) )
			{
				const size_t i = e.first.find_last_of( '/' );
				songDirs.insert( i == std::string::npos ? std::string() : e.first.substr(0, i) );
			}
		if( songDirs.empty() )
			return plan;

		// A chart folder inside another chart folder belongs to the outer song.
		std::vector<std::string> vSongDirs( songDirs.begin(), songDirs.end() );

		struct SongInfo { std::string sPack, sSong, sPackDir; };
		std::map<std::string, SongInfo> info;
		std::set<std::string> packDirs; // archive folders that are packs
		for( const std::string &sDir : vSongDirs )
		{
			std::vector<std::string> c = Split( sDir );
			SongInfo si;
			if( c.size() >= 2 && Lower(c[c.size() - 2]) != "songs" )
			{
				si.sPack = SafeName( c[c.size() - 2] );
				si.sSong = SafeName( c.back() );
				si.sPackDir = Join( c, c.size() - 1 );
			}
			else if( !c.empty() )
			{
				si.sPack = sStem;
				si.sSong = SafeName( c.back() );
				si.sPackDir = Join( c, c.size() - 1 );
			}
			else
			{
				si.sPack = "Imported";
				si.sSong = sStem;
				si.sPackDir = "\x01"; // no pack folder in the archive
			}
			info[sDir] = si;
			packDirs.insert( si.sPackDir );
		}

		for( const auto &e : vEntries )
		{
			const std::string &sName = e.first;
			// The deepest song folder containing this file.
			const std::string *pBest = nullptr;
			for( const std::string &sDir : vSongDirs )
			{
				const bool bIn = sDir.empty() || (sName.size() > sDir.size() &&
					sName.compare(0, sDir.size(), sDir) == 0 && sName[sDir.size()] == '/');
				if( bIn && (pBest == nullptr || sDir.size() > pBest->size()) )
					pBest = &sDir;
			}
			// Pack-level files (banners) sit directly in a pack folder; they win
			// over a song folder only when there is no song folder at all.
			const size_t iSlash = sName.find_last_of( '/' );
			const std::string sParent = iSlash == std::string::npos ? std::string() : sName.substr( 0, iSlash );
			const std::string sBase = iSlash == std::string::npos ? sName : sName.substr( iSlash + 1 );

			if( pBest != nullptr )
			{
				const SongInfo &si = info[*pBest];
				const std::string sRest = pBest->empty() ? sName : sName.substr( pBest->size() + 1 );
				plan.dest[sName] = si.sPack + "/" + si.sSong + "/" + sRest;
				plan.songs.insert( si.sPack + "/" + si.sSong );
				plan.packs.insert( si.sPack );
				plan.iTotalBytes += e.second;
			}
			else if( packDirs.count(sParent) )
			{
				// Find a song whose pack folder this is.
				for( const auto &kv : info )
					if( kv.second.sPackDir == sParent )
					{
						plan.dest[sName] = kv.second.sPack + "/" + SafeName( sBase );
						plan.iTotalBytes += e.second;
						break;
					}
			}
		}
		return plan;
	}

#if defined(HAVE_LIBARCHIVE)
	archive *OpenArchive( const std::string &sPath )
	{
		archive *a = archive_read_new();
		archive_read_support_filter_all( a );
		archive_read_support_format_zip( a );
		archive_read_support_format_rar( a );
		archive_read_support_format_rar5( a );
		archive_read_support_format_7zip( a );
		archive_read_support_format_tar( a );
		if( archive_read_open_filename(a, sPath.c_str(), 64 * 1024) != ARCHIVE_OK )
		{
			archive_read_free( a );
			return nullptr;
		}
		return a;
	}

	std::string EntryName( archive_entry *e )
	{
		const char *p = archive_entry_pathname_utf8( e );
		if( p == nullptr )
			p = archive_entry_pathname( e );
		return p ? std::string( p ) : std::string();
	}
#endif
}

bool ArchiveImport::IsAvailable()
{
#if defined(HAVE_LIBARCHIVE)
	return true;
#else
	return false;
#endif
}

bool ArchiveImport::IsArchive( const std::string &sPath )
{
	const std::string ext = Extension( sPath );
	return ext == "zip" || ext == "smzip" || ext == "rar" || ext == "7z";
}

ArchiveImport::Result ArchiveImport::ImportArchive( const std::string &sArchive, const std::string &sSongsDir, const Progress &progress )
{
	Result res;
#if !defined(HAVE_LIBARCHIVE)
	(void)sArchive; (void)sSongsDir; (void)progress;
	res.sError = "archive support is not built in";
	return res;
#else
	const std::string sStem = Stem( sArchive );
	const std::string sShown = fs::path( sArchive ).filename().string();

	// Pass 1: list the files and decide where they go.
	std::vector<std::pair<std::string, long long>> vEntries;
	{
		archive *a = OpenArchive( sArchive );
		if( a == nullptr )
		{
			res.sError = "not a zip/rar file this app can read";
			return res;
		}
		archive_entry *e;
		int r;
		while( (r = archive_read_next_header(a, &e)) == ARCHIVE_OK || r == ARCHIVE_WARN )
		{
			if( archive_entry_filetype(e) != AE_IFREG )
				continue;
			if( archive_entry_is_encrypted(e) )
			{
				res.sError = "it is password protected";
				archive_read_free( a );
				return res;
			}
			const std::string sName = NormalizeEntry( EntryName(e) );
			if( !sName.empty() )
				vEntries.emplace_back( sName, archive_entry_size_is_set(e) ? (long long)archive_entry_size(e) : 0 );
		}
		if( r != ARCHIVE_EOF )
			res.sError = std::string( "couldn't read it: " ) + (archive_error_string(a) ? archive_error_string(a) : "unknown error");
		archive_read_free( a );
		if( !res.sError.empty() )
			return res;
	}

	Plan plan = MakePlan( vEntries, sStem );
	if( plan.songs.empty() )
	{
		res.sError = "no songs (.sm/.ssc/.dwi files) inside";
		return res;
	}

	// Pass 2: unpack.
	archive *a = OpenArchive( sArchive );
	if( a == nullptr )
	{
		res.sError = "couldn't reopen it";
		return res;
	}
	long long iDone = 0;
	int iLastPercent = -1;
	std::vector<char> buf( 256 * 1024 );
	archive_entry *e;
	int r;
	while( (r = archive_read_next_header(a, &e)) == ARCHIVE_OK || r == ARCHIVE_WARN )
	{
		if( archive_entry_filetype(e) != AE_IFREG )
			continue;
		const auto it = plan.dest.find( NormalizeEntry(EntryName(e)) );
		if( it == plan.dest.end() )
			continue;

		const fs::path out = fs::path( sSongsDir ) / it->second;
		std::error_code ec;
		fs::create_directories( out.parent_path(), ec );
		FILE *f = std::fopen( out.string().c_str(), "wb" );
		if( f == nullptr )
		{
			res.sError = "couldn't write " + it->second;
			break;
		}
		la_ssize_t n;
		bool bOK = true;
		while( (n = archive_read_data(a, buf.data(), buf.size())) > 0 )
		{
			if( std::fwrite(buf.data(), 1, size_t(n), f) != size_t(n) )
			{
				bOK = false;
				break;
			}
			iDone += n;
			if( progress && plan.iTotalBytes > 0 )
			{
				const int iPercent = int( std::min(100LL, iDone * 100 / plan.iTotalBytes) );
				if( iPercent != iLastPercent )
				{
					iLastPercent = iPercent;
					progress( "Unpacking " + sShown + "\n" + std::to_string(iPercent) + "%" );
				}
			}
		}
		std::fclose( f );
		if( n < 0 || !bOK )
		{
			res.sError = n < 0 ? std::string( "couldn't unpack it: " ) + (archive_error_string(a) ? archive_error_string(a) : "")
				: std::string( "out of storage space?" );
			fs::remove( out, ec );
			break;
		}
	}
	if( res.sError.empty() && r != ARCHIVE_EOF )
		res.sError = std::string( "couldn't unpack it: " ) + (archive_error_string(a) ? archive_error_string(a) : "unknown error");
	archive_read_free( a );

	if( res.sError.empty() )
	{
		res.iSongs = int( plan.songs.size() );
		res.vPacks.assign( plan.packs.begin(), plan.packs.end() );
	}
	return res;
#endif
}

int ArchiveImport::ImportFolders( const std::vector<std::string> &vScanDirs, const std::string &sSongsDir,
	const std::string &sDoneDir, const Progress &progress, std::vector<std::string> *pErrors )
{
	if( !IsAvailable() )
		return 0;

	std::vector<fs::path> vFound;
	std::set<std::string> seen;
	const fs::path done = fs::path( sDoneDir ).lexically_normal();
	auto add = [&]( const fs::path &p ) {
		if( seen.insert(p.lexically_normal().string()).second )
			vFound.push_back( p );
	};
	for( const std::string &sDir : vScanDirs )
	{
		std::error_code ec;
		for( fs::directory_iterator it( sDir, ec ), end; !ec && it != end; it.increment(ec) )
		{
			if( it->is_regular_file(ec) && IsArchive(it->path().string()) )
				add( it->path() );
			else if( it->is_directory(ec) && it->path().lexically_normal() != done )
			{
				std::error_code ec2;
				for( fs::directory_iterator it2( it->path(), ec2 ), end2; !ec2 && it2 != end2; it2.increment(ec2) )
					if( it2->is_regular_file(ec2) && IsArchive(it2->path().string()) )
						add( it2->path() );
			}
		}
	}

	int iSongs = 0;
	for( const fs::path &p : vFound )
	{
		Result res = ImportArchive( p.string(), sSongsDir, progress );
		std::error_code ec;
		if( !res.sError.empty() )
		{
			if( pErrors )
				pErrors->push_back( p.filename().string() + ": " + res.sError );
			// Move it aside too, so a bad archive isn't retried on every start.
			fs::create_directories( fs::path(sDoneDir) / "Failed", ec );
			fs::rename( p, fs::path(sDoneDir) / "Failed" / p.filename(), ec );
			continue;
		}
		iSongs += res.iSongs;
		fs::create_directories( sDoneDir, ec );
		fs::path target = fs::path( sDoneDir ) / p.filename();
		if( fs::exists(target, ec) )
			fs::remove( target, ec );
		fs::rename( p, target, ec );
		if( ec )
			fs::remove( p, ec ); // never import the same archive twice
	}
	return iSongs;
}

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
