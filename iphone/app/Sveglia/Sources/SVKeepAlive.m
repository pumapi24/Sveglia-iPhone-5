#import "SVKeepAlive.h"
#import "SVAlarmAudioPolicy.h"
#import <AVFoundation/AVFoundation.h>

@implementation SVKeepAlive {
    AVAudioPlayer *_player;
    SVAudioStateMachine *_sm;
    BOOL _wanted, _inRing, _resuming;
    BOOL _alarmWanted, _mediaHold;      // 1.1: _wanted = _alarmWanted || _mediaHold
}
@synthesize wanted = _wanted;

+ (SVKeepAlive *)shared {
    static SVKeepAlive *k; static dispatch_once_t once;
    dispatch_once(&once, ^{ k = [[SVKeepAlive alloc] init]; });
    return k;
}

- (instancetype)init {
    if ((self = [super init])) {
        _sm = [[SVAudioStateMachine alloc] init];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(interruption:) name:AVAudioSessionInterruptionNotification object:nil];
        [nc addObserver:self selector:@selector(mediaReset:) name:AVAudioSessionMediaServicesWereResetNotification object:nil];
        [nc addObserver:self selector:@selector(routeChange:) name:AVAudioSessionRouteChangeNotification object:nil];
    }
    return self;
}

- (BOOL)healthy { return _wanted && _player.playing && !_sm.interrupted; }

#pragma mark - sessione

- (BOOL)activateMixing:(BOOL)mix {
    AVAudioSession *s = [AVAudioSession sharedInstance];
    NSError *e = nil;
    AVAudioSessionCategoryOptions o = mix ? AVAudioSessionCategoryOptionMixWithOthers : 0;
    if (![s.category isEqualToString:AVAudioSessionCategoryPlayback] || s.categoryOptions != o) {   // niente setCategory inutili (scatenano cambi di uscita)
        if (![s setCategory:AVAudioSessionCategoryPlayback withOptions:o error:&e]) return NO;
    }
    return [s setActive:YES error:&e];
}

- (BOOL)startLoop {
    if (_player.playing) return YES;
    if (!_player) {
        NSURL *url = [[NSBundle mainBundle] URLForResource:@"sveglia_silenzio" withExtension:@"wav"];
        if (!url) return NO;
        NSError *e = nil;
        _player = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:&e];
        if (!_player) return NO;
        _player.numberOfLoops = -1;       // per sempre
        _player.volume = 1.0;             // il file e' gia' praticamente muto (+-1 LSB); a volume 0 iOS potrebbe non contarlo come riproduzione
        [_player prepareToPlay];
    }
    return [_player play];
}

- (void)release_ {              // niente piu' da tenere vivo: ferma il loop e rilascia la sessione
    [_player stop]; _player = nil;
    [[AVAudioSession sharedInstance] setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
}

#pragma mark - API

- (void)setWanted:(BOOL)wanted { _alarmWanted = wanted; [self apply]; }
- (void)setMediaHold:(BOOL)hold { _mediaHold = hold; [self apply]; }

- (void)apply {
    BOOL wanted = _alarmWanted || _mediaHold;
    _wanted = wanted;
    _sm.wantKeepAlive = wanted;
    if (wanted) {
        if (!_inRing) [self resume];
    } else {
        if (_inRing) return;          // sta suonando: a fine suoneria leaveRingMode rilascia la sessione
        [self release_];
    }
}

- (void)resume {
    if (!_wanted || _inRing || _resuming) return;
    _resuming = YES;
    if ([self activateMixing:YES]) [self startLoop];
    _resuming = NO;
}

- (BOOL)enterRingMode {
    _inRing = YES;
    return [self activateMixing:NO];
}

- (void)leaveRingMode {
    _inRing = NO;
    if (_wanted) { [self resume]; } else { [self release_]; }
}

#pragma mark - interruzioni, reset, cambio uscita

- (void)perform:(NSUInteger)act {
    if (act & SVAudioActRebuild) {
        _player = nil;                                                   // dopo il reset i player non valgono piu'
        [self.host keepAliveMediaServicesReset];
    }
    if (act & SVAudioActResumeRing) [self.host keepAliveResumeRing];
    if (act & SVAudioActResumeKeepAlive) {
        if (_inRing) { if (!_player.playing) [self startLoop]; }       // durante la suoneria basta il loop; la sessione e' gia' non-mix
        else [self resume];
    }
}

- (void)syncRinging { _sm.ringing = [self.host keepAliveRingActive]; _sm.wantKeepAlive = _wanted; }

- (void)interruption:(NSNotification *)n {
    NSUInteger type = [[n.userInfo objectForKey:AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
    [self syncRinging];
    if (type == AVAudioSessionInterruptionTypeBegan) { [_sm interruptionBegan]; return; }
    [self perform:[_sm interruptionEnded]];
}

- (void)mediaReset:(NSNotification *)n {
    [self syncRinging];
    [self perform:[_sm mediaServicesReset]];
}

- (void)routeChange:(NSNotification *)n {
    NSUInteger reason = [[n.userInfo objectForKey:AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue];
    [self syncRinging];
    NSUInteger act = [_sm routeChangeWithReason:reason];
    if (act) [self perform:act];
}
@end
