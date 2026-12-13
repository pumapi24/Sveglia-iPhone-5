// Elenco delle notifiche locali di riserva (per quando l'app e' in secondo piano), calcolato senza UIKit
// ne' UserNotifications: i test lo provano con un finto "centro notifiche".
//  - sveglia con giorni: UNA notifica ripetuta ogni settimana per ogni giorno scelto (max 7 per sveglia);
//  - sveglia una volta sola: una notifica con data completa, non ripetuta;
//  - posticipo: una notifica con data completa.
// Massimo 4 x 7 + 1 = 29 voci, sempre sotto il limite di 64 di iOS (in ogni caso si taglia a SV_NOTIF_LIMIT).
#import <Foundation/Foundation.h>
#import "SVAlarm.h"

// chiavi di ogni voce
#define SVP_ID       @"id"        // identificatore della notifica
#define SVP_REPEATS  @"repeats"   // NSNumber BOOL
#define SVP_WEEKDAY  @"weekday"   // 1 = domenica ... 7 = sabato (solo se ripetuta; numerazione gregoriana di iOS)
#define SVP_YEAR     @"year"      // data locale (solo non ripetute)
#define SVP_MONTH    @"month"
#define SVP_DAY      @"day"
#define SVP_HOUR     @"hour"
#define SVP_MINUTE   @"minute"
#define SVP_FIRE     @"fire"      // NSDate della prossima volta
#define SVP_SOUND    @"sound"     // nome del file nel pacchetto
#define SVP_BODY     @"body"
#define SVP_SNOOZE   @"snooze"    // NSNumber BOOL: trigger a intervallo (posticipo, rete di sicurezza) invece che a data
#define SVP_SILENT   @"silent"    // NSNumber BOOL: notifica MUTA (solo banner, senza suono) con i tasti Stop/Posticipa (1.0.7)

// 1.0.7 - suoneria "armata": l'app e' viva (keep-alive) e suonera' da sola all'ora `armed`. Per quell'occorrenza la notifica
// COL SUONO viene sostituita da:
//   * una notifica MUTA alla stessa ora (banner "tocca per fermare", con i tasti Stop/Posticipa, id <...>.muta);
//   * per le sveglie con giorni, la ripetizione settimanale di quel giorno diventa una notifica singola col suono
//     alla settimana dopo (id <...>.sett): le altre settimane restano com'erano e la ripetizione si ripristina a fine suoneria;
//   * una RETE DI SICUREZZA: notifica col suono a `safety` (id sveglia.rete). Se l'app muore mentre suona, la notifica
//     arriva comunque (al massimo ~60 s dopo l'ora); finche' l'app e' viva la sposta in avanti, e la cancella a fine suoneria.
// Senza il tasto `armed` il risultato e' identico al piano normale.
#define SVP_ID_SAFETY @"sveglia.rete"
@interface SVAlarmPlan : NSObject
+ (NSArray *)planForAlarms:(NSArray *)alarms snooze:(NSDictionary *)snooze now:(NSDate *)now tz:(NSTimeZone *)tz;
+ (NSArray *)planForAlarms:(NSArray *)alarms snooze:(NSDictionary *)snooze now:(NSDate *)now tz:(NSTimeZone *)tz
                     armed:(NSDate *)armed safety:(NSDate *)safety;
@end
