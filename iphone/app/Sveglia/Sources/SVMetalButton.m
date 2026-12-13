#import "SVMetalButton.h"
#import "SVStyle.h"

@implementation SVMetalButton {
    UIActivityIndicatorView *_spinner;
}

- (instancetype)initWithTitle:(NSString *)title {
    if ((self = [super initWithFrame:CGRectZero])) {
        _title = [title copy];
        _titleSize = 19;
        self.opaque = NO;
        self.backgroundColor = [UIColor clearColor];
        self.contentMode = UIViewContentModeRedraw;
        self.isAccessibilityElement = YES;
        self.accessibilityLabel = title;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
        _spinner.color = SV_RGB(40, 42, 46);
        _spinner.hidesWhenStopped = YES;
        [self addSubview:_spinner];
    }
    return self;
}

- (void)setTitle:(NSString *)t { _title = [t copy]; self.accessibilityLabel = t; [self setNeedsDisplay]; }
- (void)setSubtitle:(NSString *)s { _subtitle = [s copy]; [self setNeedsDisplay]; }
- (void)setHighlighted:(BOOL)h { [super setHighlighted:h]; [self setNeedsDisplay]; }
- (void)setEnabled:(BOOL)e { [super setEnabled:e]; self.alpha = (e || _busy) ? 1.0 : 0.55; [self setNeedsDisplay]; }
- (void)setBusy:(BOOL)b {
    _busy = b;
    if (b) [_spinner startAnimating]; else [_spinner stopAnimating];
    self.alpha = (self.enabled || b) ? 1.0 : 0.55;
    [self setNeedsLayout];
    [self setNeedsDisplay];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    _spinner.center = CGPointMake(CGRectGetMidX(b), CGRectGetMidY(b) - 1);   // al posto del testo
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectInset(self.bounds, 3, 3);
    r.size.height -= 2;                                    // spazio per l'ombra
    BOOL down = self.highlighted;
    UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:r cornerRadius:SV_BTN_RADIUS];

    // ombra sotto il pulsante
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0, down ? 1 : 3), down ? 2 : 5,
                                [UIColor colorWithWhite:0 alpha:0.9].CGColor);
    [SV_RGB(60, 62, 66) setFill];
    [p fill];
    CGContextRestoreGState(ctx);

    // corpo in argento: gradiente verticale con "spigolo" a meta'
    CGContextSaveGState(ctx);
    [p addClip];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat up[] = {0.96, 0.96, 0.97, 1,  0.80, 0.81, 0.83, 1,  0.70, 0.71, 0.74, 1,  0.89, 0.90, 0.91, 1};
    CGFloat dn[] = {0.62, 0.63, 0.66, 1,  0.72, 0.73, 0.76, 1,  0.66, 0.67, 0.70, 1,  0.80, 0.81, 0.83, 1};
    CGFloat locs[] = {0.0, 0.48, 0.52, 1.0};
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, down ? dn : up, locs, 4);
    CGContextDrawLinearGradient(ctx, g, CGPointMake(0, CGRectGetMinY(r)), CGPointMake(0, CGRectGetMaxY(r)), 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);

    // spazzolatura: righe sottili orizzontali (sempre uguali, seme fisso)
    uint32_t s = 12345;
    for (CGFloat y = CGRectGetMinY(r); y < CGRectGetMaxY(r); y += 1.0) {
        s = s * 1664525u + 1013904223u;
        CGFloat a = ((s >> 8) & 0xff) / 255.0 * 0.07;
        BOOL light = (s >> 20) & 1;
        [[UIColor colorWithWhite:light ? 1 : 0 alpha:a] setFill];
        UIRectFillUsingBlendMode(CGRectMake(CGRectGetMinX(r), y, r.size.width, 0.5), kCGBlendModeNormal);
    }
    CGContextRestoreGState(ctx);

    // bordo scuro e filo di luce in alto
    p.lineWidth = 1;
    [SV_RGB(70, 72, 77) setStroke];
    [p stroke];
    UIBezierPath *hl = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(r, 1.5, 1.5) cornerRadius:SV_BTN_RADIUS - 1.5];
    hl.lineWidth = 1;
    [[UIColor colorWithWhite:1 alpha:down ? 0.25 : 0.7] setStroke];
    [hl stroke];

    if (_busy) return;                                     // in attesa: solo la rotellina

    // testo inciso: scuro con riflesso chiaro sotto
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    NSShadow *sh = [[NSShadow alloc] init];
    sh.shadowColor = [UIColor colorWithWhite:1 alpha:0.65];
    sh.shadowOffset = CGSizeMake(0, 1);
    sh.shadowBlurRadius = 0;
    NSDictionary *ta = @{NSFontAttributeName: [UIFont systemFontOfSize:_titleSize weight:UIFontWeightSemibold],
                         NSForegroundColorAttributeName: SV_RGB(38, 40, 44),
                         NSParagraphStyleAttributeName: ps, NSShadowAttributeName: sh};
    NSDictionary *sa = @{NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightMedium],
                         NSForegroundColorAttributeName: SV_RGB(70, 72, 78),
                         NSParagraphStyleAttributeName: ps, NSShadowAttributeName: sh};
    CGFloat th = ceil([_title sizeWithAttributes:ta].height);
    BOOL hasSub = [_subtitle length] > 0;
    CGFloat sh2 = hasSub ? ceil([_subtitle sizeWithAttributes:sa].height) : 0;
    CGFloat total = th + (hasSub ? sh2 + 1 : 0);
    CGFloat y = CGRectGetMidY(r) - total / 2 + (down ? 1 : 0);
    CGRect tr = CGRectMake(CGRectGetMinX(r) + 6, y, r.size.width - 12, th);
    [_title drawInRect:tr withAttributes:ta];
    if (hasSub)
        [_subtitle drawInRect:CGRectMake(tr.origin.x, y + th + 1, tr.size.width, sh2) withAttributes:sa];
}
@end
