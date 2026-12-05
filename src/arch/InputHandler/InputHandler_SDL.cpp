#include "global.h"
#include "InputHandler_SDL.h"
#include "RageLog.h"
#include "RageUtil.h"
#include "Preference.h"
#include "PrefsManager.h"
#include "GameState.h"
#include "Style.h"
#include "InputMapper.h"
#include "ScreenManager.h"
#include "Screen.h"
#include "ScreenTextEntry.h"
#include "ThemeManager.h"
#include "StepMania.h"
#include "GameLoop.h"
#include "RageDisplay.h"
#include "archutils/SDL/SDLPlatform.h"
#include "archutils/SDL/TouchDeck.h"
#include "archutils/SDL/ExternalFolders.h"

#include <SDL3/SDL.h>

#include <algorithm>
#include <cmath>

REGISTER_INPUT_HANDLER_CLASS2( SDL, SDL );

/* Turn off to hide the on-screen controls (e.g. when playing with a game
 * controller or a USB dance pad) and give the whole screen to the game. */
static Preference<bool> g_bTouchControls( "TouchControls", true );
// Bumped when we change what a touch device gets by default (applied once).
static Preference<int> g_iTouchDefaultsVersion( "TouchDefaultsVersion", 0 );

namespace
{
	InputHandler_SDL *g_pInstance = nullptr;

	enum DeckIds
	{
		DECK_MENU_LEFT = 1, DECK_MENU_RIGHT, DECK_MENU_UP, DECK_MENU_DOWN,
		DECK_START, DECK_BACK, DECK_SELECT, DECK_KEYBOARD, DECK_FOLDERS,
		DECK_KB_HIDE, DECK_KB_START,
		DECK_LANE_FIRST = 100
	};

	const int NUM_OTHER_KEYS_FOR_TEXT = 64;

	// Wait for the fold/rotation animation to settle before re-laying out.
	const float LAYOUT_SETTLE_SECONDS = 0.4f;

	void DeckCallback( int iId, bool bDown )
	{
		if( g_pInstance )
			g_pInstance->OnDeckButton( iId, bDown );
	}

