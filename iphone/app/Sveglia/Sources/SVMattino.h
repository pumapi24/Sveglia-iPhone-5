// 1.1 - Il "mattino" lato telefono:
//  - manda al hub le prossime suonerie (POST /sveglie): l'alba con le luci la fa il hub, anche a telefono addormentato;
//  - dopo Stop avvisa il hub (POST /sveglia/stop: piena luce) e fa partire il buongiorno parlato
//    (audio preparato dal hub; se non c'e', voce di iOS con il testo del hub; se il hub non risponde, solo l'ora);
//  - sveglia di prova (file ch.isan.sveglia.prova) per collaudare tutto in pochi minuti.
// Nessuna di queste chiamate tocca il controllo /ora (SVPollGate): un hub vecchio che risponde 403 non blocca nulla.
#import <Foundation/Foundation.h>

#define SV_PROVA_PATH @"/var/mobile/Library/Preferences/ch.isan.sveglia.prova"

@class SVRingEvent;
@interface SVMattino : NSObject
+ (SVMattino *)shared;
- (void)planChanged;                 // sveglie cambiate: sincronizza (dopo 2 s, raggruppando)
- (void)beat;                        // ogni ~5 s (anche in secondo piano): risincronizza ogni 10 min o se fallita
- (void)ringStarted:(SVRingEvent *)e;   // la sveglia sta suonando: ricorda l'ora (per il ripiego del buongiorno)
- (void)alarmStopped;                // Stop premuto (in app o dalla notifica)
- (NSString *)checkProva;            // se c'e' il file di prova: programma la sveglia di prova, ritorna il messaggio
+ (NSArray *)firesForEngineNow:(NSDate *)now max:(NSUInteger)max;   // prossime suonerie (per i test)
@property (nonatomic, readonly) NSString *lastSyncInfo;              // per la diagnosi
@end
