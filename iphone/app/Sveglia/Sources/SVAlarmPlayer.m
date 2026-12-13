#import "SVAlarmPlayer.h"
#import "SVAlarm.h"
#import "SVAlarmCenter.h"
#import "SVAlarmVolume.h"
#import "SVAlarmSystemVolume.h"
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>

#define SV_PREVIEW_SECONDS 6.0
#define SV_VOLPREVIEW_SECONDS 5.0
#define SV_FADE_STEP 0.5          // il volume di sistema si aggiorna ogni mezzo secondo

NSString *const SVAlarmPlayerStateChangedNotification = @"SVAlarmPlayerStateChanged";

@interface SVAlarmPlayer () <AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate>
@end

@implementation SVAlarmPlayer {
    AVAudioPlayer *_speechPlayer;     // 1.1 buongiorno
    AVSpeechSynthesizer *_synth;
    BOOL _speaking;
    AVAudioPlayer *_player;
    NSTimer *_previewTimer;
    BOOL _wantAlarm;          // sta suonando una sveglia vera (non l'anteprima)
    NSInteger _alarmIndex;
    SVSystemVolume *_sysVol;
    SVVolumeSession *_vol;
    NSTimer *_fadeTimer;
    NSDate *_fadeStart;
    NSTimeInterval _fadeSeconds;
    BOOL _rampPlayer;         // il volume di sistema non si e' lasciato cambiare: salita con AVAudioPlayer.volume
    BOOL _volPreviewing;
}

+ (SVAlarmPlayer *)shared {
    static SVAlarmPlayer *p; static dispatch_once_t once;
    dispatch_once(&once, ^{ p = [[SVAlarmPlayer alloc] init]; });
    return p;
}

- (instancetype)init {
    if ((self = [super init])) {
        _sysVol = [[SVSystemVolume alloc] init];
        [SVKeepAlive shared].host = self;
        _vol = [[SVVolumeSession alloc] initWithStore:[SVAlarmCenter shared].store backend:_sysVol];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(didEnterBackground:)
            name:UIApplicationDidEnterBackgroundNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(willTerminate:)
            name:UIApplicationWillTerminateNotification object:nil];
    }
    return self;
}

- (BOOL)playing { return _player.playing; }
- (BOOL)volumePreviewing { return _volPreviewing; }
- (NSString *)volumePath { return _sysVol.pathName; }

#pragma mark - volume di sistema (1.0.6)

// salita: il volume di sistema parte dal 15% del livello della sveglia e arriva al livello in "fade" secondi.
// Se il volume di sistema non si lascia cambiare, la stessa salita viene fatta con AVAudioPlayer.volume.
- (void)beginVolumeFade:(NSTimeInterval)fade {
    [_fadeTimer invalidate]; _fadeTimer = nil;
    _fadeSeconds = fade; _fadeStart = [NSDate date];
    _rampPlayer = ![_vol beginWithFade:fade];
    _player.volume = _rampPlayer ? [SVVolumeSession levelForElapsed:0 fade:fade target:1.0f] : 1.0f;
    _fadeTimer = [NSTimer timerWithTimeInterval:SV_FADE_STEP target:self selector:@selector(fadeTick) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_fadeTimer forMode:NSRunLoopCommonModes];
}

- (void)fadeTick {
    NSTimeInterval t = -[_fadeStart timeIntervalSinceNow];
    BOOL done;
    if (_rampPlayer) {
        _player.volume = [SVVolumeSession levelForElapsed:t fade:_fadeSeconds target:1.0f];
        done = t >= _fadeSeconds;
    } else {
        done = [_vol tickAtElapsed:t fade:_fadeSeconds];
        if (!_vol.controlled) { _rampPlayer = YES; }        // ha smesso di funzionare: continua con il player
    }
    if (done) { [_fadeTimer invalidate]; _fadeTimer = nil; }
}

- (void)endVolume {          // ferma la salita e rimette il volume di sistema com'era
    [_fadeTimer invalidate]; _fadeTimer = nil;
    [_vol restore];
}

