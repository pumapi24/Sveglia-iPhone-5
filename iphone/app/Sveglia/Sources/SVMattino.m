#import "SVMattino.h"
#import "SVAlarmCenter.h"
#import "SVAlarmPlayer.h"
#import "SVHubClient.h"
#import "SVSettings.h"

#define SV_SYNC_EVERY   600.0
#define SV_SYNC_RETRY    60.0
#define SV_MAX_FIRES       8

@implementation SVMattino {
    NSString *_lastSig;
    NSDate *_lastOK, *_nextTry;
    BOOL _inFlight, _pending;
    double _provaFire;
    NSInteger _provaAlba;
    NSString *_info;
    NSInteger _ringH, _ringM;      // ora della sveglia che sta suonando / e' appena suonata (-1 = ignota)
}
@synthesize lastSyncInfo = _info;

- (instancetype)init {
    if ((self = [super init])) { _ringH = -1; _ringM = 0; }
    return self;
}

+ (SVMattino *)shared {
    static SVMattino *m; static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [[SVMattino alloc] init]; });
    return m;
}

+ (NSArray *)firesForEngineNow:(NSDate *)now max:(NSUInteger)max {
    SVAlarmEngine *eng = [SVAlarmCenter shared].engine;
    NSMutableArray *out = [NSMutableArray array];
    NSDate *t = now;
    NSTimeInterval horizon = 7 * 86400.0;
    while ([out count] < max) {
        NSDate *f = [eng nextFireAfter:t];
        if (!f || [f timeIntervalSinceDate:now] > horizon) break;
        [out addObject:f];
        t = [f dateByAddingTimeInterval:1];
    }
    return out;
}

- (NSDictionary *)body {
    NSArray *fires = [SVMattino firesForEngineNow:[NSDate date] max:SV_MAX_FIRES];
    NSMutableArray *sv = [NSMutableArray array];
    for (NSDate *f in fires) {
        double t = floor([f timeIntervalSince1970]);
        NSMutableDictionary *it = [NSMutableDictionary dictionaryWithObject:@(t) forKey:@"t"];
        if (_provaFire > 0 && fabs(t - floor(_provaFire)) < 1.5) [it setObject:@(_provaAlba) forKey:@"alba"];
        NSDictionary *sn = [[SVAlarmCenter shared].store snooze];        // Posticipo: il hub dice l'ora ORIGINALE della sveglia
        if (sn && fabs([[sn objectForKey:@"fire"] doubleValue] - t) < 1.5) {
            [it setObject:@([[sn objectForKey:@"h"] integerValue]) forKey:@"h"];
            [it setObject:@([[sn objectForKey:@"m"] integerValue]) forKey:@"m"];
        }
        [sv addObject:[it count] > 1 ? (id)it : (id)@(t)];
    }
    return @{@"sveglie": sv, @"alba_min": @([SVSettings albaMinuti]), @"buongiorno": @([SVSettings buongiorno])};
}

- (void)planChanged {
    if (_pending) return;
    _pending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_pending = NO;
        [self syncForce:YES];
    });
}

- (void)beat {
    if (_provaFire > 0 && [[NSDate date] timeIntervalSince1970] > _provaFire + 3600) _provaFire = 0;
    [self syncForce:NO];
}

- (void)syncForce:(BOOL)force {
    if (_inFlight || ![SVSettings token]) return;
    NSDate *now = [NSDate date];
    NSDictionary *b = [self body];
    NSData *d = [NSJSONSerialization dataWithJSONObject:b options:0 error:nil];
    NSString *sig = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    BOOL changed = ![sig isEqualToString:_lastSig];
    BOOL stale = !_lastOK || [now timeIntervalSinceDate:_lastOK] >= SV_SYNC_EVERY;
    if (!force && !changed && !stale) return;
    if (!force && _nextTry && [now compare:_nextTry] == NSOrderedAscending) return;
    _inFlight = YES;
    [[SVHubClient shared] send:@"POST" path:@"/sveglie" json:b timeout:15 done:^(NSInteger status, id obj, NSData *data) {
        self->_inFlight = NO;
        if (status == 200) {
            self->_lastSig = sig; self->_lastOK = [NSDate date]; self->_nextTry = nil;
            self->_info = [NSString stringWithFormat:@"alba: %lu sveglie mandate al hub", (unsigned long)[b[@"sveglie"] count]];
        } else {
            self->_nextTry = [NSDate dateWithTimeIntervalSinceNow:SV_SYNC_RETRY];
            self->_info = [NSString stringWithFormat:@"alba: hub ha risposto %ld", (long)status];
        }
    }];
}

