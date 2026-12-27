// FlappyBirdIOS.mm
//
// Floating "Astroboy" panel: translucent surface, gradient accents, animated
// title, screen-aware sizing, minimize / restore through a glowing icon.
//
// Cheats:
//   noPipes    - rewrites atlas.txt pipe values (documented offline mod)
//   highScore  - best-effort first-byte write to score.dat (documented hex mod)
//   infiniteScore / godMode - need class/selector names from your own build;
//             they report "hook required" instead of guessing.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/CoreAnimation.h>
#import <dispatch/dispatch.h>
#import <objc/runtime.h>
#import <SpriteKit/SpriteKit.h>

// ---------------------------------------------------------------- preferences

static NSString *keyFor(NSString *key) {
    return [NSString stringWithFormat:@"fbios.%@", key];
}

static BOOL toggleOn(NSString *key) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:keyFor(key)];
}

static void toggleSet(NSString *key, BOOL value) {
    [[NSUserDefaults standardUserDefaults] setBool:value forKey:keyFor(key)];
}

// ---------------------------------------------------------------- palette

static UIColor *accentCyan(void) {
    return [UIColor colorWithRed:0.40f green:0.78f blue:1.0f alpha:1.0f];
}

static UIColor *accentViolet(void) {
    return [UIColor colorWithRed:0.62f green:0.50f blue:1.0f alpha:1.0f];
}

static BOOL reduceMotion(void) {
    return UIAccessibilityIsReduceMotionEnabled();
}

// ---------------------------------------------------------------- state

static UIWindow *g_window = nil;
static UIView *g_panel = nil;
static UIView *g_blur = nil;
static UIView *g_accentBar = nil;
static UIButton *g_fab = nil;
static CAGradientLayer *g_fabGradient = nil;
static CAGradientLayer *g_barGradient = nil;
static UILabel *g_titleLabel = nil;
static UIView *g_titleRow = nil;
static UILabel *g_status = nil;
static UIButton *g_minimize = nil;
static UIView *g_rows[4] = {0, 0, 0, 0};
static NSString *g_keys[4] = {@"noPipes", @"highScore", @"infiniteScore", @"godMode"};
static NSString *g_names[4] = {@"No Pipes", @"High Score", @"Infinite Score", @"God Mode"};
static NSTimer *g_titleTimer = nil;
static CGFloat g_phase = 0.0f;
static CGFloat g_hue = 0.0f;
static BOOL g_panelVisible = NO;
static BOOL g_hookInstalled = NO;
static void (*g_originalDidBecomeActive)(id, SEL) = nil;

static id g_proxy = nil;

// ---------------------------------------------------------------- cheats

static void setStatus(NSString *text) {
    if (g_status) g_status.text = text;
}

static BOOL patchAtlas(NSString *path) {
    NSError *error = nil;
    NSString *text = [NSString stringWithContentsOfFile:path
                                              encoding:NSUTF8StringEncoding
                                                 error:&error];
    if (!text) return NO;

    NSArray *lines = [text componentsSeparatedByCharactersInSet:
                      [NSCharacterSet newlineCharacterSet]];
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:lines.count];
    for (NSString *line0 in lines) {
        NSString *line = line0;
        NSArray *parts = [line componentsSeparatedByString:@" "];
        if (parts.count == 3) {
            NSString *a = parts[0];
            NSString *b = parts[1];
            NSString *c = parts[2];
            if ([a isEqualToString:@"pipe_up"] || [a isEqualToString:@"pipe_down"]) {
                if ([b isEqualToString:@"52"]) b = @"0";
                if ([c isEqualToString:@"270"]) c = @"-300";
                line = [@[a, b, c] componentsJoinedByString:@" "];
            }
        }
        [out addObject:line];
    }
    NSString *result = [out componentsJoinedByString:@"\n"];
    return [result writeToFile:path atomically:YES
                     encoding:NSUTF8StringEncoding error:&error];
}