	DeviceButton SDLKeyToDeviceButton( SDL_Keycode key )
	{
		if( key >= 32 && key < 127 )
		{
			// Letters arrive lowercase; StepMania applies shift itself.
			if( key >= 'A' && key <= 'Z' )
				key = key - 'A' + 'a';
			return DeviceButton( key );
		}
		switch( key )
		{
		case SDLK_BACKSPACE: return KEY_BACK;
		case SDLK_TAB: return KEY_TAB;
		case SDLK_RETURN: return KEY_ENTER;
		case SDLK_PAUSE: return KEY_PAUSE;
		case SDLK_ESCAPE: return KEY_ESC;
		case SDLK_DELETE: return KEY_DEL;
		case SDLK_F1: return KEY_F1;   case SDLK_F2: return KEY_F2;
		case SDLK_F3: return KEY_F3;   case SDLK_F4: return KEY_F4;
		case SDLK_F5: return KEY_F5;   case SDLK_F6: return KEY_F6;
		case SDLK_F7: return KEY_F7;   case SDLK_F8: return KEY_F8;
		case SDLK_F9: return KEY_F9;   case SDLK_F10: return KEY_F10;
		case SDLK_F11: return KEY_F11; case SDLK_F12: return KEY_F12;
		case SDLK_F13: return KEY_F13; case SDLK_F14: return KEY_F14;
		case SDLK_F15: return KEY_F15; case SDLK_F16: return KEY_F16;
		case SDLK_LCTRL: return KEY_LCTRL;   case SDLK_RCTRL: return KEY_RCTRL;
		case SDLK_LSHIFT: return KEY_LSHIFT; case SDLK_RSHIFT: return KEY_RSHIFT;
		case SDLK_LALT: return KEY_LALT;     case SDLK_RALT: return KEY_RALT;
		case SDLK_LGUI: return KEY_LMETA;    case SDLK_RGUI: return KEY_RMETA;
		case SDLK_MENU: return KEY_MENU;
		case SDLK_NUMLOCKCLEAR: return KEY_NUMLOCK;
		case SDLK_SCROLLLOCK: return KEY_SCRLLOCK;
		case SDLK_CAPSLOCK: return KEY_CAPSLOCK;
		case SDLK_PRINTSCREEN: return KEY_PRTSC;
		case SDLK_UP: return KEY_UP;       case SDLK_DOWN: return KEY_DOWN;
		case SDLK_LEFT: return KEY_LEFT;   case SDLK_RIGHT: return KEY_RIGHT;
		case SDLK_INSERT: return KEY_INSERT;
		case SDLK_HOME: return KEY_HOME;   case SDLK_END: return KEY_END;
		case SDLK_PAGEUP: return KEY_PGUP; case SDLK_PAGEDOWN: return KEY_PGDN;
		case SDLK_KP_0: return KEY_KP_C0; case SDLK_KP_1: return KEY_KP_C1;
		case SDLK_KP_2: return KEY_KP_C2; case SDLK_KP_3: return KEY_KP_C3;
		case SDLK_KP_4: return KEY_KP_C4; case SDLK_KP_5: return KEY_KP_C5;
		case SDLK_KP_6: return KEY_KP_C6; case SDLK_KP_7: return KEY_KP_C7;
		case SDLK_KP_8: return KEY_KP_C8; case SDLK_KP_9: return KEY_KP_C9;
		case SDLK_KP_DIVIDE: return KEY_KP_SLASH;
		case SDLK_KP_MULTIPLY: return KEY_KP_ASTERISK;
		case SDLK_KP_MINUS: return KEY_KP_HYPHEN;
		case SDLK_KP_PLUS: return KEY_KP_PLUS;
		case SDLK_KP_PERIOD: return KEY_KP_PERIOD;
		case SDLK_KP_EQUALS: return KEY_KP_EQUAL;
		case SDLK_KP_ENTER: return KEY_KP_ENTER;
		default: return DeviceButton_Invalid;
		}
	}

	TouchDeck::Icon IconForButtonName( const RString &sName )
	{
		static const struct { const char *name; TouchDeck::Icon icon; } names[] = {
			{ "Left", TouchDeck::Icon_Left }, { "Down", TouchDeck::Icon_Down },
			{ "Up", TouchDeck::Icon_Up }, { "Right", TouchDeck::Icon_Right },
			{ "UpLeft", TouchDeck::Icon_UpLeft }, { "UpRight", TouchDeck::Icon_UpRight },
			{ "DownLeft", TouchDeck::Icon_DownLeft }, { "DownRight", TouchDeck::Icon_DownRight },
			{ "Center", TouchDeck::Icon_Center },
		};
		for( auto &n : names )
			if( sName.EqualsNoCase(n.name) )
				return n.icon;
		return TouchDeck::Icon_None;
	}

	/* The keyboard key currently bound to a game button, if any. */
	DeviceButton KeyForGameInput( const GameInput &gi )
	{
		if( INPUTMAPPER == nullptr )
			return DeviceButton_Invalid;
		for( int slot = 0; slot < NUM_GAME_TO_DEVICE_SLOTS; ++slot )
		{
			DeviceInput di;
			if( INPUTMAPPER->GameToDevice(gi, slot, di) && di.device == DEVICE_KEYBOARD )
				return di.button;
		}
		return DeviceButton_Invalid;
	}

	DeviceButton KeyForMenuButton( GameButton gb, DeviceButton fallback )
	{
		const DeviceButton b = KeyForGameInput( GameInput(GameController_1, gb) );
		return b != DeviceButton_Invalid ? b : fallback;
	}

	Screen *TopScreen()
	{
		return SCREENMAN ? SCREENMAN->GetTopScreen() : nullptr;
	}

