// Floating "XERX" mod menu for Flappy Bird.
//
// Target: org.brandonplank.flappybird 4.5 (arm64 Swift/SpriteKit, decrypted
// IPA). The 32-bit ARMv7 Cheats.c is kept as the legacy 1.2 core only.
//
// Measured offsets in the Swift binary (verified by disassembly):
//   GameScene.score        Int64  at +0x08   (incremented by handleScore)
//   GameScene.pipes        SKNode* at +0x0d8 (container of pipe pairs)
//   GameScene.bird         SKSpriteNode* at +0x0e0 (dynamic, category 1)
//   pipe sprites           static, category 4; score triggers category 8
//   ResultBoard best       NSUserDefaults key "bestScore" (setInteger:forKey:)
//
// The 0.5s sync only discovers new nodes and re-pins the score/gap. The
// 0.1s advanced tick writes physics velocity, Big Gap local positions, and
// pipe action speeds; every value is restored when its toggle is switched off.
//
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/CoreAnimation.h>
#import <SpriteKit/SpriteKit.h>
#import <stdint.h>
#import <dispatch/dispatch.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "FlaticonImages.h"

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

static NSString *const kNoPipes = @"noPipes";
static NSString *const kGodMode = @"godMode";
static NSString *const kInfiniteScore = @"infiniteScore";
static NSString *const kHighScore = @"highScore";
static NSString *const kFly = @"fly";
static NSString *const kSpeed = @"speed";
static NSString *const kGap = @"bigGap";
static NSString *const kAutoFlap = @"autoFlap";
static NSString *const kFreeze = @"freeze";

// ---------------------------------------------------------------- palette

static UIColor *accentCyan(void) {
    return [UIColor colorWithRed:0.39f green:0.84f blue:1.0f alpha:1.0f];
}

static UIColor *accentViolet(void) {
    return [UIColor colorWithRed:0.66f green:0.55f blue:1.0f alpha:1.0f];
}

static NSArray<UIColor *> *rainbowColors(void) {
    return @[
        [UIColor colorWithRed:1.00f green:0.28f blue:0.35f alpha:1.0f],
        [UIColor colorWithRed:1.00f green:0.58f blue:0.20f alpha:1.0f],
        [UIColor colorWithRed:0.98f green:0.92f blue:0.28f alpha:1.0f],
        [UIColor colorWithRed:0.35f green:0.92f blue:0.50f alpha:1.0f],
        [UIColor colorWithRed:0.30f green:0.70f blue:1.00f alpha:1.0f],
        [UIColor colorWithRed:0.58f green:0.45f blue:1.00f alpha:1.0f],
        [UIColor colorWithRed:0.92f green:0.42f blue:0.90f alpha:1.0f],
    ];
}

// The panel rules/separator use a green-free ramp so the lower-left edge does
// not read as a solid green bar. The FAB/progress bars keep the full palette.
static NSArray<UIColor *> *rainbowColorsNoGreen(void) {
    return @[
        [UIColor colorWithRed:1.00f green:0.28f blue:0.35f alpha:1.0f],
        [UIColor colorWithRed:1.00f green:0.58f blue:0.20f alpha:1.0f],
        [UIColor colorWithRed:0.98f green:0.92f blue:0.28f alpha:1.0f],
        [UIColor colorWithRed:0.30f green:0.70f blue:1.00f alpha:1.0f],
        [UIColor colorWithRed:0.58f green:0.45f blue:1.00f alpha:1.0f],
        [UIColor colorWithRed:0.92f green:0.42f blue:0.90f alpha:1.0f],
    ];
}

static CGPathRef roundedRectPath(CGRect rect, CGFloat radius) {
    return [UIBezierPath bezierPathWithRoundedRect:rect
                                   byRoundingCorners:(UIRectCornerAllCorners)
                                     cornerRadii:CGSizeMake(radius, radius)].CGPath;
}

static BOOL reduceMotion(void) {
    return UIAccessibilityIsReduceMotionEnabled();
}

static BOOL reduceTransparency(void) {
    return UIAccessibilityIsReduceTransparencyEnabled();
}

// ---------------------------------------------------------------- state

static UIWindow *g_window = nil;
static UIView *g_panel = nil;
static UIView *g_blur = nil;
static UIButton *g_fab = nil;
static CAGradientLayer *g_fabGradient = nil;
static UILabel *g_titleLabel = nil;
static UIView *g_titleRow = nil;
static UIView *g_titleMark = nil;
static UILabel *g_status = nil;
static UIButton *g_minimize = nil;
static UILabel *g_pill = nil;
static UIView *g_pillDot = nil;
static UILabel *g_titleGlitchA = nil;
static UILabel *g_titleGlitchB = nil;
static UIView *g_resizeHandle = nil;
static UIView *g_fabInner = nil;
static UIView *g_rainbowBorder = nil;
static CAGradientLayer *g_rainbowGradient = nil;
static UIView *g_rainbowDivider = nil;
static CAGradientLayer *g_panelBg = nil;
static CAGradientLayer *g_dividerGradient = nil;
static CGFloat g_panelW = 0.0f;
static CGFloat g_panelH = 0.0f;
static CGFloat g_resizeStartW = 0.0f;
static CGFloat g_resizeStartH = 0.0f;
static CGPoint g_resizeStart = CGPointZero;

static UIView *g_rowProgressTrack[9];
static CAShapeLayer *g_rowProgressFill[9];

static UIView *g_rows[10]; // 0..8 cheats, 9 footer
static UILabel *g_nameLabels[9];
static UILabel *g_subLabels[9];
static UIImage *g_icons[9][2]; // 0 = off, 1 = on
static UIView *g_dots[9];
static UISwitch *g_switches[9];

static NSString *g_keys[9] = {kNoPipes, kGodMode, kInfiniteScore, kHighScore,
                             kFly, kSpeed, kGap, kAutoFlap, kFreeze};
static NSString *g_names[9] = {@"No Pipes", @"God Mode", @"Infinite Score", @"High Score",
                             @"Fly", @"Speed", @"Big Gap", @"Auto-flap", @"Freeze"};
static NSString *g_subs[9] = {@"Pipes stay off-screen",
                             @"No collisions at all",
                             @"Real score pinned at 2B (label INF)",
                             @"Sets/restores UserDefaults bestScore",
                             @"Bird velocity held upward",
                             @"Pipes scroll faster",
                             @"Widen the pipe gap",
                             @"Flap on a 0.3s timer",
                             @"Pause the scene"};

static NSTimer *g_titleTimer = nil;
static NSTimer *g_syncTimer = nil;
static id g_proxy = nil;
static CGFloat g_phase = 0.0f;
static CGFloat g_hue = 0.0f;
static BOOL g_panelVisible = NO;
static BOOL g_autoShown = NO;
static BOOL g_skBackend = NO;

// SK node bookkeeping. We never remove/replace physics bodies: we only clear
// and restore collision/contact masks, which are plain property writes.
#define MAX_SK_NODES 256
typedef struct {
    SKNode *node;
    BOOL wasHidden;
    BOOL hadPhysics;
    uint32_t collisionWas;
    uint32_t contactWas;
    BOOL isPipe;
    BOOL isTrigger;
    BOOL isBird;
} SkNodeState;

static SkNodeState g_skNodes[MAX_SK_NODES];
static NSInteger g_skCount = 0;
static NSInteger g_pipeCount = 0;
static SKLabelNode *g_scoreLabel = nil;
static NSString *g_scoreLabelOriginal = nil;
static BOOL g_scoreLabelManaged = NO;

// Offsets measured from the 4.5 arm64 binary (see ANALYSIS_SWIFT_45.md).
#define SCENE_SCORE_OFFSET 0x08
#define SCENE_PIPES_OFFSET 0x0d8
#define SCENE_BIRD_OFFSET 0x0e0
#define SCORE_PIN 2000000000LL

static int64_t readSceneScore(SKScene *scene);
static void writeSceneScore(SKScene *scene, int64_t value);
static SKNode *getPipesNode(SKScene *scene);
static SKSpriteNode *getBirdNode(SKScene *scene);

typedef struct {
    SKSpriteNode *upper;
    SKSpriteNode *lower;
    CGPoint baseUpper;
    CGPoint baseLower;
} GapPair;

static GapPair g_gapPairs[96];
static NSInteger g_gapCount = 0;
static NSTimer *g_advTimer = nil;
static BOOL g_pausedByCheat = NO;
static BOOL g_pausedWasPaused = NO;
static int g_advTick = 0;
static BOOL g_speedWasApplied = NO;
static int64_t g_savedScore = 0;
static NSString *g_savedScoreLabel = nil;
static BOOL g_haveSavedScore = NO;

// ---------------------------------------------------------------- cheat helpers

static void setStatus(NSString *text, UIColor *color) {
    if (!g_status) return;
    g_status.text = text;
    if (color) g_status.textColor = color;
}

static void setStatusDefault(NSString *text) {
    setStatus(text, [UIColor colorWithRed:0.72 green:0.86 blue:1.0 alpha:1.0]);
}

static void setStatusWarn(NSString *text) {
    setStatus(text, [UIColor colorWithRed:1.0f green:0.74f blue:0.35f alpha:1.0f]);
}

static NSInteger activeCount(void) {
    NSInteger n = 0;
    for (int i = 0; i < 9; i++)
        if (toggleOn(g_keys[i])) n++;
    return n;
}

static void updatePill(void) {
    if (!g_pill) return;
    NSInteger n = activeCount();
    g_pill.text = n == 0 ? @"idle" : [NSString stringWithFormat:@"%ld active", (long)n];
    g_pillDot.backgroundColor = n > 0 ? [UIColor colorWithRed:0.31 green:0.88 blue:0.51 alpha:1.0]
                                     : [UIColor colorWithRed:0.55 green:0.62 blue:0.72 alpha:1.0];
}

