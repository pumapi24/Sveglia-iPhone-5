#import "SVHubResult.h"

static NSString *SVStr(id v) {
    if ([v isKindOfClass:[NSString class]]) return v;
    if ([v isKindOfClass:[NSNumber class]]) return [v stringValue];
    return nil;
}

// Esito di un pezzo (hue / tuya). Il hub manda {"ok": true}, oppure {"on": false, ...} senza "ok"
// (Tuya riuscito), oppure {"ok": false, "errore": ...}, oppure {"ok": null, "nota": "disattivato"}.
// Ritorna 1 riuscito, 0 fallito, -1 non applicabile/sconosciuto.
static int SVOk(NSDictionary *part) {
    if (![part isKindOfClass:[NSDictionary class]]) return -1;
    id ok = [part objectForKey:@"ok"];
    if ([ok isKindOfClass:[NSNumber class]]) return [ok boolValue] ? 1 : 0;
    if ([part objectForKey:@"errore"]) return 0;
    if ([part objectForKey:@"nota"]) return -1;
    return [part count] ? 1 : -1;
}

static NSString *SVErr(NSDictionary *part) {
    if (![part isKindOfClass:[NSDictionary class]]) return nil;
    return SVStr([part objectForKey:@"errore"]);
}

@implementation SVHubResult
@synthesize esito = _esito, titolo = _titolo, dettaglio = _dettaglio, cameraAccesa = _cameraAccesa, httpStatus = _httpStatus;

+ (SVHubResult *)make:(SVEsito)e titolo:(NSString *)t dettaglio:(NSString *)d {
    SVHubResult *r = [[self alloc] init];
#if !__has_feature(objc_arc)
    [r autorelease];
#endif
    r.esito = e; r.titolo = t; r.dettaglio = d ? d : @""; r.cameraAccesa = -1;
    return r;
}

+ (SVHubResult *)resultHubNotAllowed {
    return [self make:SVEsitoErrore titolo:@"Indirizzo del hub non consentito"
            dettaglio:@"Sono ammessi solo http://10.77.0.1:8077 e http://[IP_TAILSCALE_HUB]:8077. Correggilo nelle impostazioni."];
}

+ (SVHubResult *)resultMissingToken {
    return [self make:SVEsitoErrore titolo:@"Manca il token"
            dettaglio:@"Tocca l'ingranaggio in alto a destra e inserisci il token del hub."];
}

- (NSString *)testoCompleto {
    if ([self.dettaglio length] == 0) return self.titolo;
    return [NSString stringWithFormat:@"%@\n%@", self.titolo, self.dettaglio];
}

+ (NSString *)rigaParte:(NSString *)nome part:(id)part spento:(NSString *)spento {
    int ok = SVOk(part);
    if (ok == 1) return [NSString stringWithFormat:@"%@: %@ \u2713", nome, spento];
    if (ok == 0) {
        NSString *e = SVErr(part);
        return [NSString stringWithFormat:@"%@: NON riuscito%@", nome,
                e ? [NSString stringWithFormat:@" (%@)", e] : @""];
    }
    if ([part isKindOfClass:[NSDictionary class]] && [part objectForKey:@"nota"])
        return [NSString stringWithFormat:@"%@: %@", nome, SVStr([part objectForKey:@"nota"])];
    return [NSString stringWithFormat:@"%@: esito sconosciuto", nome];
}

+ (SVHubResult *)resultForPath:(NSString *)path status:(NSInteger)status
                          body:(NSData *)body netError:(NSInteger)netError
{
    SVHubResult *r = [self interpret:path status:status body:body netError:netError];
    r.httpStatus = status;
    return r;
}

