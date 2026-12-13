#import "SVRingView.h"
#import "SVBackgroundView.h"
#import "SVStyle.h"

@implementation SVRingView {
    SVBackgroundView *_bg;
    UILabel *_head, *_time, *_sound;
    SVMetalButton *_snooze, *_stop;
    CGFloat _fontSize;
}
@synthesize snoozeButton = _snooze, stopButton = _stop;

- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.backgroundColor = [UIColor blackColor];
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _bg = [[SVBackgroundView alloc] initWithFrame:self.bounds];
        _bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_bg];
        _head = [self label:20 weight:UIFontWeightRegular color:SV_COLOR_DIM];
        _time = [self label:60 weight:SV_CLOCK_WEIGHT color:SV_COLOR_TEXT];
        _time.shadowColor = [UIColor colorWithWhite:0 alpha:0.9];
        _time.shadowOffset = CGSizeMake(0, 2);
        _sound = [self label:16 weight:UIFontWeightRegular color:SV_RGB(150, 152, 156)];
        _snooze = [[SVMetalButton alloc] initWithTitle:[NSString stringWithFormat:@"Posticipa %d min", SV_SNOOZE_SECONDS / 60]];
        _stop = [[SVMetalButton alloc] initWithTitle:@"Stop"];
        _snooze.titleSize = 20; _stop.titleSize = 24;
        [self addSubview:_snooze];
        [self addSubview:_stop];
    }
    return self;
}

- (UILabel *)label:(CGFloat)size weight:(CGFloat)w color:(UIColor *)c {
    UILabel *l = [[UILabel alloc] init];
    l.font = [UIFont systemFontOfSize:size weight:w];
    l.textColor = c;
    l.textAlignment = NSTextAlignmentCenter;
    l.backgroundColor = [UIColor clearColor];
    [self addSubview:l];
    return l;
}

- (UIColor *)silverForHeight:(CGFloat)h {
    if (h < 1) return SV_COLOR_TEXT;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(1, h), YES, 0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[] = {0.95, 0.95, 0.96, 1,  0.78, 0.79, 0.81, 1,  0.62, 0.63, 0.66, 1,  0.84, 0.85, 0.87, 1};
    CGFloat locs[] = {0.15, 0.50, 0.55, 0.88};
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 4);
    CGContextDrawLinearGradient(ctx, g, CGPointZero, CGPointMake(0, h), kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [UIColor colorWithPatternImage:img];
}

- (void)showEvent:(SVRingEvent *)e {
    _head.text = e.snoozed ? @"Sveglia posticipata" : @"Sveglia";
    _time.text = [NSString stringWithFormat:@"%02ld:%02ld", (long)e.hour, (long)e.minute];
    _sound.text = [SVAlarm soundTitle:e.sound];
    [self setNeedsLayout];
    [_time.layer removeAllAnimations];
    _time.alpha = 1;
    [UIView animateWithDuration:0.9 delay:0 options:UIViewAnimationOptionAutoreverse | UIViewAnimationOptionRepeat |
        UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseInOut animations:^{ self->_time.alpha = 0.55; } completion:nil];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, m = SV_MARGIN;
    UIFont *probe = [UIFont monospacedDigitSystemFontOfSize:100 weight:SV_CLOCK_WEIGHT];
    CGFloat w100 = [@"88:88" sizeWithAttributes:@{NSFontAttributeName: probe}].width;
    CGFloat fs = MIN(floor(100 * (W - 2 * m) * 0.8 / w100), floor(H * 0.40));
    if (fs != _fontSize) { _fontSize = fs; _time.font = [UIFont monospacedDigitSystemFontOfSize:fs weight:SV_CLOCK_WEIGHT]; }
    CGFloat ch = ceil(fs * 1.18);
    _head.frame = CGRectMake(m, 22, W - 2 * m, 26);
    _time.frame = CGRectMake(m, 46, W - 2 * m, ch);
    _time.textColor = [self silverForHeight:ch];
    _sound.frame = CGRectMake(m, CGRectGetMaxY(_time.frame) - 6, W - 2 * m, 22);
    CGFloat bh = 60, gap = SV_BTN_GAP, bw = MIN((W - 2 * m - gap) / 2, SV_BTN_W_MAX);
    CGFloat bx = round((W - 2 * bw - gap) / 2), by = H - SV_BTN_BOTTOM - bh;
    _snooze.frame = CGRectMake(bx, by, bw, bh);
    _stop.frame = CGRectMake(bx + bw + gap, by, bw, bh);
}
@end
