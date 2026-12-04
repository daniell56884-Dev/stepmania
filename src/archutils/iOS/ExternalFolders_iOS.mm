#include "global.h"
#include "archutils/SDL/ExternalFolders.h"
#include "archutils/SDL/SDLPlatform.h"
#include "RageFileManager.h"
#include "RageUtil.h"
#include "ScreenManager.h"

#include <SDL3/SDL.h>

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *const kBookmarksKey = @"SMExternalFolderBookmarks";

// Folders mounted during this run (resolved URL path), to avoid mounting twice.
static NSMutableSet<NSString *> *g_Mounted = nil;

static NSArray<NSData *> *LoadBookmarks()
{
	NSArray *a = [[NSUserDefaults standardUserDefaults] arrayForKey:kBookmarksKey];
	return a ? a : @[];
}

static void SaveBookmarks( NSArray<NSData *> *bookmarks )
{
	[[NSUserDefaults standardUserDefaults] setObject:bookmarks forKey:kBookmarksKey];
}

static NSURL *ResolveBookmark( NSData *data, NSData **refreshed )
{
	BOOL stale = NO;
	NSError *err = nil;
	NSURL *url = [NSURL URLByResolvingBookmarkData:data options:0 relativeToURL:nil
		bookmarkDataIsStale:&stale error:&err];
	if( url == nil )
	{
		NSLog( @"StepMania: couldn't resolve a linked folder: %@", err );
		return nil;
	}
	[url startAccessingSecurityScopedResource]; // kept for the app's lifetime
	if( stale && refreshed )
		*refreshed = [url bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:nil];
	return url;
}

static BOOL IsSimfile( NSString *name )
{
	NSString *ext = name.pathExtension.lowercaseString;
	// iCloud placeholders for files not downloaded yet: ".Song.ssc.icloud"
	if( [ext isEqualToString:@"icloud"] )
		ext = name.stringByDeletingPathExtension.pathExtension.lowercaseString;
	return [@[@"sm", @"ssc", @"dwi", @"bms", @"bme", @"bml", @"ksf", @"sma"] containsObject:ext];
}

static NSArray<NSURL *> *Children( NSURL *dir )
{
	NSArray *items = [[NSFileManager defaultManager] contentsOfDirectoryAtURL:dir
		includingPropertiesForKeys:@[NSURLIsDirectoryKey] options:0 error:nil];
	return items ? items : @[];
}

static BOOL IsDir( NSURL *url )
{
	NSNumber *isDir = nil;
	[url getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
	return isDir.boolValue;
}

static BOOL ContainsSimfile( NSURL *dir )
{
	for( NSURL *u in Children(dir) )
		if( IsSimfile(u.lastPathComponent) )
			return YES;
	return NO;
}

/* Ask iCloud to bring down everything under the folder that isn't on the
 * device yet. Reading a file that hasn't arrived also downloads it (slowly),
 * so this just gets it done up front, in the background. */
static void DownloadFromICloud( NSURL *root )
{
	dispatch_async( dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
		NSFileManager *fm = [NSFileManager defaultManager];
		NSDirectoryEnumerator *e = [fm enumeratorAtURL:root
			includingPropertiesForKeys:@[NSURLUbiquitousItemDownloadingStatusKey, NSURLIsUbiquitousItemKey]
			options:0 errorHandler:nil];
		int requested = 0;
		for( NSURL *u in e )
		{
			NSString *name = u.lastPathComponent;
			NSURL *target = u;
			if( [name hasPrefix:@"."] && [name.pathExtension isEqualToString:@"icloud"] )
			{
				NSString *real = [name substringFromIndex:1].stringByDeletingPathExtension;
				target = [u.URLByDeletingLastPathComponent URLByAppendingPathComponent:real];
			}
			else
			{
				NSNumber *ubiq = nil;
				[u getResourceValue:&ubiq forKey:NSURLIsUbiquitousItemKey error:nil];
				if( !ubiq.boolValue )
					continue;
				NSString *status = nil;
				[u getResourceValue:&status forKey:NSURLUbiquitousItemDownloadingStatusKey error:nil];
				if( status == nil || [status isEqualToString:NSURLUbiquitousItemDownloadingStatusCurrent] )
					continue;
			}
			if( [fm startDownloadingUbiquitousItemAtURL:target error:nil] )
				++requested;
		}
		if( requested )
			NSLog( @"StepMania: requested %d files from iCloud under %@", requested, root.path );
	});
}

