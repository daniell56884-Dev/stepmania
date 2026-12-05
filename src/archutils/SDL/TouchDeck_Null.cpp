#include "global.h"
#include "TouchDeck.h"
#include "SDLPlatform.h"
#include "ExternalFolders.h"

/* Desktop builds have no touch deck. */
void TouchDeck::Init( SDL_Window * ) { }
void TouchDeck::Shutdown() { }
bool TouchDeck::IsAvailable() { return SDLPlatform::IsTouchDevice(); } // only when faked for testing
void TouchDeck::SetCallback( ButtonCallback ) { }
void TouchDeck::SetFrame( float, float, float, float, bool ) { }
void TouchDeck::SetButtons( Mode, const std::vector<Button> & ) { }
void TouchDeck::SetLit( int, bool ) { }
void TouchDeck::SetLoadingText( const std::string & ) { }
void TouchDeck::Raise() { }
void TouchDeck::SetKeyboardBar( bool, int, int ) { }

bool ExternalFolders::IsAvailable() { return false; }
void ExternalFolders::MountAll() { }
void ExternalFolders::ShowManager() { }
void ExternalFolders::ImportArchivesAtStartup( const std::function<void(const std::string &)> & ) { }
bool ExternalFolders::SongReloadRequested() { return false; }
void ExternalFolders::ClearSongReloadRequest() { }

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
