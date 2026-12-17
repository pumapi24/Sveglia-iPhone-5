#import "SVClockViewController.h"
#import "SVBackgroundView.h"
#import "SVMetalButton.h"
#import "SVHubClient.h"
#import "SVSettings.h"
#import "SVSettingsViewController.h"
#import "SVStyle.h"
#import "SVTokenImport.h"
#import "SVPollGate.h"
#import "SVAlarmCenter.h"
#import "SVAlarmPlayer.h"
#import "SVRingView.h"
#import "SVMattino.h"
#import "SVSleepPlayer.h"
#import "SVSleepViewController.h"
#include <notify.h>

@interface SVClockViewController () <SVSettingsDelegate, SVTokenSaver, SVAlarmCenterListener>
@end

@implementation SVClockViewController {
    SVBackgroundView *_bg;
    UILabel *_clock, *_date, *_message, *_hubStatus;
    UIButton *_gear, *_moon;
    SVMetalButton *_btnSpegni, *_btnCamera;
    UIView *_nightVeil;
    NSTimer *_tick;
    NSDateFormatter *_fmtTime, *_fmtDate;
    CGFloat _clockFontSize;
    BOOL _busy, _night, _dimmed, _shownFirstSettings;
    NSDate *_wakeUntil, *_messageUntil, *_nextPoll;
    CGFloat _userBrightness;
    SVPollGate *_gate;
    NSDate *_nextImportCheck;
    NSString *_snapToken, *_snapHub;
    UILabel *_nextAlarm;          // riga "Sveglia: mar 06:30" in alto, tra pallino e ingranaggio
    SVRingView *_ring;            // schermata "sveglia che suona"
    SVRingEvent *_ringEvent;
    NSDate *_nextLabelCheck;
}

#pragma mark - vista

- (void)loadView {
    UIView *v = [[UIView alloc] initWithFrame:[UIScreen mainScreen].bounds];
    v.backgroundColor = [UIColor blackColor];
    self.view = v;

    _bg = [[SVBackgroundView alloc] initWithFrame:v.bounds];
    _bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [v addSubview:_bg];

    _hubStatus = [self label:13 weight:UIFontWeightRegular color:SV_COLOR_DIM];
    _hubStatus.textAlignment = NSTextAlignmentLeft;
    [v addSubview:_hubStatus];

    _gear = [UIButton buttonWithType:UIButtonTypeCustom];
    [_gear setTitle:@"\u2699\uFE0E" forState:UIControlStateNormal];     // ingranaggio (testo, non emoji)
    _gear.titleLabel.font = [UIFont systemFontOfSize:24];
    [_gear setTitleColor:SV_COLOR_DIM forState:UIControlStateNormal];
    [_gear setTitleColor:SV_COLOR_TEXT forState:UIControlStateHighlighted];
    _gear.accessibilityLabel = @"Impostazioni";
    [_gear addTarget:self action:@selector(openSettings) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:_gear];

    _moon = [UIButton buttonWithType:UIButtonTypeCustom];       // 1.1: suoni per dormire
    [_moon setTitle:@"\u263E\uFE0E" forState:UIControlStateNormal];
    _moon.titleLabel.font = [UIFont systemFontOfSize:24];
    [_moon setTitleColor:SV_COLOR_DIM forState:UIControlStateNormal];
    [_moon setTitleColor:SV_COLOR_TEXT forState:UIControlStateHighlighted];
    _moon.accessibilityLabel = @"Suoni per dormire";
    [_moon addTarget:self action:@selector(openSleep) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:_moon];

    _nextAlarm = [self label:13 weight:UIFontWeightRegular color:SV_COLOR_DIM];
    _nextAlarm.textAlignment = NSTextAlignmentRight;
    _nextAlarm.adjustsFontSizeToFitWidth = YES;
    _nextAlarm.minimumScaleFactor = 0.8;
    [v addSubview:_nextAlarm];

    _clock = [self label:60 weight:SV_CLOCK_WEIGHT color:SV_COLOR_TEXT];
    _clock.shadowColor = [UIColor colorWithWhite:0 alpha:0.9];
    _clock.shadowOffset = CGSizeMake(0, 2);
    [v addSubview:_clock];

    _date = [self label:18 weight:SV_DATE_WEIGHT color:SV_RGB(150, 152, 156)];
    _date.shadowColor = [UIColor blackColor];
    _date.shadowOffset = CGSizeMake(0, 1);
    [v addSubview:_date];

    _message = [self label:14 weight:UIFontWeightRegular color:SV_COLOR_TEXT];
    _message.numberOfLines = 0;
    _message.adjustsFontSizeToFitWidth = YES;          // in orizzontale lo spazio e' poco
    _message.minimumScaleFactor = 0.7;
    _message.shadowColor = [UIColor blackColor];
    _message.shadowOffset = CGSizeMake(0, 1);
    [v addSubview:_message];

    _btnSpegni = [[SVMetalButton alloc] initWithTitle:@"Spegni tutto"];
    [_btnSpegni addTarget:self action:@selector(tapSpegni) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:_btnSpegni];
    _btnCamera = [[SVMetalButton alloc] initWithTitle:@"Camera"];
    _btnCamera.subtitle = @"accendi / spegni";
    [_btnCamera addTarget:self action:@selector(tapCamera) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:_btnCamera];

    // velo notturno: sopra a tutto tranne orologio e data; un tocco riaccende
    _nightVeil = [[UIView alloc] initWithFrame:v.bounds];
    _nightVeil.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _nightVeil.backgroundColor = [UIColor blackColor];
    _nightVeil.alpha = 0;
    _nightVeil.hidden = YES;
    [_nightVeil addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(wakeUp)]];
    [v addSubview:_nightVeil];                 // copre tasti, messaggio e ingranaggio
    [v bringSubviewToFront:_clock];            // orologio e data restano sopra il velo
    [v bringSubviewToFront:_date];
    [v bringSubviewToFront:_nextAlarm];        // la riga della sveglia resta leggibile (attenuata) anche di notte

    _fmtTime = [[NSDateFormatter alloc] init];
    _fmtTime.dateFormat = @"HH:mm:ss";
    _fmtDate = [[NSDateFormatter alloc] init];
    _fmtDate.locale = [NSLocale localeWithLocaleIdentifier:@"it_IT"];
    _fmtDate.dateFormat = @"EEEE d MMMM";
    _userBrightness = [UIScreen mainScreen].brightness;
}

