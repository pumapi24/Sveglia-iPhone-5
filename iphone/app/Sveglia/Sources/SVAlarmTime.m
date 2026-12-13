#import "SVAlarmTime.h"
#include <math.h>

@implementation SVAlarmTime

+ (double)localSeconds:(NSDate *)d tz:(NSTimeZone *)tz {
    return [d timeIntervalSince1970] + (double)[tz secondsFromGMTForDate:d];
}

+ (NSInteger)dayNumberForDate:(NSDate *)d tz:(NSTimeZone *)tz {
    return (NSInteger)floor([self localSeconds:d tz:tz] / 86400.0);
}

+ (NSInteger)secondOfDayForDate:(NSDate *)d tz:(NSTimeZone *)tz {
    double l = [self localSeconds:d tz:tz];
    return (NSInteger)(l - floor(l / 86400.0) * 86400.0);
}

+ (NSInteger)weekdayForDayNumber:(NSInteger)day {
    return (((day + 3) % 7) + 7) % 7;      // 1970-01-01 era un giovedi' (= 3)
}

+ (NSDate *)instantForDay:(NSInteger)day hour:(NSInteger)h minute:(NSInteger)m tz:(NSTimeZone *)tz {
    double tl = (double)day * 86400.0 + h * 3600.0 + m * 60.0;     // "ora locale letta come UTC"
    // scarti prima e dopo: un giorno prima e un giorno dopo non possono stare dall'altra parte
    // di un passaggio d'ora legale diverso da quello vicino all'ora cercata
    NSInteger offA = [tz secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:tl - 86400.0]];
    NSInteger offB = [tz secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:tl + 86400.0]];
    double cA = tl - offA, cB = tl - offB;
    BOOL okA = [tz secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:cA]] == offA;
    BOOL okB = [tz secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:cB]] == offB;
    double c;
    if (okA && okB) c = MIN(cA, cB);          // ora doppia: la prima volta
    else if (okA) c = cA;
    else if (okB) c = cB;
    else c = cA;                              // ora inesistente: spostata in avanti
    return [NSDate dateWithTimeIntervalSince1970:c];
}

+ (NSDate *)nextFireForAlarm:(SVAlarm *)a after:(NSDate *)ref tz:(NSTimeZone *)tz {
    if (!a || !a.enabled) return nil;
    NSInteger d0 = [self dayNumberForDate:ref tz:tz], k;
    NSInteger mask = a.days & SV_DAYS_ALL;
    for (k = 0; k <= 8; k++) {
        NSInteger day = d0 + k;
        if (mask != 0 && !(mask & (1 << [self weekdayForDayNumber:day]))) continue;
        NSDate *inst = [self instantForDay:day hour:a.hour minute:a.minute tz:tz];
        if ([inst timeIntervalSinceDate:ref] > 0) return inst;
    }
    return nil;
}

+ (void)civilFromDayNumber:(NSInteger)z year:(NSInteger *)yy month:(NSInteger *)mm day:(NSInteger *)dd {
    // algoritmo di Howard Hinnant (days_from_civil inverso)
    z += 719468;
    NSInteger era = (z >= 0 ? z : z - 146096) / 146097;
    NSInteger doe = z - era * 146097;
    NSInteger yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    NSInteger y = yoe + era * 400;
    NSInteger doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    NSInteger mp = (5 * doy + 2) / 153;
    NSInteger d = doy - (153 * mp + 2) / 5 + 1;
    NSInteger m = mp < 10 ? mp + 3 : mp - 9;
    *yy = y + (m <= 2); *mm = m; *dd = d;
}

+ (NSString *)labelForNext:(NSDate *)fire snoozed:(BOOL)snoozed now:(NSDate *)now tz:(NSTimeZone *)tz {
    if (!fire) return @"Nessuna sveglia";
    NSInteger sod = [self secondOfDayForDate:fire tz:tz];
    NSString *hm = [NSString stringWithFormat:@"%02ld:%02ld", (long)(sod / 3600), (long)((sod % 3600) / 60)];
    if (snoozed) return [@"Posticipata: " stringByAppendingString:hm];
    NSInteger fd = [self dayNumberForDate:fire tz:tz], diff = fd - [self dayNumberForDate:now tz:tz];
    NSString *dd = diff <= 0 ? @"oggi" : diff == 1 ? @"domani" : [SVAlarm dayShort:[self weekdayForDayNumber:fd]];
    return [NSString stringWithFormat:@"Sveglia: %@ %@", dd, hm];
}
@end
