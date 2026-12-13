// Mantenimento in vita dell'app con audio silenzioso (1.0.7), acceso SOLO se c'e' almeno una sveglia accesa (o un posticipo).
// Sessione audio: categoria Playback con MixWithOthers (non interrompe la musica altrui), un AVAudioPlayer in ripetizione
// sul file sveglia_silenzio.wav (rumore di +-1 LSB, inudibile). Insieme a UIBackgroundModes = audio tiene l'app viva
// anche con lo schermo spento, cosi' i timer girano e la sveglia puo' suonare "in casa" (stesso percorso della 1.0.6).
// Quando suona davvero una sveglia la sessione esce da MixWithOthers (enterRingMode); a fine suoneria si torna al
// mantenimento (leaveRingMode) oppure, se non serve piu', si rilascia la sessione. Gestisce interruzioni, reset dei
// servizi multimediali e cambi di uscita con SVAudioStateMachine. Nessuna rete.
#import <Foundation/Foundation.h>

@protocol SVKeepAliveHost <NSObject>
- (BOOL)keepAliveRingActive;            // sta suonando una sveglia vera e non e' stata fermata?
- (void)keepAliveResumeRing;            // dopo un'interruzione/cambio uscita: fai ripartire la suoneria
- (void)keepAliveMediaServicesReset;    // i player vanno ricreati
@end

@interface SVKeepAlive : NSObject
+ (SVKeepAlive *)shared;
@property (nonatomic, weak) id<SVKeepAliveHost> host;
@property (nonatomic, readonly) BOOL wanted;     // c'e' almeno una sveglia accesa (o, dalla 1.1, un suono per dormire)
@property (nonatomic, readonly) BOOL healthy;    // il loop silenzioso sta girando adesso e non siamo interrotti
- (void)setWanted:(BOOL)wanted;                  // chiamato a ogni modifica delle sveglie (e al lancio)
- (void)setMediaHold:(BOOL)hold;                 // 1.1: suoni per dormire / buongiorno: tieni viva la sessione anche senza sveglie
- (BOOL)enterRingMode;                           // Playback senza MixWithOthers, sessione attiva (per suoneria e anteprime)
- (void)leaveRingMode;                           // di nuovo mantenimento (se serve) oppure sessione rilasciata
- (void)resume;                                  // se serve e non gira: riparte
@end
