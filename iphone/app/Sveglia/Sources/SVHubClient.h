// Chiamate HTTP al hub (solo indirizzo IP, niente DNS, niente Internet).
#import <Foundation/Foundation.h>
#import "SVHubResult.h"

#define SV_TIMEOUT_SECONDS 25.0

typedef void (^SVHubDone)(SVHubResult *r);

@interface SVHubClient : NSObject
+ (instancetype)shared;
// Chiama path ("/spegni-tutto", "/camera", "/ora"). done arriva sul thread principale.
// token/hub nil = quelli salvati nelle impostazioni.
- (void)call:(NSString *)method path:(NSString *)path token:(NSString *)token
         hub:(NSString *)hub done:(SVHubDone)done;
// 1.1 - chiamate "di servizio" (alba, buongiorno, stop): JSON in uscita/entrata, NESSUN effetto sul controllo /ora.
// json nil = corpo vuoto. done: status HTTP (0 = rete), oggetto JSON (o nil), dati grezzi.
- (void)send:(NSString *)method path:(NSString *)path json:(id)json
     timeout:(NSTimeInterval)timeout done:(void (^)(NSInteger status, id obj, NSData *data))done;
// richiesta autorizzata (token nell'header) per AVPlayer/download; nil se path/hub/token non validi
- (NSURL *)urlForPath:(NSString *)path;
- (NSDictionary *)authHeaders;
@end
