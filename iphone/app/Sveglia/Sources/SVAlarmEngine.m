#import "SVAlarmEngine.h"

@implementation SVAlarmEngine
@synthesize timeZone = _tz, nextWasSnooze = _nextWasSnooze;

- (id)initWithStore:(SVAlarmStore *)store timeZone:(NSTimeZone *)tz {
    if ((self = [super init])) { _store = store; _tz = tz; }
    return self;
}

- (void)noteMissedHour:(NSInteger)h minute:(NSInteger)m {
    _missedText = [NSString stringWithFormat:@"Sveglia delle %02ld:%02ld persa", (long)h, (long)m];
}

- (NSString *)takeMissedMessage { NSString *t = _missedText; _missedText = nil; return t; }

- (SVRingEvent *)checkAt:(NSDate *)now {
    SVRingEvent *event = nil;
    double nowT = [now timeIntervalSince1970];

    NSDictionary *sn = [_store snooze];
    if (sn) {
        double fire = [[sn objectForKey:@"fire"] doubleValue];
        if (fire <= nowT) {
            [_store setSnooze:nil];
            if (nowT - fire <= SV_GRACE_SECONDS) {
                event = [[SVRingEvent alloc] init];
                event.hour = [[sn objectForKey:@"h"] integerValue];
                event.minute = [[sn objectForKey:@"m"] integerValue];
                event.sound = [[sn objectForKey:@"snd"] integerValue];
                event.fire = [NSDate dateWithTimeIntervalSince1970:fire];
                event.snoozed = YES;
            } else {
                [self noteMissedHour:[[sn objectForKey:@"h"] integerValue] minute:[[sn objectForKey:@"m"] integerValue]];
            }
        }
    }

    NSArray *alarms = [_store alarms];
    BOOL changed = NO;
    NSUInteger i;
    for (i = 0; i < [alarms count]; i++) {
        SVAlarm *a = [alarms objectAtIndex:i];
        if (!a.enabled) continue;
        if (a.lastRung > nowT + 1 || a.armedAt > nowT + 1) {     // orologio del telefono tornato indietro: si riparte da adesso
            a.lastRung = 0; a.armedAt = nowT; changed = YES;
        }
        double ref = MAX(a.armedAt, a.lastRung);
        if (nowT - ref > 8 * 86400.0) ref = nowT - 8 * 86400.0;  // app ferma da settimane: guardo solo l'ultima settimana
        NSDate *fire = nil;
        NSDate *next = [SVAlarmTime nextFireForAlarm:a after:[NSDate dateWithTimeIntervalSince1970:ref] tz:_tz];
        while (next && [next timeIntervalSince1970] <= nowT) {
            fire = next;
            next = [SVAlarmTime nextFireForAlarm:a after:fire tz:_tz];
        }
        if (!fire) continue;
        double ft = [fire timeIntervalSince1970];
        a.lastRung = ft;
        if ([a isOneTime]) a.enabled = NO;                       // una volta sola: si spegne
        changed = YES;
        if (nowT - ft <= SV_GRACE_SECONDS) {
            // se ce ne sono piu' di una insieme suona la prima (le altre sono comunque segnate come gestite)
            if (!event) {
                event = [[SVRingEvent alloc] init];
                event.hour = a.hour; event.minute = a.minute; event.sound = a.sound;
                event.fire = fire; event.snoozed = NO;
            }
        } else {
            [self noteMissedHour:a.hour minute:a.minute];
        }
    }
    if (changed) [_store saveAlarms:alarms];
    return event;
}

- (NSDate *)nextFireAfter:(NSDate *)now {
    NSDate *best = nil;
    _nextWasSnooze = NO;
    NSArray *alarms = [_store alarms];
    NSUInteger i;
    for (i = 0; i < [alarms count]; i++) {
        NSDate *f = [SVAlarmTime nextFireForAlarm:[alarms objectAtIndex:i] after:now tz:_tz];
        if (f && (!best || [f timeIntervalSinceDate:best] < 0)) best = f;
    }
    NSDictionary *sn = [_store snooze];
    if (sn) {
        NSDate *f = [NSDate dateWithTimeIntervalSince1970:[[sn objectForKey:@"fire"] doubleValue]];
        if ([f timeIntervalSinceDate:now] > 0 && (!best || [f timeIntervalSinceDate:best] < 0)) { best = f; _nextWasSnooze = YES; }
    }
    return best;
}

- (NSDate *)snooze:(SVRingEvent *)e at:(NSDate *)now {
    NSDate *fire = [now dateByAddingTimeInterval:SV_SNOOZE_SECONDS];
    [_store setSnooze:[NSDictionary dictionaryWithObjectsAndKeys:
        [NSNumber numberWithDouble:[fire timeIntervalSince1970]], @"fire",
        [NSNumber numberWithInteger:e.hour], @"h", [NSNumber numberWithInteger:e.minute], @"m",
        [NSNumber numberWithInteger:e.sound], @"snd", nil]];
    return fire;
}

- (void)clearSnooze { [_store setSnooze:nil]; }
@end
