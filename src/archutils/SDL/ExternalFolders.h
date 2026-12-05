/* ExternalFolders - song folders that live outside the app, e.g. in iCloud
 * Drive, linked with the system folder picker.
 *
 * The app keeps permission to each linked folder (a security-scoped bookmark)
 * and mounts it read-only on every launch:
 *  - a folder holding Songs/, Themes/, NoteSkins/... is mounted like an extra
 *    StepMania data folder (union with the built-in one),
 *  - a folder of song packs is added to /Songs,
 *  - a single pack (its subfolders hold .sm/.ssc files) becomes /Songs/<name>.
 * Files that are only in iCloud are downloaded in the background. */

#ifndef EXTERNAL_FOLDERS_H
#define EXTERNAL_FOLDERS_H

#include <functional>
#include <string>

namespace ExternalFolders
{
	bool IsAvailable();
	/* Mount every linked folder. Called once while mounting user filesystems. */
	void MountAll();
	/* Show the "add / remove linked folders" menu. */
	void ShowManager();

	/* Unpack song archives (.zip/.rar) that were copied into the app's
	 * Documents (or its Songs folder) into Songs. Called before songs load. */
	void ImportArchivesAtStartup( const std::function<void(const std::string &)> &progress );
	/* Set after archives were imported from the menu: the song list should be
	 * reloaded once it is safe to do so. */
	bool SongReloadRequested();
	void ClearSongReloadRequest();
}

#endif

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
