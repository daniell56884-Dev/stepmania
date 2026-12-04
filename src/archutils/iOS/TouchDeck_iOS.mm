/* UIKit implementation of the touch deck (see archutils/SDL/TouchDeck.h).
 *
 * The deck is a native view placed over the bottom of SDL's OpenGL view.
 * It tracks every finger itself, so you can hold several lanes at once
 * (jumps), and slide a finger from one lane to the next without lifting it. */

#include "global.h"
#include "archutils/SDL/TouchDeck.h"

#include <SDL3/SDL.h>

#include <map>
#include <vector>

#import <UIKit/UIKit.h>

using namespace TouchDeck;

namespace
{
	SDL_Window *g_pSDLWindow = nullptr;
	ButtonCallback g_Callback = nullptr;
}

static UIColor *ColorForIcon( Icon icon )
{
	switch( icon )
	{
	case Icon_Left:      return [UIColor colorWithRed:0.93 green:0.30 blue:0.62 alpha:1];
	case Icon_Down:      return [UIColor colorWithRed:0.20 green:0.62 blue:0.96 alpha:1];
	case Icon_Up:        return [UIColor colorWithRed:0.22 green:0.80 blue:0.50 alpha:1];
	case Icon_Right:     return [UIColor colorWithRed:0.98 green:0.66 blue:0.18 alpha:1];
	case Icon_UpLeft:
	case Icon_UpRight:   return [UIColor colorWithRed:0.95 green:0.30 blue:0.30 alpha:1];
	case Icon_DownLeft:
	case Icon_DownRight: return [UIColor colorWithRed:0.25 green:0.50 blue:1.00 alpha:1];
	case Icon_Center:    return [UIColor colorWithRed:0.98 green:0.85 blue:0.20 alpha:1];
	case Icon_Start:     return [UIColor colorWithRed:0.22 green:0.80 blue:0.50 alpha:1];
	case Icon_Back:      return [UIColor colorWithRed:0.93 green:0.35 blue:0.35 alpha:1];
	default:             return [UIColor colorWithWhite:0.75 alpha:1];
	}
}

static NSString *SymbolForIcon( Icon icon )
{
	switch( icon )
	{
	case Icon_Left:      return @"arrowshape.left.fill";
	case Icon_Down:      return @"arrowshape.down.fill";
	case Icon_Up:        return @"arrowshape.up.fill";
	case Icon_Right:     return @"arrowshape.right.fill";
	case Icon_UpLeft:    return @"arrow.up.left";
	case Icon_UpRight:   return @"arrow.up.right";
	case Icon_DownLeft:  return @"arrow.down.left";
	case Icon_DownRight: return @"arrow.down.right";
	case Icon_Center:    return @"circle.fill";
	case Icon_Start:     return @"checkmark.circle.fill";
	case Icon_Back:      return @"xmark.circle.fill";
	case Icon_Select:    return @"square.grid.2x2.fill";
	case Icon_Keyboard:  return @"keyboard";
	case Icon_Folder:    return @"folder.badge.plus";
	default:             return nil;
	}
}

// ---------------------------------------------------------------------------

@interface SMDeckButton : UIView
@property (nonatomic) int buttonId;
@property (nonatomic) BOOL lane;
@property (nonatomic) BOOL pressed;
@property (nonatomic) BOOL lit;
@property (nonatomic, strong) UIColor *tint;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *label;
@end

@implementation SMDeckButton
- (instancetype)initWithButton:(const Button &)b
{
	if( (self = [super initWithFrame:CGRectZero]) )
	{
		self.buttonId = b.iId;
		self.lane = b.bLane;
		self.tint = ColorForIcon( b.icon );
		self.userInteractionEnabled = NO; // the deck view tracks touches
		self.layer.cornerRadius = b.bLane ? 18 : 12;
		self.layer.borderWidth = 2;

		NSString *symbol = SymbolForIcon( b.icon );
		if( symbol )
		{
			self.iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
			self.iconView.contentMode = UIViewContentModeScaleAspectFit;
			[self addSubview:self.iconView];
		}
		if( !b.sLabel.empty() && !b.bLane )
		{
			self.label = [[UILabel alloc] init];
			self.label.text = [NSString stringWithUTF8String:b.sLabel.c_str()];
			self.label.textAlignment = NSTextAlignmentCenter;
			self.label.adjustsFontSizeToFitWidth = YES;
			self.label.minimumScaleFactor = 0.5;
			self.label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
			[self addSubview:self.label];
		}
		[self refresh];
	}
	return self;
}

