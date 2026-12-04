#include "global.h"
#include "SDLPlatform.h"
#include "TouchDeck.h"
#include "RageLog.h"
#include "ProductInfo.h"
#include "arch/ArchHooks/ArchHooks.h"

#include <SDL3/SDL.h>

#include <algorithm>
#include <cmath>

namespace
{
	SDL_Window *g_pWindow = nullptr;
	bool g_bInitialized = false;
	bool g_bDeckEnabled = true;
	bool g_bInBackground = false;
	std::function<void(const SDL_Event &)> g_Listener;
	SDLPlatform::Layout g_Layout;
	std::uint32_t g_iLayoutSerial = 0;

	/* A display whose shorter side is at least this many points is treated as
	 * the large, unfolded screen (regular iPhones top out around 440pt; the
	 * iPhone Duo's inner display and iPads are well above this). */
	const float UNFOLDED_MIN_SIDE_PT = 500.0f;

	/* StepMania themes are laid out for aspect ratios between 4:3 and 16:9.
	 * Narrower than 4:3 and they get cut off at the sides (wider is fine: the
	 * theme just gets extra room at the edges). */
	const float MIN_GAME_ASPECT = 4.0f / 3.0f;
	const float MAX_GAME_ASPECT = 16.0f / 9.0f;
	// Smallest touch deck, in points / as a share of the screen height.
	const float MIN_DECK_PT = 120.0f;
	const float MIN_DECK_LANDSCAPE_SHARE = 0.28f;
}

bool SDLPlatform::Layout::operator==( const Layout &o ) const
{
	return iDrawableWidth == o.iDrawableWidth && iDrawableHeight == o.iDrawableHeight &&
		iGameX == o.iGameX && iGameY == o.iGameY &&
		iGameWidth == o.iGameWidth && iGameHeight == o.iGameHeight &&
		fDeckX == o.fDeckX && fDeckY == o.fDeckY &&
		fDeckWidth == o.fDeckWidth && fDeckHeight == o.fDeckHeight &&
		bDeckVisible == o.bDeckVisible && bUnfolded == o.bUnfolded;
}

bool SDLPlatform::IsTouchDevice()
{
#if defined(IOS)
	return true;
#else
	// Desktop testing of the touch layout: SM_FAKE_TOUCH_DECK=1
	static const bool bFake = SDL_getenv( "SM_FAKE_TOUCH_DECK" ) != nullptr;
	return bFake;
#endif
}