- (void)restorePendingVolumeAtLaunch { [_vol restorePendingAtLaunch]; }

- (void)didEnterBackground:(NSNotification *)n {
    if (_volPreviewing) { [self stop]; return; }
    // 1.0.7: una sveglia che sta suonando CONTINUA in secondo piano (l'app e' viva grazie all'audio): il volume resta alzato.
    // Se invece il suono non sta girando (app sospesa comunque), si rimette il volume come nella 1.0.6.
    if (_wantAlarm && !_player.playing) [self endVolume];
}

- (void)willTerminate:(NSNotification *)n { [self endVolume]; }

- (BOOL)prepareSession {
    return [[SVKeepAlive shared] enterRingMode];   // Playback senza MixWithOthers: la sveglia e' la voce principale (suona anche col silenzioso)
}

// fade < 0: il volume di sistema non si tocca (anteprima dell'editor); fade >= 0: salita fino al Volume sveglia
- (BOOL)playIndex:(NSInteger)index loops:(NSInteger)loops fade:(NSTimeInterval)fade {
    [_previewTimer invalidate]; _previewTimer = nil;
    [_player stop]; _player = nil;
    if (![self prepareSession]) return NO;
    NSString *file = [SVAlarm soundFile:index];
    NSURL *url = [[NSBundle mainBundle] URLForResource:[file stringByDeletingPathExtension] withExtension:[file pathExtension]];
    if (!url) return NO;
    NSError *e = nil;
    _player = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:&e];
    if (!_player) return NO;
    _player.numberOfLoops = loops;
    _player.volume = 1.0;
    [_player prepareToPlay];
    if (fade < 0) [self endVolume]; else [self beginVolumeFade:fade];
    if (![_player play]) { [self endVolume]; return NO; }
    return YES;
}

- (BOOL)startAlarmSound:(NSInteger)index {
    if (_speaking) [self finishSpeech:NO];      // una sveglia nuova copre il buongiorno
    _wantAlarm = YES; _alarmIndex = index; _volPreviewing = NO;
    return [self playIndex:index loops:-1 fade:SV_FADE_ALARM_SECONDS];
}

- (void)resumeIfNeeded {
    if (!_wantAlarm) return;
    if (!_player.playing) [self playIndex:_alarmIndex loops:-1 fade:SV_FADE_ALARM_SECONDS];
    else if (!_vol.active) [self beginVolumeFade:SV_FADE_ALARM_SECONDS];     // il suono c'e' ancora ma il volume era stato rimesso
}

- (void)preview:(NSInteger)index {
    if (_wantAlarm || _speaking) return;                       // mai coprire una sveglia che suona
    if ([self playIndex:index loops:0 fade:-1]) {
        _previewTimer = [NSTimer scheduledTimerWithTimeInterval:SV_PREVIEW_SECONDS target:self selector:@selector(stop)
                                                       userInfo:nil repeats:NO];
    }
}

- (void)previewVolume:(NSInteger)index {
    if (_wantAlarm || _speaking) return;          // mai durante una sveglia vera (ne' durante il buongiorno)
    if (_volPreviewing) { [self stop]; return; }  // secondo tocco: ferma e rimetti il volume
    if ([self playIndex:index loops:0 fade:SV_FADE_PREVIEW_SECONDS]) {
        _volPreviewing = YES;
        _previewTimer = [NSTimer scheduledTimerWithTimeInterval:SV_VOLPREVIEW_SECONDS target:self selector:@selector(stop)
                                                       userInfo:nil repeats:NO];
    }
}

- (void)stop {
    [_previewTimer invalidate]; _previewTimer = nil;
    _wantAlarm = NO;
    BOOL was = _volPreviewing;
    _volPreviewing = NO;
    [_player stop]; _player = nil;
    [self endVolume];                             // Stop, Posticipa, fine anteprima: il volume torna com'era
    [[SVKeepAlive shared] leaveRingMode];          // torna al mantenimento silenzioso (se serve) o rilascia la sessione
    if (was) [[NSNotificationCenter defaultCenter] postNotificationName:SVAlarmPlayerStateChangedNotification object:self];
}