static void updateRowProgress(NSInteger index);

static void updateRowAppearance(NSInteger index) {
    if (!g_rows[index]) return;
    BOOL on = toggleOn(g_keys[index]);
    g_rows[index].backgroundColor = on
        ? [UIColor colorWithRed:0.04 green:0.16 blue:0.24 alpha:0.72]
        : [UIColor colorWithRed:1 green:1 blue:1 alpha:0.03];
    g_rows[index].layer.borderColor = on
        ? [UIColor colorWithRed:0.31 green:0.94 blue:1.0 alpha:0.35].CGColor
        : [UIColor colorWithRed:1 green:1 blue:1 alpha:0.05].CGColor;
    for (UIView *v in g_rows[index].subviews) {
        if ([v isKindOfClass:[UIImageView class]]) {
            UIImageView *iv = (UIImageView *)v;
            iv.image = on ? g_icons[index][1] : g_icons[index][0];
            iv.tintColor = on ? accentCyan()
                             : [UIColor colorWithRed:0.72 green:0.80 blue:0.90 alpha:1.0];
        }
    }
    g_dots[index].backgroundColor = on
        ? [UIColor colorWithRed:0.31 green:0.88 blue:0.51 alpha:1.0]
        : [UIColor colorWithRed:0.42 green:0.48 blue:0.58 alpha:1.0];
    updateRowProgress(index);
}

static void layoutRowProgress(NSInteger index, CGRect rowFrame) {
    if (!g_rowProgressTrack[index]) return;
    CGFloat rowW = rowFrame.size.width;
    g_rowProgressTrack[index].frame = CGRectMake(12, 41, rowW - 24, 4);
    CAShapeLayer *fill = g_rowProgressFill[index];
    if (fill) {
        fill.path = [UIBezierPath bezierPathWithRect:CGRectMake(1, 1, rowW - 26, 2)].CGPath;
    }
}

static void updateRowProgress(NSInteger index) {
    if (!g_rowProgressTrack[index]) return;
    BOOL on = toggleOn(g_keys[index]);
    g_rowProgressTrack[index].hidden = !on;
    if (!on) {
        g_rowProgressFill[index].strokeEnd = 0;
        [g_rowProgressFill[index] removeAnimationForKey:@"active"];
        return;
    }
    CAShapeLayer *fill = g_rowProgressFill[index];
    [fill removeAnimationForKey:@"active"];
    fill.strokeEnd = 0;
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
    a.fromValue = @0;
    a.toValue = @1;
    a.duration = 1.6f;
    a.repeatCount = 1e9f;
    a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [fill addAnimation:a forKey:@"active"];
}

// ---------------------------------------------------------------- SK backend

static SKView *findSKView(UIView *view) {
    if (!view) return nil;
    if ([view isKindOfClass:[SKView class]]) return (SKView *)view;
    for (UIView *sub in view.subviews) {
        SKView *v = findSKView(sub);
        if (v) return v;
    }
    return nil;
}

static SKView *findSKViewAnywhere(void) {
    // The game can live in a different UIWindow than the one carrying the
    // panel (scene transitions, multi-window, a fallback window). Search all
    // windows so the SpriteKit backend is not latched off by window choice.
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        SKView *v = findSKView(w);
        if (v) return v;
    }
    return nil;
}

static SKScene *currentScene(void) {
    SKView *v = findSKView(g_window);
    if (!v) v = findSKViewAnywhere();
    return v ? v.scene : nil;
}

static BOOL isPipeNode(SKNode *node) {
    if (!node) return NO;
    if (node.physicsBody) {
        uint32_t cat = node.physicsBody.categoryBitMask;
        // 4 = pipe body, 8 = the score trigger. Triggers are not pipes and
        // must stay active for scoring; only category-4 bodies are pipes.
        if (cat & 8) return NO;
        if (cat & 4) return YES;
    }
    if (![node isKindOfClass:[SKSpriteNode class]]) return NO;
    if (node.name.length > 0 && [node.name.lowercaseString containsString:@"pipe"])
        return YES;
    return NO;
}

static BOOL nodeInList(SKNode *node) {
    for (NSInteger i = 0; i < g_skCount; i++)
        if (g_skNodes[i].node == node) return YES;
    return NO;
}

static void applySkNode(SkNodeState *st) {
    SKNode *node = st->node;
    BOOL hidePipe = toggleOn(kNoPipes) && st->isPipe;
    uint32_t mask = st->collisionWas;
    BOOL clearCollision = NO;

    if (toggleOn(kGodMode)) {
        if (st->isBird) {
            // Dump: the bird is dynamic category 1 with collision/contact 6
            // (ground bit 2 + pipe bit 4). The score trigger is category 8 with
            // collision 0 and contact 1. Keep the bird/trigger bits (1|8 = 0x9)
            // and drop ground/pipe so the contact that calls gameOver cannot
            // fire; the trigger's own contact 1 still scores.
            mask = 0x9u;
        } else if (!st->isTrigger) {
            // Obstacle bodies (pipes/ground/other) stop colliding and testing.
            clearCollision = YES;
        }
        // Triggers: leave their masks untouched.
    } else if (toggleOn(kNoPipes) && st->isPipe) {
        // Hide the pipe and remove both collision and contact, but leave the
        // bird and the score trigger intact so the run still scores.
        clearCollision = YES;
    }

    node.hidden = hidePipe ? YES : st->wasHidden;
    if (st->hadPhysics && node.physicsBody) {
        node.physicsBody.collisionBitMask = clearCollision ? 0 : mask;
        if (st->isBird && toggleOn(kGodMode))
            node.physicsBody.contactTestBitMask = 0x9u;
        else if (clearCollision)
            node.physicsBody.contactTestBitMask = 0;
    }
}

static void addSkNode(SKNode *node) {
    if (nodeInList(node)) return;
    if (g_skCount >= MAX_SK_NODES) {
        NSLog(@"fbios: SK node cap reached (%ld)", (long)g_skCount);
        return;
    }
    SkNodeState *st = &g_skNodes[g_skCount++];
    st->node = node;
    st->isPipe = isPipeNode(node);
    st->isTrigger = NO;
    st->isBird = NO;
    if (node.physicsBody) {
        uint32_t cat = node.physicsBody.categoryBitMask;
        st->isTrigger = (cat & 8) != 0;
        st->isBird = (cat & 1) != 0 && !st->isPipe && !st->isTrigger;
    }
    st->wasHidden = node.hidden;
    st->hadPhysics = NO;
    st->collisionWas = 0;
    st->contactWas = 0;
    if (node.physicsBody) {
        st->hadPhysics = YES;
        st->collisionWas = node.physicsBody.collisionBitMask;
        st->contactWas = node.physicsBody.contactTestBitMask;
    }
    applySkNode(st);
}

static void applyAllSkNodes(void) {
    for (NSInteger i = 0; i < g_skCount; i++)
        applySkNode(&g_skNodes[i]);
}

static void restoreAllSkNodes(void) {
    for (NSInteger i = 0; i < g_skCount; i++) {
        SKNode *node = g_skNodes[i].node;
        node.hidden = g_skNodes[i].wasHidden;
        if (g_skNodes[i].hadPhysics && node.physicsBody) {
            node.physicsBody.collisionBitMask = g_skNodes[i].collisionWas;
            node.physicsBody.contactTestBitMask = g_skNodes[i].contactWas;
        }
    }
}

static BOOL isNumericText(NSString *s) {
    if (s == nil || s.length == 0 || s.length > 6) return NO;
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c < '0' || c > '9') return NO;
    }
    return YES;
}

// Explicit stack traversal avoids recursive blocks that capture their own
// uninitialized pointer (and avoid stack depth on large scenes).
static void collectNodesBFS(SKNode *root, void (^handle)(SKNode *)) {
    NSMutableArray<SKNode *> *stack = [NSMutableArray arrayWithObject:root];
    while (stack.count > 0) {
        SKNode *node = stack.lastObject;
        [stack removeLastObject];
        if (!node) continue;
        handle(node);
        for (NSInteger i = 0; i < node.children.count; i++)
            [stack addObject:node.children[i]];
    }
}

static BOOL labelEqualsScore(NSString *text, int64_t score) {
    if (!text) return NO;
    NSString *clean = [text stringByReplacingOccurrencesOfString:@"," withString:@""];
    clean = [clean stringByReplacingOccurrencesOfString:@" " withString:@""];
    if (clean.length == 0) return NO;
    return clean.doubleValue == (double)score;
}

static BOOL scoreLabelMatches(SKScene *scene) {
    if (!g_scoreLabelManaged) return NO;
    return labelEqualsScore(g_scoreLabel.text, readSceneScore(scene));
}

static void ensureScoreLabel(SKScene *scene) {
    if (!scene || g_scoreLabelManaged) return;
    CGFloat midY = CGRectGetMidY(scene.frame);
    int64_t score = readSceneScore(scene);
    __block SKLabelNode *best = nil;
    __block CGFloat bestY = CGFLOAT_MIN;
    // Prefer the label that actually shows the current score, not the best
    // score or another numeric label. Fall back to the topmost numeric label.
    collectNodesBFS(scene, ^(SKNode *node) {
        if (![node isKindOfClass:[SKLabelNode class]]) return;
        SKLabelNode *label = (SKLabelNode *)node;
        if (!labelEqualsScore(label.text, score)) return;
        if (label.position.y > midY && label.position.y > bestY) {
            best = label;
            bestY = label.position.y;
        }
    });
    if (!best) {
        bestY = CGFLOAT_MIN;
        collectNodesBFS(scene, ^(SKNode *node) {
            if (![node isKindOfClass:[SKLabelNode class]]) return;
            SKLabelNode *label = (SKLabelNode *)node;
            if (isNumericText(label.text) && label.position.y > midY &&
                label.position.y > bestY) {
                best = label;
                bestY = label.position.y;
            }
        });
    }
    if (best) {
        g_scoreLabel = best;
        g_scoreLabelOriginal = [best.text copy];
        g_scoreLabelManaged = YES;
    }
}

