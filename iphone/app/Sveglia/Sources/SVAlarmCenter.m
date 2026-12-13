#import "SVAlarmCenter.h"
#import "SVAlarmPlan.h"
#import "SVAlarmTime.h"
#import "SVAlarmAudioPolicy.h"
#import "SVKeepAlive.h"
#import "SVMattino.h"
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>

#define SV_CATEGORY   @"sveglia.suona"
#define SV_ACT_STOP   @"sveglia.stop"
#define SV_ACT_SNOOZE @"sveglia.posticipa"

@interface SVAlarmCenter () <UNUserNotificationCenterDelegate>
@end

@implementation SVAlarmCenter {
    SVAlarmStore *_store;
    SVAlarmEngine *_engine;
    NSInteger _authState;
    SVRingGuard *_guard;        // suoneria armata / rete di sicurezza (logica in SVAlarmAudioPolicy.m, provata sul box)
    NSDictionary *_safetyEntry; // voce della rete (suono, testo) dall'ultimo piano
    NSTimer *_beat, *_fireTimer;
}
@synthesize store = _store, engine = _engine, authState = _authState;

+ (SVAlarmCenter *)shared {
    static SVAlarmCenter *c; static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [[SVAlarmCenter alloc] init]; });
    return c;
}

- (instancetype)init {
    if ((self = [super init])) {
        _store = [[SVAlarmStore alloc] initWithStorage:[NSUserDefaults standardUserDefaults]];
        _engine = [[SVAlarmEngine alloc] initWithStore:_store timeZone:[NSTimeZone localTimeZone]];
        _authState = -1;
        _guard = [[SVRingGuard alloc] init];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(zoneChanged) name:NSSystemTimeZoneDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(timeJumped) name:UIApplicationSignificantTimeChangeNotification object:nil];   // ora legale, rete, mezzanotte
        [nc addObserver:self selector:@selector(timeJumped) name:NSSystemClockDidChangeNotification object:nil];              // orologio cambiato a mano
    }
    return self;
}

- (BOOL)ringing { return _guard.ringing; }

- (void)zoneChanged { [NSTimeZone resetSystemTimeZone]; [self alarmsChanged]; }

- (void)start {
    UNUserNotificationCenter *c = [UNUserNotificationCenter currentNotificationCenter];
    c.delegate = self;   // dev'essere impostato al lancio
    UNNotificationAction *stop = [UNNotificationAction actionWithIdentifier:SV_ACT_STOP title:@"Stop" options:UNNotificationActionOptionNone];
    UNNotificationAction *snz = [UNNotificationAction actionWithIdentifier:SV_ACT_SNOOZE title:@"Posticipa 9 min" options:UNNotificationActionOptionNone];
    [c setNotificationCategories:[NSSet setWithObject:[UNNotificationCategory categoryWithIdentifier:SV_CATEGORY actions:@[stop, snz]
                                                                                    intentIdentifiers:@[] options:UNNotificationCategoryOptionNone]]];
    [self refreshAuthState];
    [self alarmsChanged];
    // controllo periodico: gira anche in secondo piano finche' l'app e' viva grazie al keep-alive audio
    _beat = [NSTimer timerWithTimeInterval:SV_BEAT_SECONDS target:self selector:@selector(beat) userInfo:nil repeats:YES];
    _beat.tolerance = 1.0;
    [[NSRunLoop mainRunLoop] addTimer:_beat forMode:NSRunLoopCommonModes];
}

#pragma mark - timer in secondo piano (1.0.7)

// Ripassa tutto: sveglia da controllare, occorrenza da armare, rete da spostare, timer esatto da riarmare.
- (void)beat {
    NSDate *now = [NSDate date];
    [self.listener alarmCenterShouldCheck];
    NSDate *n = [_engine nextFireAfter:now];
    if ([_guard armIfDue:n now:now healthy:[SVKeepAlive shared].healthy]) [self alarmsChanged];   // sostituisce la notifica col suono con muta + rete
    NSDate *push = [_guard pushIfDueAt:now];
    if (push) [self pushSafetyTo:push];
    [_guard expireStaleAt:now];            // doveva suonare e non e' successo: la rete di sicurezza fara' il suo
    [self rearmFireTimer];
    [[SVMattino shared] beat];             // 1.1: risincronizza col hub ogni 10 minuti (o dopo un errore)
}