	bool InGameplay()
	{
		Screen *pScreen = TopScreen();
		return pScreen != nullptr && pScreen->GetScreenType() == gameplay;
	}
}

InputHandler_SDL::InputHandler_SDL():
	m_iDeckMode(-1), m_bTextInputActive(false), m_bTextInputForced(false),
	m_bTextInputSuppressed(false), m_pTextInputScreen(nullptr),
	m_iNextOtherKey(0), m_iAppliedLayoutSerial(0), m_iMaxFingersInGesture(0)
{
	SDLPlatform::Init();
	g_pInstance = this;
	SDLPlatform::SetEventListener( [this]( const SDL_Event &e ) { OnEvent( e ); } );
	TouchDeck::SetCallback( DeckCallback );
	// If this changes the layout, ApplyLayoutIfNeeded() picks it up.
	m_iAppliedLayoutSerial = SDLPlatform::GetLayoutSerial();
	SDLPlatform::SetDeckEnabled( SDLPlatform::IsTouchDevice() && g_bTouchControls.Get() );

	// Touch defaults: one player's arrows go in the middle of the screen,
	// above the pads, instead of off to the left. Still changeable in Options.
	if( SDLPlatform::IsTouchDevice() && g_iTouchDefaultsVersion.Get() < 1 )
	{
		if( IPreference *pCenter = IPreference::GetPreferenceByName("Center1Player") )
			pCenter->FromString( "1" );
		g_iTouchDefaultsVersion.Set( 1 );
	}

	/* We're created right after the display, before any screen is loaded:
	 * make the theme's aspect ratio match the area the game is drawn in. */
	if( SDLPlatform::IsTouchDevice() && PREFSMAN && THEME && DISPLAY )
	{
		const ActualVideoModeParams cur = DISPLAY->GetActualVideoModeParams();
		if( cur.height > 0 )
		{
			const float fAspect = float(cur.width) / float(cur.height);
			if( std::abs(PREFSMAN->m_fDisplayAspectRatio.Get() - fAspect) > 0.005f )
			{
				// The theme was loaded for another shape: reload it fully
				// (happens on the next frame, before anything is shown).
				LOG->Trace( "InputHandler_SDL: aspect %.3f -> %.3f, reloading the theme",
					PREFSMAN->m_fDisplayAspectRatio.Get(), fAspect );
				PREFSMAN->m_fDisplayAspectRatio.Set( fAspect );
				THEME->UpdateLuaGlobals();
				THEME->ReloadSubscribers();
				GameLoop::ChangeTheme( THEME->GetCurThemeName() );
			}
		}
	}
}

InputHandler_SDL::~InputHandler_SDL()
{
	SDLPlatform::SetEventListener( nullptr );
	TouchDeck::SetCallback( nullptr );
	if( m_bTextInputActive )
		SDL_StopTextInput( SDLPlatform::GetWindow() );
	g_pInstance = nullptr;
}

void InputHandler_SDL::GetDevicesAndDescriptions( std::vector<InputDeviceInfo> &vDevicesOut )
{
	vDevicesOut.push_back( InputDeviceInfo(DEVICE_KEYBOARD, "Keyboard") );
}

wchar_t InputHandler_SDL::DeviceButtonToChar( DeviceButton button, bool bUseCurrentKeyModifiers )
{
	auto it = m_OtherKeyChars.find( button );
	if( it != m_OtherKeyChars.end() )
		return it->second;
	return InputHandler::DeviceButtonToChar( button, bUseCurrentKeyModifiers );
}

void InputHandler_SDL::PressKey( DeviceButton b, bool bDown )
{
	if( b == DeviceButton_Invalid )
		return;
	ButtonPressed( DeviceInput(DEVICE_KEYBOARD, b, bDown ? 1.0f : 0.0f, RageTimer()) );
}

void InputHandler_SDL::TapKey( DeviceButton b )
{
	PressKey( b, true );
	PressKey( b, false );
}

