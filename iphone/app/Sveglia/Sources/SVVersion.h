// Etichetta di versione per le impostazioni, letta a runtime da CFBundleShortVersionString (mai scritta nel codice).
#import <Foundation/Foundation.h>

@interface SVVersion : NSObject
+ (NSString *)labelForInfo:(NSDictionary *)info;   // "v" + versione oppure @"" se la chiave manca o non e' valida
+ (NSString *)currentLabel;                        // dall'Info.plist dell'app in esecuzione
@end