static BOOL labelInScene(SKScene *scene, SKNode *node) {
    if (!scene || !node) return NO;
    for (SKNode *p = node; p; p = p.parent)
        if (p == scene) return YES;
    return NO;
}

static void syncScoreLabel(SKScene *scene) {
    if (!scene) return;
    if (toggleOn(kInfiniteScore)) {
        // resetScene removes/recreates the score labels each round. If the
        // managed label is no longer in the tree, re-acquire it instead of
        // writing INF to a stale/released label.
        BOOL reacquired = NO;
        if (g_scoreLabelManaged && (!g_scoreLabel || !labelInScene(scene, g_scoreLabel))) {
            g_scoreLabelManaged = NO;
            g_scoreLabel = nil;
            g_scoreLabelOriginal = nil;
            g_savedScoreLabel = nil;
            reacquired = YES;
        }
        ensureScoreLabel(scene);
        if (reacquired && g_haveSavedScore && g_scoreLabelManaged) {
            // The round was reset while the cheat was on: the saved pre-round
            // score/label is stale. Re-base it on the current round so disabling
            // restores the right value instead of resurrecting an old score.
            g_savedScore = readSceneScore(scene);
            g_savedScoreLabel = [g_scoreLabel.text copy];
        }
        if (g_scoreLabelManaged && ![@"INF" isEqualToString:g_scoreLabel.text])
            g_scoreLabel.text = @"INF";
    } else if (g_scoreLabelManaged) {
        g_scoreLabel.text = g_scoreLabelOriginal;
        g_scoreLabelManaged = NO;
        g_scoreLabel = nil;
        g_scoreLabelOriginal = nil;
    }
}

static void pruneSkNodes(SKScene *scene) {
    if (!scene) return;
    NSMutableSet *current = [NSMutableSet set];
    collectNodesBFS(scene, ^(SKNode *node) {
        if (node.physicsBody) [current addObject:node];
    });
    NSInteger w = 0;
    for (NSInteger r = 0; r < g_skCount; r++) {
        if ([current containsObject:g_skNodes[r].node]) {
            if (w != r) g_skNodes[w] = g_skNodes[r];
            w++;
        }
    }
    g_skCount = w;
}

static void syncSkNodes(void) {
    if (!g_skBackend) return;
    SKScene *scene = currentScene();
    if (!scene) return;

    // Drop nodes that were removed/deallocated (round restart, scene reset)
    // before touching them. Without this the cache can hold dangling pointers
    // and toggling a cheat later writes into freed memory.
    pruneSkNodes(scene);

    // Collect every physics node (bird, ground, pipes, score triggers) so God
    // Mode can clear all collisions and No Pipes can hide the pipe sprites.
    // Existing nodes are not touched, so this cannot repeat a physics-body
    // mutation beyond restoring the masks captured when each node was added.
    NSMutableArray *pipes = [NSMutableArray array];
    collectNodesBFS(scene, ^(SKNode *node) {
        if (node.physicsBody) addSkNode(node);
        if (isPipeNode(node)) [pipes addObject:node];
    });
    for (SKNode *node in pipes)
        addSkNode(node);

    g_pipeCount = (NSInteger)pipes.count;
    syncScoreLabel(scene);
}

static void startSyncTimer(void) {
    if (g_syncTimer || !g_skBackend) return;
    g_syncTimer = [NSTimer scheduledTimerWithTimeInterval:0.5f repeats:YES block:^(NSTimer *timer) {
        syncSkNodes();
    }];
}

// ---------------------------------------------------------------- advanced cheats

static int64_t readSceneScore(SKScene *scene) {
    if (!scene) return 0;
    return *(int64_t *)((char *)((__bridge void *)(scene)) + SCENE_SCORE_OFFSET);
}

static void writeSceneScore(SKScene *scene, int64_t value) {
    if (scene) *(int64_t *)((char *)((__bridge void *)(scene)) + SCENE_SCORE_OFFSET) = value;
}

static BOOL looksLikePipesNode(SKNode *node) {
    if (!node) return NO;
    for (SKNode *container in node.children) {
        for (SKNode *child in container.children) {
            if (child.physicsBody && (child.physicsBody.categoryBitMask & 4) != 0)
                return YES;
        }
    }
    return NO;
}

static SKSpriteNode *getBirdNode(SKScene *scene) {
    if (!scene) return nil;
    SKSpriteNode *bird = (__bridge SKSpriteNode *)*(void **)((char *)((__bridge void *)(scene)) + SCENE_BIRD_OFFSET);
    if (bird && [bird isKindOfClass:[SKSpriteNode class]] && bird.physicsBody &&
        !isPipeNode(bird) && (bird.physicsBody.categoryBitMask & 1) != 0)
        return bird;
    // Fallback for a scene where the cached offset did not resolve: the bird
    // is the only dynamic category-1 sprite that is not a pipe.
    __block SKSpriteNode *fallback = nil;
    collectNodesBFS(scene, ^(SKNode *node) {
        if (fallback) return;
        if (![node isKindOfClass:[SKSpriteNode class]]) return;
        SKSpriteNode *s = (SKSpriteNode *)node;
        if (!s.physicsBody) return;
        if ((s.physicsBody.categoryBitMask & 1) == 0) return;
        if (isPipeNode(s)) return;
        fallback = s;
    });
    return fallback;
}

static SKNode *getPipesNode(SKScene *scene) {
    if (!scene) return nil;
    SKNode *pipes = (__bridge SKNode *)*(void **)((char *)((__bridge void *)(scene)) + SCENE_PIPES_OFFSET);
    if (![pipes isKindOfClass:[SKNode class]] || !looksLikePipesNode(pipes)) return nil;
    return pipes;
}

// The 4.5 spawner runs a moveBy sequence on each pipe container (the node that
// owns the two pipe sprites + score trigger), not on the parent pipes node.
// Multiply that action's speed instead of shifting the parent: shifting the
// parent does not change the per-container action's travel distance and the
// newly spawned pipes still arrive at the normal rate.
static void setPipesActionSpeed(CGFloat speed) {
    SKScene *scene = currentScene();
    SKNode *pipes = scene ? getPipesNode(scene) : nil;
    if (!pipes) return;
    for (SKNode *container in pipes.children) {
        SKAction *action = nil;
        id actionsObj = [container valueForKey:@"actions"];
        if ([actionsObj isKindOfClass:[NSArray class]] && ((NSArray *)actionsObj).count > 0)
            action = ((NSArray *)actionsObj).firstObject;
        if (!action) {
            id single = [container valueForKey:@"action"];
            if ([single isKindOfClass:[SKAction class]]) action = (SKAction *)single;
        }
        if (!action) continue;
        BOOL hasPipe = NO;
        for (SKNode *child in container.children) {
            if (child.physicsBody && (child.physicsBody.categoryBitMask & 4) != 0) {
                hasPipe = YES;
                break;
            }
        }
        if (!hasPipe) continue;
        action.speed = speed;
    }
}

static void refreshGapPairs(SKScene *scene) {
    SKNode *pipes = getPipesNode(scene);
    if (!pipes) return;
    NSMutableSet *known = [NSMutableSet set];
    for (NSInteger i = 0; i < g_gapCount; i++)
        [known addObject:g_gapPairs[i].upper];
    for (SKNode *container in pipes.children) {
        SKSpriteNode *upper = nil, *lower = nil;
        for (SKNode *child in container.children) {
            if (![child isKindOfClass:[SKSpriteNode class]]) continue;
            SKSpriteNode *s = (SKSpriteNode *)child;
            if (!s.physicsBody || (s.physicsBody.categoryBitMask & 4) == 0) continue;
            if (!upper) upper = s;
            else if (!lower) lower = s;
        }
        if (!upper || !lower) continue;
        if (lower.position.y > upper.position.y) {
            SKSpriteNode *t = upper; upper = lower; lower = t;
        }
        if ([known containsObject:upper]) continue;
        if (g_gapCount >= 96) break;
        g_gapPairs[g_gapCount++] = (GapPair){upper, lower, upper.position, lower.position};
        [known addObject:upper];
    }
}

static void applyGapPairs(void) {
    const CGFloat d = 26.0f;
    for (NSInteger i = 0; i < g_gapCount; i++) {
        g_gapPairs[i].upper.position =
            CGPointMake(g_gapPairs[i].baseUpper.x, g_gapPairs[i].baseUpper.y + d);
        g_gapPairs[i].lower.position =
            CGPointMake(g_gapPairs[i].baseLower.x, g_gapPairs[i].baseLower.y - d);
    }
}

static BOOL nodeIsUnder(SKNode *node, SKNode *root) {
    if (!node || !root) return NO;
    for (SKNode *p = node; p; p = p.parent) {
        if (p == root) return YES;
    }
    return NO;
}

static void restoreGapPairs(void) {
    SKScene *scene = currentScene();
    SKNode *pipes = scene ? getPipesNode(scene) : nil;
    for (NSInteger i = 0; i < g_gapCount; i++) {
        GapPair *p = &g_gapPairs[i];
        // Only touch pairs that are still in the current pipes container.
        if (pipes && nodeIsUnder(p->upper, pipes) && nodeIsUnder(p->lower, pipes)) {
            p->upper.position = p->baseUpper;
            p->lower.position = p->baseLower;
        }
    }
    g_gapCount = 0;
}