void InputHandler_SDL::TypeCodepoint( unsigned cp )
{
	if( cp >= 32 && cp < 127 )
	{
		// ASCII keys map 1:1 to DeviceButtons, and DeviceButtonToChar returns
		// the character itself (uppercase letters included) for them.
		TapKey( DeviceButton(cp) );
		return;
	}
	if( cp < 32 || cp > 0xFFFF )
		return;
	// Anything else (accents, kana, emoji in the BMP...) goes through a
	// spare "other" key that remembers which character it stands for.
	const DeviceButton b = DeviceButton( KEY_OTHER_0 + m_iNextOtherKey );
	m_iNextOtherKey = (m_iNextOtherKey + 1) % NUM_OTHER_KEYS_FOR_TEXT;
	m_OtherKeyChars[b] = wchar_t( cp );
	TapKey( b );
}

static unsigned DecodeUTF8( const char *&p )
{
	const unsigned char c = static_cast<unsigned char>( *p++ );
	if( c < 0x80 ) return c;
	int extra = (c >= 0xF0) ? 3 : (c >= 0xE0) ? 2 : (c >= 0xC0) ? 1 : 0;
	unsigned cp = c & (0x3F >> extra);
	while( extra-- > 0 && (static_cast<unsigned char>(*p) & 0xC0) == 0x80 )
		cp = (cp << 6) | (static_cast<unsigned char>(*p++) & 0x3F);
	return cp;
}

void InputHandler_SDL::OnEvent( const SDL_Event &e )
{
	switch( e.type )
	{
	case SDL_EVENT_KEY_DOWN:
	case SDL_EVENT_KEY_UP:
	{
		if( e.key.repeat )
			break; // StepMania does its own key repeat
		const DeviceButton b = SDLKeyToDeviceButton( e.key.key );
		// While typing, printable characters arrive as text events instead.
		if( m_bTextInputActive && b >= 32 && b < 127 )
			break;
		PressKey( b, e.type == SDL_EVENT_KEY_DOWN );
		break;
	}
	case SDL_EVENT_TEXT_INPUT:
	{
		if( !m_bTextInputActive || e.text.text == nullptr )
			break;
		const char *p = e.text.text;
		while( *p )
			TypeCodepoint( DecodeUTF8(p) );
		break;
	}
	case SDL_EVENT_FINGER_DOWN:
	{
		const SDLPlatform::Layout &l = SDLPlatform::GetLayout();
		const float yPt = e.tfinger.y * l.fWindowHeightPt;
		if( l.bDeckVisible && yPt >= l.fDeckY )
			break; // belongs to the deck
		Touch t;
		t.x0 = t.x = e.tfinger.x * l.fWindowWidthPt;
		t.y0 = t.y = yPt;
		m_Touches[(long long)e.tfinger.fingerID] = t;
		m_iMaxFingersInGesture = std::max( m_iMaxFingersInGesture, (int)m_Touches.size() );
		break;
	}
	case SDL_EVENT_FINGER_MOTION:
	{
		auto it = m_Touches.find( (long long)e.tfinger.fingerID );
		if( it == m_Touches.end() )
			break;
		const SDLPlatform::Layout &l = SDLPlatform::GetLayout();
		it->second.x = e.tfinger.x * l.fWindowWidthPt;
		it->second.y = e.tfinger.y * l.fWindowHeightPt;
		break;
	}
	case SDL_EVENT_FINGER_UP:
	case SDL_EVENT_FINGER_CANCELED:
	{
		auto it = m_Touches.find( (long long)e.tfinger.fingerID );
		if( it == m_Touches.end() )
			break;
		const Touch t = it->second;
		m_Touches.erase( it );
		const int iFingers = m_iMaxFingersInGesture;
		if( m_Touches.empty() )
			m_iMaxFingersInGesture = 0;
		if( e.type == SDL_EVENT_FINGER_CANCELED || InGameplay() )
			break;

		const float dx = t.x - t.x0, dy = t.y - t.y0;
		const float fDist = std::sqrt( dx*dx + dy*dy );
		const float fSecs = t.start.Ago();
		// While typing, a tap on the picture puts the keyboard away.
		if( m_bTextInputActive && iFingers == 1 && fDist < 20 && fSecs < 0.5f )
		{
			HideKeyboard();
			break;
		}
		if( iFingers >= 2 )
		{
			if( m_Touches.empty() && fDist < 30 && fSecs < 0.5f )
				TapKey( KeyForMenuButton(GAME_BUTTON_BACK, KEY_ESC) );
			break;
		}
		if( fDist >= 40 && fSecs < 0.8f )
		{
			GameButton gb;
			if( std::abs(dx) > std::abs(dy) )
				gb = dx < 0 ? GAME_BUTTON_MENULEFT : GAME_BUTTON_MENURIGHT;
			else
				gb = dy < 0 ? GAME_BUTTON_MENUUP : GAME_BUTTON_MENUDOWN;
			static const DeviceButton fallback[] = { KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN };
			TapKey( KeyForMenuButton(gb, fallback[gb - GAME_BUTTON_MENULEFT]) );
		}
		break;
	}
	default:
		break;
	}
}

