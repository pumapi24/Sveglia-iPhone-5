// Sveglie e stato del Posticipa in NSUserDefaults (o in qualunque oggetto con objectForKey:/setObject:forKey:,
// per i test). Tutto offline: nessun accesso alla rete.
#import <Foundation/Foundation.h>
#import "SVAlarm.h"

@interface SVAlarmStore : NSObject {
    id _storage;
}
- (id)initWithStorage:(id)storage;          // NSUserDefaults oppure NSMutableDictionary
- (NSArray *)alarms;                         // al massimo SV_ALARM_MAX; elementi non validi scartati
- (void)saveAlarms:(NSArray *)alarms;        // taglia a SV_ALARM_MAX
- (NSDictionary *)snooze;                    // {fire, h, m, snd} oppure nil
- (void)setSnooze:(NSDictionary *)s;         // nil = cancella
- (BOOL)authAsked;                           // abbiamo gia' chiesto il permesso per le notifiche?
- (void)setAuthAsked:(BOOL)b;
// Volume sveglia (impostazione globale, 0...1, predefinito 0,8) e volume di sistema "da rimettere" (1.0.6)
- (float)volume;                             // sempre tra 0 e 1; assente/non valido = SV_VOLUME_DEFAULT
- (void)setVolume:(float)v;                  // limitato a 0...1
- (float)savedVolume;                        // volume di sistema da ripristinare, oppure -1 se non c'e' nulla in sospeso
- (void)setSavedVolume:(float)v;             // valore negativo = cancella
@end