/* Returns a short description of how the folder was added. */
static NSString *MountFolder( NSURL *url )
{
	if( g_Mounted == nil )
		g_Mounted = [NSMutableSet set];
	NSString *path = url.path;
	if( path == nil || [g_Mounted containsObject:path] )
		return nil;
	[g_Mounted addObject:path];

	const RString sPath = [url fileSystemRepresentation];
	NSString *name = url.lastPathComponent;
	DownloadFromICloud( url );

	static NSArray *dataDirs = @[@"Songs", @"Courses", @"Themes", @"NoteSkins", @"Announcers",
		@"BGAnimations", @"Characters", @"BackgroundEffects", @"BackgroundTransitions"];
	BOOL hasDataDirs = NO, hasPackLikeChild = NO;
	for( NSURL *child in Children(url) )
	{
		if( !IsDir(child) )
			continue;
		if( [dataDirs containsObject:child.lastPathComponent] )
			hasDataDirs = YES;
		else if( ContainsSimfile(child) )
			hasPackLikeChild = YES;
	}

	if( hasDataDirs )
	{
		FILEMAN->Mount( "dirro", sPath, "/" );
		return [NSString stringWithFormat:@"“%@” (StepMania folder)", name];
	}
	if( ContainsSimfile(url) )
	{
		// A single song: put it in a pack named after its parent folder.
		NSString *pack = url.URLByDeletingLastPathComponent.lastPathComponent ?: @"iCloud";
		FILEMAN->Mount( "dirro", sPath, ssprintf("/Songs/%s/%s", pack.UTF8String, name.UTF8String) );
		return [NSString stringWithFormat:@"“%@” (song)", name];
	}
	if( hasPackLikeChild )
	{
		FILEMAN->Mount( "dirro", sPath, ssprintf("/Songs/%s", name.UTF8String) );
		return [NSString stringWithFormat:@"“%@” (song pack)", name];
	}
	FILEMAN->Mount( "dirro", sPath, "/Songs" );
	return [NSString stringWithFormat:@"“%@” (folder of song packs)", name];
}

bool ExternalFolders::IsAvailable()
{
	return true;
}

void ExternalFolders::MountAll()
{
	NSMutableArray<NSData *> *bookmarks = [LoadBookmarks() mutableCopy];
	BOOL changed = NO;
	for( NSUInteger i = 0; i < bookmarks.count; ++i )
	{
		NSData *refreshed = nil;
		NSURL *url = ResolveBookmark( bookmarks[i], &refreshed );
		if( url == nil )
			continue; // keep it; the folder may just be unavailable right now
		if( refreshed )
		{
			bookmarks[i] = refreshed;
			changed = YES;
		}
		NSString *how = MountFolder( url );
		if( how )
			NSLog( @"StepMania: mounted linked folder %@", how );
	}
	if( changed )
		SaveBookmarks( bookmarks );
}

// ---------------------------------------------------------------------------

@interface SMFolderPickerDelegate : NSObject <UIDocumentPickerDelegate>
@end