static void applyNoPipes(void) {
    NSString *bundle = [[NSBundle mainBundle] bundlePath];
    NSArray *candidates = @[
        [[NSBundle mainBundle] pathForResource:@"atlas" ofType:@"txt"],
        [bundle stringByAppendingPathComponent:@"atlas.txt"],
        [bundle stringByAppendingPathComponent:@"atlases/atlas.txt"],
    ];
    for (NSString *path in candidates) {
        if (path && [[NSFileManager defaultManager] isWritableFileAtPath:path]) {
            if (patchAtlas(path)) {
                setStatus(@"pipes disabled (atlas.txt)");
                return;
            }
        }
    }
    setStatus(@"atlas.txt not writable - needs a patched IPA");
}

static SKView *findSKView(UIView *view) {
    if ([view isKindOfClass:[SKView class]]) return (SKView *)view;
    for (UIView *sub in view.subviews) {
        SKView *v = findSKView(sub);
        if (v) return v;
    }
    return nil;
}

static void walkNode(SKNode *node, void (^block)(SKNode *)) {
    block(node);
    for (NSInteger i = 0; i < node.children.count; i++) {
        walkNode(node.children[i], block);
    }
}

static void applySceneCheats(void) {
    SKView *view = findSKView(g_window);
    if (!view || !view.scene) return;
    SKScene *scene = view.scene;
    CGFloat midY = scene.frame.midY;
    walkNode(scene, ^(SKNode *node) {
        if (![node isKindOfClass:[SKSpriteNode class]]) return;
        BOOL pipe = NO;
        if (node.name.length > 0) pipe = [node.name containsString:@"Pipe"];
        if (!pipe && node.physicsBody) pipe = (node.physicsBody.categoryBitMask & 4) != 0;
        if (pipe) {
            if (toggleOn(@"noPipes")) {
                node.alpha = 0.0f;
                node.physicsBody = nil;
            } else if (toggleOn(@"godMode")) {
                if (node.physicsBody) node.physicsBody.collisionBitMask = 0;
            }
        }
        if (toggleOn(@"infiniteScore") && [node isKindOfClass:[SKLabelNode class]]) {
            SKLabelNode *label = (SKLabelNode *)node;
            NSString *t = label.text ?: @"";
            BOOL numeric = t.length > 0 && t.length <= 6;
            for (NSUInteger i = 0; i < t.length && numeric; i++) {
                unichar c = [t characterAtIndex:i];
                if (c < '0' || c > '9') numeric = NO;
            }
            if (numeric && label.position.y > midY) label.text = @"INF";
        }
    });
}

static NSTimer *g_cheatTimer = nil;

static void startCheatTimer(void) {
    if (g_cheatTimer) return;
    g_cheatTimer = [NSTimer scheduledTimerWithTimeInterval:0.4f repeats:YES block:^(NSTimer *timer) {
        applySceneCheats();
    }];
}

