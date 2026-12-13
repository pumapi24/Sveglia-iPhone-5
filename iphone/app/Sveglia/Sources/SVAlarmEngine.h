// Decide QUANDO suona una sveglia. Solo Foundation, nessuna rete, nessun orologio interno:
// l'ora attuale e' sempre un argomento (cosi' i test controllano il tempo).
//
// Regole:
//  - una sveglia suona alla sua ora solo se quell'ora e' DOPO l'ultima volta che e' stata attivata/modificata
//    (armedAt) e dopo l'ultima suoneria gia' gestita (lastRung): niente suonerie doppie, niente suonerie
//    subito dopo averla accesa;
//  - il controllo e' "e' passata l'ora?" e non "e' esattamente adesso?": regge i ritardi del timer;
//  - se l'ora e' passata da non piu' di SV_GRACE_SECONDS (5 minuti) suona ancora (app tornata in primo
//    piano poco dopo); se e' piu' vecchia e' una sveglia PERSA: non suona, viene segnata e si avvisa;
//  - sveglia senza giorni = una volta sola: quando scatta (o viene persa) si spegne da sola;
//  - se l'orologio del telefono torna indietro non si riascolta nulla (il riferimento non supera "adesso").
#import <Foundation/Foundation.h>
#import "SVAlarmStore.h"
#import "SVAlarmTime.h"

@interface SVAlarmEngine : NSObject {
    SVAlarmStore *_store;
    NSTimeZone *_tz;
    NSString *_missedText;
    BOOL _nextWasSnooze;
}
@property (nonatomic, readonly) NSTimeZone *timeZone;
@property (nonatomic, readonly) BOOL nextWasSnooze;     // dopo nextFireAfter:, il risultato e' un posticipo?
- (id)initWithStore:(SVAlarmStore *)store timeZone:(NSTimeZone *)tz;
- (SVRingEvent *)checkAt:(NSDate *)now;                 // nil = niente da far suonare
- (NSDate *)nextFireAfter:(NSDate *)now;                // prossima suoneria (sveglie e posticipo), nil se nessuna
- (NSDate *)snooze:(SVRingEvent *)e at:(NSDate *)now;   // posticipa di SV_SNOOZE_SECONDS e salva
- (void)clearSnooze;
- (NSString *)takeMissedMessage;                         // "Sveglia delle 06:30 persa" una sola volta, poi nil
@end