- (void)layoutSubviews
{
	[super layoutSubviews];
	const CGRect r = self.bounds;
	const CGFloat labelH = self.label ? MIN( 18.0, r.size.height * 0.35 ) : 0;
	const CGFloat iconSide = MIN( r.size.width, r.size.height - labelH ) * (self.lane ? 0.55 : 0.5);
	self.iconView.frame = CGRectMake( (r.size.width - iconSide) / 2,
		(r.size.height - labelH - iconSide) / 2, iconSide, iconSide );
	if( self.label )
		self.label.frame = CGRectMake( 4, r.size.height - labelH - 4, r.size.width - 8, labelH );
}

- (void)refresh
{
	const BOOL on = self.pressed || self.lit;
	self.layer.borderColor = [self.tint colorWithAlphaComponent:on ? 1.0 : 0.55].CGColor;
	self.backgroundColor = on ? [self.tint colorWithAlphaComponent:0.85]
	                          : [UIColor colorWithWhite:0.10 alpha:0.92];
	self.iconView.tintColor = on ? UIColor.whiteColor : self.tint;
	self.label.textColor = on ? UIColor.whiteColor : [UIColor colorWithWhite:0.85 alpha:1];
	self.transform = (on && self.lane) ? CGAffineTransformMakeScale( 0.97, 0.97 ) : CGAffineTransformIdentity;
}
- (void)setPressed:(BOOL)p { _pressed = p; [self refresh]; }
- (void)setLit:(BOOL)l { _lit = l; [self refresh]; }
@end

// ---------------------------------------------------------------------------

@interface SMDeckView : UIView
@property (nonatomic) Mode mode;
@property (nonatomic, strong) NSMutableArray<SMDeckButton *> *buttons;
@property (nonatomic, strong) UIImpactFeedbackGenerator *haptic;
@end

@implementation SMDeckView
{
	std::map<void *, int> m_TouchToButton;	// UITouch* -> button id (0 = none)
	std::map<int, int> m_PressCount;		// button id -> fingers on it
}

- (instancetype)initWithFrame:(CGRect)frame
{
	if( (self = [super initWithFrame:frame]) )
	{
		self.multipleTouchEnabled = YES;
		self.exclusiveTouch = NO;
		self.backgroundColor = [UIColor colorWithWhite:0.04 alpha:1];
		self.buttons = [NSMutableArray array];
		self.haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
	}
	return self;
}

- (void)setButtonList:(const std::vector<Button> &)list mode:(Mode)mode
{
	[self releaseAll];
	for( SMDeckButton *b in self.buttons )
		[b removeFromSuperview];
	[self.buttons removeAllObjects];
	self.mode = mode;
	for( const Button &b : list )
	{
		SMDeckButton *v = [[SMDeckButton alloc] initWithButton:b];
		[self addSubview:v];
		[self.buttons addObject:v];
	}
	[self setNeedsLayout];
	[self.haptic prepare];
}

