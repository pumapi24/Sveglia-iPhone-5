// Suono della sveglia con AVAudioPlayer. Categoria audio Playback: suona anche con l'interruttore
// del silenzioso attivo. Dalla 1.0.6 il VOLUME DI SISTEMA viene alzato al "Volume sveglia" con una salita
// di ~10 s e rimesso com'era quando la sveglia finisce (Stop, Posticipa, app in secondo piano).
// 1.0.7: la sessione audio e le interruzioni sono gestite da SVKeepAlive (qui si entra/esce dalla modalita' suoneria,
// senza MixWithOthers); la suoneria puo' partire anche con l'app in secondo piano (viva grazie al keep-alive).
// Nessun accesso alla rete.
#import <Foundation/Foundation.h>
#import "SVKeepAlive.h"

extern NSString *const SVAlarmPlayerStateChangedNotification;   // inviata quando l'anteprima volume finisce

@interface SVAlarmPlayer : NSObject <SVKeepAliveHost>
+ (SVAlarmPlayer *)shared;
@property (nonatomic, readonly) BOOL playing;
@property (nonatomic, readonly) BOOL volumePreviewing;           // "Prova volume" in corso
@property (nonatomic, readonly) NSString *volumePath;            // metodo che ha cambiato il volume (o nil): per la diagnosi
- (BOOL)startAlarmSound:(NSInteger)index;    // in ripetizione finche' non si chiama stop; alza il volume con la salita
- (void)resumeIfNeeded;                       // dopo un ritorno in primo piano: se doveva suonare, riparte (e rialza il volume)
- (void)preview:(NSInteger)index;             // anteprima di ~6 secondi nell'editor (volume di sistema NON toccato)
- (void)previewVolume:(NSInteger)index;       // "Prova volume": suono al livello della sveglia per ~5 s; un secondo tocco lo ferma
- (void)stop;                                 // ferma il suono e rimette il volume
- (void)restorePendingVolumeAtLaunch;         // al lancio: se l'app era stata chiusa con il volume alzato, rimettilo
// 1.1 - buongiorno parlato, al Volume sveglia (poi il volume torna com'era). Mai sopra una sveglia che suona.
@property (nonatomic, readonly) BOOL speaking;
- (BOOL)playSpeech:(NSData *)audio;          // WAV preparato dal hub
- (BOOL)speakText:(NSString *)text;          // ripiego: voce di iOS (italiano)
- (void)stopSpeech;
@end
