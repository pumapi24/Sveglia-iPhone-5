// Test sul box (GNUstep) di SVHubURL.m (whitelist) e SVPollGate.m (stop del controllo dopo 401/403).
#import <Foundation/Foundation.h>
#import "../Sveglia/Sources/SVHubURL.h"
#import "../Sveglia/Sources/SVPollGate.h"

static int pass = 0, fail = 0;
static void check(BOOL ok, const char *name) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", name); if (ok) pass++; else fail++;
}
static void url(const char *in, NSString *want) {
    NSString *got = [SVHubURL canonicalAllowed:[NSString stringWithUTF8String:in]];
    BOOL ok = want ? [got isEqualToString:want] : got == nil;
    char buf[300]; snprintf(buf, sizeof buf, "url %-45s -> %s", in, got ? [got UTF8String] : "RIFIUTATO");
    check(ok, buf);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *H = SV_HUB_HOTSPOT, *T = SV_HUB_TAILSCALE;
    url("http://10.77.0.1:8077", H);
    url("http://10.77.0.1:8077/", H);
    url("  HTTP://10.77.0.1:8077//  ", H);
    url("http://[IP_TAILSCALE_HUB]:8077", T);
    url("Http://[IP_TAILSCALE_HUB]:8077/", T);
    url("https://10.77.0.1:8077", nil);
    url("http://10.77.0.1:8078", nil);
    url("http://10.77.0.1", nil);
    url("http://10.77.0.1:80", nil);
    url("http://user@10.77.0.1:8077", nil);
    url("http://user:pw@10.77.0.1:8077", nil);
    url("http://10.77.0.1:8077/api", nil);
    url("http://10.77.0.1:8077/?x=1", nil);
    url("http://10.77.0.1:8077#a", nil);
    url("http://10.77.0.2:8077", nil);
    url("http://evil.example:8077", nil);
    url("http://10.77.0.1:8077.evil.example", nil);
    url("http://10.77.0.1:8077@evil.example", nil);
    url("http://[::1]:8077", nil);
    url("10.77.0.1:8077", nil);
    url("", nil);
    // guardia al momento della richiesta (anche con un vecchio valore salvato)
    check([SVHubURL requestURLForHub:@"http://evil.example:8077" path:@"/ora"] == nil, "richiesta: hub fuori whitelist -> nessun URL");
    check([SVHubURL requestURLForHub:@"http://10.77.0.1:8077/x" path:@"/ora"] == nil, "richiesta: vecchio valore con percorso -> nessun URL");
    check([SVHubURL requestURLForHub:nil path:@"/ora"] == nil, "richiesta: hub nil -> nessun URL");
    check([SVHubURL requestURLForHub:H path:@"/api/v1/stato"] == nil, "richiesta: percorso non dell'app -> nessun URL");
    check([[[SVHubURL requestURLForHub:@"HTTP://10.77.0.1:8077/" path:@"/spegni-tutto"] absoluteString]
           isEqualToString:@"http://10.77.0.1:8077/spegni-tutto"], "richiesta: hotspot -> http://10.77.0.1:8077/spegni-tutto");
    check([[[SVHubURL requestURLForHub:T path:@"/camera"] absoluteString]
           isEqualToString:@"http://[IP_TAILSCALE_HUB]:8077/camera"], "richiesta: tailscale -> .../camera");
    // stop del controllo /ora
    SVPollGate *g = [[SVPollGate alloc] init];
    check([g shouldPoll], "gate: all'inizio il controllo gira");
    [g noteStatus:200]; check([g shouldPoll], "gate: 200 -> gira");
    [g noteStatus:502]; check([g shouldPoll], "gate: 502 -> gira (problema luci, non di accesso)");
    [g noteStatus:0];   check([g shouldPoll], "gate: hub non raggiungibile -> gira");
    [g noteStatus:429]; check([g shouldPoll], "gate: 429 -> gira (il blocco del hub dura 1 minuto)");
    [g noteStatus:401]; check(![g shouldPoll] && g.bloccatoDa == 401, "gate: 401 -> fermo");
    [g noteStatus:0];   check(![g shouldPoll], "gate: resta fermo anche se poi il hub non risponde");
    [g credentialsChanged]; check([g shouldPoll], "gate: token/indirizzo cambiati -> riparte");
    [g noteStatus:403]; check(![g shouldPoll] && g.bloccatoDa == 403, "gate: 403 -> fermo");
    [g noteStatus:200]; check([g shouldPoll], "gate: tasto premuto a mano con 200 -> riparte");
    printf("\n%d/%d prove superate\n", pass, pass + fail);
    [pool release];
    return fail ? 1 : 0;
}