bool SDLPlatform::Init()
{
	if( g_bInitialized )
		return g_pWindow != nullptr;
	g_bInitialized = true;

	SDL_SetHint( SDL_HINT_TOUCH_MOUSE_EVENTS, "0" );
	SDL_SetHint( SDL_HINT_MOUSE_TOUCH_EVENTS, "0" );
	SDL_SetHint( SDL_HINT_IOS_HIDE_HOME_INDICATOR, "2" );
	SDL_SetHint( SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight Portrait" );
	// StepMania keeps the screen awake itself during gameplay.
	SDL_SetHint( SDL_HINT_VIDEO_ALLOW_SCREENSAVER, "0" );

	if( !SDL_InitSubSystem(SDL_INIT_VIDEO | SDL_INIT_EVENTS) )
	{
		if( LOG ) LOG->Warn( "SDL_Init failed: %s", SDL_GetError() );
		return false;
	}

#if defined(IOS)
	// gl4es translates StepMania's desktop OpenGL to OpenGL ES 2.0.
	SDL_GL_SetAttribute( SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_ES );
	SDL_GL_SetAttribute( SDL_GL_CONTEXT_MAJOR_VERSION, 2 );
	SDL_GL_SetAttribute( SDL_GL_CONTEXT_MINOR_VERSION, 0 );
	SDL_GL_SetAttribute( SDL_GL_STENCIL_SIZE, 8 );
	const SDL_WindowFlags flags = SDL_WINDOW_OPENGL | SDL_WINDOW_FULLSCREEN |
		SDL_WINDOW_HIGH_PIXEL_DENSITY | SDL_WINDOW_RESIZABLE | SDL_WINDOW_BORDERLESS;
	const int w = 0, h = 0;
	g_bDeckEnabled = true;
#else
	SDL_GL_SetAttribute( SDL_GL_CONTEXT_MAJOR_VERSION, 2 );
	SDL_GL_SetAttribute( SDL_GL_CONTEXT_MINOR_VERSION, 1 );
	const SDL_WindowFlags flags = SDL_WINDOW_OPENGL | SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIDDEN;
	int w = 854, h = 480;
	// Desktop testing of phone screens: SM_TEST_WINDOW=626x890
	if( const char *sz = SDL_getenv("SM_TEST_WINDOW") )
		SDL_sscanf( sz, "%dx%d", &w, &h );
	g_bDeckEnabled = IsTouchDevice();
#endif
	SDL_GL_SetAttribute( SDL_GL_DOUBLEBUFFER, 1 );
	SDL_GL_SetAttribute( SDL_GL_DEPTH_SIZE, 24 );
	SDL_GL_SetAttribute( SDL_GL_RED_SIZE, 8 );
	SDL_GL_SetAttribute( SDL_GL_GREEN_SIZE, 8 );
	SDL_GL_SetAttribute( SDL_GL_BLUE_SIZE, 8 );

	g_pWindow = SDL_CreateWindow( PRODUCT_FAMILY, w, h, flags );
	if( g_pWindow == nullptr )
	{
		if( LOG ) LOG->Warn( "SDL_CreateWindow failed: %s", SDL_GetError() );
		return false;
	}

	TouchDeck::Init( g_pWindow );
	RecomputeLayout();
	return true;
}

void SDLPlatform::Shutdown()
{
	TouchDeck::Shutdown();
	if( g_pWindow )
		SDL_DestroyWindow( g_pWindow );
	g_pWindow = nullptr;
	g_bInitialized = false;
	SDL_QuitSubSystem( SDL_INIT_VIDEO | SDL_INIT_EVENTS );
}

SDL_Window *SDLPlatform::GetWindow()
{
	return g_pWindow;
}

void SDLPlatform::SetEventListener( std::function<void(const SDL_Event &)> fn )
{
	g_Listener = std::move( fn );
}

void SDLPlatform::SetDeckEnabled( bool bEnabled )
{
	if( g_bDeckEnabled == bEnabled )
		return;
	g_bDeckEnabled = bEnabled;
	RecomputeLayout();
}

bool SDLPlatform::GetDeckEnabled()
{
	return g_bDeckEnabled;
}

const SDLPlatform::Layout &SDLPlatform::GetLayout()
{
	return g_Layout;
}

std::uint32_t SDLPlatform::GetLayoutSerial()
{
	return g_iLayoutSerial;
}

void SDLPlatform::RecomputeLayout()
{
	if( g_pWindow == nullptr )
		return;

	Layout l;
	int wpt = 0, hpt = 0, wpx = 0, hpx = 0;
	SDL_GetWindowSize( g_pWindow, &wpt, &hpt );
	SDL_GetWindowSizeInPixels( g_pWindow, &wpx, &hpx );
	if( wpt <= 0 || hpt <= 0 || wpx <= 0 || hpx <= 0 )
		return;

	l.iDrawableWidth = wpx;
	l.iDrawableHeight = hpx;
	l.fWindowWidthPt = float(wpt);
	l.fWindowHeightPt = float(hpt);
	l.fPixelsPerPoint = float(hpx) / float(hpt);
	l.bPortrait = hpt > wpt;
	l.bUnfolded = std::min( wpt, hpt ) >= UNFOLDED_MIN_SIDE_PT;

	SDL_Rect safe = { 0, 0, wpt, hpt };
	SDL_GetWindowSafeArea( g_pWindow, &safe );
	const float fW = float(wpt), fH = float(hpt);
	const float s = l.fPixelsPerPoint;
	/* Use the full width. On iPhone Duo the status bar and camera sit in a
	 * vertical strip that the safe area excludes; leaving it out shows a black
	 * bar, and the status bar is hidden anyway. */
	const float fSafeX = 0, fSafeW = fW;
	{
		static int iLastW = -1, iLastH = -1;
		if( (wpt != iLastW || hpt != iLastH) && LOG )
		{
			iLastW = wpt; iLastH = hpt;
			LOG->Info( "SDLPlatform: window %dx%d pt, %dx%d px, safe area (%d,%d %dx%d)",
				wpt, hpt, wpx, hpx, safe.x, safe.y, safe.w, safe.h );
		}
	}
	l.bDeckVisible = g_bDeckEnabled && TouchDeck::IsAvailable();

	/* Game rectangle in points (top-left origin). */
	float gx = 0, gy = 0, gw = fW, gh = fH;
	if( l.bDeckVisible )
	{
		/* The game spans the full width under the notch/island, sized to a
		 * shape the themes support; the deck takes everything below it. In
		 * portrait that means a 4:3 picture with big pads underneath; in
		 * landscape a 16:9-or-wider picture over a slimmer deck. */
		const float fTop = float(safe.y);
		const float fAvailH = fH - fTop;
		const float fMinDeck = std::max( MIN_DECK_PT, l.bPortrait ? 0.f : fH * MIN_DECK_LANDSCAPE_SHARE );
		gw = fSafeW;
		gh = std::min( gw / MIN_GAME_ASPECT, fAvailH - fMinDeck );
		gh = std::max( gh, 1.0f );
		if( gw / gh > MAX_GAME_ASPECT * 1.25f )
		{
			// Very wide: keep the picture a sane shape, centred.
			gw = gh * MAX_GAME_ASPECT * 1.25f;
		}
		gx = fSafeX + (fSafeW - gw) / 2;
		gy = fTop;
		l.fDeckX = fSafeX;
		l.fDeckY = std::round( gy + gh );
		l.fDeckWidth = fSafeW;
		l.fDeckHeight = fH - l.fDeckY;
	}
	else
	{
		// No deck: use the whole screen, within the supported shapes.
		gw = fSafeW;
		const float fAspect = gw / fH;
		if( fAspect < MIN_GAME_ASPECT )
			gh = gw / MIN_GAME_ASPECT;
		else if( fAspect > MAX_GAME_ASPECT * 1.25f )
			gw = fH * MAX_GAME_ASPECT * 1.25f;
		gx = fSafeX + (fSafeW - gw) / 2;
		gy = (fH - gh) / 2;
		l.fDeckX = l.fDeckY = l.fDeckWidth = l.fDeckHeight = 0;
	}

	// To pixels, OpenGL convention (origin bottom-left).
	l.iGameWidth = int( std::lround(gw * s) );
	l.iGameHeight = int( std::lround(gh * s) );
	l.iGameWidth -= l.iGameWidth % 2;
	l.iGameHeight -= l.iGameHeight % 2;
	l.iGameX = int( std::lround(gx * s) );
	l.iGameY = hpx - int( std::lround(gy * s) ) - l.iGameHeight;
	if( l.iGameWidth <= 0 || l.iGameHeight <= 0 )
	{
		l.iGameX = 0; l.iGameY = 0;
		l.iGameWidth = wpx; l.iGameHeight = hpx;
	}
	const float fDeckH = l.fDeckHeight;

	if( l != g_Layout )
	{
		g_Layout = l;
		++g_iLayoutSerial;
		TouchDeck::SetFrame( l.fDeckX, l.fDeckY, l.fDeckWidth, l.fDeckHeight, l.bDeckVisible );
		if( LOG )
			LOG->Trace( "SDLPlatform: layout %dx%d px, game %dx%d at (%d,%d), deck %.0fpt, %s, %s",
				wpx, hpx, l.iGameWidth, l.iGameHeight, l.iGameX, l.iGameY, fDeckH,
				l.bUnfolded ? "unfolded" : "folded", l.bPortrait ? "portrait" : "landscape" );
	}
}

static void HandlePlatformEvent( const SDL_Event &e )
{
	switch( e.type )
	{
	case SDL_EVENT_QUIT:
	case SDL_EVENT_TERMINATING:
		ArchHooks::SetUserQuit();
		break;
	case SDL_EVENT_WINDOW_RESIZED:
	case SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED:
	case SDL_EVENT_WINDOW_SAFE_AREA_CHANGED:
	case SDL_EVENT_WINDOW_DISPLAY_CHANGED:
	case SDL_EVENT_DISPLAY_ORIENTATION:
	case SDL_EVENT_DISPLAY_CURRENT_MODE_CHANGED:
		SDLPlatform::RecomputeLayout();
		break;
	case SDL_EVENT_WINDOW_FOCUS_GAINED:
		if( HOOKS ) HOOKS->SetHasFocus( true );
		break;
	case SDL_EVENT_WINDOW_FOCUS_LOST:
		if( HOOKS ) HOOKS->SetHasFocus( false );
		break;
	case SDL_EVENT_WILL_ENTER_BACKGROUND:
	case SDL_EVENT_DID_ENTER_BACKGROUND:
		g_bInBackground = true;
		break;
	case SDL_EVENT_WILL_ENTER_FOREGROUND:
	case SDL_EVENT_DID_ENTER_FOREGROUND:
		g_bInBackground = false;
		break;
	default:
		break;
	}
}

void SDLPlatform::PumpEvents()
{
	if( !g_bInitialized )
		return;

	SDL_Event e;
	while( SDL_PollEvent(&e) )
	{
		HandlePlatformEvent( e );
		if( g_Listener )
			g_Listener( e );
	}

	/* iOS terminates apps that touch the GPU while backgrounded, so stop the
	 * game loop right here until we're back in the foreground. */
	while( g_bInBackground && !ArchHooks::UserQuit() )
	{
		if( SDL_WaitEventTimeout(&e, 500) )
		{
			HandlePlatformEvent( e );
			if( g_Listener )
				g_Listener( e );
		}
	}
}

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