+ (SVHubResult *)interpret:(NSString *)path status:(NSInteger)status
                      body:(NSData *)body netError:(NSInteger)netError
{
    BOOL spegni = [path isEqualToString:SV_PATH_SPEGNI];
    BOOL camera = [path isEqualToString:SV_PATH_CAMERA] || [path isEqualToString:SV_PATH_SOFFUSA];   // stessa risposta {"on": ...}

    // 1) nessuna risposta HTTP: errore di rete
    if (status == 0) {
        if (netError == SV_ERR_TIMEOUT)
            return [self make:SVEsitoErrore titolo:@"Il hub non ha risposto entro 25 secondi"
                    dettaglio:spegni ? @"Qualcosa potrebbe essere gi\u00e0 spento: guarda le luci e, se serve, riprova."
                                     : @"Riprova tra poco."];
        if (netError == SV_ERR_CANNOT_CONNECT || netError == SV_ERR_NOT_CONNECTED ||
            netError == SV_ERR_CANNOT_FIND_HOST || netError == SV_ERR_CONN_LOST)
            return [self make:SVEsitoErrore titolo:@"Hub non raggiungibile"
                    dettaglio:@"L'iPhone \u00e8 collegato al Wi-Fi \u00ab[SSID_HOTSPOT]\u00bb? Il hub \u00e8 acceso?"];
        if (netError == SV_ERR_ATS)
            return [self make:SVEsitoErrore titolo:@"iOS ha bloccato la connessione (ATS)"
                    dettaglio:@"L'app non \u00e8 configurata per http in chiaro: serve una versione corretta dell'app."];
        return [self make:SVEsitoErrore titolo:@"Errore di rete"
                dettaglio:[NSString stringWithFormat:@"Codice %ld.", (long)netError]];
    }

    // 2) c'e' una risposta: leggo SEMPRE il corpo
    NSDictionary *d = nil;
    if ([body length]) {
        id j = [NSJSONSerialization JSONObjectWithData:body options:0 error:NULL];
        if ([j isKindOfClass:[NSDictionary class]]) d = j;
    }
    NSString *errore = SVStr([d objectForKey:@"errore"]);

    // 3) /spegni-tutto: 200 tutto ok, 502 con esito parziale nel corpo
    if (spegni && (status == 200 || (status == 502 && ([d objectForKey:@"hue"] || [d objectForKey:@"tuya"])))) {
        id hue = [d objectForKey:@"hue"], tuya = [d objectForKey:@"tuya"];
        NSString *rHue = [self rigaParte:@"Luci Hue" part:hue spento:@"spente"];
        NSString *rTuya = [self rigaParte:@"Interruttore Tuya" part:tuya spento:@"spento"];
        NSString *det = [NSString stringWithFormat:@"%@\n%@", rHue, rTuya];
        if (status == 200) {
            if (!d) det = @"(il hub non ha mandato dettagli)";
            return [self make:SVEsitoOK titolo:@"Tutto spento" dettaglio:det];
        }
        int okHue = SVOk(hue), okTuya = SVOk(tuya);
        if (okHue == 0 && okTuya != 1)
            return [self make:SVEsitoErrore titolo:@"Non sono riuscito a spegnere" dettaglio:det];
        return [self make:SVEsitoParziale titolo:@"Spento solo in parte" dettaglio:det];
    }

    // 4) /camera: 200 con "on"
    if (camera && status == 200) {
        id on = [d objectForKey:@"on"];
        SVHubResult *r;
        if ([on isKindOfClass:[NSNumber class]]) {
            r = [self make:SVEsitoOK titolo:[on boolValue] ? @"Camera accesa" : @"Camera spenta" dettaglio:nil];
            r.cameraAccesa = [on boolValue] ? 1 : 0;
        } else {
            r = [self make:SVEsitoOK titolo:@"Camera: comando inviato" dettaglio:nil];
        }
        return r;
    }

    // 5) /ora: 200
    if ([path isEqualToString:SV_PATH_ORA] && status == 200) {
        NSString *ora = SVStr([d objectForKey:@"ora"]);
        return [self make:SVEsitoOK titolo:@"Hub collegato"
                dettaglio:ora ? [NSString stringWithFormat:@"Ora del hub: %@", ora] : nil];
    }
    if (status >= 200 && status < 300)
        return [self make:SVEsitoOK titolo:@"Fatto" dettaglio:nil];

    // 6) errori comuni
    if (status == 401)
        return [self make:SVEsitoErrore titolo:@"Token mancante o sbagliato"
                dettaglio:@"Tocca l'ingranaggio in alto a destra e ricontrolla il token."];
    if (status == 403) {
        if ([errore isEqualToString:@"rete non consentita"])
            return [self make:SVEsitoErrore titolo:@"Accesso negato: indirizzo non permesso"
                    dettaglio:@"Il hub accetta solo l'iPhone sull'hotspot \u00ab[SSID_HOTSPOT]\u00bb (10.77.0.10)."];
        if ([errore isEqualToString:@"il token non ha questo permesso"])
            return [self make:SVEsitoErrore titolo:@"Accesso negato: il token non ha questo permesso"
                    dettaglio:@"Serve il token \u00absveglia\u00bb del hub."];
        return [self make:SVEsitoErrore titolo:@"Accesso negato (403)"
                dettaglio:@"Indirizzo non permesso oppure token mancante o sbagliato."];
    }
    if (status == 429)
        return [self make:SVEsitoErrore titolo:@"Troppi tentativi sbagliati"
                dettaglio:@"Il hub ti blocca per un minuto: aspetta e riprova."];
    if (camera && status == 502)
        return [self make:SVEsitoErrore titolo:@"Camera: le luci Hue non rispondono"
                dettaglio:errore ? errore : @""];
    if (status == 404 || status == 405)
        return [self make:SVEsitoErrore
                   titolo:[NSString stringWithFormat:@"Il hub non conosce questo comando (%ld)", (long)status]
                dettaglio:errore ? errore : @""];
    return [self make:SVEsitoErrore
               titolo:[NSString stringWithFormat:@"Errore del hub (%ld)", (long)status]
            dettaglio:errore ? errore : @""];
}

@end