// Timer esatto: scatta 5 s prima dell'ora (per armare) e all'ora (per far suonare), poi si riarma sulla prossima.
- (void)rearmFireTimer {
    [_fireTimer invalidate]; _fireTimer = nil;
    NSDate *now = [NSDate date];
    NSDate *n = [_engine nextFireAfter:now];
    if (!n) return;
    NSDate *armAt = [n dateByAddingTimeInterval:-SV_ARM_LEAD_SECONDS];
    NSDate *target = [armAt timeIntervalSinceDate:now] > 0.2 ? armAt : n;
    _fireTimer = [NSTimer timerWithTimeInterval:MAX(0.1, [target timeIntervalSinceDate:now]) target:self selector:@selector(fireTimerFired) userInfo:nil repeats:NO];
    _fireTimer.tolerance = 0.05;
    [[NSRunLoop mainRunLoop] addTimer:_fireTimer forMode:NSRunLoopCommonModes];
}

- (void)fireTimerFired { _fireTimer = nil; [self beat]; }

- (void)timeJumped { [self alarmsChanged]; [self beat]; }     // ora/fuso cambiati: ricalcola, riprogramma, ricontrolla

- (void)refreshAuthState {
    [[UNUserNotificationCenter currentNotificationCenter] getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *s) {
        NSInteger st = s.authorizationStatus == UNAuthorizationStatusAuthorized ? 1
                     : s.authorizationStatus == UNAuthorizationStatusDenied ? 0 : -1;
        dispatch_async(dispatch_get_main_queue(), ^{ self->_authState = st; });
    }];
}

- (void)requestAuthorizationIfNeeded {
    if ([_store authAsked]) return;
    [_store setAuthAsked:YES];
    [[UNUserNotificationCenter currentNotificationCenter]
        requestAuthorizationWithOptions:(UNAuthorizationOptionAlert | UNAuthorizationOptionSound)
        completionHandler:^(BOOL granted, NSError *error) { [self refreshAuthState]; }];
}

// Riprogramma TUTTO: cancella le notifiche in attesa e ne crea di nuove dall'elenco calcolato da SVAlarmPlan.
// Se un'occorrenza e' "armata" (l'app suonera' da sola), per quella la notifica col suono e' sostituita da muta + rete.
// Aggiorna anche il keep-alive audio: acceso solo se c'e' almeno una sveglia accesa o un posticipo.
- (void)alarmsChanged {
    NSDate *now = [NSDate date];
    [[SVKeepAlive shared] setWanted:[SVAlarmAudioPolicy keepAliveWantedForAlarms:[_store alarms] snooze:[_store snooze] now:now]];
    [[SVMattino shared] planChanged];   // 1.1: le prossime suonerie al hub (alba con le luci, buongiorno)
    if (_guard.ringing) return;      // sta suonando: il piano e' quello fatto all'armamento; si ricostruisce tutto a fine suoneria (ringEnded)
    [self rebuildPlan];
    [self rearmFireTimer];
}

- (void)rebuildPlan {
    NSDate *now = [NSDate date];
    NSTimeZone *tz = _engine.timeZone;
    NSArray *plan = [SVAlarmPlan planForAlarms:[_store alarms] snooze:[_store snooze] now:now tz:tz armed:_guard.armed safety:_guard.safety];
    UNUserNotificationCenter *c = [UNUserNotificationCenter currentNotificationCenter];
    [c removeAllPendingNotificationRequests];
    _safetyEntry = nil;
    for (NSDictionary *p in plan) {
        if ([[p objectForKey:SVP_ID] isEqualToString:SVP_ID_SAFETY]) _safetyEntry = p;
        [c addNotificationRequest:[self requestForEntry:p now:now tz:tz] withCompletionHandler:nil];
    }
}

- (UNNotificationRequest *)requestForEntry:(NSDictionary *)p now:(NSDate *)now tz:(NSTimeZone *)tz {
    UNMutableNotificationContent *content = [[UNMutableNotificationContent alloc] init];
    content.title = @"Sveglia";
    content.body = [p objectForKey:SVP_BODY];
    if ([[p objectForKey:SVP_SILENT] boolValue]) {
        content.sound = nil;                            // muta: solo banner; suona gia' l'app
        content.categoryIdentifier = SV_CATEGORY;       // tasti Stop / Posticipa 9 min (tenendo premuto o scorrendo)
    } else {
        content.sound = [UNNotificationSound soundNamed:[p objectForKey:SVP_SOUND]];   // lo stesso file dell'app (max 30 s)
    }
    content.userInfo = [NSDictionary dictionaryWithObject:@"alarm" forKey:@"sveglia"];
    UNNotificationTrigger *trigger;
    if ([[p objectForKey:SVP_SNOOZE] boolValue]) {
        NSTimeInterval dt = [[p objectForKey:SVP_FIRE] timeIntervalSinceDate:now];
        trigger = [UNTimeIntervalNotificationTrigger triggerWithTimeInterval:MAX(1.0, dt) repeats:NO];
    } else {
        NSCalendar *greg = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
        greg.timeZone = tz;
        NSDateComponents *dc = [[NSDateComponents alloc] init];
        dc.calendar = greg; dc.timeZone = tz;
        dc.hour = [[p objectForKey:SVP_HOUR] integerValue];
        dc.minute = [[p objectForKey:SVP_MINUTE] integerValue];
        BOOL rep = [[p objectForKey:SVP_REPEATS] boolValue];
        if (rep) {
            dc.weekday = [[p objectForKey:SVP_WEEKDAY] integerValue];
        } else {
            dc.year = [[p objectForKey:SVP_YEAR] integerValue];
            dc.month = [[p objectForKey:SVP_MONTH] integerValue];
            dc.day = [[p objectForKey:SVP_DAY] integerValue];
        }
        trigger = [UNCalendarNotificationTrigger triggerWithDateMatchingComponents:dc repeats:rep];
    }
    return [UNNotificationRequest requestWithIdentifier:[p objectForKey:SVP_ID] content:content trigger:trigger];
}