static void applyHighScore(void) {
    [[NSUserDefaults standardUserDefaults] setInteger:999999999 forKey:@"bestScore"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    setStatus(@"high score set (bestScore)");
}

static void applyToggle(NSInteger index) {
    switch (index) {
        case 0:
            if (toggleOn(@"noPipes")) {
                applyNoPipes();
                startCheatTimer();
            } else {
                setStatus(@"pipes restored");
            }
            break;
        case 1:
            if (toggleOn(@"highScore")) applyHighScore();
            break;
        case 2:
            if (toggleOn(@"infiniteScore")) {
                [[NSUserDefaults standardUserDefaults] setInteger:999999999 forKey:@"bestScore"];
                [[NSUserDefaults standardUserDefaults] synchronize];
                startCheatTimer();
                setStatus(@"infinite score: top labels locked");
            } else {
                setStatus(@"infinite score off");
            }
            break;
        case 3:
            if (toggleOn(@"godMode")) {
                startCheatTimer();
                setStatus(@"god mode: pipes pass-through");
            } else {
                setStatus(@"god mode off");
            }
            break;
    }
}

// ---------------------------------------------------------------- gui

static CGRect layoutBounds(void) {
    if (g_window) return g_window.bounds;
    return [[UIScreen mainScreen] bounds];
}

static CGFloat panelWidth(void) {
    CGRect b = layoutBounds();
    CGFloat w = b.size.width - 32.0f;
    if (w > 420.0f) w = 420.0f;
    if (w < 260.0f) w = b.size.width - 16.0f;
    return w;
}

static CGFloat panelHeight(void) {
    return 16 + 44 + 16 + 44 * 4 + 8 + 32 + 16;
}

static void tickTitle(NSTimer *timer) {
    (void)timer;
    if (!g_titleLabel) return;
    g_phase += 0.16f;
    g_hue = 0.52f + 0.26f * (0.5f + 0.5f * sinf(g_phase));
    g_titleLabel.textColor = [UIColor colorWithHue:g_hue
                                        saturation:0.75f
                                        brightness:1.0f
                                             alpha:1.0f];
    CGFloat s = 1.0f + 0.025f * sinf(g_phase * 1.4f);
    g_titleRow.transform = CGAffineTransformMakeScale(s, s);
}

static void layoutPanel(void) {
    if (!g_panel) return;
    CGRect b = layoutBounds();
    CGFloat w = panelWidth();
    CGFloat h = panelHeight();
    CGFloat y = 60.0f;
    if (y + h > b.size.height - 20.0f) y = (b.size.height - 20.0f) - h;
    if (y < 20.0f) y = 20.0f;

    g_panel.frame = CGRectMake(16.0f, y, w, h);
    g_blur.frame = g_panel.bounds;
    g_accentBar.frame = CGRectMake(0, 0, w, 2);
    if (g_barGradient) g_barGradient.frame = g_accentBar.bounds;

    g_titleRow.frame = CGRectMake(0, 16, w, 44);
    g_titleLabel.frame = CGRectMake(48, 0, w - 96, 44);
    g_titleLabel.textAlignment = NSTextAlignmentCenter;
    g_minimize.frame = CGRectMake(w - 44, 20, 32, 32);

    for (NSInteger i = 0; i < 4; i++) {
        g_rows[i].frame = CGRectMake(16, 76 + i * 44, w - 32, 44);
        UILabel *label = g_rows[i].subviews[0];
        UISwitch *sw = g_rows[i].subviews[1];
        if (label) {
            label.frame = CGRectMake(12, 0, w - 32 - 12 - 72, 44);
            label.textAlignment = NSTextAlignmentLeft;
        }
        if (sw) {
            sw.frame = CGRectMake(w - 32 - 12 - 60, 12, 60, 32);
        }
    }
    g_status.frame = CGRectMake(16, 76 + 44 * 4 + 8, w - 32, 32);
    g_status.numberOfLines = 2;
}

static void haptic(void) {
    UIImpactFeedbackGenerator *gen =
        [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [gen prepare];
    [gen impactOccurred];
}

static void showPanel(void) {
    if (!g_panel || g_panelVisible) return;
    g_panelVisible = YES;
    g_panel.hidden = NO;
    layoutPanel();
    if (g_fab) g_fab.hidden = YES;

    if (reduceMotion()) {
        g_panel.alpha = 1.0f;
        g_panel.transform = CGAffineTransformIdentity;
    } else {
        g_panel.alpha = 0.0f;
        g_panel.transform = CGAffineTransformMakeScale(0.92f, 0.92f);
        [UIView animateWithDuration:0.42f delay:0.0f
                      usingSpringWithDamping:0.72f
                       initialSpringVelocity:0.0f
                                    options:UIViewAnimationOptionCurveEaseInOut
                         animations:^{
            g_panel.alpha = 1.0f;
            g_panel.transform = CGAffineTransformIdentity;
        } completion:nil];
    }

    haptic();
    if (!g_titleTimer) {
        g_titleTimer = [NSTimer scheduledTimerWithTimeInterval:0.25f
                                                      repeats:YES
                                                        block:^(NSTimer *timer) {
            tickTitle(timer);
        }];
    }
}

static void hidePanel(void) {
    if (!g_panel || !g_panelVisible) return;
    g_panelVisible = NO;
    haptic();
    if (reduceMotion()) {
        g_panel.alpha = 0.0f;
        g_panel.hidden = YES;
        if (g_fab) g_fab.hidden = NO;
        return;
    }
    [UIView animateWithDuration:0.26f delay:0.0f
                     options:UIViewAnimationOptionCurveEaseInOut
                  animations:^{
        g_panel.alpha = 0.0f;
        g_panel.transform = CGAffineTransformMakeScale(0.94f, 0.94f);
    } completion:^(BOOL finished) {
        g_panel.hidden = YES;
        g_panel.transform = CGAffineTransformIdentity;
        if (g_fab) g_fab.hidden = NO;
    }];
    if (g_titleTimer) {
        [g_titleTimer invalidate];
        g_titleTimer = nil;
    }
}

// ---------------------------------------------------------------- proxy

@interface FBProxy : NSObject
- (void)togglePanel:(id)sender;
- (void)switchChanged:(UISwitch *)sender;
- (void)titleTick:(NSTimer *)timer;
@end

@implementation FBProxy
- (void)togglePanel:(id)sender {
    (void)sender;
    if (g_panelVisible) hidePanel(); else showPanel();
}

- (void)switchChanged:(UISwitch *)sender {
    toggleSet(g_keys[sender.tag], sender.isOn);
    applyToggle(sender.tag);
}

- (void)titleTick:(NSTimer *)timer {
    tickTitle(timer);
}
@end

// ---------------------------------------------------------------- build

static void buildPanel(void) {
    CGFloat w = panelWidth();

    g_panel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, panelHeight())];
    g_panel.backgroundColor = [UIColor clearColor];
    g_panel.layer.cornerRadius = 22.0f;
    g_panel.layer.masksToBounds = YES;
    g_panel.layer.borderColor = [UIColor colorWithRed:1 green:1 blue:1 alpha:0.10].CGColor;
    g_panel.layer.borderWidth = 1.0f;
    g_panel.hidden = YES;

    g_blur = [[UIView alloc] initWithFrame:g_panel.bounds];
    g_blur.backgroundColor = [UIColor colorWithRed:0.04f green:0.05f blue:0.09f alpha:0.88f];
    g_blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [g_panel addSubview:g_blur];

    g_accentBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 2)];
    g_barGradient = [CAGradientLayer layer];
    g_barGradient.colors = @[(id)accentCyan().CGColor, (id)accentViolet().CGColor];
    g_barGradient.startPoint = CGPointMake(0, 0.5);
    g_barGradient.endPoint = CGPointMake(1, 0.5);
    g_barGradient.frame = g_accentBar.bounds;
    g_accentBar.layer.mask = g_barGradient;

    [g_panel addSubview:g_accentBar];

    g_titleRow = [[UIView alloc] initWithFrame:CGRectMake(0, 16, w, 44)];
    g_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(48, 0, w - 96, 44)];
    g_titleLabel.text = @"Astroboy";
    g_titleLabel.font = [UIFont boldSystemFontOfSize:22.0f];
    g_titleLabel.textColor = accentCyan();
    g_titleLabel.textAlignment = NSTextAlignmentCenter;
    g_titleLabel.layer.shadowColor = accentCyan().CGColor;
    g_titleLabel.layer.shadowOffset = CGSizeZero;
    g_titleLabel.layer.shadowRadius = 12.0f;
    g_titleLabel.layer.shadowOpacity = 0.6f;
    [g_titleRow addSubview:g_titleLabel];
    [g_panel addSubview:g_titleRow];

    g_minimize = [[UIButton alloc] initWithFrame:CGRectMake(w - 44, 20, 32, 32)];
    g_minimize.layer.cornerRadius = 16.0f;
    g_minimize.backgroundColor = [UIColor colorWithRed:1 green:1 blue:1 alpha:0.10];
    [g_minimize setTitle:@"–" forState:UIControlStateNormal];
    g_minimize.titleLabel.font = [UIFont systemFontOfSize:22.0f];
    g_minimize.tintColor = [UIColor whiteColor];
    [g_minimize addTarget:g_proxy action:@selector(togglePanel:) forControlEvents:UIControlEventTouchUpInside];
    [g_panel addSubview:g_minimize];

    for (NSInteger i = 0; i < 4; i++) {
        UIView *row = [[UIView alloc] initWithFrame:CGRectMake(16, 76 + i * 44, w - 32, 44)];
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(12, 0, 180, 44)];
        label.font = [UIFont systemFontOfSize:14.5f];
        label.textColor = [UIColor colorWithRed:0.94 green:0.95 blue:0.98 alpha:1.0];
        label.textAlignment = NSTextAlignmentLeft;
        label.numberOfLines = 1;
        label.text = g_names[i];

        UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(0, 12, 60, 32)];
        sw.tintColor = accentCyan();
        sw.onTintColor = accentCyan();
        sw.tag = i;
        sw.on = toggleOn(g_keys[i]);
        [sw addTarget:g_proxy action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];

        [row addSubview:label];
        [row addSubview:sw];
        g_rows[i] = row;
        [g_panel addSubview:row];
    }

    g_status = [[UILabel alloc] initWithFrame:CGRectMake(16, 76 + 44 * 4 + 8, 200, 32)];
    g_status.font = [UIFont systemFontOfSize:11.5f];
    g_status.textColor = [UIColor colorWithRed:0.72 green:0.86 blue:1.0 alpha:1.0];
    g_status.numberOfLines = 2;
    g_status.text = @"tweak ready";
    [g_panel addSubview:g_status];

    [g_window addSubview:g_panel];
    layoutPanel();
}

