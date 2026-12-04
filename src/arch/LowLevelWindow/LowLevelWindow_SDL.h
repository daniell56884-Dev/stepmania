/* LowLevelWindow_SDL - OpenGL window driver on top of SDL3.
 * On iOS the desktop-GL renderer runs through gl4es on an OpenGL ES 2 context. */

#ifndef LOW_LEVEL_WINDOW_SDL_H
#define LOW_LEVEL_WINDOW_SDL_H

#include "RageDisplay.h" // VideoModeParams
#include "LowLevelWindow.h"

#include <cstdint>

class LowLevelWindow_SDL : public LowLevelWindow
{
public:
	LowLevelWindow_SDL();
	~LowLevelWindow_SDL();

	void *GetProcAddress( RString s );
	RString TryVideoMode( const VideoModeParams &p, bool &bNewDeviceOut );
	void GetDisplaySpecs( DisplaySpecs &out ) const;
	void LogDebugInformation() const;
	void SwapBuffers();
	void Update();

	const ActualVideoModeParams GetActualVideoModeParams() const { return m_CurrentParams; }
	void GetOutputViewport( int &x, int &y, int &w, int &h ) const;

private:
	void SyncDrawable();

	void *m_pContext;
	ActualVideoModeParams m_CurrentParams;
	unsigned m_iDrawableFBO;
	int m_iDrawableWidth, m_iDrawableHeight;
};

#ifdef ARCH_LOW_LEVEL_WINDOW
#error "More than one LowLevelWindow selected!"
#endif
#define ARCH_LOW_LEVEL_WINDOW LowLevelWindow_SDL

#endif

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