@implementation SMFolderPickerDelegate
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls
{
	NSMutableArray<NSData *> *bookmarks = [LoadBookmarks() mutableCopy];
	NSMutableArray<NSString *> *added = [NSMutableArray array];
	for( NSURL *url in urls )
	{
		if( ![url startAccessingSecurityScopedResource] )
			NSLog( @"StepMania: no access to %@", url.path );
		NSError *err = nil;
		NSData *bm = [url bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:&err];
		if( bm == nil )
		{
			NSLog( @"StepMania: couldn't remember %@: %@", url.path, err );
			continue;
		}
		[bookmarks addObject:bm];
		NSString *how = MountFolder( url );
		if( how )
			[added addObject:how];
	}
	SaveBookmarks( bookmarks );
	if( added.count && SCREENMAN )
		SCREENMAN->SystemMessage( ssprintf("Linked %s. Restart StepMania (or Options > Reload Songs) to see the new songs.",
			[added componentsJoinedByString:@", "].UTF8String) );
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller { }
@end

static SMFolderPickerDelegate *g_PickerDelegate = nil;

static UIViewController *PresentingController()
{
	SDL_Window *pWindow = SDLPlatform::GetWindow();
	if( pWindow == nullptr )
		return nil;
	SDL_PropertiesID props = SDL_GetWindowProperties( pWindow );
	UIWindow *win = (__bridge UIWindow *)SDL_GetPointerProperty( props, SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, nullptr );
	UIViewController *vc = win.rootViewController;
	while( vc.presentedViewController )
		vc = vc.presentedViewController;
	return vc;
}

static void ShowPicker()
{
	UIViewController *vc = PresentingController();
	if( vc == nil )
		return;
	UIDocumentPickerViewController *picker =
		[[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeFolder] asCopy:NO];
	picker.allowsMultipleSelection = YES;
	picker.directoryURL = nil; // start wherever the user last was (iCloud Drive by default)
	if( g_PickerDelegate == nil )
		g_PickerDelegate = [SMFolderPickerDelegate new];
	picker.delegate = g_PickerDelegate;
	[vc presentViewController:picker animated:YES completion:nil];
}

void ExternalFolders::ShowManager()
{
	UIViewController *vc = PresentingController();
	if( vc == nil )
		return;

	NSArray<NSData *> *bookmarks = LoadBookmarks();
	NSString *msg = bookmarks.count
		? @"Songs in these folders are loaded at launch. Tap one to unlink it."
		: @"Link a folder from iCloud Drive (or anywhere in Files) to play the songs in it.";
	UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Song folders"
		message:msg preferredStyle:UIAlertControllerStyleActionSheet];

	[sheet addAction:[UIAlertAction actionWithTitle:@"Link a folder…" style:UIAlertActionStyleDefault
		handler:^(UIAlertAction *action) { ShowPicker(); }]];

	for( NSUInteger i = 0; i < bookmarks.count; ++i )
	{
		BOOL stale = NO;
		NSURL *url = [NSURL URLByResolvingBookmarkData:bookmarks[i] options:0 relativeToURL:nil
			bookmarkDataIsStale:&stale error:nil];
		NSString *name = url ? url.lastPathComponent : @"(unavailable folder)";
		NSData *bm = bookmarks[i];
		[sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"Unlink “%@”", name]
			style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
				NSMutableArray *remaining = [LoadBookmarks() mutableCopy];
				[remaining removeObject:bm];
				SaveBookmarks( remaining );
				if( SCREENMAN )
					SCREENMAN->SystemMessage( ssprintf("Unlinked “%s”. It disappears from the song list after a restart.", name.UTF8String) );
			}]];
	}
	if( bookmarks.count )
		[sheet addAction:[UIAlertAction actionWithTitle:@"Download everything from iCloud now" style:UIAlertActionStyleDefault
			handler:^(UIAlertAction *action) {
				for( NSData *bm in LoadBookmarks() )
				{
					NSURL *url = ResolveBookmark( bm, nullptr );
					if( url )
						DownloadFromICloud( url );
				}
				if( SCREENMAN )
					SCREENMAN->SystemMessage( "Downloading linked folders from iCloud in the background." );
			}]];
	[sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];

	// iPad shows action sheets as popovers, which need an anchor.
	UIPopoverPresentationController *pop = sheet.popoverPresentationController;
	if( pop )
	{
		pop.sourceView = vc.view;
		pop.sourceRect = CGRectMake( CGRectGetMidX(vc.view.bounds), CGRectGetMaxY(vc.view.bounds) * 0.7, 1, 1 );
	}
	[vc presentViewController:sheet animated:YES completion:nil];
}

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