static void enableInfiniteScore(void) {
    SKScene *scene = currentScene();
    if (!scene) { setStatusWarn(@"hook required · no SpriteKit scene"); return; }
    if (!g_haveSavedScore) {
        g_savedScore = readSceneScore(scene);
        ensureScoreLabel(scene);
        if (!scoreLabelMatches(scene)) {
            // Do not write to the score slot unless we can match it to the
            // visible score; a wrong offset could corrupt the scene.
            setStatusWarn(@"score/label mismatch · offset not pinned");
            return;
        }
        g_savedScoreLabel = [g_scoreLabel.text copy];
        g_haveSavedScore = YES;
    }
    writeSceneScore(scene, SCORE_PIN);
    if (g_scoreLabelManaged) g_scoreLabel.text = @"INF";
    setStatusDefault(@"on · score pinned at 2B (label INF)");
}

static void disableInfiniteScore(void) {
    if (!g_haveSavedScore) return;
    SKScene *scene = currentScene();
    if (scene) writeSceneScore(scene, g_savedScore);
    if (g_scoreLabelManaged) g_scoreLabel.text = g_savedScoreLabel ?: g_scoreLabelOriginal;
    g_haveSavedScore = NO;
    g_scoreLabelManaged = NO;
    g_scoreLabel = nil;
    g_scoreLabelOriginal = nil;
    g_savedScoreLabel = nil;
    setStatusDefault(@"off · score restored");
}

static void logSceneDiag(SKScene *scene, NSString *tag) {
    if (!scene) {
        NSLog(@"fbios diag %@: no scene", tag);
        return;
    }
    SKSpriteNode *bird = getBirdNode(scene);
    SKNode *pipes = getPipesNode(scene);
    __block NSUInteger triggers = 0;
    collectNodesBFS(scene, ^(SKNode *node) {
        if (node.physicsBody && (node.physicsBody.categoryBitMask & 8)) triggers++;
    });
    NSLog(@"fbios diag %@: scene=%@ bird=%@ pipes=%@ pipeChildren=%ld triggers=%lu birdMask=%u score=%lld label=%@",
          tag, NSStringFromClass(scene.class),
          bird ? @"ok" : @"nil",
          pipes ? @"ok" : @"nil",
          pipes ? (long)pipes.children.count : -1L,
          (unsigned long)triggers,
          bird ? bird.physicsBody.collisionBitMask : 0u,
          (long long)readSceneScore(scene),
          g_scoreLabelManaged ? g_scoreLabel.text : @"nil");
}

static BOOL anyAdvancedOn(void) {
    return toggleOn(kInfiniteScore) || toggleOn(kNoPipes) || toggleOn(kGodMode) ||
           toggleOn(kFly) || toggleOn(kSpeed) ||
           toggleOn(kGap) || toggleOn(kAutoFlap) || toggleOn(kFreeze);
}

static void advancedTick(NSTimer *timer) {
    SKScene *scene = currentScene();
    if (!scene) return;

    if (toggleOn(kFreeze)) {
        if (!g_pausedByCheat) {
            g_pausedWasPaused = scene.isPaused;
            g_pausedByCheat = YES;
        }
        scene.paused = YES;
        if (toggleOn(kInfiniteScore) && g_haveSavedScore) {
            writeSceneScore(scene, SCORE_PIN);
            if (g_scoreLabelManaged) g_scoreLabel.text = @"INF";
        }
        return;
    }
    if (g_pausedByCheat) {
        scene.paused = g_pausedWasPaused;
        g_pausedByCheat = NO;
    }

    if (toggleOn(kInfiniteScore) && g_haveSavedScore) {
        writeSceneScore(scene, SCORE_PIN);
        if (g_scoreLabelManaged) g_scoreLabel.text = @"INF";
    }

    if (!g_skBackend) return;

    if (toggleOn(kGap)) {
        SKNode *pipes = getPipesNode(scene);
        BOOL valid = pipes != nil;
        if (valid) {
            for (NSInteger i = 0; i < g_gapCount; i++) {
                if (!nodeIsUnder(g_gapPairs[i].upper, pipes) ||
                    !nodeIsUnder(g_gapPairs[i].lower, pipes)) {
                    valid = NO;
                    break;
                }
            }
        }
        if (!valid) g_gapCount = 0; // scene/round reset: drop stale pairs
        refreshGapPairs(scene);
        applyGapPairs();
    }

    if (toggleOn(kFly) || toggleOn(kAutoFlap)) {
        SKSpriteNode *bird = getBirdNode(scene);
        if (bird && bird.physicsBody) {
            if (toggleOn(kFly)) bird.physicsBody.velocity = CGVectorMake(0, 320);
            if (toggleOn(kAutoFlap) && (++g_advTick % 3) == 0)
                bird.physicsBody.velocity = CGVectorMake(0, 220);
        }
    }

    if (toggleOn(kSpeed)) {
        if (getPipesNode(scene)) {
            setPipesActionSpeed(2.0f);
            g_speedWasApplied = YES;
        }
    } else if (g_speedWasApplied) {
        setPipesActionSpeed(1.0f);
        g_speedWasApplied = NO;
    }

    // God Mode/No Pipes need to cover pipes spawned since the last pass.
    // Applying every 0.1s keeps the bird/trigger mask and obstacle masks in
    // sync even when the round is busy spawning pipes.
    if (toggleOn(kGodMode) || toggleOn(kNoPipes)) {
        syncSkNodes();
        applyAllSkNodes();
    }

    g_advTick++;
}

static void startAdvTimer(void) {
    if (g_advTimer || !anyAdvancedOn()) return;
    g_advTimer = [NSTimer scheduledTimerWithTimeInterval:0.1f repeats:YES block:^(NSTimer *timer) {
        advancedTick(timer);
    }];
}

static void stopAdvTimer(void) {
    if (g_advTimer) {
        [g_advTimer invalidate];
        g_advTimer = nil;
    }
    if (g_pausedByCheat) {
        SKScene *scene = currentScene();
        if (scene) scene.paused = g_pausedWasPaused;
        g_pausedByCheat = NO;
    }
    restoreGapPairs();
}

// ---------------------------------------------------------------- high score (SK)

static int g_savedBest = 0;
static int g_savedPlays = 0;
static BOOL g_haveSave = NO;

static NSString *scoreDatPath(void) {
    NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    if (dirs.count == 0) return nil;
    return [dirs[0] stringByAppendingPathComponent:@"score.dat"];
}

static BOOL readScoreFile(int *best, int *plays) {
    NSString *path = scoreDatPath();
    if (!path) return NO;
    FILE *f = fopen(path.UTF8String, "rb");
    if (!f) return NO;
    int v[2] = {0, 0};
    BOOL ok = fread(v, sizeof(int), 2, f) == 2;
    fclose(f);
    if (!ok) return NO;
    *best = v[0];
    *plays = v[1];
    return YES;
}

static void writeScoreFile(int best, int plays) {
    NSString *path = scoreDatPath();
    if (!path) return;
    FILE *f = fopen(path.UTF8String, "wb");
    if (!f) return;
    int v[2] = {best, plays};
    if (fwrite(v, sizeof(int), 2, f) != 2) { fclose(f); return; }
    fclose(f);
}

static void enableHighScore(void) {
    int best = 0, plays = 0;
    if (!readScoreFile(&best, &plays)) {
        best = (int)[[NSUserDefaults standardUserDefaults] integerForKey:@"bestScore"];
        plays = 0;
    }
    g_savedBest = best;
    g_savedPlays = plays;
    g_haveSave = YES;
    writeScoreFile(INT32_MAX, plays);
    [[NSUserDefaults standardUserDefaults] setInteger:INT32_MAX forKey:@"bestScore"];
    setStatusDefault(@"high score set (UserDefaults bestScore)");
}

static void disableHighScore(void) {
    if (!g_haveSave) return;
    writeScoreFile(g_savedBest, g_savedPlays);
    [[NSUserDefaults standardUserDefaults] setInteger:g_savedBest forKey:@"bestScore"];
    g_haveSave = NO;
    setStatusDefault(@"high score restored");
}

// ---------------------------------------------------------------- toggles

