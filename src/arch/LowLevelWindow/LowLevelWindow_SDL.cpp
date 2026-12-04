#include "global.h"
#include "LowLevelWindow_SDL.h"
#include "RageLog.h"
#include "RageDisplay.h"
#include "DisplaySpec.h"
#include "archutils/SDL/SDLPlatform.h"
#include "archutils/SDL/TouchDeck.h"

#include "RageDisplay_OGL_Helpers.h" // GL/glew.h

#include <SDL3/SDL.h>

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <set>

#if defined(IOS)
#include <dlfcn.h>

/* gl4es (static library, see ios/README.md). Its GL entry points are
 * linked into this binary under the standard gl* names via a linker alias
 * list, so the renderer's GL calls go through the translation layer, while
 * SDL (a separate framework) keeps talking to the real OpenGL ES. */
extern "C"
{
	void set_getprocaddress( void *(*new_proc_address)(const char *) );
	void set_getmainfbsize( void (*new_getMainFBSize)(int *width, int *height) );
	void initialize_gl4es( void );
	void *gl4es_GetProcAddress( const char *name );
	// Added by ios/patches/gl4es-ios-main-fbo.diff
	void gl4es_setMainFBO( unsigned int fbo, int width, int height );
}

namespace
{
	void *g_pGLES = nullptr;
	typedef void (*PFN_BindRenderbuffer)( GLenum, GLuint );
	PFN_BindRenderbuffer g_RealBindRenderbuffer = nullptr;
	int g_iMainFBWidth = 0, g_iMainFBHeight = 0;

	void *RealGLESProcAddress( const char *name )
	{
		if( g_pGLES == nullptr )
			g_pGLES = dlopen( "/System/Library/Frameworks/OpenGLES.framework/OpenGLES", RTLD_LAZY | RTLD_LOCAL );
		if( g_pGLES == nullptr )
			return nullptr;
		return dlsym( g_pGLES, name );
	}

	void GetMainFBSize( int *width, int *height )
	{
		*width = g_iMainFBWidth;
		*height = g_iMainFBHeight;
	}
}
#endif

LowLevelWindow_SDL::LowLevelWindow_SDL():
	m_pContext(nullptr), m_iDrawableFBO(0), m_iDrawableWidth(0), m_iDrawableHeight(0)
{
	if( !SDLPlatform::Init() )
		RageException::Throw( "Couldn't create the SDL window: %s", SDL_GetError() );
}

LowLevelWindow_SDL::~LowLevelWindow_SDL()
{
	if( m_pContext )
	{
		SDL_GL_MakeCurrent( SDLPlatform::GetWindow(), nullptr );
		SDL_GL_DestroyContext( static_cast<SDL_GLContext>(m_pContext) );
		m_pContext = nullptr;
	}
}

void *LowLevelWindow_SDL::GetProcAddress( RString s )
{
#if defined(IOS)
	return gl4es_GetProcAddress( s.c_str() );
#else
	return reinterpret_cast<void *>( SDL_GL_GetProcAddress(s.c_str()) );
#endif
}

/* Keep gl4es pointed at SDL's framebuffer. On iOS there is no "default"
 * framebuffer 0; SDL renders into an FBO it owns, and recreates its storage
 * whenever the view is resized (rotation, or opening/closing the fold). */
