#import "SVAlarmPlan.h"
#import "SVAlarmTime.h"

static NSInteger SVPlanCompare(id x, id y, void *ctx) {
    id a = [x objectForKey:SVP_FIRE], b = [y objectForKey:SVP_FIRE];
    if (![a isKindOfClass:[NSDate class]]) return NSOrderedDescending;
    if (![b isKindOfClass:[NSDate class]]) return NSOrderedAscending;
    return [a compare:b];
}

static BOOL SVSameInstant(NSDate *a, NSDate *b) { return a && b && fabs([a timeIntervalSinceDate:b]) < 1.0; }

// voce a data completa (non ripetuta), oppure a intervallo (posticipo / rete / muta di un posticipo)
static NSDictionary *SVEntryAt(NSString *ident, NSDate *f, NSTimeZone *tz, NSString *sound, NSString *body, BOOL silent, BOOL interval) {
    NSInteger y, mo, d, sod = [SVAlarmTime secondOfDayForDate:f tz:tz];
    [SVAlarmTime civilFromDayNumber:[SVAlarmTime dayNumberForDate:f tz:tz] year:&y month:&mo day:&d];
    return [NSDictionary dictionaryWithObjectsAndKeys:
        ident, SVP_ID, [NSNumber numberWithBool:NO], SVP_REPEATS,
        [NSNumber numberWithInteger:y], SVP_YEAR, [NSNumber numberWithInteger:mo], SVP_MONTH, [NSNumber numberWithInteger:d], SVP_DAY,
        [NSNumber numberWithInteger:sod / 3600], SVP_HOUR, [NSNumber numberWithInteger:(sod % 3600) / 60], SVP_MINUTE,
        f, SVP_FIRE, sound, SVP_SOUND, body, SVP_BODY,
        [NSNumber numberWithBool:interval], SVP_SNOOZE, [NSNumber numberWithBool:silent], SVP_SILENT, nil];
}

@implementation SVAlarmPlan

+ (NSArray *)planForAlarms:(NSArray *)alarms snooze:(NSDictionary *)snooze now:(NSDate *)now tz:(NSTimeZone *)tz {
    return [self planForAlarms:alarms snooze:snooze now:now tz:tz armed:nil safety:nil];
}