- (UILabel *)label:(CGFloat)size weight:(CGFloat)w color:(UIColor *)c {
    UILabel *l = [[UILabel alloc] init];
    l.font = [UIFont systemFontOfSize:size weight:w];
    l.textColor = c;
    l.textAlignment = NSTextAlignmentCenter;
    l.backgroundColor = [UIColor clearColor];
    return l;
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)shouldAutorotate { return YES; }                 // gira tra i due versi orizzontali (muovendo il telefono)
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation { return UIInterfaceOrientationLandscapeLeft; }   // 1.1.2: di partenza, telefono fermo/piatto: tasto Home a SINISTRA = tasti volume IN ALTO

// Gradiente argento per le cifre (colore a motivo alto quanto l'etichetta).
- (UIColor *)silverForHeight:(CGFloat)h {
    if (h < 1) return SV_COLOR_TEXT;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(1, h), YES, 0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[] = {0.95, 0.95, 0.96, 1,  0.78, 0.79, 0.81, 1,  0.62, 0.63, 0.66, 1,  0.84, 0.85, 0.87, 1};
    CGFloat locs[] = {0.15, 0.50, 0.55, 0.88};
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 4);
    CGContextDrawLinearGradient(ctx, g, CGPointZero, CGPointMake(0, h),
                                kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [UIColor colorWithPatternImage:img];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // Solo orizzontale: iPhone 5 = 568 x 320 punti (1136 x 640 pixel).
    CGRect b = self.view.bounds;
    CGFloat W = b.size.width, H = b.size.height, m = SV_MARGIN;

    _hubStatus.frame = CGRectMake(m, 16, W / 2, 20);
    _gear.frame = CGRectMake(W - m - 34, 10, 40, 32);
    _moon.frame = CGRectMake(W - m - 34 - 40, 10, 36, 32);      // 1.1: luna a sinistra dell'ingranaggio
    // prossima sveglia: stessa riga del pallino, tra il centro e la luna (il pallino finisce prima del centro)
    CGFloat nax = W / 2 + 8;
    _nextAlarm.frame = CGRectMake(nax, 16, W - m - 34 - 40 - 6 - nax, 20);

    // due tasti in basso, centrati, larghi al massimo SV_BTN_W_MAX
    CGFloat bh = SV_BTN_H, gap = SV_BTN_GAP;
    CGFloat bw = MIN((W - 2 * m - gap) / 2, SV_BTN_W_MAX);
    CGFloat bx = round((W - 2 * bw - gap) / 2);
    CGFloat by = H - SV_BTN_BOTTOM - bh;
    _btnSpegni.frame = CGRectMake(bx, by, bw, bh);
    _btnCamera.frame = CGRectMake(bx + bw + gap, by, bw, bh);

    // orologio: il piu' grande possibile (92% della larghezza utile, max 34% dell'altezza)
    UIFont *probe = [UIFont monospacedDigitSystemFontOfSize:100 weight:SV_CLOCK_WEIGHT];
    CGFloat w100 = [@"88:88:88" sizeWithAttributes:@{NSFontAttributeName: probe}].width;
    CGFloat fs = floor(100 * (W - 2 * m) * 0.92 / w100);
    fs = MIN(fs, floor(H * 0.34));
    if (fs != _clockFontSize) {
        _clockFontSize = fs;
        _clock.font = [UIFont monospacedDigitSystemFontOfSize:fs weight:SV_CLOCK_WEIGHT];
    }
    CGFloat ch = ceil(fs * 1.18);
    _clock.frame = CGRectMake(m / 2, 30, W - m, ch);
    _clock.textColor = [self silverForHeight:ch];
    _date.frame = CGRectMake(m, CGRectGetMaxY(_clock.frame) - 12, W - 2 * m, 24);

    CGFloat my = CGRectGetMaxY(_date.frame) + 4;
    _message.frame = CGRectMake(m + 4, my, W - 2 * m - 8, MAX(0, by - 8 - my));
    [_bg setNeedsDisplay];
}

