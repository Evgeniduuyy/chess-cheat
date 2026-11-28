#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// ============================================================
//  GLOBALS
// ============================================================
static BOOL autoMoveEnabled  = NO;
static BOOL showMoveEnabled  = NO;
static BOOL predictEnabled   = NO;

// Слабые ссылки на живые объекты движка
static __weak id gBoardView           = nil;   // CHBoardView
static __weak id gLiveGameVC          = nil;   // CHLiveGameViewController
static __weak id gEngineManager       = nil;   // CHEngineInteractionManager
static __weak id gBoardProcessor      = nil;   // CHBoardProcessor
static NSString *gLastBestMoveUCI     = nil;   // "e2e4"
static NSTimer  *gAutoMoveTimer       = nil;

// ============================================================
//  FORWARD DECLARATIONS  (ObjC классы найдены реверсом)
// ============================================================
@interface CHBoardView : UIView
- (NSString *)boardFEN;
- (BOOL)makeMoveFromSourceRank:(NSInteger)sr SourceFile:(NSInteger)sf
                     DestRank:(NSInteger)dr DestFile:(NSInteger)df
               PromotingPiece:(NSInteger)promo Animated:(BOOL)anim;
- (void)showBestMoveArrow;
- (void)showHintWithSANMove:(NSString *)san;
- (void)showHintWithSANMove:(NSString *)san forceShowDuringAnimation:(BOOL)force;
- (void)setHintArrow:(id)arrow;
- (NSArray *)bestMovesForPieceColor:(NSInteger)color;
- (id)bestMove;
@end

@interface CHBoardProcessor : NSObject
- (NSString *)boardFEN;
- (void)analyzePositionForDuration:(double)dur depth:(NSInteger)depth
                    visualAnalysis:(BOOL)vis multiPV:(NSInteger)mpv
                   showSuggestions:(BOOL)sugg;
@end

@interface CHEngineInteractionManager : NSObject
- (id)initWithBoardProcessor:(CHBoardProcessor *)bp;
- (void)analyzeFEN:(NSString *)fen withDuration:(double)dur
             depth:(NSInteger)depth multiPV:(NSInteger)mpv
   ignnoreBestMove:(BOOL)ignore;
@end

@interface CHEngineResponse : NSObject
@property (nonatomic, copy) NSString *bestMove;    // UCI e.g. "e2e4"
@property (nonatomic, assign) NSInteger depth;
@property (nonatomic, assign) NSInteger score;
@end

@interface CHLiveGameViewController : UIViewController
@property (nonatomic, strong) CHBoardView *chessBoard;
@property (nonatomic, strong) CHBoardProcessor *boardProcessor;
@property (nonatomic, strong) CHEngineInteractionManager *interactionHelper;
- (void)sendMove:(id)move;
- (void)makeMoveFromGame;
@end

// ============================================================
//  UCI PARSER  (e2e4 -> rank/file)
// ============================================================
static void uciToCoords(NSString *uci,
                        NSInteger *sr, NSInteger *sf,
                        NSInteger *dr, NSInteger *df,
                        NSInteger *promo) {
    // UCI format: "e2e4" or "e7e8q"
    if (uci.length < 4) return;
    *sf = [uci characterAtIndex:0] - 'a';   // 0-7
    *sr = [uci characterAtIndex:1] - '1';   // 0-7
    *df = [uci characterAtIndex:2] - 'a';
    *dr = [uci characterAtIndex:3] - '1';
    *promo = 0; // queen=5, rook=4, bishop=3, knight=2
    if (uci.length >= 5) {
        char p = [uci characterAtIndex:4];
        if (p == 'q') *promo = 5;
        else if (p == 'r') *promo = 4;
        else if (p == 'b') *promo = 3;
        else if (p == 'n') *promo = 2;
    }
}

