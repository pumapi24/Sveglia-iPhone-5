// Volume della sveglia (1.0.6): logica pura, solo Foundation, senza rete e senza UIKit.
// Un SVVolumeSession salva il volume di sistema, lo porta al "Volume sveglia" con una salita graduale
// (fade-in) e poi lo rimette com'era. Il volume salvato e' scritto subito in NSUserDefaults, cosi' se l'app
// viene chiusa mentre suona il volume si puo' rimettere al lancio successivo.
// Come si legge/scrive il volume di sistema lo decide il "backend" (AVSystemController o MPVolumeView, nel file
// SVAlarmSystemVolume.m); qui dentro non c'e' nulla di privato, quindi si prova sul box con un backend finto.
#import <Foundation/Foundation.h>

#define SV_VOLUME_DEFAULT          0.8f      // predefinito del "Volume sveglia"
#define SV_VOLUME_SLIDER_MIN       0.2f      // il cursore parte da qui (un allarme muto non serve a nessuno)
#define SV_FADE_ALARM_SECONDS      10.0      // salita del volume quando suona la sveglia
#define SV_FADE_PREVIEW_SECONDS    1.5       // salita breve per "Prova volume"
#define SV_FADE_START_FRACTION     0.15f     // si parte dal 15% del livello finale
#define SV_VOLUME_RESTORE_TOL      0.02f     // al lancio si rimette il volume solo se e' ancora piu' alto del salvato

@class SVAlarmStore;

@protocol SVVolumeBackend <NSObject>
- (BOOL)readVolume:(float *)v;       // YES se ha letto il volume di sistema (0...1)
- (BOOL)writeVolume:(float)v;        // YES se ha impostato il volume di sistema
@end

@interface SVVolumeSession : NSObject {
    SVAlarmStore *_store;
    id<SVVolumeBackend> _backend;
    BOOL _active, _controlled;
}
@property (nonatomic, readonly) BOOL active;        // abbiamo toccato il volume e dobbiamo ancora rimetterlo
@property (nonatomic, readonly) BOOL controlled;    // l'ultima scrittura del volume di sistema e' riuscita
+ (float)clamp:(float)v;                            // 0...1; NaN = predefinito
+ (float)levelForElapsed:(NSTimeInterval)t fade:(NSTimeInterval)fade target:(float)target;
- (id)initWithStore:(SVAlarmStore *)store backend:(id<SVVolumeBackend>)backend;
- (BOOL)beginWithFade:(NSTimeInterval)fade;                                      // salva (se non c'e' gia' un salvataggio in sospeso) e scrive il livello di partenza
- (BOOL)tickAtElapsed:(NSTimeInterval)t fade:(NSTimeInterval)fade;   // scrive il livello; YES quando ha raggiunto il finale
- (void)restore;                                    // rimette il volume salvato (se c'e') e cancella il salvataggio
- (void)restorePendingAtLaunch;                     // al lancio: se un salvataggio e' rimasto in sospeso, rimettilo (se serve)
@end