#pragma mark - ciclo di vita

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_shownFirstSettings && ![SVSettings token]) {
        _shownFirstSettings = YES;
        [self openSettings];
    }
}

- (void)appDidBecomeActive {
    [self checkTokenImport];
    [[SVAlarmCenter shared] clearDelivered];                       // notifiche gia' arrivate: via dal centro notifiche
    [[SVAlarmCenter shared] refreshAuthState];
    [[SVAlarmCenter shared] alarmsChanged];                        // riprogramma le notifiche a ogni ritorno in primo piano
    [[SVAlarmPlayer shared] resumeIfNeeded];                       // se stava suonando, riparte
    [UIApplication sharedApplication].idleTimerDisabled = YES;     // schermo sempre acceso
    if (!_dimmed) _userBrightness = [UIScreen mainScreen].brightness;
    else [UIScreen mainScreen].brightness = 0.0;          // torno di notte: di nuovo al minimo
    [_tick invalidate];
    _tick = [NSTimer timerWithTimeInterval:0.25 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    _tick.tolerance = 0.05;
    [[NSRunLoop mainRunLoop] addTimer:_tick forMode:NSRunLoopCommonModes];
    _nextPoll = nil;
    [self tick];
}

- (void)appWillResignActive {
    [_tick invalidate];
    _tick = nil;
    [UIApplication sharedApplication].idleTimerDisabled = NO;
    if (_dimmed) [UIScreen mainScreen].brightness = _userBrightness;  // ridai la luminosita' di prima
}

#pragma mark - orologio e notte

- (void)tick {
    NSDate *now = [NSDate date];
    NSString *t = [_fmtTime stringFromDate:now];
    if (![t isEqualToString:_clock.text]) {
        _clock.text = t;
        _date.text = [_fmtDate stringFromDate:now];
    }
    [self checkAlarms:now];
    if (_messageUntil && [now compare:_messageUntil] == NSOrderedDescending && !_busy) {
        _message.text = nil;
        _messageUntil = nil;
    }
    // token messo via SSH mentre l'app e' gia' aperta: lo vedo entro 5 secondi (una sola stat)
    if (!_nextImportCheck || [now compare:_nextImportCheck] == NSOrderedDescending) {
        _nextImportCheck = [now dateByAddingTimeInterval:5];
        if (!self.presentedViewController) [self checkTokenImport];
        [self checkProva];
    }
    BOOL awake = _ring != nil || (_wakeUntil && [now compare:_wakeUntil] == NSOrderedAscending);   // con la sveglia che suona niente notte
    [self applyNight:[SVSettings eNotteAdesso:now] awake:awake];

    if (!_busy && (!_nextPoll || [now compare:_nextPoll] == NSOrderedDescending)) {
        _nextPoll = [now dateByAddingTimeInterval:60];
        [self pollHub];
    }
}

- (void)applyNight:(BOOL)night awake:(BOOL)awake {
    if (night && !_night && !_dimmed) _userBrightness = [UIScreen mainScreen].brightness;  // entro in notte
    _night = night;
    BOOL dim = night && !awake;
    if (dim == _dimmed) return;
    _dimmed = dim;
    if (dim) self->_nightVeil.hidden = NO;
    [UIView animateWithDuration:dim ? 2.0 : 0.3 animations:^{
        self->_nightVeil.alpha = dim ? SV_NIGHT_ALPHA : 0;
        self->_clock.alpha = dim ? 0.55 : 1;
        self->_date.alpha = dim ? 0.35 : 1;
        self->_nextAlarm.alpha = dim ? 0.5 : 1;
    } completion:^(BOOL f) {
        if (!self->_dimmed) self->_nightVeil.hidden = YES;
    }];
    [UIScreen mainScreen].brightness = dim ? 0.0 : _userBrightness;
}

- (void)wakeUp {
    _wakeUntil = [NSDate dateWithTimeIntervalSinceNow:SV_WAKE_SECONDS];
    [self tick];
}

#pragma mark - sveglie

- (void)alarmCenterShouldCheck { _nextLabelCheck = nil; [self checkProva]; [self checkAlarms:[NSDate date]]; }

// 1.1: sveglia di prova messa via SSH (file ch.isan.sveglia.prova): vale anche in secondo piano (battito da 5 s)
- (void)checkProva {
    if (_ring) return;
    NSString *msg = [[SVMattino shared] checkProva];
    if (!msg) return;
    _message.text = msg;
    _message.textColor = SV_COLOR_OK;
    _messageUntil = [NSDate dateWithTimeIntervalSinceNow:60];
    _nextLabelCheck = nil;
}

// tasti Stop / Posticipa della notifica muta (1.0.7): valgono solo se sta suonando qualcosa
- (void)alarmCenterStopRequested { if (_ring) [self ringStop]; }
- (void)alarmCenterSnoozeRequested { if (_ring) [self ringSnooze]; }

- (void)checkAlarms:(NSDate *)now {
    SVAlarmCenter *c = [SVAlarmCenter shared];
    SVRingEvent *e = [c.engine checkAt:now];
    if (e) [self startRing:e];
    NSString *miss = [c.engine takeMissedMessage];
    if (miss) {
        _message.text = miss;
        _message.textColor = SV_COLOR_WARN;
        _messageUntil = [now dateByAddingTimeInterval:120];
        _wakeUntil = [now dateByAddingTimeInterval:SV_WAKE_SECONDS];
    }
    if (!_nextLabelCheck || [now compare:_nextLabelCheck] != NSOrderedAscending) {
        _nextLabelCheck = [now dateByAddingTimeInterval:1];
        NSDate *nf = [c.engine nextFireAfter:now];
        _nextAlarm.text = [SVAlarmTime labelForNext:nf snoozed:c.engine.nextWasSnooze now:now tz:c.engine.timeZone];
    }
}

- (void)startRing:(SVRingEvent *)e {
    _ringEvent = e;
    [[SVMattino shared] ringStarted:e];
    notify_post("ch.isan.sveglia.squillo.inizio");   // 1.1: i tasti volume (SvegliaLuci) tornano normali mentre suona
    [[SVSleepPlayer shared] stopFading:NO];          // 1.1: i suoni per dormire si fermano subito
    [[SVAlarmPlayer shared] stopSpeech];
    if (self.presentedViewController) [self dismissViewControllerAnimated:NO completion:nil];   // impostazioni/elenco/editor via
    [self.view endEditing:YES];
    BOOL started = [[SVAlarmPlayer shared] startAlarmSound:e.sound];   // categoria Playback, ripetizione infinita; anche in secondo piano (keep-alive)
    if (started) [[SVAlarmCenter shared] ringBegan:e.fire];            // la notifica col suono di questa occorrenza e' sostituita (niente doppio suono)
    else [[SVAlarmCenter shared] ringFailed];                           // il suono non parte: la notifica col suono arriva subito
    if (!_ring) {
        _ring = [[SVRingView alloc] initWithFrame:self.view.bounds];
        [_ring.snoozeButton addTarget:self action:@selector(ringSnooze) forControlEvents:UIControlEventTouchUpInside];
        [_ring.stopButton addTarget:self action:@selector(ringStop) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:_ring];
    }
    [_ring showEvent:e];
    [self applyNight:[SVSettings eNotteAdesso:[NSDate date]] awake:YES];   // la luminosita' notturna si toglie subito
}

- (void)endRing {
    [_ring.layer removeAllAnimations];
    [_ring removeFromSuperview];
    _ring = nil; _ringEvent = nil;
    notify_post("ch.isan.sveglia.squillo.fine");
    _wakeUntil = [NSDate dateWithTimeIntervalSinceNow:SV_WAKE_SECONDS];
    _nextLabelCheck = nil;
    [self tick];
}

- (void)ringStop {
    [[SVAlarmPlayer shared] stop];
    [[SVAlarmCenter shared].engine clearSnooze];
    [self endRing];
    [[SVAlarmCenter shared] ringEnded];                            // cancella muta e rete, ripristina le notifiche, rilascia/ripristina l'audio
    [[SVMattino shared] alarmStopped];                             // 1.1: piena luce e buongiorno parlato
}

- (void)ringSnooze {
    SVRingEvent *e = _ringEvent;
    [[SVAlarmPlayer shared] stop];
    if (e) [[SVAlarmCenter shared].engine snooze:e at:[NSDate date]];
    [self endRing];
    [[SVAlarmCenter shared] ringEnded];                           // ripristina le notifiche e programma anche quella di riserva del posticipo
}

#pragma mark - comandi

- (void)setBusy:(BOOL)b on:(SVMetalButton *)btn {
    _busy = b;
    btn.busy = b;
    _btnSpegni.enabled = !b;
    _btnCamera.enabled = !b;
    _gear.enabled = !b;
}

- (void)show:(SVHubResult *)r {
    _message.text = [r testoCompleto];
    _message.textColor = r.esito == SVEsitoOK ? SV_COLOR_OK : r.esito == SVEsitoParziale ? SV_COLOR_WARN : SV_COLOR_ERR;
    _messageUntil = [NSDate dateWithTimeIntervalSinceNow:r.esito == SVEsitoOK ? 30 : 120];
    if (_night) [self wakeUp];      // di notte resta leggibile per un po'
}

- (void)tapSpegni {
    if (_busy) return;
    [self setBusy:YES on:_btnSpegni];
    _message.textColor = SV_COLOR_TEXT;
    _message.text = @"Spengo tutto\u2026\nPu\u00f2 volerci fino a 20 secondi.";
    _messageUntil = nil;
    [[SVHubClient shared] call:@"POST" path:SV_PATH_SPEGNI token:nil hub:nil done:^(SVHubResult *r) {
        [self setBusy:NO on:self->_btnSpegni];
        [self show:r];
        [self updateHubStatus:r];
        if (r.esito != SVEsitoErrore) self->_btnCamera.subtitle = @"accendi / spegni";
    }];
}

- (void)tapCamera {
    if (_busy) return;
    [self setBusy:YES on:_btnCamera];
    _message.textColor = SV_COLOR_TEXT;
    _message.text = @"Camera\u2026";
    _messageUntil = nil;
    [[SVHubClient shared] call:@"POST" path:SV_PATH_SOFFUSA token:nil hub:nil done:^(SVHubResult *r) {   // 16 dic 2026: scambiato con volume + (prima: /camera)
        [self setBusy:NO on:self->_btnCamera];
        [self show:r];
        [self updateHubStatus:r];
        if (r.cameraAccesa >= 0) self->_btnCamera.subtitle = r.cameraAccesa ? @"ora accesa" : @"ora spenta";
    }];
}

- (void)pollHub {
    if (![SVSettings token]) {
        _hubStatus.text = @"\u25CF manca il token";
        _hubStatus.textColor = SV_COLOR_WARN;
        return;
    }
    if (![self gate].shouldPoll) return;      // dopo 401/403: fermo finche' token o indirizzo cambiano
    [[SVHubClient shared] call:@"GET" path:SV_PATH_ORA token:nil hub:nil done:^(SVHubResult *r) {
        [self updateHubStatus:r];
    }];
}

- (SVPollGate *)gate {
    if (!_gate) _gate = [[SVPollGate alloc] init];
    return _gate;
}

- (void)updateHubStatus:(SVHubResult *)r {
    [[self gate] noteStatus:r.httpStatus];
    if ([self gate].bloccatoDa) {
        BOOL t401 = [self gate].bloccatoDa == 401;
        _hubStatus.text = t401 ? @"\u25CF controllo fermo: token sbagliato (401)"
                               : @"\u25CF controllo fermo: accesso negato (403)";
        _hubStatus.textColor = SV_COLOR_ERR;
        if (!_message.text.length || !_busy) {
            [self show:r];
            _message.text = [[r testoCompleto] stringByAppendingString:
                @"\nIl controllo automatico \u00e8 fermo: correggi token o indirizzo nelle impostazioni."];
        }
        return;
    }
    if (r.esito != SVEsitoErrore) {
        _hubStatus.text = @"\u25CF hub collegato";
        _hubStatus.textColor = SV_RGB(110, 160, 110);
    } else {
        _hubStatus.text = [@"\u25CF " stringByAppendingString:[r.titolo lowercaseString]];
        _hubStatus.textColor = SV_COLOR_ERR;
    }
}

#pragma mark - importazione token

- (void)saveImportedToken:(NSString *)token { [SVSettings setToken:token]; }

- (void)checkTokenImport {
    if (![SVTokenImport fileExistsAtPath:SV_TOKEN_IMPORT_PATH]) return;     // controllo economico
    SVImportEsito e = [SVTokenImport importFromPath:SV_TOKEN_IMPORT_PATH saver:self];
    NSString *msg = [SVTokenImport messaggioPerEsito:e];
    if (!msg) return;
    BOOL ok = (e == SVImportOK || e == SVImportOKNonCancellato);
    _message.text = msg;
    _message.textColor = e == SVImportOK ? SV_COLOR_OK : ok ? SV_COLOR_WARN : SV_COLOR_ERR;
    _messageUntil = [NSDate dateWithTimeIntervalSinceNow:ok ? 15 : 120];
    _wakeUntil = [NSDate dateWithTimeIntervalSinceNow:SV_WAKE_SECONDS];
    if (ok) {
        _shownFirstSettings = YES;            // non serve piu' aprire le impostazioni
        [[self gate] credentialsChanged];     // token nuovo: il controllo riparte
        _nextPoll = nil;                      // riprova subito il collegamento col nuovo token
        if ([self.presentedViewController isKindOfClass:[SVSettingsViewController class]])
            [self dismissViewControllerAnimated:YES completion:nil];
    }
}

#pragma mark - suoni per dormire (1.1)

- (void)openSleep {
    if (_busy || _ring || self.presentedViewController) return;
    [self presentViewController:[[SVSleepViewController alloc] init] animated:YES completion:nil];
}

#pragma mark - impostazioni

- (void)openSettings {
    if (_busy || _ring || self.presentedViewController) return;
    SVSettingsViewController *s = [[SVSettingsViewController alloc] init];
    s.delegate = self;
    _snapToken = [SVSettings token];
    _snapHub = [SVSettings hubURL];
    [self presentViewController:s animated:YES completion:nil];
}

- (void)settingsDidClose:(BOOL)saved {
    [self dismissViewControllerAnimated:YES completion:nil];
    if (saved) {
        BOOL tokChanged = !([SVSettings token] == _snapToken || [[SVSettings token] isEqualToString:_snapToken]);
        if (tokChanged || ![[SVSettings hubURL] isEqualToString:_snapHub]) [[self gate] credentialsChanged];
        _nextPoll = nil;
        _wakeUntil = nil;
        [self tick];
    }
}
@end
