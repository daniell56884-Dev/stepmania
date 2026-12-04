#ifndef INPUT_HANDLER_SDL_H
#define INPUT_HANDLER_SDL_H

#include "InputHandler.h"
#include "RageTimer.h"

#include <map>
#include <vector>

union SDL_Event;

/* Keyboard, touch and on-screen-keyboard input via SDL3.
 *
 * - Hardware keyboards work as on desktop.
 * - When a text-entry screen is up, the system (iPhone) keyboard is shown and
 *   typed characters, including non-ASCII ones, are passed to the screen.
 * - Touches on the bottom touch deck press the keys bound to the matching
 *   game buttons (so user remaps in "Config Key/Joy Mappings" still apply).
 * - Swipes on the game area navigate menus; a two-finger tap goes back. */
class InputHandler_SDL: public InputHandler
{
public:
	InputHandler_SDL();
	~InputHandler_SDL();

	void Update();
	void GetDevicesAndDescriptions( std::vector<InputDeviceInfo> &vDevicesOut );
	wchar_t DeviceButtonToChar( DeviceButton button, bool bUseCurrentKeyModifiers );

	void OnEvent( const SDL_Event &e );
	void OnDeckButton( int iId, bool bDown );

private:
	void PressKey( DeviceButton b, bool bDown );
	void TapKey( DeviceButton b );
	void TypeCodepoint( unsigned cp );
	void UpdateDeck();
	void UpdateTextInput();
	void HideKeyboard();
	void ApplyLayoutIfNeeded();

	// Touch-deck state
	int m_iDeckMode;			// -1 = not built yet
	RString m_sDeckSignature;
	std::map<int, DeviceButton> m_DeckButtonToKey;
	std::map<int, bool> m_DeckButtonDown;

	// Text input
	bool m_bTextInputActive;
	bool m_bTextInputForced;	// user pressed the keyboard key on the deck
	bool m_bTextInputSuppressed;	// user put the keyboard away on this screen
	const class Screen *m_pTextInputScreen;
	RageTimer m_KeyboardShownTimer;
	std::map<int, wchar_t> m_OtherKeyChars;	// KEY_OTHER_n -> character
	int m_iNextOtherKey;

	// Layout
	unsigned m_iAppliedLayoutSerial;
	RageTimer m_LayoutChangedTimer;

	// Gestures
	struct Touch { float x0, y0, x, y; RageTimer start; };
	std::map<long long, Touch> m_Touches;
	int m_iMaxFingersInGesture;
};

#endif

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