static void applyToggle(NSInteger index) {
    BOOL on = toggleOn(g_keys[index]);
    if (index == 3) {
        // High score does not need the SpriteKit backend.
        if (on) enableHighScore();
        else disableHighScore();
        updateRowAppearance(index);
        updatePill();
        return;
    }
    if (!g_skBackend) {
        updateRowAppearance(index);
        updatePill();
        setStatusWarn(@"hook required · no SpriteKit scene");
        return;
    }
    if (index == 0 || index == 1) {
        // Pick up pipes spawned since the last 0.5s sync, then apply.
        syncSkNodes();
        applyAllSkNodes();
        if (on) {
            if (g_pipeCount == 0)
                setStatusWarn(@"hook required · no pipe nodes found");
            else if (index == 1)
                setStatusDefault([NSString stringWithFormat:
                    @"on · god · score kept · %ld nodes", (long)g_pipeCount]);
            else
                setStatusDefault([NSString stringWithFormat:
                    @"on · %@ · %ld nodes",
                    index == 0 ? @"pipes hidden" : @"collisions cleared",
                    (long)g_pipeCount]);
        } else {
            setStatusDefault(@"off · defaults restored");
        }
    } else if (index == 2) {
        if (on) enableInfiniteScore();
        else disableInfiniteScore();
    } else if (index >= 4) {
        SKScene *scene = currentScene();
        if (index == 6) { // Big Gap
            if (on) {
                if (scene && getPipesNode(scene)) {
                    refreshGapPairs(scene);
                    applyGapPairs();
                    setStatusDefault(@"on · gap widened");
                } else {
                    setStatusWarn(@"gap · pipes container not found");
                }
            } else {
                restoreGapPairs();
                setStatusDefault(@"off · gap restored");
            }
        } else if (index == 8) { // Freeze
            setStatusDefault(on ? @"on · scene paused" : @"off · scene resumed");
        } else if (index == 4) {
            if (on && (!scene || !getBirdNode(scene)))
                setStatusWarn(@"fly · bird not found");
            else
                setStatusDefault(on ? @"on · bird velocity pinned" : @"off · flight released");
        } else if (index == 5) {
            if (on) {
                if (scene && getPipesNode(scene)) {
                    setPipesActionSpeed(2.0f);
                    g_speedWasApplied = YES;
                    setStatusDefault(@"on · pipes action speed x2");
                } else {
                    setStatusWarn(@"speed · pipes container not found");
                }
            } else {
                setPipesActionSpeed(1.0f);
                g_speedWasApplied = NO;
                setStatusDefault(@"off · speed restored");
            }
        } else {
            if (on && (!scene || !getBirdNode(scene)))
                setStatusWarn(@"auto-flap · bird not found");
            else
                setStatusDefault(on ? @"on · auto-flap timer" : @"off · auto-flap stopped");
        }
        logSceneDiag(scene, index == 6 ? @"gap" : (index == 4 ? @"fly" : (index == 5 ? @"speed" : @"autoFlap")));
    }
    if (index != 3) {
        if (!anyAdvancedOn()) stopAdvTimer();
        else startAdvTimer();
    }
    updateRowAppearance(index);
    updatePill();
}

static void resetAll(void) {
    for (int i = 0; i < 9; i++) {
        toggleSet(g_keys[i], NO);
        if (g_switches[i]) g_switches[i].on = NO;
    }
    if (g_skBackend) {
        restoreAllSkNodes();
        if (g_scoreLabelManaged) {
            g_scoreLabel.text = g_scoreLabelOriginal;
            g_scoreLabelManaged = NO;
            g_scoreLabel = nil;
            g_scoreLabelOriginal = nil;
        }
    }
    disableInfiniteScore();
    disableHighScore();
    restoreGapPairs();
    setPipesActionSpeed(1.0f);
    g_speedWasApplied = NO;
    if (g_pausedByCheat) {
        SKScene *scene = currentScene();
        if (scene) scene.paused = g_pausedWasPaused;
        g_pausedByCheat = NO;
    }
    stopAdvTimer();
    for (int i = 0; i < 9; i++)
        updateRowAppearance(i);
    updatePill();
    setStatusDefault(@"all defaults restored");
}

static void applyEnabledSkCheats(void) {
    // Persisted toggles should be active after a relaunch. High score is
    // skipped: its defaults already hold INT32_MAX from the last enable.
    for (int i = 0; i < 9; i++) {
        if (i == 3) continue;
        if (toggleOn(g_keys[i])) applyToggle(i);
    }
}

// ---------------------------------------------------------------- icons

