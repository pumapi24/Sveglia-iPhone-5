// Importazione una tantum del token da un file messo via SSH (mai nel pacchetto).
// Solo Foundation, niente blocchi ne' letterali: si compila anche sul box per i test.
#import <Foundation/Foundation.h>

#define SV_TOKEN_IMPORT_PATH @"/var/mobile/Library/Preferences/ch.isan.sveglia.token"
#define SV_TOKEN_MAX_FILE    4096

typedef enum {
    SVImportNessuno = 0,          // nessun file: niente da fare
    SVImportOK = 1,               // token salvato e file cancellato
    SVImportOKNonCancellato = 2,  // token salvato ma il file non si cancella
    SVImportVuoto = 3,            // file vuoto (o solo spazi)
    SVImportNonValido = 4,        // caratteri non ammessi, troppo lungo/corto, non e' un file normale
    SVImportIlleggibile = 5       // file presente ma non leggibile
} SVImportEsito;

@protocol SVTokenSaver
- (void)saveImportedToken:(NSString *)token;
@end

@interface SVTokenImport : NSObject
// Controllo economico (una stat): c'e' il file?
+ (BOOL)fileExistsAtPath:(NSString *)path;
// Legge, ripulisce, valida; se valido salva con saver e poi cancella il file.
// I file vuoti o non validi vengono cancellati anche loro (cosi' il messaggio non si ripete).
// Il token non viene mai scritto nei log ne' nei messaggi.
+ (SVImportEsito)importFromPath:(NSString *)path saver:(id<SVTokenSaver>)saver;
+ (NSString *)messaggioPerEsito:(SVImportEsito)e;
+ (BOOL)tokenValido:(NSString *)t;
@end