void InputHandler_SDL::OnDeckButton( int iId, bool bDown )
{
	if( iId == DECK_KEYBOARD )
	{
		if( bDown )
		{
			if( m_bTextInputActive )
				HideKeyboard();
			else
			{
				m_bTextInputForced = true;
				m_bTextInputSuppressed = false;
			}
		}
		return;
	}
	if( iId == DECK_KB_HIDE )
	{
		if( bDown )
			HideKeyboard();
		return;
	}
	if( iId == DECK_KB_START )
	{
		PressKey( KeyForMenuButton(GAME_BUTTON_START, KEY_ENTER), bDown );
		return;
	}
	if( iId == DECK_FOLDERS )
	{
		if( !bDown )
			ExternalFolders::ShowManager();
		return;
	}
	auto it = m_DeckButtonToKey.find( iId );
	if( it == m_DeckButtonToKey.end() )
		return;
	if( m_DeckButtonDown[iId] == bDown )
		return;
	m_DeckButtonDown[iId] = bDown;
	PressKey( it->second, bDown );
}

void InputHandler_SDL::UpdateDeck()
{
	if( !SDLPlatform::GetLayout().bDeckVisible )
		return;

	const bool bGameplay = InGameplay();
	std::vector<TouchDeck::Button> vButtons;
	std::map<int, DeviceButton> keys;
	RString sSig = bGameplay ? "G" : "M";

	auto add = [&]( int id, TouchDeck::Icon icon, const RString &sLabel, bool bLane, DeviceButton key )
	{
		if( key == DeviceButton_Invalid && id != DECK_KEYBOARD && id != DECK_FOLDERS )
			return;
		TouchDeck::Button b;
		b.iId = id; b.icon = icon; b.sLabel = sLabel; b.bLane = bLane;
		vButtons.push_back( b );
		keys[id] = key;
		sSig += ssprintf( "|%d:%d", id, int(key) );
	};

	if( bGameplay && GAMESTATE && INPUTMAPPER )
	{
		const PlayerNumber pn = GAMESTATE->GetMasterPlayerNumber();
		const Style *pStyle = GAMESTATE->GetCurrentStyle( pn );
		const InputScheme *pScheme = INPUTMAPPER->GetInputScheme();
		if( pStyle && pScheme )
		{
			for( int col = 0; col < pStyle->m_iColsPerPlayer; ++col )
			{
				std::vector<GameInput> gis;
				pStyle->StyleInputToGameInput( col, pn, gis );
				if( gis.empty() )
					continue;
				const RString sName = pScheme->GetGameButtonName( gis[0].button );
				add( DECK_LANE_FIRST + col, IconForButtonName(sName), sName, true, KeyForGameInput(gis[0]) );
			}
		}
		// Hold to leave the song, like holding Back on a cabinet.
		add( DECK_BACK, TouchDeck::Icon_Back, "Hold to exit", false, KeyForMenuButton(GAME_BUTTON_BACK, KEY_ESC) );
	}
	else
	{
		add( DECK_MENU_LEFT, TouchDeck::Icon_Left, "", false, KeyForMenuButton(GAME_BUTTON_MENULEFT, KEY_LEFT) );
		add( DECK_MENU_UP, TouchDeck::Icon_Up, "", false, KeyForMenuButton(GAME_BUTTON_MENUUP, KEY_UP) );
		add( DECK_MENU_DOWN, TouchDeck::Icon_Down, "", false, KeyForMenuButton(GAME_BUTTON_MENUDOWN, KEY_DOWN) );
		add( DECK_MENU_RIGHT, TouchDeck::Icon_Right, "", false, KeyForMenuButton(GAME_BUTTON_MENURIGHT, KEY_RIGHT) );
		if( ExternalFolders::IsAvailable() )
			add( DECK_FOLDERS, TouchDeck::Icon_Folder, "Folders", false, DeviceButton_Invalid );
		add( DECK_SELECT, TouchDeck::Icon_Select, "Select", false, KeyForMenuButton(GAME_BUTTON_SELECT, KEY_SLASH) );
		add( DECK_BACK, TouchDeck::Icon_Back, "Back", false, KeyForMenuButton(GAME_BUTTON_BACK, KEY_ESC) );
		add( DECK_KEYBOARD, TouchDeck::Icon_Keyboard, "Keyboard", false, DeviceButton_Invalid );
		add( DECK_START, TouchDeck::Icon_Start, "Start", false, KeyForMenuButton(GAME_BUTTON_START, KEY_ENTER) );
	}

	if( sSig == m_sDeckSignature )
		return;

	// Release anything held on the old layout so no key gets stuck down.
	for( auto &held : m_DeckButtonDown )
		if( held.second )
			PressKey( m_DeckButtonToKey[held.first], false );
	m_DeckButtonDown.clear();

	m_sDeckSignature = sSig;
	m_DeckButtonToKey = keys;
	m_iDeckMode = bGameplay ? TouchDeck::Mode_Gameplay : TouchDeck::Mode_Menu;
	TouchDeck::SetButtons( bGameplay ? TouchDeck::Mode_Gameplay : TouchDeck::Mode_Menu, vButtons );
}

