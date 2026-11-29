#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// ============================================================
//  GLOBALS
// ============================================================
static BOOL autoMoveEnabled  = NO;
static BOOL showMoveEnabled  = NO;
static BOOL predictEnabled   = NO;
static NSString *gLastBestMove = nil;

// ============================================================
//  FORWARD DECLARATIONS
// ============================================================
@interface CHBoardView : UIView
- (NSString *)boardFEN;
- (BOOL)makeMoveFromSourceRank:(NSInteger)sr SourceFile:(NSInteger)sf
                     DestRank:(NSInteger)dr DestFile:(NSInteger)df
               PromotingPiece:(NSInteger)promo Animated:(BOOL)anim;
- (void)showBestMoveArrow;
- (void)showHintWithSANMove:(NSString *)san forceShowDuringAnimation:(BOOL)force;
@end

@interface CHBoardProcessor : NSObject
- (void)analyzePositionForDuration:(double)dur depth:(NSInteger)depth
                    visualAnalysis:(BOOL)vis multiPV:(NSInteger)mpv
                   showSuggestions:(BOOL)sugg;
@end

@interface CHEngineResponse : NSObject
@property (nonatomic, copy) NSString *bestMove;
@property (nonatomic, assign) NSInteger depth;
@end

// ============================================================
//  SWIZZLE HELPERS
// ============================================================
static void swizzle(Class cls, SEL orig, SEL swiz) {
    Method o = class_getInstanceMethod(cls, orig);
    Method s = class_getInstanceMethod(cls, swiz);
    if (o && s) method_exchangeImplementations(o, s);
}

// ============================================================
//  UIWindow SWIZZLE — детектор 3 пальцев
// ============================================================
@interface UIWindow (CapybaraCheat)
- (void)capybara_sendEvent:(UIEvent *)event;
@end

@implementation UIWindow (CapybaraCheat)

- (void)capybara_sendEvent:(UIEvent *)event {
    [self capybara_sendEvent:event]; // вызов оригинала

    NSSet<UITouch *> *touches = [event allTouches];
    if (touches.count != 3) return;
    UITouch *t = touches.anyObject;
    if (t.phase != UITouchPhaseBegan) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *kw = nil;
        for (UIWindowScene *sc in (NSSet *)UIApplication.sharedApplication.connectedScenes) {
            if (![sc isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in sc.windows) {
                if (w.isKeyWindow) { kw = w; break; }
            }
            if (kw) break;
        }
        if (!kw) return;
        for (UIView *v in kw.subviews) {
            if ([v isKindOfClass:NSClassFromString(@"CapybaraMenuView")]) return;
        }
        [CapybaraMenu showInWindow:kw];
    });
}

@end

// ============================================================
//  CHEngineInteractionManager SWIZZLE — перехват лучшего хода
// ============================================================
@interface NSObject (CapybaraEngine)
- (void)capybara_engineOutputReceived:(id)response originalString:(NSString *)str;
@end

@implementation NSObject (CapybaraEngine)

- (void)capybara_engineOutputReceived:(id)response originalString:(NSString *)str {
    [self capybara_engineOutputReceived:response originalString:str];
    
    NSString *best = [response valueForKey:@"bestMove"];
    if (best.length >= 4) {
        gLastBestMove = best;
        NSLog(@"[Capybara] bestMove: %@", best);
    }
}

@end

// ============================================================
//  MENU UI
// ============================================================
@interface CapybaraMenu : UIView
+ (void)showInWindow:(UIWindow *)window;
@end

@implementation CapybaraMenu {
    UIButton *_btnAuto, *_btnShow, *_btnPredict;
    UILabel  *_status;
    NSTimer  *_timer;
}

+ (void)showInWindow:(UIWindow *)window {
    CapybaraMenu *m = [[CapybaraMenu alloc] init];
    m.center = window.center;
    m.alpha = 0;
    m.transform = CGAffineTransformMakeScale(0.8, 0.8);
    [window addSubview:m];
    [UIView animateWithDuration:0.25 delay:0
         usingSpringWithDamping:0.7 initialSpringVelocity:0.5
                        options:0 animations:^{ m.alpha=1; m.transform=CGAffineTransformIdentity; } completion:nil];
}

