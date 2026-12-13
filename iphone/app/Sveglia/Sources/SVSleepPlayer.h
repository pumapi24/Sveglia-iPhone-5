// 1.1 - Suoni per dormire: pioggia, mare, rumore bianco (file in /var: rumore bianco sintetico da tools/make_sleep_sounds.py;
// dalla 1.1.3 pioggia e mare sono registrazioni CC0, vedi LEGGIMI/README-TECNICO) oppure radio internet (attraverso il hub: l'iPhone sull'hotspot non esce su
// Internet). Timer: negli ultimi 60 secondi il volume scende piano fino a zero, poi si ferma.
// Non tocca il volume di sistema. Quando suona una sveglia si ferma subito.
#import <Foundation/Foundation.h>

#define SV_SLEEP_DIR    @"/var/mobile/Library/Sveglia/suoni"
#define SV_SLEEP_FADE   60.0

extern NSString *const SVSleepStateChangedNotification;

@interface SVSleepPlayer : NSObject
+ (SVSleepPlayer *)shared;
+ (NSArray *)titles;                 // nomi delle sorgenti, nell'ordine
+ (BOOL)isRadio:(NSInteger)i;
@property (nonatomic, readonly) BOOL active;
@property (nonatomic, readonly) NSInteger source;
@property (nonatomic, readonly) NSDate *endsAt;
@property (nonatomic, readonly) NSString *status;      // testo per l'utente ("Pioggia: si spegne alle 23:40", errori)
- (BOOL)start:(NSInteger)source minutes:(NSInteger)minutes;
- (void)stopFading:(BOOL)fade;
+ (float)volumeAt:(NSTimeInterval)remaining;            // logica della sfumatura (provata sul box)
@end
