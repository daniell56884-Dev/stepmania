#include "global.h"
#include "LoadingWindow_SDL.h"
#include "RageUtil.h"
#include "archutils/SDL/SDLPlatform.h"
#include "archutils/SDL/TouchDeck.h"
#include "archutils/SDL/ExternalFolders.h"
#include "PrefsManager.h"

#include <cmath>

LoadingWindow_SDL::LoadingWindow_SDL()
{
	m_progress = 0;
	m_totalWork = 0;
	m_indeterminate = true;
}

LoadingWindow_SDL::~LoadingWindow_SDL()
{
	TouchDeck::SetLoadingText( "" );
	SDLPlatform::PumpEvents();
}

RString LoadingWindow_SDL::Init()
{
	if( !SDLPlatform::Init() )
		return "Couldn't create the SDL window";

	/* The window exists now, so we know the shape of the game area. Tell the
	 * preferences before the theme is loaded, so it is laid out for this
	 * screen from the start. */
	if( SDLPlatform::IsTouchDevice() && PREFSMAN )
	{
		SDLPlatform::RecomputeLayout();
		const float fAspect = SDLPlatform::GetLayout().GameAspect();
		if( std::abs(PREFSMAN->m_fDisplayAspectRatio.Get() - fAspect) > 0.005f )
			PREFSMAN->m_fDisplayAspectRatio.Set( fAspect );
	}
	// Unpack any .zip/.rar song archives dropped into the app's folder.
	ExternalFolders::ImportArchivesAtStartup( [this]( const std::string &s ) {
		m_sText = s;
		Refresh();
	} );

	m_sText = "Loading...";
	Refresh();
	return RString();
}

void LoadingWindow_SDL::Refresh()
{
	RString s = m_sText;
	if( !m_indeterminate && m_totalWork > 0 )
		s += ssprintf( "\n%d%%", int(100.0 * m_progress / m_totalWork) );
	TouchDeck::SetLoadingText( s );
	// Don't spend all of the loading time pumping events.
	if( m_LastPump.Ago() > 1/30.f )
	{
		SDLPlatform::PumpEvents();
		m_LastPump.Touch();
	}
}

void LoadingWindow_SDL::SetText( RString str )
{
	m_sText = str;
	Refresh();
}

void LoadingWindow_SDL::SetProgress( const int progress )
{
	LoadingWindow::SetProgress( progress );
	Refresh();
}

void LoadingWindow_SDL::SetTotalWork( const int totalWork )
{
	LoadingWindow::SetTotalWork( totalWork );
	m_indeterminate = false;
	Refresh();
}

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