void LowLevelWindow_SDL::SyncDrawable()
{
	SDL_Window *pWindow = SDLPlatform::GetWindow();
	int w = 0, h = 0;
	SDL_GetWindowSizeInPixels( pWindow, &w, &h );
	unsigned fbo = 0;
#if defined(IOS)
	SDL_PropertiesID props = SDL_GetWindowProperties( pWindow );
	fbo = unsigned( SDL_GetNumberProperty(props, SDL_PROP_WINDOW_UIKIT_OPENGL_FRAMEBUFFER_NUMBER, 0) );
#endif
	if( fbo == m_iDrawableFBO && w == m_iDrawableWidth && h == m_iDrawableHeight )
		return;
	m_iDrawableFBO = fbo;
	m_iDrawableWidth = w;
	m_iDrawableHeight = h;
#if defined(IOS)
	g_iMainFBWidth = w;
	g_iMainFBHeight = h;
	gl4es_setMainFBO( fbo, w, h );
	// gl4es maps 0 to SDL's FBO. (Looked up directly: this runs before
	// glewInit() on the first mode set.)
	typedef void (*PFN_BindFramebuffer)( GLenum, GLuint );
	static PFN_BindFramebuffer s_BindFramebuffer = nullptr;
	if( s_BindFramebuffer == nullptr )
		s_BindFramebuffer = reinterpret_cast<PFN_BindFramebuffer>( gl4es_GetProcAddress("glBindFramebuffer") );
	if( s_BindFramebuffer )
		s_BindFramebuffer( GL_FRAMEBUFFER, 0 );
#endif
}

RString LowLevelWindow_SDL::TryVideoMode( const VideoModeParams &p, bool &bNewDeviceOut )
{
	SDL_Window *pWindow = SDLPlatform::GetWindow();
	bNewDeviceOut = false;

#if !defined(IOS)
	// Desktop (used for testing the SDL path): honour the requested size.
	if( m_pContext == nullptr && SDL_getenv("SM_TEST_WINDOW") == nullptr )
	{
		SDL_SetWindowFullscreen( pWindow, !p.windowed );
		if( p.windowed )
			SDL_SetWindowSize( pWindow, p.width, p.height );
	}
	SDL_SetWindowTitle( pWindow, p.sWindowTitle.c_str() );
	SDL_ShowWindow( pWindow );
	SDL_SyncWindow( pWindow );
#endif

	if( m_pContext == nullptr )
	{
		SDL_GLContext ctx = SDL_GL_CreateContext( pWindow );
		if( ctx == nullptr )
			return ssprintf( "SDL_GL_CreateContext failed: %s", SDL_GetError() );
		m_pContext = ctx;
		bNewDeviceOut = true;
		SDL_GL_MakeCurrent( pWindow, ctx );

#if defined(IOS)
		setenv( "LIBGL_NOBANNER", "1", 0 );
		setenv( "LIBGL_ES", "2", 0 );
		set_getprocaddress( RealGLESProcAddress );
		set_getmainfbsize( GetMainFBSize );
		initialize_gl4es();
		g_RealBindRenderbuffer = reinterpret_cast<PFN_BindRenderbuffer>( RealGLESProcAddress("glBindRenderbuffer") );
#endif
	}

	SDLPlatform::RecomputeLayout();
	SyncDrawable();
	TouchDeck::Raise();

	SDL_GL_SetSwapInterval( p.vsync ? 1 : 0 );

	// The engine renders at the size of the game area (everything above the
	// touch deck), so the theme's aspect ratio matches what's on screen.
	const SDLPlatform::Layout &layout = SDLPlatform::GetLayout();
	m_CurrentParams = ActualVideoModeParams( p );
	m_CurrentParams.width = layout.iGameWidth;
	m_CurrentParams.height = layout.iGameHeight;
	m_CurrentParams.windowWidth = layout.iGameWidth;
	m_CurrentParams.windowHeight = layout.iGameHeight;
	m_CurrentParams.renderOffscreen = false;
	m_CurrentParams.bpp = 32;
#if defined(IOS)
	m_CurrentParams.windowed = false;
	m_CurrentParams.bWindowIsFullscreenBorderless = false;
	m_CurrentParams.vsync = true;
#endif
	const SDL_DisplayMode *pMode = SDL_GetCurrentDisplayMode( SDL_GetDisplayForWindow(pWindow) );
	m_CurrentParams.rate = (pMode && pMode->refresh_rate > 0) ? int( std::lround(pMode->refresh_rate) ) : 60;

	return RString();
}

