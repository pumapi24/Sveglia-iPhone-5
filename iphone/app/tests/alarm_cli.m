// Calcolo "prossima suoneria" a blocchi, per il confronto con Python zoneinfo (test_alarms.py).
// stdin: "h m maschera riferimento_epoch" per riga; stdout: epoch della prossima suoneria (o -1).
#import <Foundation/Foundation.h>
#import "../Sveglia/Sources/SVAlarmTime.h"
int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSTimeZone *tz = [NSTimeZone timeZoneWithName:@"Europe/Zurich"];
    char line[256];
    while (fgets(line, sizeof line, stdin)) {
        int h, m, mask; double ref;
        if (sscanf(line, "%d %d %d %lf", &h, &m, &mask, &ref) != 4) continue;
        SVAlarm *a = [[SVAlarm alloc] init]; a.hour = h; a.minute = m; a.days = mask; a.enabled = YES;
        NSDate *f = [SVAlarmTime nextFireForAlarm:a after:[NSDate dateWithTimeIntervalSince1970:ref] tz:tz];
        printf("%.0f\n", f ? [f timeIntervalSince1970] : -1.0);
    }
    [pool release];
    return 0;
}
