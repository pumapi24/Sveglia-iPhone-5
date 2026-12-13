// Modello di una sveglia + elenco dei 6 suoni. Solo Foundation, niente blocchi ne' letterali:
// si compila anche sul box (GNUstep) per i test. Nessun accesso alla rete.
#import <Foundation/Foundation.h>

#define SV_ALARM_MAX       4      // sveglie al massimo
#define SV_SOUND_COUNT     6
#define SV_SNOOZE_SECONDS  540    // Posticipa = 9 minuti
#define SV_GRACE_SECONDS   300    // un'ora mancata si recupera solo entro 5 minuti (ritardo del timer, ritorno in primo piano)
#define SV_NOTIF_LIMIT     64     // limite iOS di notifiche locali in attesa

// Giorni: bit 0 = lunedi' ... bit 6 = domenica. Nessun bit = sveglia UNA VOLTA SOLA:
// suona alla prossima occorrenza dell'ora e poi si spegne da sola.
#define SV_DAYS_ALL        0x7F

@interface SVAlarm : NSObject {
    NSInteger _hour, _minute, _days, _sound;
    BOOL _enabled;
    double _armedAt;     // quando e' stata attivata/modificata (secondi dal 1970): prima di allora non suona
    double _lastRung;    // ultima ora di suoneria gia' gestita (secondi dal 1970), 0 = mai
}
@property (nonatomic, assign) NSInteger hour;      // 0-23
@property (nonatomic, assign) NSInteger minute;    // 0-59
@property (nonatomic, assign) NSInteger days;      // maschera giorni
@property (nonatomic, assign) NSInteger sound;     // 0 ... SV_SOUND_COUNT-1
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) double armedAt;
@property (nonatomic, assign) double lastRung;

+ (SVAlarm *)alarmFromDictionary:(NSDictionary *)d;   // nil se i dati non sono validi
- (NSDictionary *)dictionary;                          // solo tipi da property list
- (SVAlarm *)clone;
- (void)armAt:(NSDate *)now;                           // ripartenza: azzera lo storico
- (BOOL)isOneTime;
- (NSString *)timeString;                              // "06:30"
- (NSString *)daysSummary;                             // "Ogni giorno", "Lun Mar Mer", "Una volta"

+ (NSString *)soundTitle:(NSInteger)i;                 // "Campanelli"
+ (NSString *)soundFile:(NSInteger)i;                  // "sveglia_campanelli.wav" (nel pacchetto)
+ (NSString *)dayLetter:(NSInteger)i;                  // "L" "M" "M" "G" "V" "S" "D"
+ (NSString *)dayShort:(NSInteger)i;                   // "lun" ...
@end

// Una suoneria da far partire.
@interface SVRingEvent : NSObject {
    NSInteger _hour, _minute, _sound;
    NSDate *_fire;
    BOOL _snoozed;
}
@property (nonatomic, assign) NSInteger hour;
@property (nonatomic, assign) NSInteger minute;
@property (nonatomic, assign) NSInteger sound;
@property (nonatomic, retain) NSDate *fire;        // ora prevista della suoneria
@property (nonatomic, assign) BOOL snoozed;        // viene da un Posticipa
@end