void LowLevelWindow_SDL::GetOutputViewport( int &x, int &y, int &w, int &h ) const
{
	const SDLPlatform::Layout &l = SDLPlatform::GetLayout();
	x = l.iGameX; y = l.iGameY; w = l.iGameWidth; h = l.iGameHeight;
	if( m_CurrentParams.width <= 0 || m_CurrentParams.height <= 0 || w <= 0 || h <= 0 )
		return;

	/* While the engine still renders at an older size (the fold changed in the
	 * middle of a song, and we wait until it's over to re-layout the theme),
	 * fit the old aspect ratio inside the new game area. */
	const float fWant = float(m_CurrentParams.width) / float(m_CurrentParams.height);
	const float fHave = float(w) / float(h);
	if( std::abs(fWant - fHave) < 0.01f )
		return;
	if( fHave > fWant )
	{
		const int iNewW = int( std::lround(h * fWant) );
		x += (w - iNewW) / 2;
		w = iNewW;
	}
	else
	{
		const int iNewH = int( std::lround(w / fWant) );
		y += h - iNewH; // keep it against the top of the game area
		h = iNewH;
	}
}

void LowLevelWindow_SDL::GetDisplaySpecs( DisplaySpecs &out ) const
{
	SDL_Window *pWindow = SDLPlatform::GetWindow();
	const SDLPlatform::Layout &l = SDLPlatform::GetLayout();
	const SDL_DisplayMode *pMode = SDL_GetCurrentDisplayMode( SDL_GetDisplayForWindow(pWindow) );
	const double rate = (pMode && pMode->refresh_rate > 0) ? double(pMode->refresh_rate) : 60.0;

	DisplayMode mode = { unsigned(std::max(l.iGameWidth, 1)), unsigned(std::max(l.iGameHeight, 1)), rate };
	std::set<DisplayMode> modes;
	modes.insert( mode );
#if !defined(IOS)
	// Offer the usual windowed sizes on desktop.
	const int sizes[][2] = { {640,480}, {854,480}, {1280,720}, {1920,1080} };
	for( auto &sz : sizes )
		modes.insert( DisplayMode{ unsigned(sz[0]), unsigned(sz[1]), rate } );
#endif
	RectI bounds( 0, 0, l.iGameWidth, l.iGameHeight );
	out.insert( DisplaySpec("SDL", "Screen", modes, mode, bounds) );
}

void LowLevelWindow_SDL::LogDebugInformation() const
{
	LOG->Info( "OpenGL: %s / %s / %s",
		reinterpret_cast<const char *>( glGetString(GL_VENDOR) ),
		reinterpret_cast<const char *>( glGetString(GL_RENDERER) ),
		reinterpret_cast<const char *>( glGetString(GL_VERSION) ) );
	LOG->Info( "SDL video driver: %s", SDL_GetCurrentVideoDriver() );
}

void LowLevelWindow_SDL::SwapBuffers()
{
	SDL_Window *pWindow = SDLPlatform::GetWindow();
#if defined(IOS)
	/* SDL presents whatever renderbuffer is bound. gl4es may have bound one of
	 * the engine's render-target buffers, so rebind SDL's colour buffer behind
	 * gl4es' back, then restore what gl4es believes is bound. */
	if( g_RealBindRenderbuffer )
	{
		SDL_PropertiesID props = SDL_GetWindowProperties( pWindow );
		const GLuint iColor = GLuint( SDL_GetNumberProperty(props, SDL_PROP_WINDOW_UIKIT_OPENGL_RENDERBUFFER_NUMBER, 0) );
		GLint iEngineRB = 0;
		glGetIntegerv( GL_RENDERBUFFER_BINDING, &iEngineRB ); // gl4es' cached value
		g_RealBindRenderbuffer( GL_RENDERBUFFER, iColor );
		SDL_GL_SwapWindow( pWindow );
		g_RealBindRenderbuffer( GL_RENDERBUFFER, GLuint(iEngineRB) );
	}
	else
#endif
	{
		SDL_GL_SwapWindow( pWindow );
	}
}

void LowLevelWindow_SDL::Update()
{
	SDLPlatform::PumpEvents();
	if( m_pContext )
		SyncDrawable();
}

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