- (void)layoutSubviews
{
	[super layoutSubviews];
	const CGFloat gap = 6;
	// Keep clear of the home indicator at the bottom, but use the full width:
	// on iPhone Duo the side inset is the (hidden) status-bar/camera strip, and
	// honouring it pushes the pads off-centre.
	const UIEdgeInsets safe = self.safeAreaInsets;
	const CGFloat side = gap * 2;
	const CGRect r = CGRectMake( side, gap,
		self.bounds.size.width - side * 2,
		self.bounds.size.height - gap - MAX(gap, safe.bottom) );

	NSMutableArray<SMDeckButton *> *lanes = [NSMutableArray array];
	NSMutableArray<SMDeckButton *> *others = [NSMutableArray array];
	for( SMDeckButton *b in self.buttons )
		[(b.lane ? lanes : others) addObject:b];

	if( self.mode == Mode_Gameplay )
	{
		// Slim strip on top for the extra buttons, big pads below.
		const CGFloat stripH = others.count ? MIN( 36.0, r.size.height * 0.2 ) : 0;
		CGFloat x = CGRectGetMaxX( r );
		for( SMDeckButton *b in others )
		{
			const CGFloat w = 120;
			x -= w;
			b.frame = CGRectMake( x, r.origin.y, w, stripH );
			x -= gap;
		}
		const CGFloat padY = r.origin.y + (stripH > 0 ? stripH + gap : 0);
		const CGFloat padH = CGRectGetMaxY( r ) - padY;
		const NSUInteger n = MAX( lanes.count, (NSUInteger)1 );
		const CGFloat w = (r.size.width - gap * (n - 1)) / n;
		for( NSUInteger i = 0; i < lanes.count; ++i )
			lanes[i].frame = CGRectMake( r.origin.x + i * (w + gap), padY, w, padH );
	}
	else
	{
		// Two rows: the first half of the buttons on top, the rest below,
		// each row spread across the full width.
		const NSUInteger n = others.count;
		const NSUInteger rows = n > 4 ? 2 : 1;
		const NSUInteger topCount = (n + 1) / rows;
		const CGFloat h = (r.size.height - gap * (rows - 1)) / rows;
		for( NSUInteger row = 0; row < rows; ++row )
		{
			const NSUInteger first = row == 0 ? 0 : topCount;
			const NSUInteger count = row == 0 ? MIN( topCount, n ) : n - topCount;
			if( count == 0 )
				continue;
			const CGFloat w = (r.size.width - gap * (count - 1)) / count;
			for( NSUInteger i = 0; i < count; ++i )
				others[first + i].frame = CGRectMake( r.origin.x + i * (w + gap),
					r.origin.y + row * (h + gap), w, h );
		}
	}
}

- (int)buttonAt:(CGPoint)p
{
	// Lanes extend to the edges between them so no tap falls through a gap.
	SMDeckButton *best = nil;
	CGFloat bestDist = 1e9;
	for( SMDeckButton *b in self.buttons )
	{
		if( CGRectContainsPoint(b.frame, p) )
			return b.buttonId;
		if( b.lane && p.y >= b.frame.origin.y - 6 )
		{
			const CGFloat d = fabs( p.x - CGRectGetMidX(b.frame) );
			if( d < bestDist ) { bestDist = d; best = b; }
		}
	}
	return best ? best.buttonId : 0;
}

- (SMDeckButton *)viewFor:(int)bid
{
	for( SMDeckButton *b in self.buttons )
		if( b.buttonId == bid )
			return b;
	return nil;
}

- (void)press:(int)bid down:(BOOL)down
{
	if( bid == 0 )
		return;
	int &count = m_PressCount[bid];
	const int before = count;
	count = MAX( 0, count + (down ? 1 : -1) );
	if( (before == 0) == (count == 0) )
		return; // still held by another finger, or already up
	SMDeckButton *v = [self viewFor:bid];
	v.pressed = count > 0;
	if( down && v.lane )
		[self.haptic impactOccurred];
	if( g_Callback )
		g_Callback( bid, count > 0 );
}

- (void)releaseAll
{
	for( auto &it : m_PressCount )
		if( it.second > 0 )
		{
			it.second = 0;
			[self viewFor:it.first].pressed = NO;
			if( g_Callback )
				g_Callback( it.first, false );
		}
	m_TouchToButton.clear();
	m_PressCount.clear();
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
	for( UITouch *t in touches )
	{
		const int bid = [self buttonAt:[t locationInView:self]];
		m_TouchToButton[(__bridge void *)t] = bid;
		[self press:bid down:YES];
	}
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event
{
	if( self.mode != Mode_Gameplay )
		return; // menu buttons don't slide
	for( UITouch *t in touches )
	{
		auto it = m_TouchToButton.find( (__bridge void *)t );
		if( it == m_TouchToButton.end() )
			continue;
		const int bid = [self buttonAt:[t locationInView:self]];
		SMDeckButton *v = [self viewFor:bid];
		if( bid == it->second || (v && !v.lane) )
			continue;
		[self press:it->second down:NO];
		it->second = bid;
		[self press:bid down:YES];
	}
}

- (void)endTouches:(NSSet<UITouch *> *)touches
{
	for( UITouch *t in touches )
	{
		auto it = m_TouchToButton.find( (__bridge void *)t );
		if( it == m_TouchToButton.end() )
			continue;
		const int bid = it->second;
		m_TouchToButton.erase( it );
		[self press:bid down:NO];
	}
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self endTouches:touches]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self endTouches:touches]; }
@end