#pragma mark - suoneria in-process: niente doppio suono, niente silenzio (1.0.7)
//
// Scelta: a SV_ARM_LEAD_SECONDS dall'ora, se il keep-alive e' sano, l'occorrenza viene "armata": la notifica COL SUONO di
// quell'occorrenza non viene semplicemente cancellata ma SOSTITUITA da (1) una notifica muta alla stessa ora, con i tasti
// Stop/Posticipa, e (2) una rete di sicurezza col suono a ora+60 s. Mentre la sveglia suona davvero la rete viene spostata
// in avanti ogni 20 s; a Stop/Posticipa viene cancellata. Quindi: se l'app e' viva suona solo l'app; se muore in quella
// finestra la notifica col suono arriva comunque entro ~60 s; se il suono non parte (ringFailed) arriva dopo ~3 s.
// Se l'app e' stata sospesa/uccisa PRIMA dell'armamento non c'e' nessuna sostituzione: la notifica col suono suona a ora.

- (void)pushSafetyTo:(NSDate *)when {
    if (!_safetyEntry) return;
    NSMutableDictionary *e = [NSMutableDictionary dictionaryWithDictionary:_safetyEntry];
    [e setObject:when forKey:SVP_FIRE];
    _safetyEntry = e;
    UNUserNotificationCenter *c = [UNUserNotificationCenter currentNotificationCenter];
    [c removePendingNotificationRequestsWithIdentifiers:@[SVP_ID_SAFETY]];
    [c addNotificationRequest:[self requestForEntry:e now:[NSDate date] tz:_engine.timeZone] withCompletionHandler:nil];
}

- (void)ringBegan:(NSDate *)fire {
    BOOL late = [_guard beganFire:fire now:[NSDate date]];
    if (late) [self rebuildPlan];                    // partita senza armamento (tardi): sostituisce cio' che e' ancora in attesa
    [self pushSafetyTo:_guard.safety];
}

- (void)ringFailed {
    // il suono non e' partito: la notifica col suono deve arrivare, subito (la rete si sposta a ora + 3 s e non si tocca piu')
    NSDate *when = [_guard failedAt:[NSDate date]];
    if (_safetyEntry) [self pushSafetyTo:when];
}

- (void)ringEnded {
    [_guard reset]; _safetyEntry = nil;
    [self clearDelivered];                       // via il banner muto
    [self alarmsChanged];                        // ripristina le ripetizioni settimanali, il posticipo, e cancella muta e rete
}

- (void)clearDelivered { [[UNUserNotificationCenter currentNotificationCenter] removeAllDeliveredNotifications]; }

#pragma mark - UNUserNotificationCenterDelegate

// App in primo piano: NIENTE banner e NIENTE suono della notifica (suona gia' l'app): nessun doppio squillo.
- (void)userNotificationCenter:(UNUserNotificationCenter *)center willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completionHandler {
    completionHandler(UNNotificationPresentationOptionNone);
    dispatch_async(dispatch_get_main_queue(), ^{ [self.listener alarmCenterShouldCheck]; });
}

// L'utente ha toccato la notifica: l'app si apre e il controllo normale (entro 5 minuti dall'ora) la fa suonare.
- (void)userNotificationCenter:(UNUserNotificationCenter *)center didReceiveNotificationResponse:(UNNotificationResponse *)response
         withCompletionHandler:(void (^)())completionHandler {
    NSString *act = response.actionIdentifier;
    completionHandler();
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([act isEqualToString:SV_ACT_STOP]) [self.listener alarmCenterStopRequested];
        else if ([act isEqualToString:SV_ACT_SNOOZE]) [self.listener alarmCenterSnoozeRequested];
        else [self.listener alarmCenterShouldCheck];
    });
}
@end
