// Prove sul box (GNUstep) della logica delle sveglie: SVAlarm, SVAlarmTime, SVAlarmStore, SVAlarmEngine, SVAlarmPlan.
// Sono gli STESSI file dell'app. Fuso: Europe/Zurich. Ora attuale sempre passata a mano.
#import <Foundation/Foundation.h>
#import "../Sveglia/Sources/SVAlarm.h"
#import "../Sveglia/Sources/SVAlarmTime.h"
#import "../Sveglia/Sources/SVAlarmStore.h"
#import "../Sveglia/Sources/SVAlarmEngine.h"
#import "../Sveglia/Sources/SVAlarmPlan.h"
#import "../Sveglia/Sources/SVAlarmVolume.h"
#import "../Sveglia/Sources/SVAlarmAudioPolicy.h"

static int pass = 0, fail = 0;
static void check(BOOL ok, NSString *name) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", [name UTF8String]); if (ok) pass++; else fail++;
}
static NSTimeZone *TZ;

static long dfc(long y, long m, long d) {      // giorni dal 1970 di una data civile
    y -= m <= 2; long era = (y >= 0 ? y : y - 399) / 400; long yoe = y - era * 400;
    long doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1; long doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + doe - 719468;
}
// ora locale -> istante, con lo scarto dato (3600 inverno, 7200 estate)
static NSDate *Z(int y, int mo, int d, int h, int mi, int s, int off) {
    return [NSDate dateWithTimeIntervalSince1970:dfc(y, mo, d) * 86400.0 + h * 3600 + mi * 60 + s - off];
}
static NSString *loc(NSDate *d) {     // "2026-12-07 06:30:00 +0100" in Zurich
    if (!d) return @"nil";
    NSInteger day = [SVAlarmTime dayNumberForDate:d tz:TZ], sod = [SVAlarmTime secondOfDayForDate:d tz:TZ], y, m, dd;
    [SVAlarmTime civilFromDayNumber:day year:&y month:&m day:&dd];
    return [NSString stringWithFormat:@"%04ld-%02ld-%02ld %02ld:%02ld:%02ld", (long)y, (long)m, (long)dd,
            (long)(sod / 3600), (long)((sod % 3600) / 60), (long)(sod % 60)];
}
static SVAlarm *A(int h, int m, int days, int snd, BOOL on) {
    SVAlarm *a = [[SVAlarm alloc] init]; a.hour = h; a.minute = m; a.days = days; a.sound = snd; a.enabled = on; return a;
}
#define MON 1
#define TUE 2
#define WED 4
#define THU 8
#define FRI 16
#define SAT 32
#define SUN 64
static void nextIs(NSString *name, SVAlarm *a, NSDate *ref, NSString *want) {
    NSString *got = loc([SVAlarmTime nextFireForAlarm:a after:ref tz:TZ]);
    check([got isEqualToString:want], [NSString stringWithFormat:@"prossima: %@ -> %@%@", name, got, [got isEqualToString:want] ? @"" : [@"  ATTESO " stringByAppendingString:want]]);
}
static SVAlarmEngine *engineWith(NSMutableDictionary *store, NSArray *alarms) {
    SVAlarmStore *s = [[SVAlarmStore alloc] initWithStorage:store];
    if (alarms) [s saveAlarms:alarms];
    return [[SVAlarmEngine alloc] initWithStore:s timeZone:TZ];
}