// ============================================================
//  AUTO MOVE EXECUTION
// ============================================================
static void executeAutoMove(void) {
    if (!autoMoveEnabled) return;
    if (!gLastBestMoveUCI || gLastBestMoveUCI.length < 4) return;
    CHBoardView *board = gBoardView;
    if (!board) return;

    NSInteger sr, sf, dr, df, promo;
    uciToCoords(gLastBestMoveUCI, &sr, &sf, &dr, &df, &promo);

    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL ok = [board makeMoveFromSourceRank:sr SourceFile:sf
                                       DestRank:dr DestFile:df
                                 PromotingPiece:promo Animated:YES];
        NSLog(@"[ChessCheat] AutoMove %@ -> %@", gLastBestMoveUCI, ok ? @"OK" : @"FAIL");
    });
}

// ============================================================
//  SHOW MOVE ARROW (лучший ход на доске)
// ============================================================
static void executeShowMove(void) {
    if (!showMoveEnabled) return;
    CHBoardView *board = gBoardView;
    if (!board) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        // Метод 1: нативный showBestMoveArrow
        if ([board respondsToSelector:@selector(showBestMoveArrow)]) {
            [board showBestMoveArrow];
            NSLog(@"[ChessCheat] showBestMoveArrow called");
            return;
        }
        // Метод 2: showHint с UCI ходом переконвертированным в SAN
        if (gLastBestMoveUCI && [board respondsToSelector:@selector(showHintWithSANMove:forceShowDuringAnimation:)]) {
            [board showHintWithSANMove:gLastBestMoveUCI forceShowDuringAnimation:YES];
            NSLog(@"[ChessCheat] showHint with %@", gLastBestMoveUCI);
        }
    });
}

// ============================================================
//  PREDICT — запуск анализа движка
// ============================================================
static void executePredictAnalysis(void) {
    if (!predictEnabled) return;
    CHBoardProcessor *bp = gBoardProcessor;
    if (!bp) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        // depth 15, multiPV 3 линии, время 2 сек
        [bp analyzePositionForDuration:2.0
                                 depth:15
                        visualAnalysis:YES
                               multiPV:3
                       showSuggestions:YES];
        NSLog(@"[ChessCheat] Predict analysis started");
    });
}

// ============================================================
//  HOOK: CHBoardView — захват ссылки
// ============================================================
%hook CHBoardView

- (void)didMoveToWindow {
    %orig;
    if (self.window) {
        gBoardView = self;
        NSLog(@"[ChessCheat] CHBoardView captured: %@", self);
    }
}

%end

// ============================================================
//  HOOK: CHLiveGameViewController — захват ссылки
// ============================================================
%hook CHLiveGameViewController

- (void)viewDidLoad {
    %orig;
    gLiveGameVC = self;
    NSLog(@"[ChessCheat] CHLiveGameViewController captured");
}

%end

// ============================================================
//  HOOK: CHBoardProcessor — захват + перехват анализа
// ============================================================
%hook CHBoardProcessor

- (void)analyzePositionForDuration:(double)dur depth:(NSInteger)depth
                    visualAnalysis:(BOOL)vis multiPV:(NSInteger)mpv
                   showSuggestions:(BOOL)sugg {
    gBoardProcessor = self;
    %orig;
}

%end

// ============================================================
//  HOOK: CHEngineInteractionManager — перехват лучшего хода
// ============================================================
%hook CHEngineInteractionManager

- (void)engineOutputReceived:(CHEngineResponse *)response originalString:(NSString *)str {
    %orig;
    // Сохраняем лучший ход из любого ответа движка
    if (response && response.bestMove.length >= 4) {
        gLastBestMoveUCI = response.bestMove;
        NSLog(@"[ChessCheat] Engine bestMove: %@ (depth:%ld score:%ld)",
              response.bestMove, (long)response.depth, (long)response.score);

        // Если AutoMove включён — ходим
        if (autoMoveEnabled) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                           (int64_t)(0.3 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                executeAutoMove();
            });
        }
        // Если ShowMove включён — стрелка
        if (showMoveEnabled) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                           (int64_t)(0.1 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                executeShowMove();
            });
        }
    }
}

%end

// ============================================================
//  CHEAT MENU UI
// ============================================================
@interface CapybaraMenuView : UIView
@property (nonatomic, strong) UIButton *btnAuto;
@property (nonatomic, strong) UIButton *btnShow;
@property (nonatomic, strong) UIButton *btnPredict;
@property (nonatomic, strong) UILabel  *statusLabel;
@end

