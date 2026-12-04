/* SDLPlatform - shared SDL3 window, event pump and screen layout.
 *
 * Used by LowLevelWindow_SDL, InputHandler_SDL and LoadingWindow_SDL.
 * On iOS the screen is split into a "game area" (StepMania renders here) and
 * a "touch deck" at the bottom (native UIKit controls, see TouchDeck.h).
 * The split depends on the screen size, so it changes when a foldable phone
 * such as the iPhone Duo is opened or closed. */

#ifndef SDL_PLATFORM_H
#define SDL_PLATFORM_H

#include <cstdint>
#include <functional>

union SDL_Event;
struct SDL_Window;

namespace SDLPlatform
{
	struct Layout
	{
		// Whole drawable, in pixels.
		int iDrawableWidth = 0, iDrawableHeight = 0;
		// Window size in points (UIKit units).
		float fWindowWidthPt = 0, fWindowHeightPt = 0;
		float fPixelsPerPoint = 1;

		// Game area, in pixels, OpenGL convention (origin bottom-left).
		int iGameX = 0, iGameY = 0, iGameWidth = 0, iGameHeight = 0;

		// Touch deck, in points, UIKit convention (origin top-left).
		float fDeckX = 0, fDeckY = 0, fDeckWidth = 0, fDeckHeight = 0;

		bool bDeckVisible = false;
		bool bUnfolded = false;		// large (inner) display in use
		bool bPortrait = false;

		float GameAspect() const { return iGameHeight > 0 ? float(iGameWidth) / float(iGameHeight) : 16.f/9.f; }
		bool operator==( const Layout &o ) const;
		bool operator!=( const Layout &o ) const { return !(*this == o); }
	};

	/* Initialize SDL video/events and create the main window (once). */
	bool Init();
	void Shutdown();
	SDL_Window *GetWindow();
	bool IsTouchDevice();

	/* Poll every pending SDL event and dispatch it to the listener.
	 * Blocks while the app is in the background (iOS forbids GL calls then). */
	void PumpEvents();

	/* Receives every SDL event pumped (keyboard, text, touch...). */
	void SetEventListener( std::function<void(const SDL_Event &)> fn );

	/* Whether the bottom touch deck should take up screen space. */
	void SetDeckEnabled( bool bEnabled );
	bool GetDeckEnabled();

	/* Current layout (recomputed on resize / fold / rotation). */
	const Layout &GetLayout();
	/* Incremented every time the layout changes. */
	std::uint32_t GetLayoutSerial();
	void RecomputeLayout();
}

#endif

/*
 * (c) 2026 StepMania iOS port contributors
 * All rights reserved.
 *
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software and associated documentation files (the
 * "Software"), to deal in the Software without restriction, including
 * without limitation the rights to use, copy, modify, merge, publish,
 * distribute, and/or sell copies of the Software, and to permit persons to
 * whom the Software is furnished to do so, provided that the above
 * copyright notice(s) and this permission notice appear in all copies of
 * the Software and that both the above copyright notice(s) and this
 * permission notice appear in supporting documentation.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS
 * OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
 * MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF
 * THIRD PARTY RIGHTS. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS
 * INCLUDED IN THIS NOTICE BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT
 * OR CONSEQUENTIAL DAMAGES, OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS
 * OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR
 * OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR
 * PERFORMANCE OF THIS SOFTWARE.
 */