// ---- 1.0.6: volume. Backend finto del volume di sistema
@interface MockVol : NSObject <SVVolumeBackend> {
@public
    float cur; BOOL canRead, canWrite; NSMutableArray *writes;
}
@end
@implementation MockVol
- (id)init { if ((self = [super init])) { cur = 0.3f; canRead = YES; canWrite = YES; writes = [[NSMutableArray alloc] init]; } return self; }
- (BOOL)readVolume:(float *)v { if (!canRead) return NO; *v = cur; return YES; }
- (BOOL)writeVolume:(float)v { if (!canWrite) return NO; cur = v; [writes addObject:[NSNumber numberWithFloat:v]]; return YES; }
@end
static BOOL near(float a, float b) { return fabsf(a - b) < 0.001f; }

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    TZ = [NSTimeZone timeZoneWithName:@"Europe/Zurich"];
    check(TZ != nil, @"fuso Europe/Zurich disponibile");

    // ---- numerazione giorni
    check([SVAlarmTime weekdayForDayNumber:dfc(2026, 12, 4)] == 4, @"2026-12-04 e' venerdi' (4)");
    check([SVAlarmTime weekdayForDayNumber:dfc(1970, 1, 1)] == 3, @"1970-01-01 e' giovedi' (3)");
    check([SVAlarmTime weekdayForDayNumber:dfc(2026, 12, 7)] == 0 && [SVAlarmTime weekdayForDayNumber:dfc(2026, 12, 6)] == 6, @"lunedi' = 0, domenica = 6");
    check([SVAlarmTime weekdayForDayNumber:dfc(1969, 12, 31)] == 2, @"giorno negativo (1969-12-31, mercoledi') = 2");
    { NSInteger y, m, d; [SVAlarmTime civilFromDayNumber:dfc(2028, 2, 29) year:&y month:&m day:&d];
      check(y == 2028 && m == 2 && d == 29, @"data civile 2028-02-29 (bisestile) ricostruita"); }

    // ---- prossima suoneria: giorni, mezzanotte, settimana
    NSDate *fri0700 = Z(2026, 12, 4, 7, 0, 0, 3600);
    nextIs(@"lun-ven 06:30 da ven 07:00 (salta il weekend)", A(6, 30, MON|TUE|WED|THU|FRI, 0, YES), fri0700, @"2026-12-07 06:30:00");
    nextIs(@"lun-ven 06:30 da ven 05:00 (oggi)", A(6, 30, MON|TUE|WED|THU|FRI, 0, YES), Z(2026, 12, 4, 5, 0, 0, 3600), @"2026-12-04 06:30:00");
    nextIs(@"tutti i giorni 06:30 da 06:30:00 esatto (strettamente dopo)", A(6, 30, SV_DAYS_ALL, 0, YES), Z(2026, 12, 4, 6, 30, 0, 3600), @"2026-12-05 06:30:00");
    nextIs(@"tutti i giorni 06:30 da 06:29:59", A(6, 30, SV_DAYS_ALL, 0, YES), Z(2026, 12, 4, 6, 29, 59, 3600), @"2026-12-04 06:30:00");
    nextIs(@"solo domenica 23:59 da dom 23:59:30 (stessa domenica passata)", A(23, 59, SUN, 0, YES), Z(2026, 12, 6, 23, 59, 30, 3600), @"2026-12-13 23:59:00");
    nextIs(@"solo mercoledi' 06:00 da mer 06:00:01 (dopo 7 giorni)", A(6, 0, WED, 0, YES), Z(2026, 12, 9, 6, 0, 1, 3600), @"2026-12-16 06:00:00");
    nextIs(@"00:05 ogni giorno da 23:59 (oltre la mezzanotte)", A(0, 5, SV_DAYS_ALL, 0, YES), Z(2026, 12, 4, 23, 59, 0, 3600), @"2026-12-05 00:05:00");
    nextIs(@"00:05 ogni giorno da 31/12 23:59 (cambio anno)", A(0, 5, SV_DAYS_ALL, 0, YES), Z(2026, 12, 31, 23, 59, 0, 3600), @"2027-01-01 00:05:00");
    nextIs(@"23:59 ogni giorno da 28/2/2028 23:59:30 (anno bisestile)", A(23, 59, SV_DAYS_ALL, 0, YES), Z(2028, 2, 28, 23, 59, 30, 3600), @"2028-02-29 23:59:00");
    nextIs(@"una volta 06:30 da 07:00 (domani)", A(6, 30, 0, 0, YES), fri0700, @"2026-12-05 06:30:00");
    nextIs(@"una volta 06:30 da 05:00 (oggi)", A(6, 30, 0, 0, YES), Z(2026, 12, 4, 5, 0, 0, 3600), @"2026-12-04 06:30:00");
    nextIs(@"spenta", A(6, 30, SV_DAYS_ALL, 0, NO), fri0700, @"nil");

    // ---- ora legale Europe/Zurich (2027: avanti 28 marzo alle 02:00, indietro 31 ottobre alle 03:00)
    nextIs(@"DST marzo: 02:30 (non esiste) -> 03:30 del 28/3", A(2, 30, SV_DAYS_ALL, 0, YES), Z(2027, 3, 27, 12, 0, 0, 3600), @"2027-03-28 03:30:00");
    nextIs(@"DST marzo: 06:30 del 28/3 e' ora estiva", A(6, 30, SV_DAYS_ALL, 0, YES), Z(2027, 3, 28, 0, 10, 0, 3600), @"2027-03-28 06:30:00");
    {
        NSDate *a = [SVAlarmTime nextFireForAlarm:A(6, 30, SV_DAYS_ALL, 0, YES) after:Z(2027, 3, 27, 7, 0, 0, 3600) tz:TZ];
        NSDate *b = [SVAlarmTime nextFireForAlarm:A(6, 30, SV_DAYS_ALL, 0, YES) after:a tz:TZ];
        check([a timeIntervalSince1970] == [Z(2027, 3, 28, 6, 30, 0, 7200) timeIntervalSince1970], @"DST marzo: 06:30 = 04:30 UTC (scarto estivo)");
        check([[SVAlarmTime nextFireForAlarm:A(6, 30, SV_DAYS_ALL, 0, YES) after:Z(2027, 3, 27, 6, 30, 0, 3600) tz:TZ] timeIntervalSinceDate:Z(2027, 3, 27, 6, 30, 0, 3600)] == 23 * 3600, @"DST marzo: da 06:30 di sabato a 06:30 di domenica passano 23 ore");
        check([b timeIntervalSinceDate:a] == 24 * 3600, @"DST marzo: poi di nuovo 24 ore");
    }
    nextIs(@"DST ottobre: 02:30 esiste due volte -> la prima (CEST)", A(2, 30, SV_DAYS_ALL, 0, YES), Z(2027, 10, 30, 12, 0, 0, 7200), @"2027-10-31 02:30:00");
    check([[SVAlarmTime nextFireForAlarm:A(2, 30, SV_DAYS_ALL, 0, YES) after:Z(2027, 10, 30, 12, 0, 0, 7200) tz:TZ] timeIntervalSince1970] == [Z(2027, 10, 31, 2, 30, 0, 7200) timeIntervalSince1970], @"DST ottobre: e' la prima occorrenza (00:30 UTC)");
    check([[SVAlarmTime nextFireForAlarm:A(6, 30, SV_DAYS_ALL, 0, YES) after:Z(2027, 10, 30, 6, 30, 0, 7200) tz:TZ] timeIntervalSinceDate:Z(2027, 10, 30, 6, 30, 0, 7200)] == 25 * 3600, @"DST ottobre: da 06:30 di sabato a 06:30 di domenica passano 25 ore");
    nextIs(@"DST ottobre: dopo la prima 02:30 la seconda NON suona (prossima = 1/11)", A(2, 30, SV_DAYS_ALL, 0, YES), Z(2027, 10, 31, 2, 30, 0, 7200), @"2027-11-01 02:30:00");
    nextIs(@"DST: sveglia 03:00 il giorno del cambio d'ottobre", A(3, 0, SV_DAYS_ALL, 0, YES), Z(2027, 10, 31, 0, 0, 0, 7200), @"2027-10-31 03:00:00");

    // ---- salvataggio
    {
        NSMutableDictionary *st = [NSMutableDictionary dictionary];
        SVAlarmStore *s1 = [[SVAlarmStore alloc] initWithStorage:st];
        SVAlarm *a = A(6, 30, MON|FRI, 3, YES); a.armedAt = 1234.5; a.lastRung = 99.25;
        [s1 saveAlarms:[NSArray arrayWithObjects:a, A(7, 5, 0, 5, NO), nil]];
        SVAlarmStore *s2 = [[SVAlarmStore alloc] initWithStorage:st];     // "riavvio": nuovo oggetto, stessi dati
        NSArray *r = [s2 alarms];
        SVAlarm *b = [r objectAtIndex:0];
        check([r count] == 2 && b.hour == 6 && b.minute == 30 && b.days == (MON|FRI) && b.sound == 3 && b.enabled && b.armedAt == 1234.5 && b.lastRung == 99.25
              && [[r objectAtIndex:1] days] == 0 && ![[r objectAtIndex:1] enabled] && [[r objectAtIndex:1] sound] == 5, @"salvataggio: dati identici dopo la rilettura");
        NSData *x = [NSPropertyListSerialization dataFromPropertyList:st format:NSPropertyListXMLFormat_v1_0 errorDescription:NULL];
        NSMutableDictionary *back = [NSPropertyListSerialization propertyListFromData:x mutabilityOption:NSPropertyListMutableContainers format:NULL errorDescription:NULL];
        check(x != nil && [[[SVAlarmStore alloc] initWithStorage:back] alarms].count == 2, @"salvataggio: solo tipi da property list (round-trip XML)");
        NSMutableArray *six = [NSMutableArray array]; int i; for (i = 0; i < 6; i++) [six addObject:A(i, 0, 0, 0, YES)];
        [s1 saveAlarms:six];
        check([[s2 alarms] count] == SV_ALARM_MAX, @"al massimo 4 sveglie (6 salvate -> 4)");
        NSMutableDictionary *bad = [NSMutableDictionary dictionaryWithObject:
            [NSArray arrayWithObjects:@"x", [NSDictionary dictionaryWithObject:@"a" forKey:@"h"],
             [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:25], @"h", [NSNumber numberWithInt:0], @"m", [NSNumber numberWithInt:0], @"days", [NSNumber numberWithInt:0], @"snd", [NSNumber numberWithInt:1], @"on", nil],
             [a dictionary], nil] forKey:@"sveglie.v1"];
        check([[[[SVAlarmStore alloc] initWithStorage:bad] alarms] count] == 1, @"dati rovinati o fuori scala scartati (25:00, testo, tipo sbagliato)");
        check([[[[SVAlarmStore alloc] initWithStorage:[NSMutableDictionary dictionary]] alarms] count] == 0, @"nessun dato = nessuna sveglia");
        SVAlarmStore *s3 = [[SVAlarmStore alloc] initWithStorage:st];
        check(![s3 authAsked], @"permesso notifiche: all'inizio non ancora chiesto");
        [s3 setAuthAsked:YES]; check([[[SVAlarmStore alloc] initWithStorage:st] authAsked], @"permesso notifiche: 'chiesto' si ricorda");
    }

    // ---- motore: suoneria, ritardi, doppioni
    {
        NSMutableDictionary *st = [NSMutableDictionary dictionary];
        SVAlarm *a = A(6, 30, SV_DAYS_ALL, 1, YES); [a armAt:Z(2026, 12, 4, 20, 0, 0, 3600)];
        SVAlarmEngine *e = engineWith(st, [NSArray arrayWithObject:a]);
        check([e checkAt:Z(2026, 12, 4, 23, 0, 0, 3600)] == nil, @"motore: di sera non suona");
        check([e checkAt:Z(2026, 12, 5, 6, 29, 59, 3600)] == nil, @"motore: 06:29:59 non suona");
        SVRingEvent *ev = [e checkAt:Z(2026, 12, 5, 6, 30, 0, 3600) ];
        check(ev && ev.hour == 6 && ev.minute == 30 && ev.sound == 1 && !ev.snoozed, @"motore: 06:30:00 suona (ora, minuto, suono giusti)");
        check([e checkAt:Z(2026, 12, 5, 6, 30, 1, 3600)] == nil && [e checkAt:Z(2026, 12, 5, 6, 31, 0, 3600)] == nil, @"motore: nessun secondo squillo per la stessa ora");
        check([e checkAt:Z(2026, 12, 6, 6, 30, 3, 3600)] != nil, @"motore: il giorno dopo suona di nuovo");
        // ritardi del timer / app tornata in primo piano
        NSMutableDictionary *st2 = [NSMutableDictionary dictionary];
        SVAlarm *b = A(6, 30, SV_DAYS_ALL, 0, YES); [b armAt:Z(2026, 12, 4, 20, 0, 0, 3600)];
        SVAlarmEngine *e2 = engineWith(st2, [NSArray arrayWithObject:b]);
        check([e2 checkAt:Z(2026, 12, 5, 6, 30, 7, 3600)] != nil, @"ritardo: controllo a 06:30:07 (timer in ritardo) suona");
        NSMutableDictionary *st3 = [NSMutableDictionary dictionary];
        SVAlarmEngine *e3 = engineWith(st3, [NSArray arrayWithObject:[b clone]]);
        SVAlarm *c = [[[[SVAlarmStore alloc] initWithStorage:st3] alarms] objectAtIndex:0];
        check([e3 checkAt:Z(2026, 12, 5, 6, 34, 59, 3600)] != nil && c != nil, @"ritardo: app tornata dopo 4 min 59 s suona ancora");
        NSMutableDictionary *st4 = [NSMutableDictionary dictionary];
        SVAlarmEngine *e4 = engineWith(st4, [NSArray arrayWithObject:[b clone]]);
        check([e4 checkAt:Z(2026, 12, 5, 6, 35, 1, 3600)] == nil, @"ritardo: dopo 5 min 1 s e' PERSA, non suona");
        check([[e4 takeMissedMessage] isEqualToString:@"Sveglia delle 06:30 persa"] && [e4 takeMissedMessage] == nil, @"ritardo: messaggio 'Sveglia delle 06:30 persa' una sola volta");
        check([e4 checkAt:Z(2026, 12, 5, 6, 36, 0, 3600)] == nil, @"ritardo: la persa non suona piu' dopo");
        check([e4 checkAt:Z(2026, 12, 6, 6, 30, 0, 3600)] != nil, @"ritardo: ma il giorno dopo suona regolarmente");
        // app ferma per giorni
        NSMutableDictionary *st5 = [NSMutableDictionary dictionary];
        SVAlarmEngine *e5 = engineWith(st5, [NSArray arrayWithObject:[b clone]]);
        check([e5 checkAt:Z(2026, 12, 20, 6, 31, 0, 3600)] != nil, @"app ferma 15 giorni: all'avvio alle 06:31 suona l'ultima, una sola volta");
        check([e5 checkAt:Z(2026, 12, 20, 6, 31, 1, 3600)] == nil, @"app ferma 15 giorni: nessuna raffica di suonerie arretrate");
        // accesa dopo l'ora
        NSMutableDictionary *st6 = [NSMutableDictionary dictionary];
        SVAlarm *d = A(6, 30, SV_DAYS_ALL, 0, YES); [d armAt:Z(2026, 12, 5, 6, 31, 0, 3600)];
        SVAlarmEngine *e6 = engineWith(st6, [NSArray arrayWithObject:d]);
        check([e6 checkAt:Z(2026, 12, 5, 6, 31, 30, 3600)] == nil && [e6 takeMissedMessage] == nil, @"accesa alle 06:31 per le 06:30: non suona subito e non segna 'persa'");
        // giorni scelti
        NSMutableDictionary *st7 = [NSMutableDictionary dictionary];
        SVAlarm *m = A(6, 30, MON, 0, YES); [m armAt:Z(2026, 12, 4, 20, 0, 0, 3600)];
        SVAlarmEngine *e7 = engineWith(st7, [NSArray arrayWithObject:m]);
        check([e7 checkAt:Z(2026, 12, 5, 6, 30, 1, 3600)] == nil && [e7 checkAt:Z(2026, 12, 6, 6, 30, 1, 3600)] == nil, @"solo lunedi': sabato e domenica non suona");
        check([e7 checkAt:Z(2026, 12, 7, 6, 30, 1, 3600)] != nil, @"solo lunedi': lunedi' suona");
        // due sveglie insieme
        NSMutableDictionary *st8 = [NSMutableDictionary dictionary];
        SVAlarm *p = A(6, 30, SV_DAYS_ALL, 0, YES), *q = A(6, 30, SV_DAYS_ALL, 4, YES);
        [p armAt:Z(2026, 12, 4, 20, 0, 0, 3600)]; [q armAt:Z(2026, 12, 4, 20, 0, 0, 3600)];
        SVAlarmEngine *e8 = engineWith(st8, [NSArray arrayWithObjects:p, q, nil]);
        check([e8 checkAt:Z(2026, 12, 5, 6, 30, 1, 3600)] != nil && [e8 checkAt:Z(2026, 12, 5, 6, 30, 2, 3600)] == nil, @"due sveglie alla stessa ora: un solo squillo, nessuna ripetizione");
        // orologio indietro
        NSMutableDictionary *st9 = [NSMutableDictionary dictionary];
        SVAlarm *r = A(6, 30, SV_DAYS_ALL, 0, YES); [r armAt:Z(2026, 12, 4, 20, 0, 0, 3600)];
        SVAlarmEngine *e9 = engineWith(st9, [NSArray arrayWithObject:r]);
        [e9 checkAt:Z(2026, 12, 5, 6, 30, 1, 3600)];
        check([e9 checkAt:Z(2026, 12, 4, 6, 40, 0, 3600)] == nil && [e9 checkAt:Z(2026, 12, 4, 6, 41, 0, 3600)] == nil, @"orologio spostato indietro di un giorno: non suona di colpo");
        check([e9 checkAt:Z(2026, 12, 5, 6, 30, 5, 3600)] != nil, @"orologio spostato indietro: poi suona all'ora giusta");
    }

    // ---- una volta sola
    {
        NSMutableDictionary *st = [NSMutableDictionary dictionary];
        SVAlarm *a = A(6, 30, 0, 2, YES); [a armAt:Z(2026, 12, 4, 22, 0, 0, 3600)];
        SVAlarmEngine *e = engineWith(st, [NSArray arrayWithObject:a]);
        check([e checkAt:Z(2026, 12, 5, 6, 29, 0, 3600)] == nil, @"una volta: prima dell'ora non suona");
        check([e checkAt:Z(2026, 12, 5, 6, 30, 0, 3600)] != nil, @"una volta: all'ora suona");
        SVAlarm *after = [[[[SVAlarmStore alloc] initWithStorage:st] alarms] objectAtIndex:0];
        check(!after.enabled, @"una volta: dopo aver suonato si spegne da sola (salvato)");
        check([e checkAt:Z(2026, 12, 6, 6, 30, 0, 3600)] == nil, @"una volta: il giorno dopo non suona");
        NSMutableDictionary *st2 = [NSMutableDictionary dictionary];
        SVAlarm *b = A(6, 30, 0, 2, YES); [b armAt:Z(2026, 12, 4, 22, 0, 0, 3600)];
        SVAlarmEngine *e2 = engineWith(st2, [NSArray arrayWithObject:b]);
        check([e2 checkAt:Z(2026, 12, 5, 7, 0, 0, 3600)] == nil && [e2 takeMissedMessage] != nil
              && ![[[[[SVAlarmStore alloc] initWithStorage:st2] alarms] objectAtIndex:0] enabled], @"una volta persa (app aperta alle 07:00): non suona, si spegne, avviso");
        NSMutableDictionary *st3 = [NSMutableDictionary dictionary];
        SVAlarm *c = A(6, 30, 0, 2, YES); [c armAt:Z(2026, 12, 5, 6, 45, 0, 3600)];
        SVAlarmEngine *e3 = engineWith(st3, [NSArray arrayWithObject:c]);
        check([e3 checkAt:Z(2026, 12, 5, 6, 46, 0, 3600)] == nil && [e3 checkAt:Z(2026, 12, 6, 6, 30, 0, 3600)] != nil, @"una volta accesa alle 06:45 per le 06:30: vale per domani");
    }

    // ---- posticipa
    {
        NSMutableDictionary *st = [NSMutableDictionary dictionary];
        SVAlarm *a = A(6, 30, SV_DAYS_ALL, 4, YES); [a armAt:Z(2026, 12, 4, 20, 0, 0, 3600)];
        SVAlarmEngine *e = engineWith(st, [NSArray arrayWithObject:a]);
        SVRingEvent *ev = [e checkAt:Z(2026, 12, 5, 6, 30, 0, 3600)];
        NSDate *t0 = Z(2026, 12, 5, 6, 30, 20, 3600);
        NSDate *fire = [e snooze:ev at:t0];
        check([fire timeIntervalSinceDate:t0] == 540 && [loc(fire) isEqualToString:@"2026-12-05 06:39:20"], @"posticipa: 9 minuti esatti (06:39:20)");
        check([e checkAt:Z(2026, 12, 5, 6, 39, 19, 3600)] == nil, @"posticipa: 06:39:19 ancora zitta");
        // "riavvio" dell'app a meta' posticipo: stessi dati, nuovo motore
        SVAlarmEngine *e2 = [[SVAlarmEngine alloc] initWithStore:[[SVAlarmStore alloc] initWithStorage:st] timeZone:TZ];
        check([e2 nextFireAfter:Z(2026, 12, 5, 6, 35, 0, 3600)] != nil && e2.nextWasSnooze, @"posticipa: sopravvive al riavvio (prossima = posticipo)");
        SVRingEvent *ev2 = [e2 checkAt:Z(2026, 12, 5, 6, 39, 21, 3600)];
        check(ev2 && ev2.snoozed && ev2.sound == 4 && ev2.hour == 6 && ev2.minute == 30, @"posticipa: dopo 9 minuti suona di nuovo, stesso suono");
        check([e2 checkAt:Z(2026, 12, 5, 6, 39, 22, 3600)] == nil, @"posticipa: una sola volta");
        NSDate *f2 = [e2 snooze:ev2 at:Z(2026, 12, 5, 6, 39, 30, 3600)];
        check([loc(f2) isEqualToString:@"2026-12-05 06:48:30"], @"posticipa di nuovo: altri 9 minuti");
        [e2 clearSnooze];
        check([e2 checkAt:Z(2026, 12, 5, 6, 48, 31, 3600)] == nil, @"Stop cancella il posticipo");
        // posticipo troppo vecchio (app chiusa) = persa
        NSMutableDictionary *st3 = [NSMutableDictionary dictionary];
        SVAlarmEngine *e3 = engineWith(st3, nil);
        SVRingEvent *x = [[SVRingEvent alloc] init]; x.hour = 6; x.minute = 30; x.sound = 1;
        [e3 snooze:x at:Z(2026, 12, 5, 6, 30, 0, 3600)];
        check([e3 checkAt:Z(2026, 12, 5, 7, 30, 0, 3600)] == nil && [e3 takeMissedMessage] != nil, @"posticipo scaduto da 50 minuti: persa, non suona");
        // posticipo con sveglia semplice una-volta: il posticipo funziona anche se la sveglia e' gia' spenta
        NSMutableDictionary *st4 = [NSMutableDictionary dictionary];
        SVAlarm *o = A(6, 30, 0, 0, YES); [o armAt:Z(2026, 12, 4, 20, 0, 0, 3600)];
        SVAlarmEngine *e4 = engineWith(st4, [NSArray arrayWithObject:o]);
        SVRingEvent *oe = [e4 checkAt:Z(2026, 12, 5, 6, 30, 0, 3600)];
        [e4 snooze:oe at:Z(2026, 12, 5, 6, 30, 5, 3600)];
        check([e4 checkAt:Z(2026, 12, 5, 6, 39, 6, 3600)].snoozed, @"una volta sola + Posticipa: suona dopo 9 minuti anche se la sveglia si e' gia' spenta");
    }

    // ---- etichetta "prossima sveglia"
    {
        NSMutableDictionary *st = [NSMutableDictionary dictionary];
        SVAlarm *a = A(6, 30, TUE, 0, YES); [a armAt:Z(2026, 12, 4, 20, 0, 0, 3600)];
        SVAlarmEngine *e = engineWith(st, [NSArray arrayWithObject:a]);
        NSDate *sat = Z(2026, 12, 5, 12, 0, 0, 3600);
        NSDate *nf = [e nextFireAfter:sat];
        NSString *l = [SVAlarmTime labelForNext:nf snoozed:e.nextWasSnooze now:sat tz:TZ];
        check([l isEqualToString:@"Sveglia: mar 06:30"], [@"etichetta: " stringByAppendingString:l]);
        NSDate *tue = Z(2026, 12, 8, 5, 0, 0, 3600);
        l = [SVAlarmTime labelForNext:[e nextFireAfter:tue] snoozed:NO now:tue tz:TZ];
        check([l isEqualToString:@"Sveglia: oggi 06:30"], [@"etichetta: " stringByAppendingString:l]);
        NSDate *mon = Z(2026, 12, 7, 22, 0, 0, 3600);
        l = [SVAlarmTime labelForNext:[e nextFireAfter:mon] snoozed:NO now:mon tz:TZ];
        check([l isEqualToString:@"Sveglia: domani 06:30"], [@"etichetta: " stringByAppendingString:l]);
        SVRingEvent *x = [[SVRingEvent alloc] init]; x.hour = 6; x.minute = 30; x.sound = 0;
        [e snooze:x at:Z(2026, 12, 8, 6, 30, 0, 3600)];
        NSDate *n = Z(2026, 12, 8, 6, 31, 0, 3600);
        nf = [e nextFireAfter:n];
        l = [SVAlarmTime labelForNext:nf snoozed:e.nextWasSnooze now:n tz:TZ];
        check([l isEqualToString:@"Posticipata: 06:39"], [@"etichetta: " stringByAppendingString:l]);
        check([[SVAlarmTime labelForNext:nil snoozed:NO now:n tz:TZ] isEqualToString:@"Nessuna sveglia"], @"etichetta: Nessuna sveglia");
        SVAlarmEngine *empty = engineWith([NSMutableDictionary dictionary], [NSArray arrayWithObject:A(6, 30, SV_DAYS_ALL, 0, NO)]);
        check([empty nextFireAfter:n] == nil, @"nessuna sveglia attiva -> nessuna prossima");
    }

    // ---- elenco notifiche (finto centro notifiche)
    {
        NSDate *now = Z(2026, 12, 4, 12, 0, 0, 3600);
        NSArray *alarms = [NSArray arrayWithObjects:A(6, 30, MON|TUE|WED|THU|FRI, 2, YES), A(7, 15, 0, 5, YES), A(8, 0, SV_DAYS_ALL, 0, NO), A(9, 0, SAT|SUN, 1, YES), nil];
        NSArray *plan = [SVAlarmPlan planForAlarms:alarms snooze:nil now:now tz:TZ];
        check([plan count] == 8, [NSString stringWithFormat:@"notifiche: 5 (lun-ven) + 1 (una volta) + 2 (sab, dom) = 8 (sono %lu)", (unsigned long)[plan count]]);
        NSMutableSet *ids = [NSMutableSet set]; NSUInteger i;
        for (i = 0; i < [plan count]; i++) [ids addObject:[[plan objectAtIndex:i] objectForKey:SVP_ID]];
        check([ids count] == [plan count], @"notifiche: identificatori tutti diversi");
        NSMutableArray *wd = [NSMutableArray array]; BOOL snd = YES, rep = YES;
        for (i = 0; i < [plan count]; i++) {
            NSDictionary *p = [plan objectAtIndex:i];
            if ([[p objectForKey:SVP_ID] hasPrefix:@"sveglia.0."]) { [wd addObject:[p objectForKey:SVP_WEEKDAY]]; snd = snd && [[p objectForKey:SVP_SOUND] isEqualToString:@"sveglia_alba.wav"]; rep = rep && [[p objectForKey:SVP_REPEATS] boolValue] && [[p objectForKey:SVP_HOUR] intValue] == 6 && [[p objectForKey:SVP_MINUTE] intValue] == 30; }
        }
        check([[wd sortedArrayUsingSelector:@selector(compare:)] isEqual:[NSArray arrayWithObjects:[NSNumber numberWithInt:2], [NSNumber numberWithInt:3], [NSNumber numberWithInt:4], [NSNumber numberWithInt:5], [NSNumber numberWithInt:6], nil]] && snd && rep,
              @"notifiche: lun-ven = giorni iOS 2..6, ripetute ogni settimana, 06:30, suono 'alba'");
        NSMutableArray *wk = [NSMutableArray array];
        for (i = 0; i < [plan count]; i++) if ([[[plan objectAtIndex:i] objectForKey:SVP_ID] hasPrefix:@"sveglia.3."]) [wk addObject:[[plan objectAtIndex:i] objectForKey:SVP_WEEKDAY]];
        check([[wk sortedArrayUsingSelector:@selector(compare:)] isEqual:[NSArray arrayWithObjects:[NSNumber numberWithInt:1], [NSNumber numberWithInt:7], nil]], @"notifiche: sab = 7, dom = 1 (numerazione gregoriana di iOS)");
        NSDictionary *once = nil; for (i = 0; i < [plan count]; i++) if ([[[plan objectAtIndex:i] objectForKey:SVP_ID] hasPrefix:@"sveglia.1."]) once = [plan objectAtIndex:i];
        check(once && ![[once objectForKey:SVP_REPEATS] boolValue] && [[once objectForKey:SVP_YEAR] intValue] == 2026 && [[once objectForKey:SVP_MONTH] intValue] == 12 && [[once objectForKey:SVP_DAY] intValue] == 5
              && [[once objectForKey:SVP_HOUR] intValue] == 7 && [[once objectForKey:SVP_MINUTE] intValue] == 15 && [[once objectForKey:SVP_SOUND] isEqualToString:@"sveglia_marimba.wav"], @"notifiche: una volta sola = non ripetuta, 5/12/2026 07:15, suono marimba");
        check(![ids containsObject:@"sveglia.2.g2"], @"notifiche: la sveglia spenta non genera nulla");
        // posticipo
        NSDictionary *sn = [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithDouble:[now timeIntervalSince1970] + 540], @"fire", [NSNumber numberWithInt:6], @"h", [NSNumber numberWithInt:30], @"m", [NSNumber numberWithInt:3], @"snd", nil];
        NSArray *plan2 = [SVAlarmPlan planForAlarms:alarms snooze:sn now:now tz:TZ];
        NSDictionary *sp = [plan2 lastObject];
        check([plan2 count] == 9 && [[sp objectForKey:SVP_SNOOZE] boolValue] && [[sp objectForKey:SVP_SOUND] isEqualToString:@"sveglia_campana.wav"]
              && [[sp objectForKey:SVP_FIRE] timeIntervalSinceDate:now] == 540 && ![[sp objectForKey:SVP_REPEATS] boolValue], @"notifiche: il posticipo aggiunge una notifica con lo stesso suono, 9 minuti dopo");
        NSDictionary *old = [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithDouble:[now timeIntervalSince1970] - 5], @"fire", [NSNumber numberWithInt:6], @"h", [NSNumber numberWithInt:30], @"m", [NSNumber numberWithInt:3], @"snd", nil];
        check([[SVAlarmPlan planForAlarms:alarms snooze:old now:now tz:TZ] count] == 8, @"notifiche: un posticipo gia' passato non viene programmato");
        // limite: 4 sveglie tutti i giorni + posticipo
        NSMutableArray *full = [NSMutableArray array]; int k; for (k = 0; k < 4; k++) [full addObject:A(6 + k, 0, SV_DAYS_ALL, k, YES)];
        NSArray *p3 = [SVAlarmPlan planForAlarms:full snooze:sn now:now tz:TZ];
        check([p3 count] == 29 && [p3 count] <= SV_NOTIF_LIMIT, [NSString stringWithFormat:@"notifiche: caso peggiore 4 x 7 + 1 = %lu <= 64", (unsigned long)[p3 count]]);
        NSMutableArray *huge = [NSMutableArray array]; for (k = 0; k < 4; k++) [huge addObject:[full objectAtIndex:k]];
        check([[SVAlarmPlan planForAlarms:[huge arrayByAddingObjectsFromArray:huge] snooze:sn now:now tz:TZ] count] <= SV_NOTIF_LIMIT, @"notifiche: anche con dati anomali mai oltre 64");
        // finto centro notifiche: ogni modifica RIMPIAZZA tutto
        NSMutableDictionary *pending = [NSMutableDictionary dictionary];
        NSArray *pl = [SVAlarmPlan planForAlarms:alarms snooze:nil now:now tz:TZ];
        [pending removeAllObjects]; for (i = 0; i < [pl count]; i++) [pending setObject:[pl objectAtIndex:i] forKey:[[pl objectAtIndex:i] objectForKey:SVP_ID]];
        NSMutableArray *edited = [NSMutableArray arrayWithArray:alarms]; [[edited objectAtIndex:0] setEnabled:NO];
        pl = [SVAlarmPlan planForAlarms:edited snooze:nil now:now tz:TZ];
        [pending removeAllObjects]; for (i = 0; i < [pl count]; i++) [pending setObject:[pl objectAtIndex:i] forKey:[[pl objectAtIndex:i] objectForKey:SVP_ID]];
        BOOL leftover = NO; for (NSString *kid in [pending allKeys]) if ([kid hasPrefix:@"sveglia.0."]) leftover = YES;
        check(!leftover && [pending count] == 3, @"finto centro: spengo la sveglia 1 -> sparisce subito dall'elenco (restano 3)");
    }

    // ===== 1.0.6: Volume sveglia =====
    {
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        SVAlarmStore *st = [[[SVAlarmStore alloc] initWithStorage:d] autorelease];
        check(near([st volume], 0.8f) && near(SV_VOLUME_DEFAULT, 0.8f), @"volume: predefinito 80%");
        [st setVolume:0.55f]; check(near([st volume], 0.55f), @"volume: salvato e riletto (0,55)");
        SVAlarmStore *st2 = [[[SVAlarmStore alloc] initWithStorage:d] autorelease];
        check(near([st2 volume], 0.55f), @"volume: persiste (nuova istanza sullo stesso archivio)");
        [st setVolume:1.7f]; check(near([st volume], 1.0f), @"volume: sopra 1 -> 1");
        [st setVolume:-0.4f]; check(near([st volume], 0.0f), @"volume: sotto 0 -> 0");
        [d setObject:@"abc" forKey:@"sveglie.volume.v1"]; check(near([st volume], 0.8f), @"volume: valore non numerico -> predefinito");
        [d setObject:[NSNumber numberWithFloat:7.0f] forKey:@"sveglie.volume.v1"]; check(near([st volume], 1.0f), @"volume: valore salvato fuori scala (7) -> 1");
        [d setObject:[NSNumber numberWithDouble:0.0/0.0] forKey:@"sveglie.volume.v1"]; check(near([st volume], 0.8f), @"volume: NaN -> predefinito");
        check(near([SVVolumeSession clamp:0.5f], 0.5f) && near([SVVolumeSession clamp:2], 1) && near([SVVolumeSession clamp:-1], 0) && near([SVVolumeSession clamp:0.0/0.0], 0.8f), @"volume: clamp 0...1");
        check([st savedVolume] < 0, @"volume salvato: niente in sospeso all'inizio");
        [st setSavedVolume:0.25f]; check(near([st savedVolume], 0.25f), @"volume salvato: scritto");
        [st setSavedVolume:-1]; check([st savedVolume] < 0, @"volume salvato: cancellato");
        [d setObject:[NSNumber numberWithFloat:3.0f] forKey:@"sveglie.volumeSalvato.v1"]; check([st savedVolume] < 0, @"volume salvato: valore fuori scala ignorato");
        check([[d allKeys] indexOfObject:@"sveglie.volume.v1"] != NSNotFound, @"volume: chiave sveglie.volume.v1 in NSUserDefaults");
    }
    {   // salita
        check(near([SVVolumeSession levelForElapsed:0 fade:10 target:0.8f], 0.12f), @"salita: all'inizio 15% del livello (0,12)");
        check(near([SVVolumeSession levelForElapsed:5 fade:10 target:0.8f], 0.8f * (0.15f + 0.85f * 0.5f)), @"salita: a meta' lineare");
        check(near([SVVolumeSession levelForElapsed:10 fade:10 target:0.8f], 0.8f) && near([SVVolumeSession levelForElapsed:99 fade:10 target:0.8f], 0.8f), @"salita: dopo 10 s resta al livello");
        check(near([SVVolumeSession levelForElapsed:-3 fade:10 target:0.8f], 0.12f), @"salita: tempo negativo -> inizio");
        check(near([SVVolumeSession levelForElapsed:0 fade:0 target:0.8f], 0.8f), @"salita: durata 0 -> subito il livello");
        check(near([SVVolumeSession levelForElapsed:4 fade:10 target:5.0f], 0.15f + 0.85f * 0.4f), @"salita: livello > 1 limitato a 1");
        float prev = -1; BOOL mono = YES; double t;
        for (t = 0; t <= 12; t += 0.5) { float l = [SVVolumeSession levelForElapsed:t fade:10 target:0.8f]; if (l < prev - 1e-6 || l > 0.8f + 1e-6) mono = NO; prev = l; }
        check(mono, @"salita: sempre crescente e mai sopra il livello");
    }
    {   // salva / alza / rimetti
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        SVAlarmStore *st = [[[SVAlarmStore alloc] initWithStorage:d] autorelease];
        MockVol *m = [[[MockVol alloc] init] autorelease];
        SVVolumeSession *v = [[[SVVolumeSession alloc] initWithStore:st backend:m] autorelease];
        BOOL ctl = [v beginWithFade:10];
        check(ctl && near([st savedVolume], 0.3f) && near(m->cur, 0.12f) && v.active, @"suona: salva il volume (0,3) e parte dal 15% del livello 80% (0,12), anche se il volume era piu' alto del punto di partenza");
        [v tickAtElapsed:5 fade:10]; check(near(m->cur, 0.8f * 0.575f), @"suona: a 5 s il volume sale");
        BOOL done = [v tickAtElapsed:10 fade:10]; check(done && near(m->cur, 0.8f), @"suona: a 10 s raggiunge il livello 80%");
        [v restore]; check(near(m->cur, 0.3f) && [st savedVolume] < 0 && !v.active, @"Stop: rimette 0,3 e cancella il salvataggio");
        // volume di sistema gia' al massimo: il livello sveglia vale comunque (assoluto)
        m->cur = 1.0f; [m->writes removeAllObjects];
        [v beginWithFade:10]; [v tickAtElapsed:10 fade:10];
        check(near(m->cur, 0.8f) && near([st savedVolume], 1.0f), @"con volume di sistema 100% il livello sveglia e' 80% (assoluto) e si salva 100%");
        [v restore]; check(near(m->cur, 1.0f), @"... e si rimette 100%");
        // volume a 0 (telefono muto): sale comunque
        m->cur = 0.0f; [v beginWithFade:10]; [v tickAtElapsed:10 fade:10];
        check(near(m->cur, 0.8f) && near([st savedVolume], 0.0f), @"con volume di sistema 0 sale a 80% e il salvato e' 0 (non si confonde con 'nessun salvataggio')");
        [v restore]; check(near(m->cur, 0.0f) && [st savedVolume] < 0, @"... e si rimette 0");
        // Posticipa: ripete salva/alza/rimetti, ogni volta dal volume di quel momento
        m->cur = 0.4f; [v beginWithFade:10]; [v tickAtElapsed:10 fade:10]; [v restore];
        m->cur = 0.2f; [v beginWithFade:10]; [v tickAtElapsed:10 fade:10];
        check(near([st savedVolume], 0.2f) && near(m->cur, 0.8f), @"posticipo: la seconda suoneria salva il volume di allora (0,2)");
        [v restore]; check(near(m->cur, 0.2f), @"posticipo: rimesso 0,2");
        // riavvio della stessa suoneria (interruzione/telefonata) con salvataggio in sospeso: non si sovrascrive col volume alzato
        m->cur = 0.35f; [v beginWithFade:10]; [v tickAtElapsed:10 fade:10];
        [v beginWithFade:10];
        check(near([st savedVolume], 0.35f), @"nuovo begin con salvataggio in sospeso: resta il volume originale (0,35), non quello alzato");
        [v restore]; check(near(m->cur, 0.35f), @"... rimesso 0,35");
        // restore senza begin: nessun effetto
        [m->writes removeAllObjects]; [v restore]; check([m->writes count] == 0, @"restore senza suoneria: non scrive nulla");
        // livello cambiato dallo slider mentre sale: il tick usa il valore nuovo
        m->cur = 0.5f; [v beginWithFade:10]; [st setVolume:0.4f]; [v tickAtElapsed:10 fade:10];
        check(near(m->cur, 0.4f), @"se il Volume sveglia cambia durante la salita, il tick usa il valore nuovo");
        [v restore];
    }
    {   // guasti
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        SVAlarmStore *st = [[[SVAlarmStore alloc] initWithStorage:d] autorelease];
        MockVol *m = [[[MockVol alloc] init] autorelease];
        SVVolumeSession *v = [[[SVVolumeSession alloc] initWithStore:st backend:m] autorelease];
        m->canWrite = NO;
        BOOL ctl = [v beginWithFade:10];
        check(!ctl && !v.active && [st savedVolume] < 0 && near(m->cur, 0.3f), @"scrittura impossibile: begin torna NO, niente salvataggio, volume intatto (l'app ripiega sul player)");
        [v restore]; check(near(m->cur, 0.3f), @"scrittura impossibile: restore non fa danni");
        m->canWrite = YES; m->canRead = NO;
        ctl = [v beginWithFade:10];
        check(ctl && [st savedVolume] < 0 && v.active, @"lettura impossibile: alza lo stesso, ma non puo' rimettere (nessun salvataggio)");
        [v restore]; check(near(m->cur, 0.12f) && !v.active, @"lettura impossibile: restore non inventa un valore");
    }
    {   // chiusura con volume alzato -> rimesso al lancio
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        SVAlarmStore *st = [[[SVAlarmStore alloc] initWithStorage:d] autorelease];
        MockVol *m = [[[MockVol alloc] init] autorelease];
        SVVolumeSession *v = [[[SVVolumeSession alloc] initWithStore:st backend:m] autorelease];
        m->cur = 0.3f; [v beginWithFade:10]; [v tickAtElapsed:10 fade:10];       // l'app muore qui: salvato 0,3 resta nello store
        SVAlarmStore *st2 = [[[SVAlarmStore alloc] initWithStorage:d] autorelease];
        SVVolumeSession *v2 = [[[SVVolumeSession alloc] initWithStore:st2 backend:m] autorelease];
        [v2 restorePendingAtLaunch];
        check(near(m->cur, 0.3f) && [st2 savedVolume] < 0, @"lancio dopo chiusura con volume alzato: rimesso 0,3");
        m->cur = 0.3f; [v beginWithFade:10]; [v tickAtElapsed:10 fade:10]; m->cur = 0.1f;   // poi l'utente abbassa a mano
        [v2 restorePendingAtLaunch];
        check(near(m->cur, 0.1f) && [st2 savedVolume] < 0, @"lancio: se l'utente ha gia' abbassato a mano (0,1 <= salvato), non si tocca");
        [v2 restorePendingAtLaunch]; check(near(m->cur, 0.1f), @"lancio senza nulla in sospeso: nessuna scrittura");
    }

    // ===== 1.0.7: keep-alive, suoneria armata, interruzioni =====
    {
        NSDate *now = Z(2026, 12, 7, 6, 0, 0, 3600);
        NSArray *none = [NSArray array];
        check(![SVAlarmAudioPolicy keepAliveWantedForAlarms:none snooze:nil now:now], @"keep-alive: nessuna sveglia -> spento");
        check(![SVAlarmAudioPolicy keepAliveWantedForAlarms:[NSArray arrayWithObjects:A(6, 30, MON, 0, NO), A(7, 0, 0, 1, NO), nil] snooze:nil now:now], @"keep-alive: sveglie tutte spente -> spento");
        check([SVAlarmAudioPolicy keepAliveWantedForAlarms:[NSArray arrayWithObjects:A(6, 30, MON, 0, NO), A(7, 0, 0, 1, YES), nil] snooze:nil now:now], @"keep-alive: una sveglia accesa -> acceso");
        check([SVAlarmAudioPolicy keepAliveWantedForAlarms:[NSArray arrayWithObject:A(7, 0, 0, 1, YES)] snooze:nil now:now], @"keep-alive: anche una sola 'una volta sola' accesa -> acceso");
        NSDictionary *sn = [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithDouble:[now timeIntervalSince1970] + 300], @"fire", [NSNumber numberWithInt:6], @"h", [NSNumber numberWithInt:0], @"m", [NSNumber numberWithInt:0], @"snd", nil];
        check([SVAlarmAudioPolicy keepAliveWantedForAlarms:none snooze:sn now:now], @"keep-alive: sveglie spente ma posticipo in attesa -> acceso");
        NSDictionary *snOld = [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithDouble:[now timeIntervalSince1970] - 200], @"fire", [NSNumber numberWithInt:6], @"h", [NSNumber numberWithInt:0], @"m", [NSNumber numberWithInt:0], @"snd", nil];
        check([SVAlarmAudioPolicy keepAliveWantedForAlarms:none snooze:snOld now:now], @"keep-alive: posticipo scaduto da 200 s (ancora recuperabile) -> acceso");
        NSDictionary *snVeryOld = [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithDouble:[now timeIntervalSince1970] - 400], @"fire", [NSNumber numberWithInt:6], @"h", [NSNumber numberWithInt:0], @"m", [NSNumber numberWithInt:0], @"snd", nil];
        check(![SVAlarmAudioPolicy keepAliveWantedForAlarms:none snooze:snVeryOld now:now], @"keep-alive: posticipo scaduto da 400 s -> spento");
        check(![SVAlarmAudioPolicy keepAliveWantedForAlarms:none snooze:[NSDictionary dictionaryWithObject:@"x" forKey:@"fire"] now:now], @"keep-alive: posticipo malformato -> spento");
        // eventi: abilita, disabilita, elimina, una volta sola che scatta
        SVAlarm *one = A(7, 0, 0, 1, YES);
        NSMutableArray *list = [NSMutableArray arrayWithObject:one];
        BOOL w1 = [SVAlarmAudioPolicy keepAliveWantedForAlarms:list snooze:nil now:now];
        one.enabled = NO;
        BOOL w2 = [SVAlarmAudioPolicy keepAliveWantedForAlarms:list snooze:nil now:now];
        one.enabled = YES; [list removeAllObjects];
        BOOL w3 = [SVAlarmAudioPolicy keepAliveWantedForAlarms:list snooze:nil now:now];
        check(w1 && !w2 && !w3, @"keep-alive: abilita -> acceso, disabilita -> spento, elimina -> spento");
        // una volta sola che scatta: l'engine la spegne -> senza posticipo il keep-alive si spegne, con posticipo resta
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        SVAlarmEngine *eng = engineWith(d, [NSArray arrayWithObject:A(7, 0, 0, 1, YES)]);
        NSDate *t0 = Z(2026, 12, 7, 6, 59, 0, 3600);
        SVAlarmStore *st = [eng valueForKey:@"_store"];
        NSMutableArray *al = [NSMutableArray arrayWithArray:[st alarms]]; [[al objectAtIndex:0] armAt:t0]; [st saveAlarms:al];
        SVRingEvent *ev = [eng checkAt:Z(2026, 12, 7, 7, 0, 1, 3600)];
        check(ev != nil && ![SVAlarmAudioPolicy keepAliveWantedForAlarms:[st alarms] snooze:[st snooze] now:Z(2026, 12, 7, 7, 0, 2, 3600)], @"keep-alive: la sveglia una volta sola scatta e si spegne -> keep-alive spento");
        [eng snooze:ev at:Z(2026, 12, 7, 7, 0, 5, 3600)];
        check([SVAlarmAudioPolicy keepAliveWantedForAlarms:[st alarms] snooze:[st snooze] now:Z(2026, 12, 7, 7, 0, 6, 3600)], @"keep-alive: ... ma con il posticipo salvato resta acceso");
        [eng clearSnooze];
        check(![SVAlarmAudioPolicy keepAliveWantedForAlarms:[st alarms] snooze:[st snooze] now:Z(2026, 12, 7, 7, 0, 7, 3600)], @"keep-alive: Stop (posticipo cancellato) -> spento");
    }
    {   // decisione di armare
        NSDate *T = Z(2026, 12, 7, 6, 30, 0, 3600);
        check([SVAlarmAudioPolicy shouldArmFire:T now:[T dateByAddingTimeInterval:-5] armed:nil keepAliveHealthy:YES], @"armare: a 5 s dall'ora, keep-alive sano -> si'");
        check([SVAlarmAudioPolicy shouldArmFire:T now:[T dateByAddingTimeInterval:-0.2] armed:nil keepAliveHealthy:YES], @"armare: a 0,2 s dall'ora -> si'");
        check(![SVAlarmAudioPolicy shouldArmFire:T now:[T dateByAddingTimeInterval:-6] armed:nil keepAliveHealthy:YES], @"armare: a 6 s -> ancora no");
        check(![SVAlarmAudioPolicy shouldArmFire:T now:[T dateByAddingTimeInterval:-3] armed:nil keepAliveHealthy:NO], @"armare: keep-alive NON sano (es. interruzione) -> no: la notifica col suono resta com'e'");
        check(![SVAlarmAudioPolicy shouldArmFire:T now:[T dateByAddingTimeInterval:1] armed:nil keepAliveHealthy:YES], @"armare: ora gia' passata -> no");
        check(![SVAlarmAudioPolicy shouldArmFire:T now:[T dateByAddingTimeInterval:-3] armed:T keepAliveHealthy:YES], @"armare: gia' armata per la stessa ora -> no");
        check([SVAlarmAudioPolicy shouldArmFire:T now:[T dateByAddingTimeInterval:-3] armed:[T dateByAddingTimeInterval:-86400] keepAliveHealthy:YES], @"armare: armata per ieri -> si' per oggi");
        check(![SVAlarmAudioPolicy shouldArmFire:nil now:T armed:nil keepAliveHealthy:YES], @"armare: nessuna prossima sveglia -> no");
    }
    {   // piano con suoneria armata (finto centro notifiche)
        NSDate *T = Z(2026, 12, 7, 6, 30, 0, 3600);                       // lunedi'
        NSDate *now = [T dateByAddingTimeInterval:-4];
        SVAlarm *a = A(6, 30, MON | TUE | WED | THU | FRI, 2, YES);
        NSArray *alarms = [NSArray arrayWithObject:a];
        NSDate *safety = [T dateByAddingTimeInterval:60];
        NSArray *plain = [SVAlarmPlan planForAlarms:alarms snooze:nil now:now tz:TZ];
        NSArray *armedPlan = [SVAlarmPlan planForAlarms:alarms snooze:nil now:now tz:TZ armed:T safety:safety];
        NSArray *noArm = [SVAlarmPlan planForAlarms:alarms snooze:nil now:now tz:TZ armed:nil safety:safety];
        check([plain count] == 5 && [noArm count] == 5, @"piano armato: senza armamento e' il piano normale (5 voci), la rete non compare da sola");
        NSMutableDictionary *byId = [NSMutableDictionary dictionary]; NSUInteger i;
        for (i = 0; i < [armedPlan count]; i++) [byId setObject:[armedPlan objectAtIndex:i] forKey:[[armedPlan objectAtIndex:i] objectForKey:SVP_ID]];
        check([armedPlan count] == 7 && [byId objectForKey:@"sveglia.0.g2"] == nil, @"piano armato: lunedi' perde la ripetizione col suono (4 giorni + continuazione + muta + rete = 7 voci)");
        NSDictionary *sett = [byId objectForKey:@"sveglia.0.g2.sett"], *muta = [byId objectForKey:@"sveglia.0.muta"], *rete = [byId objectForKey:SVP_ID_SAFETY];
        check(sett && ![[sett objectForKey:SVP_REPEATS] boolValue] && [loc([sett objectForKey:SVP_FIRE]) isEqualToString:@"2026-12-14 06:30:00"] && [[sett objectForKey:SVP_SOUND] isEqualToString:@"sveglia_alba.wav"] && ![[sett objectForKey:SVP_SILENT] boolValue], @"piano armato: continuazione col suono lunedi' 14/12 06:30, non ripetuta");
        check(muta && [[muta objectForKey:SVP_SILENT] boolValue] && [loc([muta objectForKey:SVP_FIRE]) isEqualToString:@"2026-12-07 06:30:00"] && [[muta objectForKey:SVP_HOUR] intValue] == 6 && [[muta objectForKey:SVP_MINUTE] intValue] == 30 && [[muta objectForKey:SVP_DAY] intValue] == 7, @"piano armato: notifica muta alle 06:30 di lunedi'");
        check(rete && ![[rete objectForKey:SVP_SILENT] boolValue] && [[rete objectForKey:SVP_SNOOZE] boolValue] && [[rete objectForKey:SVP_FIRE] isEqual:safety] && [[rete objectForKey:SVP_SOUND] isEqualToString:@"sveglia_alba.wav"], @"piano armato: rete di sicurezza col suono a ora + 60 s (trigger a intervallo)");
        // nessuna voce COL SUONO scatta alla stessa ora (entro 1 s) dell'occorrenza armata: niente doppio suono
        int soundAtT = 0, silentAtT = 0;
        for (i = 0; i < [armedPlan count]; i++) {
            NSDictionary *e = [armedPlan objectAtIndex:i];
            BOOL rep = [[e objectForKey:SVP_REPEATS] boolValue];
            NSDate *f = rep ? [SVAlarmTime nextFireForAlarm:a after:[T dateByAddingTimeInterval:-1] tz:TZ] : [e objectForKey:SVP_FIRE];
            if (rep) { SVAlarm *o = [a clone]; o.days = 1 << (([[e objectForKey:SVP_WEEKDAY] intValue] + 5) % 7); f = [SVAlarmTime nextFireForAlarm:o after:[T dateByAddingTimeInterval:-1] tz:TZ]; }
            if (f && fabs([f timeIntervalSinceDate:T]) < 1) { if ([[e objectForKey:SVP_SILENT] boolValue]) silentAtT++; else soundAtT++; }
        }
        check(soundAtT == 0 && silentAtT == 1, @"piano armato: alle 06:30 di lunedi' nessuna notifica col suono (0) e una muta (1)");
        // il normale invece suona a T: confronto
        int plainSoundAtT = 0;
        for (i = 0; i < [plain count]; i++) { NSDictionary *e = [plain objectAtIndex:i]; id f = [e objectForKey:SVP_FIRE]; if ([f isKindOfClass:[NSDate class]] && fabs([f timeIntervalSinceDate:T]) < 1) plainSoundAtT++; }
        check(plainSoundAtT == 1, @"piano normale: una notifica col suono alle 06:30 di lunedi'");
        // alla riprogrammazione dopo la suoneria (nessun armamento) la ripetizione di lunedi' torna
        NSArray *after = [SVAlarmPlan planForAlarms:alarms snooze:nil now:[T dateByAddingTimeInterval:30] tz:TZ];
        BOOL hasMon = NO; for (i = 0; i < [after count]; i++) if ([[[after objectAtIndex:i] objectForKey:SVP_ID] isEqualToString:@"sveglia.0.g2"] && [[[after objectAtIndex:i] objectForKey:SVP_REPEATS] boolValue]) hasMon = YES;
        check(hasMon && [after count] == 5, @"dopo la suoneria: ripetizione settimanale di lunedi' ripristinata (5 voci, nessuna rete/muta)");
        // una volta sola
        SVAlarm *ot = A(6, 30, 0, 1, YES);
        NSArray *p1 = [SVAlarmPlan planForAlarms:[NSArray arrayWithObject:ot] snooze:nil now:now tz:TZ armed:T safety:safety];
        NSMutableArray *ids = [NSMutableArray array]; for (i = 0; i < [p1 count]; i++) [ids addObject:[[p1 objectAtIndex:i] objectForKey:SVP_ID]];
        check([p1 count] == 2 && [ids containsObject:@"sveglia.0.muta"] && [ids containsObject:SVP_ID_SAFETY] && ![ids containsObject:@"sveglia.0.una"], @"piano armato: una volta sola -> niente notifica col suono a ora, solo muta + rete");
        ot.enabled = NO;
        check([[SVAlarmPlan planForAlarms:[NSArray arrayWithObject:ot] snooze:nil now:now tz:TZ armed:T safety:safety] count] == 0, @"piano armato: sveglia spenta nel frattempo -> nessuna voce (neanche la rete)");
        // posticipo armato
        NSDate *sf = [T dateByAddingTimeInterval:0];
        NSDictionary *snz = [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithDouble:[sf timeIntervalSince1970]], @"fire", [NSNumber numberWithInt:6], @"h", [NSNumber numberWithInt:21], @"m", [NSNumber numberWithInt:3], @"snd", nil];
        NSArray *p2 = [SVAlarmPlan planForAlarms:[NSArray array] snooze:snz now:now tz:TZ armed:sf safety:safety];
        [ids removeAllObjects]; for (i = 0; i < [p2 count]; i++) [ids addObject:[[p2 objectAtIndex:i] objectForKey:SVP_ID]];
        check([p2 count] == 2 && [ids containsObject:@"sveglia.posticipo.muta"] && [ids containsObject:SVP_ID_SAFETY] && ![ids containsObject:@"sveglia.posticipo"], @"piano armato: posticipo -> muta + rete, niente notifica col suono a ora");
        for (i = 0; i < [p2 count]; i++) if ([[[p2 objectAtIndex:i] objectForKey:SVP_ID] isEqualToString:SVP_ID_SAFETY]) check([[[p2 objectAtIndex:i] objectForKey:SVP_SOUND] isEqualToString:@"sveglia_campana.wav"], @"piano armato: la rete del posticipo usa il suono del posticipo");
        // due sveglie alla stessa ora
        NSArray *two = [NSArray arrayWithObjects:A(6, 30, MON, 0, YES), A(6, 30, MON, 3, YES), nil];
        NSArray *p3 = [SVAlarmPlan planForAlarms:two snooze:nil now:now tz:TZ armed:T safety:safety];
        int nm = 0, nr = 0, ns = 0; for (i = 0; i < [p3 count]; i++) { NSString *k = [[p3 objectAtIndex:i] objectForKey:SVP_ID]; if ([k hasSuffix:@".muta"]) nm++; if ([k isEqualToString:SVP_ID_SAFETY]) nr++; if ([k hasSuffix:@".sett"]) ns++; }
        check(nm == 2 && nr == 1 && ns == 2, @"piano armato: due sveglie alla stessa ora -> 2 mute, 2 continuazioni, UNA rete");
        // armata ma l'occorrenza non corrisponde a nessuna sveglia
        check([[SVAlarmPlan planForAlarms:alarms snooze:nil now:now tz:TZ armed:[T dateByAddingTimeInterval:3600] safety:safety] count] == 5, @"piano armato: ora che non corrisponde a nessuna sveglia -> piano normale");
        // limite 64 con tutto armato
        NSMutableArray *full = [NSMutableArray array]; int k;
        for (k = 0; k < 4; k++) [full addObject:A(6, 30, SV_DAYS_ALL, k, YES)];
        NSArray *p4 = [SVAlarmPlan planForAlarms:full snooze:snz now:now tz:TZ armed:T safety:safety];
        check([p4 count] <= SV_NOTIF_LIMIT, [NSString stringWithFormat:@"piano armato: caso peggiore %lu voci <= 64", (unsigned long)[p4 count]]);
        // ora legale: domenica 21/3/2027 06:30 armata -> continuazione domenica 28/3 alle 06:30 locali (CEST = 04:30 UTC)
        NSDate *T2 = Z(2027, 3, 21, 6, 30, 0, 3600);
        NSArray *p5 = [SVAlarmPlan planForAlarms:[NSArray arrayWithObject:A(6, 30, SUN, 0, YES)] snooze:nil now:[T2 dateByAddingTimeInterval:-3] tz:TZ armed:T2 safety:[T2 dateByAddingTimeInterval:60]];
        NSDictionary *s5 = nil; for (i = 0; i < [p5 count]; i++) if ([[[p5 objectAtIndex:i] objectForKey:SVP_ID] hasSuffix:@".sett"]) s5 = [p5 objectAtIndex:i];
        check(s5 && [loc([s5 objectForKey:SVP_FIRE]) isEqualToString:@"2027-03-28 06:30:00"] && [[s5 objectForKey:SVP_FIRE] isEqual:Z(2027, 3, 28, 6, 30, 0, 7200)], @"piano armato: la continuazione attraversa l'ora legale (28/3/2027 06:30 CEST)");
    }
    {   // ciclo di vita della suoneria armata (SVRingGuard) con una linea del tempo
        NSDate *T = Z(2026, 12, 7, 6, 30, 0, 3600);
        SVRingGuard *g = [[[SVRingGuard alloc] init] autorelease];
        check(![g armIfDue:T now:[T dateByAddingTimeInterval:-30] healthy:YES], @"linea del tempo: a -30 s non si arma");
        check([g armIfDue:T now:[T dateByAddingTimeInterval:-5] healthy:YES] && [g.armed isEqual:T] && [g.safety isEqual:[T dateByAddingTimeInterval:60]] && !g.ringing, @"linea del tempo: a -5 s si arma, rete a +60 s");
        check(![g armIfDue:T now:[T dateByAddingTimeInterval:-3] healthy:YES], @"linea del tempo: il controllo successivo non riarma");
        BOOL late = [g beganFire:T now:[T dateByAddingTimeInterval:0.2]];
        check(!late && g.ringing && [g.safety isEqual:[T dateByAddingTimeInterval:60.2]], @"linea del tempo: il suono parte a +0,2 s -> rete spostata a +60,2 s");
        check([g pushIfDueAt:[T dateByAddingTimeInterval:10]] == nil, @"linea del tempo: a +10 s la rete non si sposta (meno di 20 s)");
        NSDate *p1 = [g pushIfDueAt:[T dateByAddingTimeInterval:21]];
        check(p1 && [p1 isEqual:[T dateByAddingTimeInterval:81]], @"linea del tempo: a +21 s la rete si sposta a +81 s");
        NSDate *p2 = [g pushIfDueAt:[T dateByAddingTimeInterval:45]];
        check(p2 && [p2 isEqual:[T dateByAddingTimeInterval:105]], @"linea del tempo: a +45 s di nuovo (+105 s): finche' l'app e' viva la rete non scatta mai");
        [g reset];
        check(g.armed == nil && g.safety == nil && !g.ringing, @"linea del tempo: Stop/Posticipa -> tutto azzerato (rete cancellata dal piano normale)");
        // l'app muore mentre suona: la rete resta a +60 s dall'ultimo spostamento
        SVRingGuard *g2 = [[[SVRingGuard alloc] init] autorelease];
        [g2 armIfDue:T now:[T dateByAddingTimeInterval:-4] healthy:YES]; [g2 beganFire:T now:T]; [g2 pushIfDueAt:[T dateByAddingTimeInterval:25]];
        NSDate *lastSafety = g2.safety;
        check([lastSafety timeIntervalSinceDate:[T dateByAddingTimeInterval:25]] == 60, @"app uccisa mentre suona: la notifica col suono arriva al piu' 60 s dopo l'ultimo battito (qui +85 s)");
        // il suono non parte
        SVRingGuard *g3 = [[[SVRingGuard alloc] init] autorelease];
        [g3 armIfDue:T now:[T dateByAddingTimeInterval:-4] healthy:YES];
        NSDate *fs = [g3 failedAt:[T dateByAddingTimeInterval:0.5]];
        check([fs isEqual:[T dateByAddingTimeInterval:3.5]] && g3.armed == nil && !g3.ringing && [g3 pushIfDueAt:[T dateByAddingTimeInterval:30]] == nil, @"suono non parte: la notifica col suono arriva dopo 3 s e non viene piu' spostata");
        // armata ma non succede nulla (es. sveglia spenta)
        SVRingGuard *g4 = [[[SVRingGuard alloc] init] autorelease];
        [g4 armIfDue:T now:[T dateByAddingTimeInterval:-4] healthy:YES];
        [g4 expireStaleAt:[T dateByAddingTimeInterval:3]]; BOOL still = g4.armed != nil;
        [g4 expireStaleAt:[T dateByAddingTimeInterval:6]];
        check(still && g4.armed == nil, @"armata e poi niente: dopo 5 s dall'ora lo stato scade (la rete resta nel piano e fa il suo)");
        // suono partito senza armamento (tardi)
        SVRingGuard *g5 = [[[SVRingGuard alloc] init] autorelease];
        check([g5 beganFire:T now:[T dateByAddingTimeInterval:1]] && g5.ringing && [g5.armed isEqual:T], @"suono partito senza armamento: segnalato (piano da rifare) e armato ora");
        // posticipo: dopo Posticipa la ripetizione riparte: nuova occorrenza = ora + 540 s armabile di nuovo
        NSDate *T3 = [T dateByAddingTimeInterval:540 + 12];
        check([g armIfDue:T3 now:[T3 dateByAddingTimeInterval:-5] healthy:YES], @"posticipo: la nuova occorrenza (+9 min) si arma di nuovo");
    }
    {   // macchina a stati delle interruzioni
        SVAudioStateMachine *sm = [[[SVAudioStateMachine alloc] init] autorelease];
        sm.wantKeepAlive = YES;
        check([sm interruptionBegan] == 0 && sm.interrupted, @"interruzione: inizio -> nessuna azione, stato 'interrotto'");
        check([sm interruptionEnded] == SVAudioActResumeKeepAlive && !sm.interrupted, @"interruzione: fine con solo keep-alive -> riparte il keep-alive");
        sm.ringing = YES; [sm interruptionBegan];
        check([sm interruptionEnded] == (SVAudioActResumeRing | SVAudioActResumeKeepAlive), @"interruzione durante una suoneria vera: a fine interruzione riparte la suoneria (e il keep-alive)");
        sm.ringing = YES; [sm interruptionBegan]; sm.ringing = NO;
        check([sm interruptionEnded] == SVAudioActResumeKeepAlive, @"suoneria fermata durante l'interruzione: NON riparte");
        sm.wantKeepAlive = NO; sm.ringing = NO; [sm interruptionBegan];
        check([sm interruptionEnded] == 0, @"interruzione senza sveglie accese e senza suoneria: niente da riprendere");
        sm.ringing = YES; sm.wantKeepAlive = NO; [sm interruptionBegan];
        check([sm interruptionEnded] == SVAudioActResumeRing, @"suoneria del una-volta-sola (keep-alive spento): riparte lo stesso");
        sm.wantKeepAlive = YES; sm.ringing = NO;
        check([sm mediaServicesReset] == (SVAudioActRebuild | SVAudioActResumeKeepAlive), @"reset dei servizi multimediali: si ricrea tutto e riparte il keep-alive");
        sm.ringing = YES;
        check([sm mediaServicesReset] == (SVAudioActRebuild | SVAudioActResumeRing | SVAudioActResumeKeepAlive), @"reset durante la suoneria: si ricrea e riparte la suoneria");
        sm.ringing = NO; sm.wantKeepAlive = NO;
        check([sm mediaServicesReset] == SVAudioActRebuild, @"reset senza nulla di attivo: solo si ricrea");
        sm.wantKeepAlive = YES; sm.ringing = YES;
        check([sm routeChangeWithReason:2] == (SVAudioActResumeRing | SVAudioActResumeKeepAlive), @"cambio uscita (cuffie staccate): riparte tutto");
        check([sm routeChangeWithReason:1] != 0 && [sm routeChangeWithReason:6] != 0 && [sm routeChangeWithReason:7] != 0, @"cambio uscita: nuovo dispositivo / risveglio / nessuna uscita -> si riprende");
        check([sm routeChangeWithReason:3] == 0, @"cambio di categoria (lo facciamo noi): ignorato -> nessun ciclo");
        check([sm routeChangeWithReason:8] == 0 && [sm routeChangeWithReason:0] == 0 && [sm routeChangeWithReason:4] == 0, @"altri motivi (configurazione, sconosciuto, override): nessuna azione");
        [sm interruptionBegan];
        check([sm routeChangeWithReason:2] == 0, @"cambio uscita durante un'interruzione: aspetta la fine dell'interruzione");
        [sm interruptionEnded];
        check([sm interruptionEnded] != 0 && !sm.interrupted, @"doppia fine interruzione: sicura (ripete le azioni, nessun danno)");
    }

    printf("\n%d/%d prove superate\n", pass, pass + fail);
    [pool release];
    return fail ? 1 : 0;
}
