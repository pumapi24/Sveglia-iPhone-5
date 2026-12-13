#import "SVTokenImport.h"

@implementation SVTokenImport

+ (BOOL)fileExistsAtPath:(NSString *)path {
    return [[NSFileManager defaultManager] fileExistsAtPath:path];
}

// Token del hub: "hl_" + token_urlsafe(32). Accetto qualsiasi token "url-safe" da 8 a 256 caratteri.
+ (BOOL)tokenValido:(NSString *)t {
    NSUInteger n = [t length];
    if (n < 8 || n > 256) return NO;
    NSCharacterSet *ok = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~"];
    return [t rangeOfCharacterFromSet:[ok invertedSet]].location == NSNotFound;
}

+ (BOOL)removeFile:(NSString *)path {
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:path error:NULL];
    return ![fm fileExistsAtPath:path];
}

+ (SVImportEsito)importFromPath:(NSString *)path saver:(id<SVTokenSaver>)saver {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *attr = [fm attributesOfItemAtPath:path error:NULL];   // non segue i link simbolici
    if (!attr) return [fm fileExistsAtPath:path] ? SVImportIlleggibile : SVImportNessuno;
    if (![[attr fileType] isEqualToString:NSFileTypeRegular] || [attr fileSize] > SV_TOKEN_MAX_FILE) {
        // mai cancellare cartelle (niente rimozioni ricorsive); link e file troppo grandi si'
        if (![[attr fileType] isEqualToString:NSFileTypeDirectory]) [self removeFile:path];
        return SVImportNonValido;
    }
    NSData *d = [NSData dataWithContentsOfFile:path];
    if (!d) return SVImportIlleggibile;
    NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
#if !__has_feature(objc_arc)
    [s autorelease];
#endif
    if (!s) { [self removeFile:path]; return SVImportNonValido; }
    NSString *t = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([t length] == 0) { [self removeFile:path]; return SVImportVuoto; }
    if (![self tokenValido:t]) { [self removeFile:path]; return SVImportNonValido; }
    [saver saveImportedToken:t];                 // prima salvo, poi cancello
    return [self removeFile:path] ? SVImportOK : SVImportOKNonCancellato;
}

+ (NSString *)messaggioPerEsito:(SVImportEsito)e {
    switch (e) {
        case SVImportOK:
            return @"Token importato";
        case SVImportOKNonCancellato:
            return @"Token importato, ma il file non si cancella.\nCancellalo dalla VM (vedi INSTALLA.txt).";
        case SVImportVuoto:
            return @"Il file del token era vuoto: nessun token importato.\nRifai il comando dalla VM.";
        case SVImportNonValido:
            return @"Il file del token non contiene un token valido.\nRifai il comando dalla VM.";
        case SVImportIlleggibile:
            return @"Non riesco a leggere il file del token.\nRifai il comando dalla VM.";
        default:
            return nil;
    }
}
@end