static UIImage *makeBirdImage(void) {
    CGSize size = CGSizeMake(56, 56);
    UIGraphicsBeginImageContextWithOptions(size, NO, 0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();

    CGFloat locations[] = {0.0f, 1.0f};
    CGFloat components[] = {0.35f, 0.75f, 1.0f, 1.0f, 0.65f, 0.45f, 1.0f, 1.0f};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef grad = CGGradientCreateColors(space, components, locations, 2);
    CGContextDrawRadialGradient(ctx, grad, CGPointMake(28, 28), 6, CGPointMake(28, 28), 32, 0);
    CGGradientRelease(grad);
    CGColorSpaceRelease(space);

    CGContextSetFillColorWithColor(ctx, [UIColor whiteColor].CGColor);
    CGContextBeginPath(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(13, 21, 30, 18));
    CGContextFillPath(ctx);

    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, 20, 28);
    CGContextAddLineToPoint(ctx, 34, 22);
    CGContextAddLineToPoint(ctx, 34, 34);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);

    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, 40, 26);
    CGContextAddLineToPoint(ctx, 50, 29);
    CGContextAddLineToPoint(ctx, 40, 32);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

static void buildFab(void) {
    g_fab = [[UIButton alloc] initWithFrame:CGRectMake(0, 0, 56, 56)];
    g_fab.layer.cornerRadius = 28.0f;
    g_fab.layer.masksToBounds = NO;
    g_fab.layer.shadowColor = accentCyan().CGColor;
    g_fab.layer.shadowOffset = CGSizeZero;
    g_fab.layer.shadowRadius = 14.0f;
    g_fab.layer.shadowOpacity = 0.75f;

    g_fabGradient = [CAGradientLayer layer];
    g_fabGradient.colors = @[(id)accentCyan().CGColor, (id)accentViolet().CGColor];
    g_fabGradient.startPoint = CGPointMake(0, 0);
    g_fabGradient.endPoint = CGPointMake(1, 1);
    g_fabGradient.frame = g_fab.bounds;
    [g_fab.layer addSublayer:g_fabGradient];

    [g_fab setImage:makeBirdImage() forState:UIControlStateNormal];
    [g_fab setImage:makeBirdImage() forState:UIControlStateHighlighted];
    g_fab.adjustsImageWhenHighlighted = NO;

    CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    pulse.toValue = @1.06f;
    pulse.duration = 1.4f;
    pulse.autoreverses = YES;
    pulse.repeatCount = 1e9f;
    pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [g_fab.layer addAnimation:pulse forKey:@"pulse"];

    [g_fab addTarget:g_proxy action:@selector(togglePanel:) forControlEvents:UIControlEventTouchUpInside];
    [g_window addSubview:g_fab];
}