void InputHandler_SDL::HideKeyboard()
{
	m_bTextInputForced = false;
	m_bTextInputSuppressed = true; // until the screen changes or Keyboard is pressed
}

void InputHandler_SDL::UpdateTextInput()
{
	Screen *pScreen = TopScreen();
	if( pScreen != m_pTextInputScreen )
	{
		m_pTextInputScreen = pScreen;
		m_bTextInputSuppressed = false;
	}
	const bool bTextScreen = pScreen != nullptr && dynamic_cast<ScreenTextEntry *>( pScreen ) != nullptr;
	if( InGameplay() )
		m_bTextInputForced = false;

	// If iOS put the keyboard away by itself, don't keep it "on" invisibly.
	SDL_Window *pWin = SDLPlatform::GetWindow();
	if( m_bTextInputActive && pWin != nullptr && SDL_HasScreenKeyboardSupport() )
	{
		if( SDL_ScreenKeyboardShown(pWin) )
			m_KeyboardShownTimer.Touch();
		else if( m_KeyboardShownTimer.Ago() > 1.0f )
			HideKeyboard();
	}

	const bool bWant = (bTextScreen && !m_bTextInputSuppressed) || m_bTextInputForced;
	if( bWant == m_bTextInputActive )
		return;
	if( bWant )
		m_KeyboardShownTimer.Touch();
	TouchDeck::SetKeyboardBar( bWant, DECK_KB_HIDE, DECK_KB_START );

	SDL_Window *pWindow = SDLPlatform::GetWindow();
	if( bWant )
	{
		SDL_PropertiesID props = SDL_CreateProperties();
		SDL_SetNumberProperty( props, SDL_PROP_TEXTINPUT_TYPE_NUMBER, SDL_TEXTINPUT_TYPE_TEXT );
		SDL_SetNumberProperty( props, SDL_PROP_TEXTINPUT_CAPITALIZATION_NUMBER, SDL_CAPITALIZE_NONE );
		SDL_SetBooleanProperty( props, SDL_PROP_TEXTINPUT_AUTOCORRECT_BOOLEAN, false );
		SDL_StartTextInputWithProperties( pWindow, props );
		SDL_DestroyProperties( props );
	}
	else
	{
		SDL_StopTextInput( pWindow );
		m_bTextInputForced = false;
	}
	m_bTextInputActive = bWant;
}

