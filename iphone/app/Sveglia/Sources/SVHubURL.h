// Indirizzi del hub ammessi: SOLO questi due (whitelist). Solo Foundation: testato anche sul box.
#import <Foundation/Foundation.h>

#define SV_HUB_HOTSPOT   @"http://10.77.0.1:8077"        // hotspot [SSID_HOTSPOT]
#define SV_HUB_TAILSCALE @"http://[IP_TAILSCALE_HUB]:8077"  // Tailscale

@interface SVHubURL : NSObject
// Ripulisce (spazi, maiuscole, "/" finali) e ritorna la forma canonica se e' nella whitelist,
// altrimenti nil (altre porte, https, utente@, percorsi, query, ecc.).
+ (NSString *)canonicalAllowed:(NSString *)input;
// URL completo per la richiesta, oppure nil se hub fuori whitelist o path non tra quelli dell'app.
// SVHubClient crea la richiesta (e mette il token) SOLO se questo non e' nil.
+ (NSURL *)requestURLForHub:(NSString *)hub path:(NSString *)path;
@end
