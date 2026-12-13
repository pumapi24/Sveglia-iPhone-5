#import "SVBackgroundView.h"
#import "SVStyle.h"
#include "SVLeather.h"

static UIColor *SVLeatherColor(void) {
    static UIColor *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const size_t n = SV_LEATHER_TILE;
        uint8_t *buf = malloc(n * n * 4);
        sv_leather_tile(buf, 0);
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef bc = CGBitmapContextCreate(buf, n, n, 8, n * 4, cs,
                                                kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
        CGImageRef img = CGBitmapContextCreateImage(bc);
        c = [UIColor colorWithPatternImage:[UIImage imageWithCGImage:img scale:2 orientation:UIImageOrientationUp]];
        CGImageRelease(img);
        CGContextRelease(bc);
        CGColorSpaceRelease(cs);
        free(buf);
    });
    return c;
}

@implementation SVBackgroundView

- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.contentMode = UIViewContentModeRedraw;
        self.opaque = YES;
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect b = self.bounds;
    [SVLeatherColor() setFill];
    UIRectFill(b);

    // vignettatura: bordi piu' scuri
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[] = {0, 0, 0, 0.0,  0, 0, 0, 0.35,  0, 0, 0, 0.85};
    CGFloat locs[] = {0.0, 0.6, 1.0};
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 3);
    CGPoint c = CGPointMake(CGRectGetMidX(b), CGRectGetMidY(b) * 0.85);
    CGFloat rad = hypot(b.size.width, b.size.height) * 0.62;
    CGContextDrawRadialGradient(ctx, g, c, 0, c, rad, kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);

    // cucitura: solco scuro + punto chiaro tratteggiato
    CGRect s = CGRectInset(b, SV_STITCH_INSET, SV_STITCH_INSET);
    UIBezierPath *groove = [UIBezierPath bezierPathWithRoundedRect:CGRectOffset(s, 0, 1) cornerRadius:16];
    groove.lineWidth = 1.5;
    [[UIColor colorWithWhite:0 alpha:0.7] setStroke];
    [groove stroke];
    UIBezierPath *stitch = [UIBezierPath bezierPathWithRoundedRect:s cornerRadius:16];
    stitch.lineWidth = 1.2;
    CGFloat dash[] = {6, 4};
    [stitch setLineDash:dash count:2 phase:0];
    [[UIColor colorWithRed:0.55 green:0.52 blue:0.47 alpha:0.5] setStroke];
    [stitch stroke];
}
@end