static UIImage * __attribute__((unused)) makeGlyphImage(NSString *kind, UIColor *color, CGFloat size) {
    CGSize imageSize = CGSizeMake(size, size);
    UIGraphicsBeginImageContextWithOptions(imageSize, NO, 0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetFillColorWithColor(ctx, color.CGColor);
    CGFloat stroke = 1.8f;
    CGContextSetStrokeColorWithColor(ctx, color.CGColor);
    CGContextSetLineWidth(ctx, stroke);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    CGFloat s = size / 24.0f;

    if ([kind isEqualToString:@"pipe"]) {
        CGRect a = CGRectMake(5 * s, 4 * s, 4 * s, 16 * s);
        CGRect b = CGRectMake(15 * s, 4 * s, 4 * s, 16 * s);
        CGContextFillRect(ctx, a);
        CGContextFillRect(ctx, b);
        CGContextStrokeRect(ctx, CGRectMake(4 * s, 3 * s, 16 * s, 18 * s));
    } else if ([kind isEqualToString:@"god"]) {
        UIBezierPath *shield = [UIBezierPath bezierPath];
        [shield moveToPoint:CGPointMake(12 * s, 3 * s)];
        [shield addLineToPoint:CGPointMake(19 * s, 6 * s)];
        [shield addLineToPoint:CGPointMake(19 * s, 12 * s)];
        [shield addQuadCurveToPoint:CGPointMake(12 * s, 21 * s) controlPoint:CGPointMake(19 * s, 15 * s)];
        [shield addQuadCurveToPoint:CGPointMake(5 * s, 12 * s) controlPoint:CGPointMake(5 * s, 15 * s)];
        [shield addLineToPoint:CGPointMake(5 * s, 6 * s)];
        [shield closePath];
        [shield stroke];
        UIBezierPath *check = [UIBezierPath bezierPath];
        [check moveToPoint:CGPointMake(8.5 * s, 12 * s)];
        [check addLineToPoint:CGPointMake(11 * s, 14.5 * s)];
        [check addLineToPoint:CGPointMake(15.5 * s, 9 * s)];
        [check stroke];
    } else if ([kind isEqualToString:@"infinity"]) {
        UIBezierPath *inf = [UIBezierPath bezierPath];
        [inf moveToPoint:CGPointMake(21 * s, 12 * s)];
        [inf addCurveToPoint:CGPointMake(12 * s, 4 * s)
              controlPoint1:CGPointMake(18 * s, 7.5 * s)
              controlPoint2:CGPointMake(18 * s, 4 * s)];
        [inf addCurveToPoint:CGPointMake(3 * s, 12 * s)
              controlPoint1:CGPointMake(6 * s, 20 * s)
              controlPoint2:CGPointMake(3 * s, 16 * s)];
        [inf addCurveToPoint:CGPointMake(12 * s, 20 * s)
              controlPoint1:CGPointMake(3 * s, 16 * s)
              controlPoint2:CGPointMake(6 * s, 20 * s)];
        [inf addCurveToPoint:CGPointMake(21 * s, 12 * s)
              controlPoint1:CGPointMake(18 * s, 16 * s)
              controlPoint2:CGPointMake(18 * s, 12 * s)];
        [inf stroke];
    } else if ([kind isEqualToString:@"trophy"]) {
        UIBezierPath *cup = [UIBezierPath bezierPath];
        [cup moveToPoint:CGPointMake(8 * s, 5 * s)];
        [cup addLineToPoint:CGPointMake(16 * s, 5 * s)];
        [cup addArcWithCenter:CGPointMake(12 * s, 10 * s) radius:4 * s startAngle:0 endAngle:M_PI clockwise:NO];
        [cup addLineToPoint:CGPointMake(8 * s, 5 * s)];
        [cup closePath];
        [cup stroke];
        UIBezierPath *stem = [UIBezierPath bezierPath];
        [stem moveToPoint:CGPointMake(12 * s, 14 * s)];
        [stem addLineToPoint:CGPointMake(12 * s, 19 * s)];
        [stem stroke];
        UIBezierPath *base = [UIBezierPath bezierPath];
        [base moveToPoint:CGPointMake(8 * s, 21 * s)];
        [base addLineToPoint:CGPointMake(16 * s, 21 * s)];
        [base stroke];
    } else if ([kind isEqualToString:@"bolt"]) {
        UIBezierPath *bolt = [UIBezierPath bezierPath];
        [bolt moveToPoint:CGPointMake(14 * s, 2 * s)];
        [bolt addLineToPoint:CGPointMake(8 * s, 13 * s)];
        [bolt addLineToPoint:CGPointMake(12.5 * s, 13 * s)];
        [bolt addLineToPoint:CGPointMake(10 * s, 22 * s)];
        [bolt addLineToPoint:CGPointMake(17 * s, 10 * s)];
        [bolt addLineToPoint:CGPointMake(12.5 * s, 10 * s)];
        [bolt addLineToPoint:CGPointMake(16 * s, 2 * s)];
        [bolt closePath];
        [bolt stroke];
    } else if ([kind isEqualToString:@"gap"]) {
        CGContextFillRect(ctx, CGRectMake(4 * s, 5 * s, 16 * s, 4 * s));
        CGContextFillRect(ctx, CGRectMake(4 * s, 15 * s, 16 * s, 4 * s));
        UIBezierPath *arrow = [UIBezierPath bezierPath];
        [arrow moveToPoint:CGPointMake(19 * s, 12 * s)];
        [arrow addLineToPoint:CGPointMake(22 * s, 12 * s)];
        [arrow addLineToPoint:CGPointMake(20.5 * s, 10 * s)];
        [arrow addLineToPoint:CGPointMake(20.5 * s, 14 * s)];
        [arrow closePath];
        [arrow stroke];
    } else if ([kind isEqualToString:@"flap"]) {
        UIBezierPath *arrow = [UIBezierPath bezierPath];
        [arrow moveToPoint:CGPointMake(12 * s, 3 * s)];
        [arrow addLineToPoint:CGPointMake(19 * s, 12 * s)];
        [arrow addLineToPoint:CGPointMake(15 * s, 12 * s)];
        [arrow addLineToPoint:CGPointMake(15 * s, 21 * s)];
        [arrow addLineToPoint:CGPointMake(9 * s, 21 * s)];
        [arrow addLineToPoint:CGPointMake(9 * s, 12 * s)];
        [arrow addLineToPoint:CGPointMake(5 * s, 12 * s)];
        [arrow closePath];
        [arrow stroke];
    } else if ([kind isEqualToString:@"pause"]) {
        CGContextFillRect(ctx, CGRectMake(7 * s, 4 * s, 5 * s, 16 * s));
        CGContextFillRect(ctx, CGRectMake(12 * s, 4 * s, 5 * s, 16 * s));
    }

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

static UIImage * __attribute__((unused)) makeBirdImage(void) {
    CGSize size = CGSizeMake(56, 56);
    UIGraphicsBeginImageContextWithOptions(size, NO, 0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();

    CGRect bg = CGRectMake(2, 2, 52, 52);
    CGContextSetFillColorWithColor(ctx, [UIColor colorWithRed:0.35f green:0.75f blue:1.0f alpha:1.0f].CGColor);
    CGContextFillEllipseInRect(ctx, bg);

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

// ---------------------------------------------------------------- gui

static CGRect layoutBounds(void) {
    if (g_window) return g_window.bounds;
    return [[UIScreen mainScreen] bounds];
}

static CGFloat panelWidth(void) {
    if (g_panelW > 0) return g_panelW;
    CGRect b = layoutBounds();
    CGFloat w = b.size.width - 24.0f;
    if (w > 420.0f) w = 420.0f;
    if (w < 260.0f) w = b.size.width - 12.0f;
    return w;
}

static CGFloat panelHeight(void) {
    if (g_panelH > 0) return g_panelH;
    // padding 12 + header 46 + 10 + section 18 + 8 + 9*48 + 8 + footer 36 + 12
    return 12 + 46 + 10 + 18 + 8 + 9 * 48 + 8 + 36 + 12;
}

static void tickTitle(NSTimer *timer) {
    (void)timer;
    if (!g_titleLabel) return;
    if (reduceMotion()) {
        if (g_titleGlitchA) g_titleGlitchA.alpha = 0.0f;
        if (g_titleGlitchB) g_titleGlitchB.alpha = 0.0f;
        g_titleLabel.textColor = [UIColor whiteColor];
        g_titleRow.transform = CGAffineTransformIdentity;
        return;
    }
    g_phase += 0.22f;
    CGFloat dx = (CGFloat)(arc4random() % 21 - 10) / 100.0f;
    CGFloat dy = (CGFloat)(arc4random() % 11 - 5) / 100.0f;
    BOOL showA = (arc4random() % 100) < 38;
    BOOL showB = (arc4random() % 100) < 38;
    if (g_titleGlitchA) {
        g_titleGlitchA.alpha = showA ? 0.85f : 0.0f;
        g_titleGlitchA.transform = CGAffineTransformMakeTranslation(dx * 1.5f, dy);
    }
    if (g_titleGlitchB) {
        g_titleGlitchB.alpha = showB ? 0.85f : 0.0f;
        g_titleGlitchB.transform = CGAffineTransformMakeTranslation(-dx * 1.5f, -dy);
    }
    g_hue = 0.52f + 0.26f * (0.5f + 0.5f * sinf(g_phase));
    g_titleLabel.textColor = [UIColor colorWithHue:g_hue
                                       saturation:0.90f
                                       brightness:1.0f
                                            alpha:1.0f];
    CGFloat s = 1.0f + 0.012f * sinf(g_phase * 1.4f);
    g_titleRow.transform = CGAffineTransformMakeScale(s, s);
}

static void clampPanelSize(void) {
    CGRect b = layoutBounds();
    UIEdgeInsets sa = g_window ? g_window.safeAreaInsets : UIEdgeInsetsZero;
    CGFloat availW = b.size.width - sa.left - sa.right - 16.0f;
    CGFloat availH = b.size.height - sa.top - sa.bottom - 16.0f;
    CGFloat maxW = MIN(420.0f, MAX(220.0f, availW));
    CGFloat maxH = MIN(620.0f, MAX(220.0f, availH));
    CGFloat minW = MIN(260.0f, maxW);
    CGFloat minH = MIN(240.0f, maxH);
    CGFloat cw = (g_panelW > 0) ? g_panelW : (b.size.width - 24.0f);
    CGFloat ch = (g_panelH > 0) ? g_panelH : 572.0f;
    g_panelW = MAX(minW, MIN(maxW, cw));
    g_panelH = MAX(minH, MIN(maxH, ch));
}

static void layoutPanel(void) {
    if (!g_panel) return;
    clampPanelSize();
    CGRect b = layoutBounds();
    UIEdgeInsets sa = g_window ? g_window.safeAreaInsets : UIEdgeInsetsZero;
    CGFloat availW = b.size.width - sa.left - sa.right - 16.0f;
    CGFloat availH = b.size.height - sa.top - sa.bottom - 16.0f;
    if (availW < 220.0f) availW = 220.0f;
    if (availH < 220.0f) availH = 220.0f;

    CGFloat w = MIN(420.0f, MAX(260.0f, availW));
    if (g_panelW > 0) w = MIN(g_panelW, MAX(260.0f, availW));

    // Compact mode when the window is short: smaller header/footer and rows,
    // and the two-line descriptions drop out so the switches stay usable.
    BOOL compact = availH < 520.0f;
    CGFloat headerH = compact ? 38.0f : 46.0f;
    CGFloat footerH = compact ? 30.0f : 36.0f;
    CGFloat gap = compact ? 4.0f : 6.0f;
    CGFloat rowsY = 8.0f + headerH + 4.0f + 16.0f + gap;

    CGFloat rowH = (availH - (rowsY + 6.0f + footerH + 8.0f)) / 9.0f;
    rowH = MAX(20.0f, MIN(48.0f, rowH));
    CGFloat contentH = rowsY + 9.0f * rowH + 6.0f + footerH + 8.0f;
    CGFloat desiredH = (g_panelH > 0) ? g_panelH : panelHeight();
    CGFloat h = MIN(desiredH, availH);
    if (h < contentH) {
        rowH = MAX(18.0f, (availH - (rowsY + 6.0f + footerH + 8.0f)) / 9.0f);
        contentH = rowsY + 9.0f * rowH + 6.0f + footerH + 8.0f;
        h = MIN(availH, contentH);
    }

    CGFloat x = sa.left + (MAX(0.0f, availW - w)) / 2.0f;
    CGFloat y = sa.top + 8.0f;
    if (y + h > sa.top + availH) y = sa.top + availH - h;
    if (y < sa.top) y = sa.top;

    g_panel.frame = CGRectMake(x, y, w, h);
    g_blur.frame = g_panel.bounds;
    if (g_panelBg) g_panelBg.frame = g_panel.bounds;

    // Header
    g_titleRow.frame = CGRectMake(0, 8, w, headerH);
    g_titleLabel.frame = CGRectMake(compact ? 46.0f : 54.0f,
                                   compact ? 4.0f : 8.0f,
                                   w - (compact ? 150.0f : 188.0f),
                                   headerH - 10.0f);
    g_titleLabel.textAlignment = NSTextAlignmentLeft;
    if (g_titleMark) g_titleMark.frame = CGRectMake(12, (headerH - 34.0f) / 2.0f, 34, 34);
    if (g_minimize) {
        CGFloat ms = compact ? 26.0f : 30.0f;
        g_minimize.frame = CGRectMake(w - 12 - ms, (headerH - ms) / 2.0f, ms, ms);
    }
    if (g_pill) {
        CGFloat pw = 78.0f, ph = compact ? 22.0f : 26.0f;
        g_pill.frame = CGRectMake(w - 12 - pw - (compact ? 34.0f : 40.0f),
                                  (headerH - ph) / 2.0f, pw, ph);
    }

    // Rows
    CGFloat rowW = w - 20.0f;
    for (NSInteger i = 0; i < 9; i++) {
        g_rows[i].frame = CGRectMake(10, rowsY + i * rowH, rowW, rowH);
        UIView *row = g_rows[i];
        UIImageView *icon = (UIImageView *)row.subviews[0];
        if (icon) {
            CGFloat isz = MIN(34.0f, rowH - 8.0f);
            icon.frame = CGRectMake(8, (rowH - isz) / 2.0f, isz, isz);
        }
        UILabel *name = (UILabel *)row.subviews[1];
        if (name) {
            BOOL showSub = rowH >= 40.0f;
            name.frame = CGRectMake(50, 2.0f, rowW - 152.0f,
                                    showSub ? rowH - 24.0f : rowH - 8.0f);
            name.numberOfLines = 1;
        }
        UILabel *sub = (UILabel *)row.subviews[2];
        if (sub) {
            BOOL showSub = rowH >= 40.0f;
            sub.hidden = !showSub;
            if (showSub)
                sub.frame = CGRectMake(50, rowH - 22.0f, rowW - 152.0f, 20.0f);
        }
        UIView *dot = (UIView *)row.subviews[3];
        if (dot) dot.frame = CGRectMake(rowW - 92, (rowH - 8) / 2.0f, 8, 8);
        UISwitch *sw = (UISwitch *)row.subviews[4];
        if (sw) {
            CGFloat sh = MIN(32.0f, rowH - 6.0f);
            sw.frame = CGRectMake(rowW - 68, (rowH - sh) / 2.0f, 60, sh);
        }
        layoutRowProgress(i, row.frame);
    }

    // Footer stays at the bottom so the status/reset are always reachable.
    UIView *footer = g_rows[9];
    if (footer) {
        footer.frame = CGRectMake(0, h - footerH, w, footerH);
        for (UIView *v in footer.subviews) {
            if ([v isKindOfClass:[UIButton class]]) {
                CGFloat rh = MIN(28.0f, footerH - 4.0f);
                ((UIButton *)v).frame = CGRectMake(10, (footerH - rh) / 2.0f, 90, rh);
            } else if ([v isKindOfClass:[UILabel class]]) {
                ((UILabel *)v).frame = CGRectMake(110, 4, w - 190, footerH - 8);
            }
        }
    }
    if (g_status) {
        g_status.numberOfLines = compact ? 1 : 2;
        g_status.frame = CGRectMake(110, 4, w - 190, footerH - 8);
    }

    if (g_resizeHandle) {
        g_resizeHandle.hidden = compact || h < 420.0f;
        if (!g_resizeHandle.hidden)
            g_resizeHandle.frame = CGRectMake(w - 44, h - 40, 30, 30);
    }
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
        g_titleTimer = [NSTimer scheduledTimerWithTimeInterval:0.25f repeats:YES block:^(NSTimer *timer) {
            tickTitle(timer);
        }];
    }
}

static void hidePanel(void) {
    if (!g_panel || !g_panelVisible) return;
    g_panelVisible = NO;
    haptic();
    // Show the floating button immediately: the panel fade must not leave the
    // user with no way back in if the animation is interrupted/backgrounded.
    if (g_fab) g_fab.hidden = NO;
    if (reduceMotion()) {
        g_panel.alpha = 0.0f;
        g_panel.hidden = YES;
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

static void applyResize(CGFloat nw, CGFloat nh) {
    g_panelW = nw;
    g_panelH = nh;
    clampPanelSize();
    if (g_panel) layoutPanel();
}

// ---------------------------------------------------------------- proxy

@interface FBProxy : NSObject
- (void)togglePanel:(id)sender;
- (void)switchChanged:(UISwitch *)sender;
- (void)titleTick:(NSTimer *)timer;
- (void)resetTapped:(id)sender;
- (void)resizePan:(UIPanGestureRecognizer *)sender;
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

- (void)resetTapped:(id)sender {
    (void)sender;
    resetAll();
    haptic();
}

- (void)resizePan:(UIPanGestureRecognizer *)p {
    if (p.state == UIGestureRecognizerStateBegan) {
        g_resizeStartW = g_panelW;
        g_resizeStartH = g_panelH;
        g_resizeStart = [p locationInView:g_window];
        haptic();
    } else if (p.state == UIGestureRecognizerStateChanged ||
               p.state == UIGestureRecognizerStateEnded) {
        CGPoint p2 = [p locationInView:g_window];
        applyResize(g_resizeStartW + (p2.x - g_resizeStart.x),
                    g_resizeStartH + (p2.y - g_resizeStart.y));
        if (p.state == UIGestureRecognizerStateEnded) haptic();
    }
}
@end

// ---------------------------------------------------------------- build

static UIView *makePill(void) {
    UIView *pill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 78, 26)];
    pill.backgroundColor = [UIColor colorWithRed:0.10 green:0.22 blue:0.16 alpha:0.9];
    pill.layer.cornerRadius = 13;
    pill.layer.borderWidth = 1;
    pill.layer.borderColor = [UIColor colorWithRed:0.31 green:0.88 blue:0.51 alpha:0.35].CGColor;

    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(9, 9, 8, 8)];
    dot.backgroundColor = [UIColor colorWithRed:0.31 green:0.88 blue:0.51 alpha:1.0];
    dot.layer.cornerRadius = 4;
    [pill addSubview:dot];

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(22, 0, 52, 26)];
    label.font = [UIFont systemFontOfSize:10.5f weight:UIFontWeightBold];
    label.textColor = [UIColor colorWithRed:0.72 green:0.96 blue:0.83 alpha:1.0];
    label.text = @"idle";
    label.textAlignment = NSTextAlignmentCenter;
    [pill addSubview:label];

    // Keep the dot and text accessible; the pill is styled in code.
    g_pill = label;
    g_pillDot = dot;
    return pill;
}

static void buildPanel(void) {
    CGFloat w = panelWidth();
    g_panelW = w;
    g_panelH = panelHeight();

    g_panel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, g_panelH)];
    g_panel.backgroundColor = [UIColor clearColor];
    g_panel.layer.cornerRadius = 18.0f;
    g_panel.layer.masksToBounds = YES;
    g_panel.layer.borderColor = [UIColor colorWithRed:0.31 green:0.94 blue:1.0 alpha:0.22].CGColor;
    g_panel.layer.borderWidth = 1.0f;
    g_panel.hidden = YES;

    // Cyber glass: deep navy gradient with a faint cyan top glow. The panel's
    // rounded corner/masks clip the background to the panel shape.
    g_blur = [[UIView alloc] initWithFrame:g_panel.bounds];
    g_blur.backgroundColor = [UIColor clearColor];
    g_panelBg = [CAGradientLayer layer];
    g_panelBg.colors = @[
        (id)[UIColor colorWithRed:0.045f green:0.075f blue:0.145f alpha:1.0f].CGColor,
        (id)[UIColor colorWithRed:0.012f green:0.022f blue:0.055f alpha:1.0f].CGColor
    ];
    g_panelBg.startPoint = CGPointMake(0.0f, 0.0f);
    g_panelBg.endPoint = CGPointMake(0.0f, 1.0f);
    g_panelBg.frame = g_panel.bounds;
    [g_blur.layer addSublayer:g_panelBg];
    [g_panel addSubview:g_blur];

    // Header: clean cyber title (no glitch/rainbow layers).
    g_titleRow = [[UIView alloc] initWithFrame:CGRectMake(0, 12, w, 46)];
    g_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(54, 8, w - 54 - 118, 30)];
    g_titleLabel.text = @"XERX";
    g_titleLabel.font = [UIFont fontWithName:@"Menlo" size:19.0f];
    g_titleLabel.textColor = [UIColor colorWithRed:0.92 green:0.98 blue:1.0 alpha:1.0];
    g_titleLabel.textAlignment = NSTextAlignmentLeft;
    g_titleLabel.numberOfLines = 1;
    g_titleLabel.layer.shadowColor = accentCyan().CGColor;
    g_titleLabel.layer.shadowOffset = CGSizeZero;
    g_titleLabel.layer.shadowRadius = 10.0f;
    g_titleLabel.layer.shadowOpacity = 0.55f;
    [g_titleRow addSubview:g_titleLabel];

    UIView *mark = [[UIView alloc] initWithFrame:CGRectMake(12, 14, 36, 36)];
    g_titleMark = mark;
    mark.backgroundColor = [UIColor colorWithRed:0.04 green:0.14 blue:0.20 alpha:0.95];
    mark.layer.cornerRadius = 18;
    mark.layer.borderWidth = 1;
    mark.layer.borderColor = [UIColor colorWithRed:0.31 green:0.94 blue:1.0 alpha:0.30].CGColor;
    UIImageView *markImg = [[UIImageView alloc] initWithImage:FlaticonImage(@"bird")];
    markImg.frame = CGRectMake(7, 7, 22, 22);
    markImg.contentMode = UIViewContentModeScaleAspectFit;
    markImg.tintColor = accentCyan();
    [mark addSubview:markImg];
    [g_titleRow addSubview:mark];

    UIView *pill = makePill();
    [g_titleRow addSubview:pill];

    g_minimize = [[UIButton alloc] initWithFrame:CGRectMake(w - 44, 16, 30, 30)];
    g_minimize.layer.cornerRadius = 10;
    g_minimize.backgroundColor = [UIColor colorWithRed:0.04 green:0.10 blue:0.16 alpha:0.95];
    g_minimize.layer.borderWidth = 1;
    g_minimize.layer.borderColor = [UIColor colorWithRed:0.31 green:0.94 blue:1.0 alpha:0.22].CGColor;
    UIImageView *closeIcon = [[UIImageView alloc] initWithImage:FlaticonImage(@"close")];
    closeIcon.frame = CGRectMake(7, 7, 16, 16);
    closeIcon.contentMode = UIViewContentModeScaleAspectFit;
    closeIcon.tintColor = [UIColor colorWithRed:0.72 green:0.90 blue:1.0 alpha:1.0];
    [g_minimize addSubview:closeIcon];
    [g_minimize addTarget:g_proxy action:@selector(togglePanel:) forControlEvents:UIControlEventTouchUpInside];
    [g_titleRow addSubview:g_minimize];

    [g_panel addSubview:g_titleRow];

    // Rows
    CGFloat rowW = w - 20.0f;
    for (NSInteger i = 0; i < 9; i++) {
        UIView *row = [[UIView alloc] initWithFrame:CGRectMake(10, 88 + i * 48, rowW, 48)];
        row.backgroundColor = [UIColor colorWithRed:1 green:1 blue:1 alpha:0.035];
        row.layer.cornerRadius = 16;
        row.layer.borderWidth = 1;
        row.layer.borderColor = [UIColor colorWithRed:1 green:1 blue:1 alpha:0.05].CGColor;
        g_rows[i] = row;

        UIImage *iconImg = nil;
        if (i == 0) iconImg = FlaticonImage(@"pipe");
        else if (i == 1) iconImg = FlaticonImage(@"god");
        else if (i == 2) iconImg = FlaticonImage(@"infinite");
        else if (i == 3) iconImg = FlaticonImage(@"trophy");
        else if (i == 4) iconImg = FlaticonImage(@"bird");
        else if (i == 5) iconImg = makeGlyphImage(@"bolt", [UIColor whiteColor], 34);
        else if (i == 6) iconImg = makeGlyphImage(@"gap", [UIColor whiteColor], 34);
        else if (i == 7) iconImg = makeGlyphImage(@"flap", [UIColor whiteColor], 34);
        else iconImg = makeGlyphImage(@"pause", [UIColor whiteColor], 34);
        g_icons[i][0] = iconImg;
        g_icons[i][1] = iconImg;

        UIImageView *icon = [[UIImageView alloc] initWithImage:iconImg];
        icon.frame = CGRectMake(8, 7, 34, 34);
        icon.contentMode = UIViewContentModeScaleAspectFit;
        icon.backgroundColor = [UIColor colorWithRed:1 green:1 blue:1 alpha:0.06];
        icon.layer.cornerRadius = 12;
        icon.layer.borderWidth = 1;
        icon.layer.borderColor = [UIColor colorWithRed:1 green:1 blue:1 alpha:0.08].CGColor;
        icon.tintColor = [UIColor colorWithRed:0.72 green:0.80 blue:0.90 alpha:1.0];
        [row addSubview:icon];

        UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(50, 4, rowW - 152, 20)];
        name.font = [UIFont systemFontOfSize:14.0f weight:UIFontWeightSemibold];
        name.textColor = [UIColor colorWithRed:0.95 green:0.96 blue:0.98 alpha:1.0];
        name.text = g_names[i];
        name.numberOfLines = 1;
        [row addSubview:name];
        g_nameLabels[i] = name;

        UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(50, 22, rowW - 152, 22)];
        sub.font = [UIFont systemFontOfSize:10.5f];
        sub.textColor = [UIColor colorWithRed:0.62 green:0.70 blue:0.82 alpha:1.0];
        sub.text = g_subs[i];
        sub.numberOfLines = 2;
        sub.lineBreakMode = NSLineBreakByTruncatingTail;
        [row addSubview:sub];
        g_subLabels[i] = sub;

        UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(rowW - 92, 20, 8, 8)];
        dot.backgroundColor = [UIColor colorWithRed:0.42 green:0.48 blue:0.58 alpha:1.0];
        dot.layer.cornerRadius = 4;
        [row addSubview:dot];
        g_dots[i] = dot;

        UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(rowW - 68, 8, 60, 32)];
        sw.tintColor = accentCyan();
        sw.onTintColor = accentCyan();
        sw.tag = i;
        sw.on = toggleOn(g_keys[i]);
        [sw addTarget:g_proxy action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
        [row addSubview:sw];

        [g_panel addSubview:row];
    }

    // Footer
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 88 + 9 * 48 + 8, w, 36)];
    g_rows[9] = footer;

    UIButton *reset = [[UIButton alloc] initWithFrame:CGRectMake(10, 6, 90, 28)];
    [reset setTitle:@"Reset all" forState:UIControlStateNormal];
    reset.titleLabel.font = [UIFont monospacedSystemFontOfSize:11.0f weight:UIFontWeightSemibold];
    reset.backgroundColor = [UIColor colorWithRed:0.04 green:0.10 blue:0.16 alpha:0.95];
    reset.layer.cornerRadius = 8;
    reset.layer.borderWidth = 1;
    reset.layer.borderColor = [UIColor colorWithRed:0.31 green:0.94 blue:1.0 alpha:0.22].CGColor;
    [reset setTitleColor:[UIColor colorWithRed:0.72 green:0.90 blue:1.0 alpha:1.0] forState:UIControlStateNormal];
    [reset addTarget:g_proxy action:@selector(resetTapped:) forControlEvents:UIControlEventTouchUpInside];
    [footer addSubview:reset];

    g_status = [[UILabel alloc] initWithFrame:CGRectMake(110, 4, w - 190, 30)];
    g_status.font = [UIFont monospacedSystemFontOfSize:10.0f weight:UIFontWeightRegular];
    g_status.textColor = [UIColor colorWithRed:0.72 green:0.88 blue:1.0 alpha:1.0];
    g_status.numberOfLines = 2;
    g_status.text = @"tweak ready · values restore on off";
    [footer addSubview:g_status];

    // Resize handle: a round grip with a triangle affordance at the lower right.
    g_resizeHandle = [[UIView alloc] initWithFrame:CGRectMake(w - 48, g_panelH - 48, 34, 34)];
    g_resizeHandle.layer.cornerRadius = 17;
    g_resizeHandle.backgroundColor = [UIColor colorWithRed:1 green:1 blue:1 alpha:0.08];
    g_resizeHandle.layer.borderWidth = 1;
    g_resizeHandle.layer.borderColor = [UIColor colorWithRed:1 green:1 blue:1 alpha:0.14].CGColor;
    g_resizeHandle.userInteractionEnabled = YES;
    CAShapeLayer *tri = [CAShapeLayer layer];
    UIBezierPath *triPath = [UIBezierPath bezierPath];
    [triPath moveToPoint:CGPointMake(10, 22)];
    [triPath addLineToPoint:CGPointMake(24, 22)];
    [triPath addLineToPoint:CGPointMake(24, 8)];
    [triPath closePath];
    tri.path = triPath.CGPath;
    tri.fillColor = [UIColor colorWithRed:1.0f green:0.82f blue:0.35f alpha:1.0f].CGColor;
    tri.strokeColor = [UIColor whiteColor].CGColor;
    tri.lineWidth = 1.0f;
    [g_resizeHandle.layer addSublayer:tri];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:g_proxy action:@selector(resizePan:)];
    [g_resizeHandle addGestureRecognizer:pan];
    [g_panel addSubview:g_resizeHandle];

    [g_window addSubview:g_panel];
    layoutPanel();

    // Apply the initial saved states without re-writing files.
    for (int i = 0; i < 9; i++) {
        g_switches[i].on = toggleOn(g_keys[i]);
        updateRowAppearance(i);
    }
    updatePill();
    if (toggleOn(kHighScore)) {
        // Show the saved state; the file is not rewritten until the user toggles.
        g_status.text = @"high score restored from previous session";
    }
}