// ---------------------------------------------------------------------------

static SMDeckView *g_Deck = nil;
static UILabel *g_LoadingLabel = nil;

// ---------------------------------------------------------------------------
// Bar on top of the system keyboard: "Hide keyboard" and "Start".

static UIView *g_KeyboardBar = nil;
static bool g_bKeyboardBarEnabled = false;
static int g_iKbHideId = 0, g_iKbStartId = 0;
static CGRect g_KeyboardScreenFrame = CGRectZero;
static id g_KeyboardObserver = nil;

static UIWindow *SDLUIWindow();

static void LayoutKeyboardBar()
{
	if( g_KeyboardBar == nil )
		return;
	UIWindow *win = SDLUIWindow();
	if( win == nil || !g_bKeyboardBarEnabled || CGRectIsEmpty(g_KeyboardScreenFrame) )
	{
		g_KeyboardBar.hidden = YES;
		return;
	}
	const CGRect kb = [win convertRect:g_KeyboardScreenFrame fromCoordinateSpace:win.windowScene.screen.coordinateSpace];
	if( kb.origin.y >= win.bounds.size.height - 1 )
	{
		g_KeyboardBar.hidden = YES; // keyboard is off screen
		return;
	}
	const CGFloat h = 52;
	g_KeyboardBar.frame = CGRectMake( 0, kb.origin.y - h, win.bounds.size.width, h );
	g_KeyboardBar.hidden = NO;
	if( g_KeyboardBar.superview != win )
		[win addSubview:g_KeyboardBar];
	[win bringSubviewToFront:g_KeyboardBar];
}

static UIButton *MakeBarButton( NSString *title, NSString *symbol, UIColor *tint )
{
	UIButtonConfiguration *cfg = [UIButtonConfiguration filledButtonConfiguration];
	cfg.title = title;
	cfg.image = [UIImage systemImageNamed:symbol];
	cfg.imagePadding = 6;
	cfg.baseBackgroundColor = [UIColor colorWithWhite:0.16 alpha:1];
	cfg.baseForegroundColor = tint;
	cfg.cornerStyle = UIButtonConfigurationCornerStyleLarge;
	UIButton *b = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
	b.translatesAutoresizingMaskIntoConstraints = NO;
	return b;
}

static void CreateKeyboardBar()
{
	if( g_KeyboardBar != nil )
		return;
	UIView *bar = [[UIView alloc] initWithFrame:CGRectZero];
	bar.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.96];
	bar.hidden = YES;

	UIButton *hide = MakeBarButton( @"Hide keyboard", @"keyboard.chevron.compact.down", [UIColor colorWithWhite:0.9 alpha:1] );
	[hide addAction:[UIAction actionWithHandler:^(UIAction *action) {
		if( g_Callback ) { g_Callback( g_iKbHideId, true ); g_Callback( g_iKbHideId, false ); }
	}] forControlEvents:UIControlEventTouchUpInside];

	UIButton *start = MakeBarButton( @"Start", @"checkmark.circle.fill", ColorForIcon(Icon_Start) );
	[start addAction:[UIAction actionWithHandler:^(UIAction *action) {
		if( g_Callback ) g_Callback( g_iKbStartId, true );
	}] forControlEvents:UIControlEventTouchDown];
	[start addAction:[UIAction actionWithHandler:^(UIAction *action) {
		if( g_Callback ) g_Callback( g_iKbStartId, false );
	}] forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];

	[bar addSubview:hide];
	[bar addSubview:start];
	[NSLayoutConstraint activateConstraints:@[
		[hide.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:12],
		[hide.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
		[hide.heightAnchor constraintEqualToConstant:40],
		[start.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-12],
		[start.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
		[start.heightAnchor constraintEqualToConstant:40],
		[start.widthAnchor constraintGreaterThanOrEqualToConstant:110],
	]];
	g_KeyboardBar = bar;

	g_KeyboardObserver = [[NSNotificationCenter defaultCenter]
		addObserverForName:UIKeyboardWillChangeFrameNotification object:nil
		queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
			g_KeyboardScreenFrame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
			LayoutKeyboardBar();
		}];
	[[NSNotificationCenter defaultCenter]
		addObserverForName:UIKeyboardWillHideNotification object:nil
		queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
			g_KeyboardScreenFrame = CGRectZero;
			LayoutKeyboardBar();
		}];
}