- (instancetype)init {
    self = [super initWithFrame:CGRectMake(0,0,240,250)];
    if (!self) return nil;
    self.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.96];
    self.layer.cornerRadius = 18;
    self.layer.borderColor = [UIColor colorWithRed:0.2 green:0.75 blue:0.35 alpha:1].CGColor;
    self.layer.borderWidth = 1.5;
    self.layer.shadowColor = [UIColor blackColor].CGColor;
    self.layer.shadowOpacity = 0.6;
    self.layer.shadowRadius = 12;

    UILabel *title = [UILabel new];
    title.frame = CGRectMake(0,10,240,26);
    title.text = @"🐾 Capybara Chess";
    title.textColor = [UIColor colorWithRed:0.2 green:0.8 blue:0.35 alpha:1];
    title.font = [UIFont boldSystemFontOfSize:15];
    title.textAlignment = NSTextAlignmentCenter;
    [self addSubview:title];

    _btnAuto    = [self btn:@"[+] Auto Move"  y:46  sel:@selector(tapAuto)];
    _btnShow    = [self btn:@"[+] Show Move"  y:100 sel:@selector(tapShow)];
    _btnPredict = [self btn:@"[+] Predict"    y:154 sel:@selector(tapPredict)];

    _status = [UILabel new];
    _status.frame = CGRectMake(10,205,220,18);
    _status.text = @"Best: —";
    _status.textColor = [UIColor colorWithWhite:0.5 alpha:1];
    _status.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    _status.textAlignment = NSTextAlignmentCenter;
    [self addSubview:_status];

    UIButton *x = [UIButton buttonWithType:UIButtonTypeCustom];
    x.frame = CGRectMake(206,6,28,28);
    [x setTitle:@"✕" forState:UIControlStateNormal];
    x.titleLabel.font = [UIFont systemFontOfSize:14];
    [x setTitleColor:[UIColor colorWithWhite:0.5 alpha:1] forState:UIControlStateNormal];
    [x addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:x];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
    [self addGestureRecognizer:pan];

    _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    return self;
}

- (UIButton *)btn:(NSString *)t y:(CGFloat)y sel:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(14,y,212,44);
    b.backgroundColor = [UIColor colorWithWhite:0.18 alpha:1];
    b.layer.cornerRadius = 10;
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    b.contentEdgeInsets = UIEdgeInsetsMake(0,16,0,0);
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:b];
    return b;
}

- (void)setBtn:(UIButton *)b on:(BOOL)on title:(NSString *)t {
    [b setTitle:t forState:UIControlStateNormal];
    b.backgroundColor = on
        ? [UIColor colorWithRed:0.1 green:0.55 blue:0.2 alpha:1]
        : [UIColor colorWithWhite:0.18 alpha:1];
}

- (void)tapAuto {
    autoMoveEnabled = !autoMoveEnabled;
    [self setBtn:_btnAuto on:autoMoveEnabled title:autoMoveEnabled ? @"✅ Auto Move  ON" : @"[+] Auto Move"];
}
- (void)tapShow {
    showMoveEnabled = !showMoveEnabled;
    [self setBtn:_btnShow on:showMoveEnabled title:showMoveEnabled ? @"✅ Show Move  ON" : @"[+] Show Move"];
}
- (void)tapPredict {
    predictEnabled = !predictEnabled;
    [self setBtn:_btnPredict on:predictEnabled title:predictEnabled ? @"✅ Predict  ON" : @"[+] Predict"];
}
- (void)tick {
    _status.text = [NSString stringWithFormat:@"Best: %@", gLastBestMove ?: @"—"];
    if (gLastBestMove) _status.textColor = [UIColor colorWithRed:0.2 green:0.8 blue:0.4 alpha:1];
}
- (void)close {
    [_timer invalidate];
    [UIView animateWithDuration:0.2 animations:^{ self.alpha=0; self.transform=CGAffineTransformMakeScale(0.85,0.85); }
                     completion:^(BOOL d){ [self removeFromSuperview]; }];
}
- (void)drag:(UIPanGestureRecognizer *)g {
    CGPoint delta = [g translationInView:self.superview];
    self.center = CGPointMake(self.center.x+delta.x, self.center.y+delta.y);
    [g setTranslation:CGPointZero inView:self.superview];
}
- (void)dealloc { [_timer invalidate]; }

@end

// ============================================================
//  CONSTRUCTOR — регистрируем все swizzle при загрузке dylib
// ============================================================
__attribute__((constructor))
static void capybaraInit(void) {
    @autoreleasepool {
        NSLog(@"[Capybara] Loaded!");

        // Swizzle UIWindow
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            Class wc = [UIWindow class];
            SEL orig = @selector(sendEvent:);
            SEL swiz = @selector(capybara_sendEvent:);
            Method o = class_getInstanceMethod(wc, orig);
            Method s = class_getInstanceMethod(wc, swiz);
            if (o && s) method_exchangeImplementations(o, s);
            NSLog(@"[Capybara] UIWindow swizzled");

            // Swizzle CHEngineInteractionManager
            Class ec = NSClassFromString(@"CHEngineInteractionManager");
            if (ec) {
                SEL eorig = NSSelectorFromString(@"engineOutputReceived:originalString:");
                SEL eswiz = @selector(capybara_engineOutputReceived:originalString:);
                Method eo = class_getInstanceMethod(ec, eorig);
                Method es = class_getInstanceMethod([NSObject class], eswiz);
                if (eo && es) {
                    class_addMethod(ec, eswiz, method_getImplementation(es), method_getTypeEncoding(es));
                    method_exchangeImplementations(eo, class_getInstanceMethod(ec, eswiz));
                    NSLog(@"[Capybara] Engine swizzled");
                }
            }
        });
    }
}