@implementation CapybaraMenuView

static UIColor *colorOn  = nil;
static UIColor *colorOff = nil;
static UIColor *colorBg  = nil;

+ (void)initialize {
    colorOn  = [UIColor colorWithRed:0.10 green:0.72 blue:0.30 alpha:1];
    colorOff = [UIColor colorWithRed:0.20 green:0.20 blue:0.22 alpha:1];
    colorBg  = [UIColor colorWithWhite:0.07 alpha:0.96];
}

- (instancetype)init {
    self = [super initWithFrame:CGRectMake(0, 0, 240, 260)];
    if (!self) return nil;

    self.backgroundColor = colorBg;
    self.layer.cornerRadius = 18;
    self.layer.borderColor  = [UIColor colorWithRed:0.20 green:0.75 blue:0.35 alpha:1].CGColor;
    self.layer.borderWidth  = 1.5;
    self.layer.shadowColor  = [UIColor blackColor].CGColor;
    self.layer.shadowOpacity = 0.6;
    self.layer.shadowRadius  = 12;
    self.layer.shadowOffset  = CGSizeMake(0, 4);

    // Заголовок
    UILabel *title = [UILabel new];
    title.frame = CGRectMake(0, 10, 240, 26);
    title.text  = @"🐾 Capybara Chess";
    title.textColor = [UIColor colorWithRed:0.20 green:0.80 blue:0.35 alpha:1];
    title.font  = [UIFont boldSystemFontOfSize:15];
    title.textAlignment = NSTextAlignmentCenter;
    [self addSubview:title];

    // Разделитель
    UIView *sep = [UIView new];
    sep.frame = CGRectMake(16, 42, 208, 0.5);
    sep.backgroundColor = [UIColor colorWithWhite:0.3 alpha:1];
    [self addSubview:sep];

    // Кнопки
    self.btnAuto    = [self makeBtn:@"[+] Auto Move"  y:52  action:@selector(tapAuto)];
    self.btnShow    = [self makeBtn:@"[+] Show Move"  y:106 action:@selector(tapShow)];
    self.btnPredict = [self makeBtn:@"[+] Predict"    y:160 action:@selector(tapPredict)];

    // Статус
    self.statusLabel = [UILabel new];
    self.statusLabel.frame = CGRectMake(10, 210, 220, 18);
    self.statusLabel.text  = @"Best: —";
    self.statusLabel.textColor = [UIColor colorWithWhite:0.5 alpha:1];
    self.statusLabel.font  = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    [self addSubview:self.statusLabel];

    // Закрыть (X)
    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    closeBtn.frame = CGRectMake(206, 6, 28, 28);
    [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:14];
    [closeBtn setTitleColor:[UIColor colorWithWhite:0.5 alpha:1] forState:UIControlStateNormal];
    [closeBtn addTarget:self action:@selector(closeMenu) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:closeBtn];

    // Drag
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc]
        initWithTarget:self action:@selector(handleDrag:)];
    [self addGestureRecognizer:pan];

    // Таймер обновления статуса
    [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(updateStatus)
                                   userInfo:nil repeats:YES];
    return self;
}

- (UIButton *)makeBtn:(NSString *)title y:(CGFloat)y action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(14, y, 212, 46);
    b.backgroundColor = colorOff;
    b.layer.cornerRadius = 10;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    b.contentEdgeInsets = UIEdgeInsetsMake(0, 16, 0, 0);
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)tapAuto {
    autoMoveEnabled = !autoMoveEnabled;
    [self.btnAuto setTitle:autoMoveEnabled ? @"✅ Auto Move  ON" : @"[+] Auto Move"
                 forState:UIControlStateNormal];
    self.btnAuto.backgroundColor = autoMoveEnabled ? colorOn : colorOff;

    if (autoMoveEnabled && !gBoardProcessor) {
        // Если движок ещё не захвачен — триггерим анализ принудительно
        executePredictAnalysis();
    }
    NSLog(@"[ChessCheat] AutoMove -> %d", autoMoveEnabled);
}

