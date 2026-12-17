// Traduce la risposta del hub (codice HTTP + corpo JSON) in un messaggio italiano.
// Solo Foundation, niente blocchi ne' letterali: si compila anche sul box per i test.
#import <Foundation/Foundation.h>

typedef enum { SVEsitoOK = 0, SVEsitoParziale = 1, SVEsitoErrore = 2 } SVEsito;

// Codici di errore di rete di NSURLErrorDomain usati qui (valori Apple documentati).
#define SV_ERR_TIMEOUT          (-1001)
#define SV_ERR_CANNOT_FIND_HOST (-1003)
#define SV_ERR_CANNOT_CONNECT   (-1004)
#define SV_ERR_CONN_LOST        (-1005)
#define SV_ERR_NOT_CONNECTED    (-1009)
#define SV_ERR_ATS              (-1022)   // App Transport Security ha bloccato http

#define SV_PATH_ORA     @"/ora"
#define SV_PATH_SPEGNI  @"/spegni-tutto"
#define SV_PATH_CAMERA  @"/camera"
#define SV_PATH_SOFFUSA @"/luce-soffusa"   // 16 dic 2026: il tasto Camera fa la luce soffusa (scambio con il tasto volume +)

@interface SVHubResult : NSObject {
    SVEsito _esito;
    NSString *_titolo, *_dettaglio;
    int _cameraAccesa;
    NSInteger _httpStatus;
}
@property (nonatomic, assign) SVEsito esito;
@property (nonatomic, copy) NSString *titolo;     // riga breve
@property (nonatomic, copy) NSString *dettaglio;  // righe successive (puo' essere vuoto)
@property (nonatomic, assign) int cameraAccesa;   // -1 sconosciuto, 0 spenta, 1 accesa
@property (nonatomic, assign) NSInteger httpStatus; // 0 se nessuna risposta HTTP

// status: codice HTTP (0 se non e' arrivata risposta); body: corpo grezzo (anche nil);
// netError: codice NSURLErrorDomain (0 se nessun errore di rete).
+ (SVHubResult *)resultForPath:(NSString *)path status:(NSInteger)status
                          body:(NSData *)body netError:(NSInteger)netError;
+ (SVHubResult *)resultMissingToken;
+ (SVHubResult *)resultHubNotAllowed;   // indirizzo fuori whitelist: nessuna richiesta fatta
- (NSString *)testoCompleto;
@end