#pragma mark - Stop e buongiorno

- (void)ringStarted:(SVRingEvent *)e {
    _ringH = e.hour; _ringM = e.minute;
}

// Ripiego (hub non raggiungibile o buongiorno non pronto): stessa frase del hub, senza giorno e meteo.
- (NSString *)oraLocale {
    NSString *quando = @"";
    if (_ringH >= 0) {
        NSString *b = _ringH == 0 ? @"di mezzanotte" : _ringH == 12 ? @"di mezzogiorno" : _ringH == 1 ? @"dell'una" :
                      [NSString stringWithFormat:@"delle %ld", (long)_ringH];
        if (_ringM) b = [b stringByAppendingFormat:@" e %ld", (long)_ringM];
        quando = [NSString stringWithFormat:@" %@", b];
    }
    return [NSString stringWithFormat:@"Buongiorno [NOME]. La sveglia%@ è appena suonata. E ricordati di dare un'occhiata ai tuoi appuntamenti di oggi. Buona giornata!", quando];
}

- (void)alarmStopped {
    [[SVHubClient shared] send:@"POST" path:@"/sveglia/stop" json:nil timeout:10 done:nil];
    if (![SVSettings buongiorno]) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[SVHubClient shared] send:@"GET" path:@"/buongiorno" json:nil timeout:25 done:^(NSInteger status, id obj, NSData *data) {
            NSString *testo = [obj isKindOfClass:[NSDictionary class]] ? [obj objectForKey:@"testo"] : nil;
            if (![testo isKindOfClass:[NSString class]]) testo = nil;
            BOOL audio = [obj isKindOfClass:[NSDictionary class]] && [[obj objectForKey:@"audio"] boolValue];
            if (status == 200 && audio) {
                [[SVHubClient shared] send:@"GET" path:@"/buongiorno.wav" json:nil timeout:25 done:^(NSInteger st2, id o2, NSData *wav) {
                    if (st2 == 200 && [wav length] > 44 && [[SVAlarmPlayer shared] playSpeech:wav]) return;
                    [[SVAlarmPlayer shared] speakText:testo ?: [self oraLocale]];
                }];
            } else {
                [[SVAlarmPlayer shared] speakText:(status == 200 && testo) ? testo : [self oraLocale]];
            }
        }];
    });
}

#pragma mark - sveglia di prova

// File di una riga, per esempio "tra=3 alba=2": suona tra 3 minuti, luce che sale in 2 minuti.
// Usa il meccanismo del Posticipa (stesso percorso, stesse notifiche di riserva). File letto e cancellato.
- (NSString *)checkProva {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *a = [fm attributesOfItemAtPath:SV_PROVA_PATH error:nil];
    if (!a) return nil;
    NSString *txt = nil;
    if ([[a fileType] isEqualToString:NSFileTypeRegular] && [a fileSize] <= 64)
        txt = [NSString stringWithContentsOfFile:SV_PROVA_PATH encoding:NSUTF8StringEncoding error:nil];
    [fm removeItemAtPath:SV_PROVA_PATH error:nil];
    if (!txt) return @"Prova: file non valido";
    NSInteger tra = 3, alba = 2;
    for (NSString *w in [txt componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
        if ([w hasPrefix:@"tra="]) tra = [[w substringFromIndex:4] integerValue];
        if ([w hasPrefix:@"alba="]) alba = [[w substringFromIndex:5] integerValue];
    }
    tra = MAX(2, MIN(60, tra)); alba = MAX(0, MIN(tra, alba));
    SVAlarmCenter *c = [SVAlarmCenter shared];
    if (c.ringing) return @"Prova: sta gia' suonando";
    NSDate *fire = [NSDate dateWithTimeIntervalSinceNow:tra * 60];
    fire = [NSDate dateWithTimeIntervalSince1970:floor([fire timeIntervalSince1970])];
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDateComponents *dc = [cal components:NSCalendarUnitHour | NSCalendarUnitMinute fromDate:fire];
    [c.store setSnooze:@{@"fire": @([fire timeIntervalSince1970]), @"h": @(dc.hour), @"m": @(dc.minute), @"snd": @0}];
    _provaFire = [fire timeIntervalSince1970];
    _provaAlba = alba;
    [c alarmsChanged];                 // notifiche di riserva, keep-alive, sincronizzazione col hub
    return [NSString stringWithFormat:@"Sveglia di prova alle %02ld:%02ld (alba %ld min)", (long)dc.hour, (long)dc.minute, (long)alba];
}
@end
