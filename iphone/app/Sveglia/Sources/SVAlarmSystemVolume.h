// Volume di sistema dell'iPhone (1.0.6). Solo iOS, solo per l'app su telefono con jailbreak (non App Store).
// Percorso PRIMARIO: AVSystemController (classe privata di Celestial.framework), caricato a runtime con
// NSClassFromString / dlopen: nessuna intestazione privata, nessun collegamento al build. Metodi usati:
//   +sharedAVSystemController, -getVolume:forCategory:, -setVolumeTo:forCategory:   categoria @"Audio/Video".
// Percorso di RIPIEGO: cursore (UISlider) dentro un MPVolumeView nascosto fuori schermo.
// Tutto e' protetto (classe nil, respondsToSelector, risultato NO): se niente funziona, scrive NO e l'app
// ripiega sulla salita di AVAudioPlayer.volume. Nessun accesso alla rete.
#import <Foundation/Foundation.h>
#import "SVAlarmVolume.h"

@interface SVSystemVolume : NSObject <SVVolumeBackend>
@property (nonatomic, readonly) NSString *pathName;     // @"AVSystemController", @"MPVolumeView" oppure nil se nessuna scrittura e' riuscita
- (BOOL)readVolume:(float *)v;
- (BOOL)writeVolume:(float)v;
@end