static void buildFab(void) {
    // Minimized state: a docked pill at the bottom edge, not a floating
    // circular button. Tapping it reopens the panel.
    g_fab = [[UIButton alloc] initWithFrame:CGRectMake(0, 0, 164, 40)];
    g_fab.layer.cornerRadius = 20.0f;
    g_fab.layer.masksToBounds = YES;
    g_fab.backgroundColor = [UIColor colorWithRed:0.035f green:0.090f blue:0.150f alpha:0.96f];
    g_fab.layer.borderWidth = 1.0f;
    g_fab.layer.borderColor = [UIColor colorWithRed:0.31f green:0.94f blue:1.0f alpha:0.35f].CGColor;
    g_fab.layer.shadowColor = [UIColor colorWithRed:0.31f green:0.94f blue:1.0f alpha:0.22f].CGColor;
    g_fab.layer.shadowOffset = CGSizeZero;
    g_fab.layer.shadowRadius = 12.0f;
    g_fab.layer.shadowOpacity = 0.45f;

    UIImageView *icon = [[UIImageView alloc] initWithImage:FlaticonImage(@"bird")];
    icon.frame = CGRectMake(10, 9, 22, 22);
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.tintColor = accentCyan();
    [g_fab addSubview:icon];

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(40, 0, 88, 40)];
    label.font = [UIFont fontWithName:@"Menlo" size:13.0f];
    label.text = @"XERX";
    label.textColor = [UIColor colorWithRed:0.90 green:0.97 blue:1.0 alpha:1.0];
    label.textAlignment = NSTextAlignmentLeft;
    [g_fab addSubview:label];

    UILabel *more = [[UILabel alloc] initWithFrame:CGRectMake(130, 0, 26, 40)];
    more.font = [UIFont systemFontOfSize:18.0f weight:UIFontWeightSemibold];
    more.text = @"»";
    more.textColor = [UIColor colorWithRed:0.45 green:0.90 blue:1.0 alpha:1.0];
    more.textAlignment = NSTextAlignmentCenter;
    [g_fab addSubview:more];

    [g_fab addTarget:g_proxy action:@selector(togglePanel:) forControlEvents:UIControlEventTouchUpInside];
    [g_window addSubview:g_fab];
}

