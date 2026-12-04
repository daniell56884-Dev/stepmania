#ifndef LOADING_WINDOW_SDL_H
#define LOADING_WINDOW_SDL_H

#include "LoadingWindow.h"
#include "RageTimer.h"

/* Opens the SDL window early and keeps its event loop alive while songs load.
 * On iOS a blocked main thread would get the app killed by the watchdog, and
 * the progress text is shown with a native label. */
class LoadingWindow_SDL: public LoadingWindow
{
public:
	LoadingWindow_SDL();
	~LoadingWindow_SDL();
	RString Init();
	void SetText( RString str );
	void SetProgress( const int progress );
	void SetTotalWork( const int totalWork );

private:
	void Refresh();
	RString m_sText;
	RageTimer m_LastPump;
};
#define USE_LOADING_WINDOW_SDL

#endif

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
