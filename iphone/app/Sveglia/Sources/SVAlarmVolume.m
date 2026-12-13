#import "SVAlarmVolume.h"
#import "SVAlarmStore.h"
#include <math.h>

@implementation SVVolumeSession
@synthesize active = _active, controlled = _controlled;

+ (float)clamp:(float)v {
    if (v != v) return SV_VOLUME_DEFAULT;     // NaN
    if (v < 0) return 0;
    if (v > 1) return 1;
    return v;
}

// livello al secondo t: dal 15% del finale fino al 100% in "fade" secondi (salita lineare), poi costante
+ (float)levelForElapsed:(NSTimeInterval)t fade:(NSTimeInterval)fade target:(float)target {
    float tg = [self clamp:target];
    if (fade <= 0 || t >= fade) return tg;
    if (t < 0) t = 0;
    float f = SV_FADE_START_FRACTION + (1.0f - SV_FADE_START_FRACTION) * (float)(t / fade);
    return [self clamp:tg * f];
}

- (id)initWithStore:(SVAlarmStore *)store backend:(id<SVVolumeBackend>)backend {
    if ((self = [super init])) { _store = store; _backend = backend; }
    return self;
}

- (BOOL)beginWithFade:(NSTimeInterval)fade {
    if ([_store savedVolume] < 0) {                        // niente in sospeso: salva il volume attuale
        float cur;
        if ([_backend readVolume:&cur]) [_store setSavedVolume:cur];
    }
    float start = [SVVolumeSession levelForElapsed:0 fade:fade target:[_store volume]];
    _controlled = [_backend writeVolume:start];
    _active = _controlled || [_store savedVolume] >= 0;
    if (!_controlled && [_store savedVolume] >= 0) {       // non siamo riusciti a cambiare nulla: niente da rimettere
        [_store setSavedVolume:-1]; _active = NO;
    }
    return _controlled;
}

- (BOOL)tickAtElapsed:(NSTimeInterval)t fade:(NSTimeInterval)fade {
    if (!_active) return YES;
    float target = [_store volume];
    float level = [SVVolumeSession levelForElapsed:t fade:fade target:target];
    _controlled = [_backend writeVolume:level];
    return fade <= 0 || t >= fade;
}

- (void)restore {
    float saved = [_store savedVolume];
    if (saved >= 0) [_backend writeVolume:saved];
    [_store setSavedVolume:-1];
    _active = NO; _controlled = NO;
}

- (void)restorePendingAtLaunch {
    float saved = [_store savedVolume];
    if (saved < 0) return;
    float cur;
    if (![_backend readVolume:&cur] || cur > saved + SV_VOLUME_RESTORE_TOL) [_backend writeVolume:saved];
    [_store setSavedVolume:-1];
    _active = NO; _controlled = NO;
}
@end
