/* TouchDeck - native on-screen controls shown at the bottom of a touch screen.
 *
 * In gameplay it shows one big pad per column (with an arrow indicator that
 * lights up while pressed). In menus it shows navigation buttons plus a key
 * to bring up the system keyboard. The iOS implementation is UIKit based
 * (TouchDeck_iOS.mm); other platforms use the no-op TouchDeck_Null.cpp. */

#ifndef TOUCH_DECK_H
#define TOUCH_DECK_H

#include <string>
#include <vector>

struct SDL_Window;

namespace TouchDeck
{
	enum Mode
	{
		Mode_Menu,
		Mode_Gameplay
	};

	enum Icon
	{
		Icon_None,
		Icon_Left, Icon_Down, Icon_Up, Icon_Right,
		Icon_UpLeft, Icon_UpRight, Icon_DownLeft, Icon_DownRight,
		Icon_Center,
		Icon_Start, Icon_Back, Icon_Select, Icon_Keyboard, Icon_Folder
	};

	struct Button
	{
		int iId = 0;
		Icon icon = Icon_None;
		std::string sLabel;
		// Lanes are the big gameplay pads; other buttons are drawn in the
		// slimmer row above them (gameplay) or in the menu grid.
		bool bLane = false;
	};

	/* Called on the main thread when a button goes down or up. */
	typedef void (*ButtonCallback)( int iId, bool bDown );

	void Init( SDL_Window *pWindow );
	void Shutdown();
	bool IsAvailable();

	void SetCallback( ButtonCallback pfn );
	/* Position in window points (top-left origin). */
	void SetFrame( float x, float y, float w, float h, bool bVisible );
	void SetButtons( Mode mode, const std::vector<Button> &vButtons );
	/* Light up a lane indicator (e.g. when the engine reports a step). */
	void SetLit( int iId, bool bLit );
	/* Progress text shown over the screen while songs load ("" hides it). */
	void SetLoadingText( const std::string &sText );
	/* Keep the deck above the game view (SDL may swap its views). */
	void Raise();
	/* A bar that sits on top of the on-screen keyboard while it is up, with
	 * "Hide keyboard" and "Start" buttons (the keyboard covers the deck).
	 * They report iHideId / iStartId through the button callback. */
	void SetKeyboardBar( bool bEnabled, int iHideId, int iStartId );
}

#endif

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