+ (NSArray *)planForAlarms:(NSArray *)alarms snooze:(NSDictionary *)snooze now:(NSDate *)now tz:(NSTimeZone *)tz
                     armed:(NSDate *)armed safety:(NSDate *)safety {
    NSMutableArray *out = [NSMutableArray array];
    NSString *safeSound = nil, *safeBody = nil;       // suono e testo della rete (della prima voce armata)
    NSUInteger i;
    NSInteger w;
    for (i = 0; i < [alarms count] && i < SV_ALARM_MAX; i++) {
        SVAlarm *a = [alarms objectAtIndex:i];
        if (!a.enabled) continue;
        NSString *sound = [SVAlarm soundFile:a.sound];
        NSString *body = [@"Sveglia " stringByAppendingString:[a timeString]];
        if ([a isOneTime]) {
            NSDate *f = [SVAlarmTime nextFireForAlarm:a after:now tz:tz];
            if (armed) {                                  // l'occorrenza armata e' proprio questa?
                NSDate *fa = [SVAlarmTime nextFireForAlarm:a after:[armed dateByAddingTimeInterval:-1] tz:tz];
                if (SVSameInstant(fa, armed)) {
                    if ([armed timeIntervalSinceDate:now] > 1) [out addObject:SVEntryAt([NSString stringWithFormat:@"sveglia.%lu.muta", (unsigned long)i], armed, tz, sound, [body stringByAppendingString:@": tocca per fermarla"], YES, NO)];
                    if (!safeSound) { safeSound = sound; safeBody = body; }
                    continue;
                }
            }
            if (!f) continue;
            NSInteger y, mo, d, sod = [SVAlarmTime secondOfDayForDate:f tz:tz];
            [SVAlarmTime civilFromDayNumber:[SVAlarmTime dayNumberForDate:f tz:tz] year:&y month:&mo day:&d];
            [out addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                [NSString stringWithFormat:@"sveglia.%lu.una", (unsigned long)i], SVP_ID,
                [NSNumber numberWithBool:NO], SVP_REPEATS,
                [NSNumber numberWithInteger:y], SVP_YEAR, [NSNumber numberWithInteger:mo], SVP_MONTH,
                [NSNumber numberWithInteger:d], SVP_DAY,
                [NSNumber numberWithInteger:sod / 3600], SVP_HOUR, [NSNumber numberWithInteger:(sod % 3600) / 60], SVP_MINUTE,
                f, SVP_FIRE, sound, SVP_SOUND, body, SVP_BODY, [NSNumber numberWithBool:NO], SVP_SNOOZE, nil]];
            continue;
        }
        BOOL silentDone = NO;
        for (w = 0; w < 7; w++) {
            if (!(a.days & (1 << w))) continue;
            NSInteger greg = ((w + 1) % 7) + 1;       // lun = 2 ... sab = 7, dom = 1
            // prossima volta di quel giorno (per l'ordinamento e per i test)
            SVAlarm *one = [a clone];
            one.days = (1 << w); one.enabled = YES;
            NSDate *f = [SVAlarmTime nextFireForAlarm:one after:now tz:tz];
            if (armed) {
                NSDate *fa = [SVAlarmTime nextFireForAlarm:one after:[armed dateByAddingTimeInterval:-1] tz:tz];
                if (SVSameInstant(fa, armed)) {           // questo giorno e' quello armato: niente ripetizione, notifica muta + settimana dopo
                    if ([armed timeIntervalSinceDate:now] > 1 && !silentDone)
                        [out addObject:SVEntryAt([NSString stringWithFormat:@"sveglia.%lu.muta", (unsigned long)i], armed, tz, sound, [body stringByAppendingString:@": tocca per fermarla"], YES, NO)];
                    silentDone = YES;
                    NSDate *next = [SVAlarmTime instantForDay:[SVAlarmTime dayNumberForDate:armed tz:tz] + 7 hour:a.hour minute:a.minute tz:tz];
                    [out addObject:SVEntryAt([NSString stringWithFormat:@"sveglia.%lu.g%ld.sett", (unsigned long)i, (long)greg], next, tz, sound, body, NO, NO)];
                    if (!safeSound) { safeSound = sound; safeBody = body; }
                    continue;
                }
            }
            [out addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                [NSString stringWithFormat:@"sveglia.%lu.g%ld", (unsigned long)i, (long)greg], SVP_ID,
                [NSNumber numberWithBool:YES], SVP_REPEATS, [NSNumber numberWithInteger:greg], SVP_WEEKDAY,
                [NSNumber numberWithInteger:a.hour], SVP_HOUR, [NSNumber numberWithInteger:a.minute], SVP_MINUTE,
                (f ? (id)f : (id)[NSNull null]), SVP_FIRE, sound, SVP_SOUND, body, SVP_BODY,
                [NSNumber numberWithBool:NO], SVP_SNOOZE, nil]];
        }
    }
    if (snooze) {
        NSDate *f = [NSDate dateWithTimeIntervalSince1970:[[snooze objectForKey:@"fire"] doubleValue]];
        NSInteger h = [[snooze objectForKey:@"h"] integerValue], m = [[snooze objectForKey:@"m"] integerValue];
        if (armed && SVSameInstant(f, armed)) {           // il posticipo e' la suoneria armata
            NSString *ss = [SVAlarm soundFile:[[snooze objectForKey:@"snd"] integerValue]];
            NSString *sb = [NSString stringWithFormat:@"Sveglia %02ld:%02ld (posticipata)", (long)h, (long)m];
            if ([f timeIntervalSinceDate:now] > 1) [out addObject:SVEntryAt(@"sveglia.posticipo.muta", f, tz, ss, [sb stringByAppendingString:@": tocca per fermarla"], YES, YES)];
            if (!safeSound) { safeSound = ss; safeBody = sb; }
        } else if ([f timeIntervalSinceDate:now] > 1) {
            [out addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                @"sveglia.posticipo", SVP_ID, [NSNumber numberWithBool:NO], SVP_REPEATS, f, SVP_FIRE,
                [NSNumber numberWithInteger:[SVAlarmTime secondOfDayForDate:f tz:tz] / 3600], SVP_HOUR,
                [NSNumber numberWithInteger:([SVAlarmTime secondOfDayForDate:f tz:tz] % 3600) / 60], SVP_MINUTE,
                [SVAlarm soundFile:[[snooze objectForKey:@"snd"] integerValue]], SVP_SOUND,
                [NSString stringWithFormat:@"Sveglia %02ld:%02ld (posticipata)", (long)h, (long)m], SVP_BODY,
                [NSNumber numberWithBool:YES], SVP_SNOOZE, nil]];
        }
    }
    if (armed && safety && safeSound)                    // rete di sicurezza: col suono, a intervallo, id fisso
        [out addObject:SVEntryAt(SVP_ID_SAFETY, safety, tz, safeSound, safeBody, NO, YES)];
    // niente piu' di SV_NOTIF_LIMIT: se mai servisse, tengo le piu' vicine
    if ([out count] > SV_NOTIF_LIMIT) {
        [out sortUsingFunction:SVPlanCompare context:NULL];
        [out removeObjectsInRange:NSMakeRange(SV_NOTIF_LIMIT, [out count] - SV_NOTIF_LIMIT)];
    }
    return out;
}
@end