static void layoutChrome(void) {
    if (!g_window) return;
    CGRect b = g_window.bounds;
    UIEdgeInsets sa = g_window.safeAreaInsets;
    if (g_fab) {
        CGFloat dw = g_fab.frame.size.width;
        CGFloat dh = g_fab.frame.size.height;
        if (dw <= 0) { dw = 164; dh = 40; }
        CGFloat x = (b.size.width - dw) / 2.0f;
        CGFloat y = b.size.height - sa.bottom - dh - 8.0f;
        g_fab.frame = CGRectMake(x, y, dw, dh);
    }
    if (g_panel && !g_panel.hidden) layoutPanel();
}

static void relayoutChromePanel(void) {
    if (g_panel) layoutPanel();
    if (g_fab) layoutChrome();
}

// ---------------------------------------------------------------- install

static UIWindow *g_fallbackWindow = nil;

static UIWindow *fbKeyWindow(void) {
    for (UIWindow *w in [UIApplication sharedApplication].windows)
        if (w.isKeyWindow) return w;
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

    if (key && g_fallbackWindow && g_fallbackWindow != key)
        g_fallbackWindow.hidden = YES;
    g_window.hidden = NO;
    if (!key) [g_window makeKeyAndVisible];

    // Re-check every time: the SKView can appear after the first GUI pass,
    // and a false "no SKView" must not latch the SpriteKit cheats off.
    SKView *skv = findSKView(g_window);
    if (skv && !g_skBackend) {
        g_skBackend = YES;
        NSLog(@"fbios: SK backend ready");
        applyEnabledSkCheats();
    }
    if (g_skBackend) {
        startSyncTimer();
        syncSkNodes();
    } else {
        NSLog(@"fbios: no SKView yet; cheats require a SpriteKit target");
    }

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
        SEL beginOrientationSel = NSSelectorFromString(@"beginGeneratingOrientationNotifications");
        UIDevice *device = [UIDevice currentDevice];
        if ([device respondsToSelector:beginOrientationSel])
            ((void (*)(id, SEL))objc_msgSend)(device, beginOrientationSel);
        [[NSNotificationCenter defaultCenter] addObserverForName:UIDeviceOrientationDidChangeNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            relayoutChromePanel();
        }];
    });
}

__attribute__((constructor))
static void fbInstall(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        installObservers();
        ensureGui();
        scheduleGuiRetry();
    });
}