/* When the screen changes shape (fold opened/closed, rotation), the theme has
 * to be reloaded with the new aspect ratio, which also returns to the title
 * screen. So it only happens when nothing would be lost: on attract/title
 * screens, or when nobody has joined. Until then (in a song, picking songs...)
 * the current picture is scaled to fit the new space (LowLevelWindow_SDL). */
void InputHandler_SDL::ApplyLayoutIfNeeded()
{
	const unsigned iSerial = SDLPlatform::GetLayoutSerial();
	if( iSerial == m_iAppliedLayoutSerial )
		return;
	static unsigned s_iSeenSerial = 0;
	if( s_iSeenSerial != iSerial )
	{
		s_iSeenSerial = iSerial;
		m_LayoutChangedTimer.Touch();
		return;
	}
	if( m_LayoutChangedTimer.Ago() < LAYOUT_SETTLE_SECONDS )
		return;

	Screen *pScreen = TopScreen();
	if( DISPLAY == nullptr || pScreen == nullptr || GAMESTATE == nullptr || THEME == nullptr )
		return;
	if( InGameplay() || m_bTextInputActive )
		return;
	const bool bSafe = pScreen->GetScreenType() == attract || GAMESTATE->GetNumSidesJoined() == 0;
	if( !bSafe )
		return;

	m_iAppliedLayoutSerial = iSerial;
	const SDLPlatform::Layout &l = SDLPlatform::GetLayout();
	const ActualVideoModeParams cur = DISPLAY->GetActualVideoModeParams();
	if( cur.width == l.iGameWidth && cur.height == l.iGameHeight )
		return;

	LOG->Trace( "InputHandler_SDL: screen changed to %dx%d, reloading the theme (on %s)",
		l.iGameWidth, l.iGameHeight, pScreen->GetName().c_str() );
	PREFSMAN->m_fDisplayAspectRatio.Set( l.GameAspect() );
	// Reloads the theme and calls ApplyGraphicOptions(), which picks up the
	// new size in LowLevelWindow_SDL::TryVideoMode().
	GameLoop::ChangeTheme( THEME->GetCurThemeName() );
}

void InputHandler_SDL::Update()
{
	SDLPlatform::PumpEvents();

	const bool bDeck = SDLPlatform::IsTouchDevice() && g_bTouchControls.Get();
	if( bDeck != SDLPlatform::GetDeckEnabled() )
	{
		SDLPlatform::SetDeckEnabled( bDeck );
		m_sDeckSignature = RString();
	}

	UpdateTextInput();
	UpdateDeck();
	ApplyLayoutIfNeeded();

	// Songs were imported from the folders menu: reload the list (not mid-song).
	if( ExternalFolders::SongReloadRequested() && !InGameplay() && SCREENMAN != nullptr )
	{
		ExternalFolders::ClearSongReloadRequest();
		SCREENMAN->SetNewScreen( "ScreenReloadSongs" );
	}

	InputHandler::UpdateTimer();
}

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
