// Impostazioni salvate in NSUserDefaults (mai nel pacchetto).
#import <Foundation/Foundation.h>

#import "SVHubURL.h"

#define SV_DEFAULT_HUB SV_HUB_HOTSPOT

@interface SVSettings : NSObject
+ (NSString *)token;            // nil se non impostato
+ (void)setToken:(NSString *)t; // nil o vuoto = cancella
+ (NSString *)hubURL;            // valore salvato cosi' com'e' (il client lo ricontrolla sempre)
+ (BOOL)setHubURL:(NSString *)u; // salva SOLO se e' nella whitelist; NO = non salvato
+ (BOOL)notteAttiva;
+ (void)setNotteAttiva:(BOOL)b;
+ (NSInteger)notteDalle;        // ora 0-23
+ (void)setNotteDalle:(NSInteger)h;
+ (NSInteger)notteAlle;
+ (void)setNotteAlle:(NSInteger)h;
+ (BOOL)eNotteAdesso:(NSDate *)now;
// 1.1
+ (NSInteger)albaMinuti;            // 0 = niente alba; 15, 30 (predefinito), 45
+ (void)setAlbaMinuti:(NSInteger)m;
+ (BOOL)buongiorno;                 // voce dopo Stop (predefinito SI)
+ (void)setBuongiorno:(BOOL)b;
+ (NSInteger)sonnoSorgente;         // indice in SVSleepPlayer
+ (void)setSonnoSorgente:(NSInteger)i;
+ (NSInteger)sonnoMinuti;           // timer, predefinito 30
+ (void)setSonnoMinuti:(NSInteger)m;
@end