void TouchDeck::SetKeyboardBar( bool bEnabled, int iHideId, int iStartId )
{
	g_iKbHideId = iHideId;
	g_iKbStartId = iStartId;
	if( bEnabled )
		CreateKeyboardBar();
	g_bKeyboardBarEnabled = bEnabled;
	LayoutKeyboardBar();
}

static UIWindow *SDLUIWindow()
{
	if( g_pSDLWindow == nullptr )
		return nil;
	SDL_PropertiesID props = SDL_GetWindowProperties( g_pSDLWindow );
	return (__bridge UIWindow *)SDL_GetPointerProperty( props, SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, nullptr );
}

void TouchDeck::Init( SDL_Window *pWindow )
{
	g_pSDLWindow = pWindow;
	UIWindow *win = SDLUIWindow();
	if( win == nil )
		return;
	g_Deck = [[SMDeckView alloc] initWithFrame:CGRectZero];
	g_Deck.hidden = YES;
	[win addSubview:g_Deck];

	g_LoadingLabel = [[UILabel alloc] initWithFrame:win.bounds];
	g_LoadingLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	g_LoadingLabel.backgroundColor = UIColor.blackColor;
	g_LoadingLabel.textColor = [UIColor colorWithWhite:0.9 alpha:1];
	g_LoadingLabel.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
	g_LoadingLabel.textAlignment = NSTextAlignmentCenter;
	g_LoadingLabel.numberOfLines = 0;
	g_LoadingLabel.hidden = YES;
	[win addSubview:g_LoadingLabel];
}

void TouchDeck::Shutdown()
{
	[g_Deck removeFromSuperview];
	[g_LoadingLabel removeFromSuperview];
	g_Deck = nil;
	g_LoadingLabel = nil;
	g_pSDLWindow = nullptr;
}

bool TouchDeck::IsAvailable()
{
	return g_Deck != nil;
}

void TouchDeck::SetCallback( ButtonCallback pfn )
{
	g_Callback = pfn;
}

void TouchDeck::Raise()
{
	UIWindow *win = SDLUIWindow();
	if( win == nil )
		return;
	if( g_Deck && g_Deck.superview != win )
		[win addSubview:g_Deck];
	if( g_Deck )
		[win bringSubviewToFront:g_Deck];
	if( g_KeyboardBar && !g_KeyboardBar.hidden )
		[win bringSubviewToFront:g_KeyboardBar];
	if( g_LoadingLabel )
		[win bringSubviewToFront:g_LoadingLabel];
}

void TouchDeck::SetFrame( float x, float y, float w, float h, bool bVisible )
{
	if( g_Deck == nil )
		return;
	g_Deck.frame = CGRectMake( x, y, w, h );
	g_Deck.hidden = !bVisible || h <= 0;
	if( g_Deck.hidden )
		[g_Deck releaseAll];
	Raise();
}

void TouchDeck::SetButtons( Mode mode, const std::vector<Button> &vButtons )
{
	if( g_Deck == nil )
		return;
	[g_Deck setButtonList:vButtons mode:mode];
	Raise();
}

void TouchDeck::SetLit( int iId, bool bLit )
{
	[g_Deck viewFor:iId].lit = bLit;
}

void TouchDeck::SetLoadingText( const std::string &sText )
{
	if( g_LoadingLabel == nil )
		return;
	if( sText.empty() )
	{
		g_LoadingLabel.hidden = YES;
		return;
	}
	g_LoadingLabel.text = [NSString stringWithUTF8String:sText.c_str()];
	g_LoadingLabel.hidden = NO;
	Raise();
}

/*
 * (c) 2026 StepMania iOS port contributors
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software, under the same MIT-style terms as the rest of
 * StepMania (see Docs/Licenses.txt).
 */
