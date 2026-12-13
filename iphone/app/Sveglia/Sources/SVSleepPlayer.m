#import "SVSleepPlayer.h"
#import "SVKeepAlive.h"
#import "SVHubClient.h"
#import "SVSleepSources.h"
#import <AVFoundation/AVFoundation.h>

NSString *const SVSleepStateChangedNotification = @"SVSleepStateChanged";

@implementation SVSleepPlayer {
    AVAudioPlayer *_loop;
    AVPlayer *_radio;
    NSTimer *_tick;
    BOOL _active, _fadingOut;
    NSInteger _source;
    NSDate *_endsAt, *_fadeOutStart;
    NSString *_status;
    NSInteger _stallCount;
}
@synthesize active = _active, source = _source, endsAt = _endsAt, status = _status;

+ (SVSleepPlayer *)shared {
    static SVSleepPlayer *p; static dispatch_once_t once;
    dispatch_once(&once, ^{ p = [[SVSleepPlayer alloc] init]; });
    return p;
}

+ (NSArray *)titles { return [SVSleepSources titles]; }                       // 1.1.3: elenco in SVSleepSources (provato sul box)
+ (NSArray *)files { return [SVSleepSources files]; }
+ (NSArray *)radioPaths { return [SVSleepSources radioPaths]; }
+ (BOOL)isRadio:(NSInteger)i { return [SVSleepSources isRadio:i]; }

// volume del suono quando mancano "remaining" secondi alla fine: 1 fino all'ultimo minuto, poi giu' fino a 0
+ (float)volumeAt:(NSTimeInterval)remaining {
    if (remaining >= SV_SLEEP_FADE) return 1.0f;
    if (remaining <= 0) return 0.0f;
    float f = (float)(remaining / SV_SLEEP_FADE);
    return f * f;                       // discesa morbida (percepita lineare)
}

- (void)setStatus:(NSString *)s {
    _status = s;
    [[NSNotificationCenter defaultCenter] postNotificationName:SVSleepStateChangedNotification object:self];
}

- (NSString *)endText {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.dateFormat = @"HH:mm";
    return [NSString stringWithFormat:@"%@: si spegne alle %@", [SVSleepPlayer titles][_source], [f stringFromDate:_endsAt]];
}

- (BOOL)start:(NSInteger)source minutes:(NSInteger)minutes {
    if (source < 0 || source >= (NSInteger)[[SVSleepPlayer titles] count]) return NO;
    [self stopFading:NO];
    _source = source;
    _endsAt = [NSDate dateWithTimeIntervalSinceNow:MAX(1, minutes) * 60.0];
    _fadingOut = NO; _stallCount = 0;
    [[SVKeepAlive shared] setMediaHold:YES];          // sessione Playback + MixWithOthers attiva anche senza sveglie
    BOOL ok;
    if ([SVSleepPlayer isRadio:source]) {
        NSURL *u = [[SVHubClient shared] urlForPath:[SVSleepPlayer radioPaths][source - 3]];
        if (!u) { [self failed:@"Radio: manca il token del hub"]; return NO; }
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:u options:@{@"AVURLAssetHTTPHeaderFieldsKey": [[SVHubClient shared] authHeaders]}];
        AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
        _radio = [AVPlayer playerWithPlayerItem:item];
        _radio.volume = 1.0f;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(stalled:)
                                                     name:AVPlayerItemPlaybackStalledNotification object:item];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(stalled:)
                                                     name:AVPlayerItemFailedToPlayToEndTimeNotification object:item];
        [_radio play];
        ok = YES;
    } else {
        NSString *path = [SV_SLEEP_DIR stringByAppendingPathComponent:[SVSleepPlayer files][source]];
        NSError *e = nil;
        _loop = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] error:&e];
        _loop.numberOfLoops = -1;
        _loop.volume = 1.0f;
        ok = _loop && [_loop play];
        if (!ok) { [self failed:@"Suono non trovato: reinstalla l'app"]; return NO; }
    }
    _active = YES;
    _tick = [NSTimer timerWithTimeInterval:1.0 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    _tick.tolerance = 0.2;
    [[NSRunLoop mainRunLoop] addTimer:_tick forMode:NSRunLoopCommonModes];
    [self setStatus:[SVSleepPlayer isRadio:source] ? [@"Collego la radio\u2026 " stringByAppendingString:[self endText]] : [self endText]];
    return ok;
}

- (void)failed:(NSString *)why {
    [self stopFading:NO];
    [self setStatus:why];
}

- (void)stalled:(NSNotification *)n {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_radio) return;
        if (++self->_stallCount > 5) { [self failed:@"Radio interrotta"]; return; }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self->_radio play]; });
    });
}

- (void)setVol:(float)v { _loop.volume = v; _radio.volume = v; }

- (void)tick {
    if (!_active) return;
    if (_radio) {
        AVPlayerItem *it = _radio.currentItem;
        if (it.status == AVPlayerItemStatusFailed) { [self failed:@"Radio non raggiungibile (hub o Internet)"]; return; }
        if (it.status == AVPlayerItemStatusReadyToPlay && [_status hasPrefix:@"Collego"]) [self setStatus:[self endText]];
    }
    NSTimeInterval rem;
    if (_fadingOut) rem = 3.0 - [[NSDate date] timeIntervalSinceDate:_fadeOutStart];   // Ferma: sfumatura breve (3 s)
    else rem = [_endsAt timeIntervalSinceNow];
    float v = _fadingOut ? (float)MAX(0, rem / 3.0) : [SVSleepPlayer volumeAt:rem];
    [self setVol:v];
    if (rem <= 0) { [self stopFading:NO]; [self setStatus:@"Spento"]; }
}

- (void)stopFading:(BOOL)fade {
    if (fade && _active && !_fadingOut) {
        _fadingOut = YES; _fadeOutStart = [NSDate date];
        [_tick invalidate];
        _tick = [NSTimer timerWithTimeInterval:0.25 target:self selector:@selector(tick) userInfo:nil repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:_tick forMode:NSRunLoopCommonModes];
        return;
    }
    [_tick invalidate]; _tick = nil;
    [_loop stop]; _loop = nil;
    if (_radio) {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:nil object:_radio.currentItem];
        [_radio pause];
        [_radio replaceCurrentItemWithPlayerItem:nil];    // chiude la connessione verso il hub
        _radio = nil;
    }
    BOOL was = _active;
    _active = NO; _fadingOut = NO;
    [[SVKeepAlive shared] setMediaHold:NO];
    if (was) [self setStatus:@"Spento"];
}
@end
