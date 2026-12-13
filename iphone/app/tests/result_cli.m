// Test sul box (GNUstep): passa (percorso, codice HTTP, file corpo, errore rete) a SVHubResult
// - lo stesso file usato dall'app - e stampa esito e messaggio in JSON.
#import <Foundation/Foundation.h>
#import "../Sveglia/Sources/SVHubResult.h"

int main(int argc, const char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    if (argc < 5) { fprintf(stderr, "uso: result_cli path status bodyfile neterr\n"); return 2; }
    NSString *path = [NSString stringWithUTF8String:argv[1]];
    NSInteger status = atoi(argv[2]);
    NSData *body = strcmp(argv[3], "-") ? [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[3]]] : nil;
    NSInteger ne = atoi(argv[4]);
    SVHubResult *r = [SVHubResult resultForPath:path status:status body:body netError:ne];
    NSDictionary *out = [NSDictionary dictionaryWithObjectsAndKeys:
        [NSNumber numberWithInt:r.esito], @"esito", r.titolo, @"titolo", r.dettaglio, @"dettaglio",
        [NSNumber numberWithInt:r.cameraAccesa], @"camera", nil];
    NSData *j = [NSJSONSerialization dataWithJSONObject:out options:0 error:NULL];
    fwrite([j bytes], 1, [j length], stdout); fputc('\n', stdout);
    [pool release];
    return 0;
}