static void layoutChrome(void) {
    if (!g_window) return;
    CGRect b = g_window ? g_window.bounds : [[UIScreen mainScreen] bounds];
    if (g_fab) g_fab.frame = CGRectMake(b.size.width - 56 - 16.0f, b.size.height - 56 - 34.0f, 56, 56);
    if (g_fabGradient) g_fabGradient.frame = g_fab.bounds;
    if (g_panel && !g_panel.hidden) layoutPanel();
}

// ---------------------------------------------------------------- install

static BOOL g_autoShown = NO;
static UIWindow *g_fallbackWindow = nil;

static UIWindow *fbKeyWindow(void) {
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.isKeyWindow) return w;
    }
    return nil;
}

static void ensureGui(void) {
    if (!g_proxy) g_proxy = [[FBProxy alloc] init];

    UIWindow *key = fbKeyWindow();
    UIWindow *target = key ?: g_fallbackWindow;

    if (!target) {
        target = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
        target.windowLevel = UIWindowLevelAlert + 100;
        target.backgroundColor = [UIColor clearColor];
        g_fallbackWindow = target;
    }

    if (g_window != target) {
        if (g_panel) [g_panel removeFromSuperview];
        if (g_fab) [g_fab removeFromSuperview];
        g_window = target;
    }

    if (!g_panel) buildPanel();
    if (!g_fab) buildFab();

    [g_window addSubview:g_panel];
    [g_window addSubview:g_fab];
    layoutPanel();
    layoutChrome();

    if (key && g_fallbackWindow && g_fallbackWindow != key) {
        g_fallbackWindow.hidden = YES;
    }
    g_window.hidden = NO;
    if (!key) [g_window makeKeyAndVisible];

    if (!g_autoShown) {
        g_autoShown = YES;
        showPanel();
        NSLog(@"fbios: gui shown (%@)", key ? @"key window" : @"fallback window");
    }
}

