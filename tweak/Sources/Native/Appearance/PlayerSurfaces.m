#import "PlayerSurfaces.h"
#import "Core/SGViewTree.h"

@implementation SGCardPaint {
    NSMapTable<CALayer *, id> *_colors;
    NSHashTable<CALayer *> *_hidden;
    NSMapTable<UIView *, NSNumber *> *_alphas;
}
- (void)rememberColor:(CALayer *)layer {
    if (!_colors) _colors = [NSMapTable weakToStrongObjectsMapTable];
    [_colors setObject:(__bridge id)layer.backgroundColor forKey:layer];
}
- (void)rememberVisible:(CALayer *)layer {
    if (!_hidden) _hidden = [NSHashTable weakObjectsHashTable];
    [_hidden addObject:layer];
}
- (void)rememberAlpha:(UIView *)view {
    if (!_alphas) _alphas = [NSMapTable weakToStrongObjectsMapTable];
    [_alphas setObject:@(view.alpha) forKey:view];
}
- (void)restore {
    for (CALayer *layer in _colors)
        if (!layer.backgroundColor) layer.backgroundColor = (__bridge CGColorRef)[_colors objectForKey:layer];
    for (CALayer *layer in _hidden)
        if (layer.hidden) layer.hidden = NO;
    for (UIView *view in _alphas)
        if (view.alpha == 0) view.alpha = [_alphas objectForKey:view].doubleValue;
}
@end

void SGStripPlayerSurface(UIView *view, SGCardPaint *original) {
    if ([view isKindOfClass:UIVisualEffectView.class] || SGClassNamed(view.class, @"SGRKaraoke")) return;
    CALayer *layer = view.layer;
    if (layer.backgroundColor && !SGKeepsColor(view)) {
        [original rememberColor:layer];
        layer.backgroundColor = NULL;
    }
    if (view.alpha != 0 && !view.hidden && ([layer isKindOfClass:CAGradientLayer.class] || SGClassNamed(view.class, @"GradientView"))) {
        [original rememberAlpha:view];
        view.alpha = 0;
    }
    for (CALayer *sub in layer.sublayers) {
        if (!sub.hidden && [sub isKindOfClass:CAGradientLayer.class]) {
            if ([sub.delegate isKindOfClass:UIView.class] && ((UIView *)sub.delegate).layer == sub) continue;
            [original rememberVisible:sub];
            sub.hidden = YES;
        }
    }
    for (UIView *child in view.subviews) SGStripPlayerSurface(child, original);
}
