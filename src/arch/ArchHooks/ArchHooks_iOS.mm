#include "global.h"
#include "ArchHooks_iOS.h"
#include "RageLog.h"
#include "RageUtil.h"
#include "RageFileManager.h"
#include "ProductInfo.h"
#include "archutils/SDL/SDLPlatform.h"
#include "archutils/SDL/ExternalFolders.h"

#include <cstdint>
#include <ctime>
#include <sys/utsname.h>

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

void ArchHooks_iOS::Init()
{
	/* Song folders are scanned and stat'ed a lot; nothing to set up here, but
	 * make sure the user-visible folders exist so they show up in the Files
	 * app ("On My iPhone > StepMania") before the first launch finishes. */
}

void ArchHooks_iOS::DumpDebugInfo()
{
	struct utsname u;
	uname( &u );
	UIDevice *dev = [UIDevice currentDevice];
	LOG->Info( "Model: %s (%s)", u.machine, [[dev model] UTF8String] );
	LOG->Info( "%s %s", [[dev systemName] UTF8String], [[dev systemVersion] UTF8String] );
	LOG->Info( "Memory: %.2f GB", [NSProcessInfo processInfo].physicalMemory / (1024.0*1024.0*1024.0) );
	LOG->Info( "CPUs: %lu", (unsigned long)[NSProcessInfo processInfo].activeProcessorCount );
}

bool ArchHooks_iOS::GoToURL( RString sUrl )
{
	NSURL *url = [NSURL URLWithString:[NSString stringWithUTF8String:sUrl.c_str()]];
	if( url == nil )
		return false;
	[[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
	return true;
}

float ArchHooks_iOS::GetDisplayAspectRatio()
{
	return SDLPlatform::GetLayout().GameAspect();
}

RString ArchHooks_iOS::GetClipboard()
{
	NSString *s = [UIPasteboard generalPasteboard].string;
	return s ? RString([s UTF8String]) : RString();
}

RString ArchHooks::GetPreferredLanguage()
{
	NSArray<NSString *> *langs = [NSLocale preferredLanguages];
	if( langs.count == 0 )
		return "en";
	RString s = [langs[0] UTF8String];	// e.g. "en-US", "zh-Hant-TW"
	if( s.size() >= 7 && s.substr(0, 3) == "zh-" )
		return s.substr( 0, 7 );			// zh-Hans / zh-Hant
	return s.substr( 0, 2 );
}

std::int64_t ArchHooks::GetMicrosecondsSinceStart( bool bAccurate )
{
	timespec ts;
	clock_gettime( CLOCK_MONOTONIC, &ts );
	return std::int64_t(ts.tv_sec) * 1000000 + std::int64_t(ts.tv_nsec) / 1000;
}

static std::string PathForDirectory( NSSearchPathDirectory directory )
{
	NSURL *url = [[NSFileManager defaultManager] URLForDirectory:directory inDomain:NSUserDomainMask
		appropriateForURL:nil create:YES error:nil];
	if( url == nil )
		FAIL_M( "URLForDirectory() failed." );
	return [url fileSystemRepresentation];
}

static void MakeDir( const std::string &path )
{
	[[NSFileManager defaultManager] createDirectoryAtPath:[NSString stringWithUTF8String:path.c_str()]
		withIntermediateDirectories:YES attributes:nil error:nil];
}

/* The app bundle holds the stock game data (read-only). */
void ArchHooks::MountInitialFilesystems( const RString &sDirOfExecutable )
{
	NSString *resourcePath = [[NSBundle mainBundle] resourcePath];
	RString sRoot = resourcePath ? RString([resourcePath fileSystemRepresentation]) : sDirOfExecutable;
	// Depending on how the bundle was assembled the data may sit in a
	// Resources subfolder.
	if( ![[NSFileManager defaultManager] fileExistsAtPath:[NSString stringWithUTF8String:(sRoot + "/Themes").c_str()]] )
	{
		RString sAlt = sRoot + "/Resources";
		if( [[NSFileManager defaultManager] fileExistsAtPath:[NSString stringWithUTF8String:(sAlt + "/Themes").c_str()]] )
			sRoot = sAlt;
	}
	FILEMAN->Mount( "dirro", sRoot, "/" );
}

/* User data goes in Documents, which is shared with the Files app (and
 * Finder/iTunes file sharing), so song packs can be copied straight into
 * "StepMania/Songs". Caches and logs stay in Library. */
void ArchHooks::MountUserFilesystems( const RString &sDirOfExecutable )
{
	const std::string docs = PathForDirectory( NSDocumentDirectory );
	static const char *userDirs[] = {
		"Songs", "Courses", "Themes", "NoteSkins", "Announcers", "BGAnimations",
		"BackgroundEffects", "BackgroundTransitions", "CDTitles", "Characters",
		"Packages", "RandomMovies", "Save", "Screenshots", "Downloads"
	};
	for( const char *dir : userDirs )
	{
		const std::string path = docs + "/" + dir;
		MakeDir( path );
		FILEMAN->Mount( "dir", path, RString("/") + dir );
	}

	const std::string caches = PathForDirectory( NSCachesDirectory ) + "/" PRODUCT_ID;
	MakeDir( caches );
	FILEMAN->Mount( "dir", caches, "/Cache" );

	const std::string logs = PathForDirectory( NSLibraryDirectory ) + "/Logs/" PRODUCT_ID;
	MakeDir( logs );
	FILEMAN->Mount( "dir", logs, "/Logs" );

	// Folders the user linked from iCloud Drive / Files.
	ExternalFolders::MountAll();
}

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