#pragma mark - SVKeepAliveHost (interruzioni, reset, cambio uscita: decide SVAudioStateMachine in SVKeepAlive)

- (BOOL)keepAliveRingActive { return _wantAlarm; }

- (void)keepAliveResumeRing {
    if (_wantAlarm && !_player.playing) [self playIndex:_alarmIndex loops:-1 fade:SV_FADE_ALARM_SECONDS];
}

- (void)keepAliveMediaServicesReset {
    [_fadeTimer invalidate]; _fadeTimer = nil;
    [_player stop]; _player = nil;                  // dopo il reset il player non vale piu'
    if (_volPreviewing) [self stop];
    if (_speaking) [self finishSpeech:NO];          // 1.1: anche il buongiorno
}
#pragma mark - buongiorno parlato (1.1)

- (BOOL)speaking { return _speaking; }

- (BOOL)beginSpeech {
    if (_wantAlarm || _volPreviewing) return NO;
    if (_speaking) [self finishSpeech:NO];
    if (![self prepareSession]) return NO;       // Playback senza MixWithOthers: si sente anche col silenzioso
    [_fadeTimer invalidate]; _fadeTimer = nil;
    [_vol beginWithFade:0];                      // subito al Volume sveglia (salvato quello di prima)
    _speaking = YES;
    return YES;
}

- (BOOL)playSpeech:(NSData *)audio {
    if (![audio length] || ![self beginSpeech]) return NO;
    NSError *e = nil;
    _speechPlayer = [[AVAudioPlayer alloc] initWithData:audio error:&e];
    _speechPlayer.delegate = self;
    _speechPlayer.volume = 1.0;
    if (!_speechPlayer || ![_speechPlayer play]) { [self finishSpeech:NO]; return NO; }
    return YES;
}

- (BOOL)speakText:(NSString *)text {
    if (![text length] || ![self beginSpeech]) return NO;
    if (!_synth) { _synth = [[AVSpeechSynthesizer alloc] init]; _synth.delegate = self; }
    AVSpeechUtterance *u = [AVSpeechUtterance speechUtteranceWithString:text];
    u.voice = [AVSpeechSynthesisVoice voiceWithLanguage:@"it-IT"];
    u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95f;
    u.preUtteranceDelay = 0.3;
    [_synth speakUtterance:u];
    return YES;
}

- (void)stopSpeech { if (_speaking) [self finishSpeech:NO]; }

- (void)finishSpeech:(BOOL)natural {
    _speaking = NO;
    _speechPlayer.delegate = nil;
    [_speechPlayer stop]; _speechPlayer = nil;
    if (_synth.speaking) [_synth stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    [self endVolume];                             // volume com'era
    [[SVKeepAlive shared] leaveRingMode];          // mantenimento silenzioso (se serve) o sessione rilasciata
    [[NSNotificationCenter defaultCenter] postNotificationName:SVAlarmPlayerStateChangedNotification object:self];
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)p successfully:(BOOL)ok {
    if (p == _speechPlayer) dispatch_async(dispatch_get_main_queue(), ^{ if (self->_speaking && !self->_wantAlarm) [self finishSpeech:YES]; });
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)p error:(NSError *)error {
    if (p == _speechPlayer) dispatch_async(dispatch_get_main_queue(), ^{ if (self->_speaking && !self->_wantAlarm) [self finishSpeech:NO]; });
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)s didFinishSpeechUtterance:(AVSpeechUtterance *)u {
    dispatch_async(dispatch_get_main_queue(), ^{ if (self->_speaking && !self->_speechPlayer && !self->_wantAlarm) [self finishSpeech:YES]; });
}

- (void)speechSynthesizer:(AVSpeechSynthesizer *)s didCancelSpeechUtterance:(AVSpeechUtterance *)u {}
@end