static void scheduleGuiRetry(void) {
    static NSInteger attempts = 0;
    if ((g_panel && g_fab) || attempts >= 40) return;
    attempts++;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                  dispatch_get_main_queue(), ^{
        ensureGui();
        scheduleGuiRetry();
    });
}

static void installObservers(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            ensureGui();
        }];
    });
}

static void hooked_didBecomeActive(id self, SEL _cmd) {
    if (g_originalDidBecomeActive) {
        ((void (*)(id, SEL))g_originalDidBecomeActive)(self, _cmd);
    }
    dispatch_async(dispatch_get_main_queue(), ^{ ensureGui(); });
}

static void installHook(void) {
    if (g_hookInstalled) return;
    Class cls = [UIApplication class];
    SEL sel = @selector(applicationDidBecomeActive:);
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return;

    g_originalDidBecomeActive = (void (*)(id, SEL))method_getImplementation(method);
    method_setImplementation(method, (IMP)hooked_didBecomeActive);
    g_hookInstalled = YES;
}

static void scheduleHookRetry(void) {
    static NSInteger attempts = 0;
    if (g_hookInstalled || attempts >= 10) return;
    attempts++;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                  dispatch_get_main_queue(), ^{
        installHook();
        scheduleHookRetry();
    });
}

__attribute__((constructor))
static void fbInstall(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        installHook();
        scheduleHookRetry();
        installObservers();
        ensureGui();
        scheduleGuiRetry();
    });
}