- (void)tapShow {
    showMoveEnabled = !showMoveEnabled;
    [self.btnShow setTitle:showMoveEnabled ? @"✅ Show Move  ON" : @"[+] Show Move"
                 forState:UIControlStateNormal];
    self.btnShow.backgroundColor = showMoveEnabled ? colorOn : colorOff;

    if (showMoveEnabled) {
        executeShowMove(); // Сразу показать
    }
    NSLog(@"[ChessCheat] ShowMove -> %d", showMoveEnabled);
}

- (void)tapPredict {
    predictEnabled = !predictEnabled;
    [self.btnPredict setTitle:predictEnabled ? @"✅ Predict  ON" : @"[+] Predict"
                    forState:UIControlStateNormal];
    self.btnPredict.backgroundColor = predictEnabled ? colorOn : colorOff;

    if (predictEnabled) {
        executePredictAnalysis(); // Сразу запуск
    }
    NSLog(@"[ChessCheat] Predict -> %d", predictEnabled);
}

- (void)updateStatus {
    NSString *best = gLastBestMoveUCI ?: @"—";
    self.statusLabel.text = [NSString stringWithFormat:@"Best: %@", best];
    if (gLastBestMoveUCI) {
        self.statusLabel.textColor = [UIColor colorWithRed:0.2 green:0.8 blue:0.4 alpha:1];
    }
}

- (void)closeMenu {
    [UIView animateWithDuration:0.2 animations:^{
        self.alpha = 0;
        self.transform = CGAffineTransformMakeScale(0.85, 0.85);
    } completion:^(BOOL done) {
        [self removeFromSuperview];
    }];
}

- (void)handleDrag:(UIPanGestureRecognizer *)g {
    CGPoint delta = [g translationInView:self.superview];
    self.center = CGPointMake(self.center.x + delta.x, self.center.y + delta.y);
    [g setTranslation:CGPointZero inView:self.superview];
}

@end

// ============================================================
//  HOOK: UIWindow — детектор 3-пальцевого тапа
// ============================================================
%hook UIWindow

- (void)sendEvent:(UIEvent *)event {
    %orig;

    NSSet<UITouch *> *touches = [event allTouches];
    if (touches.count != 3) return;

    UITouch *t = touches.anyObject;
    if (t.phase != UITouchPhaseBegan) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        // Найти keyWindow
        UIWindow *kw = nil;
        for (UIWindowScene *sc in (NSSet<UIWindowScene *> *)UIApplication.sharedApplication.connectedScenes) {
            if (![sc isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in sc.windows) {
                if (w.isKeyWindow) { kw = w; break; }
            }
            if (kw) break;
        }
        if (!kw) return;

        // Не открывать дважды
        for (UIView *v in kw.subviews) {
            if ([v isKindOfClass:[CapybaraMenuView class]]) return;
        }

        // Запуск анализа при первом открытии
        executePredictAnalysis();

        CapybaraMenuView *menu = [[CapybaraMenuView alloc] init];

        // Позиция: где тапнули (центр между пальцами)
        CGFloat sumX = 0, sumY = 0;
        for (UITouch *touch in touches) {
            CGPoint pt = [touch locationInView:kw];
            sumX += pt.x; sumY += pt.y;
        }
        CGPoint tap = CGPointMake(sumX / 3, sumY / 3);

        // Не выходить за экран
        CGFloat mx = MAX(120, MIN(tap.x, kw.bounds.size.width  - 120));
        CGFloat my = MAX(130, MIN(tap.y, kw.bounds.size.height - 130));
        menu.center = CGPointMake(mx, my);

        menu.alpha = 0;
        menu.transform = CGAffineTransformMakeScale(0.75, 0.75);
        [kw addSubview:menu];

        [UIView animateWithDuration:0.28 delay:0
             usingSpringWithDamping:0.65 initialSpringVelocity:0.6
                            options:UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            menu.alpha = 1;
            menu.transform = CGAffineTransformIdentity;
        } completion:nil];
    });
}

%end
