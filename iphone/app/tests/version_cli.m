// Prova SVVersion (lo stesso file dell'app) sul box con GNUstep.
#import <Foundation/Foundation.h>
#import "../Sveglia/Sources/SVVersion.h"
static int n = 0, bad = 0;
static void chk(NSString *name, NSDictionary *info, NSString *want) {
    NSString *got = [SVVersion labelForInfo:info]; n++;
    BOOL ok = [got isEqualToString:want]; if (!ok) bad++;
    printf("%s etichetta versione: %s -> \"%s\"\n", ok ? "PASS" : "FAIL", [name UTF8String], [got UTF8String]);
}
int main(int argc, const char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *k = @"CFBundleShortVersionString";
    if (argc > 1) {   // Info.plist vero dell'app
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];
        chk(@"Info.plist del .deb", d, [@"v" stringByAppendingString:[d objectForKey:k]]);
        chk(@"Info.plist del .deb = v1.1.3", d, @"v1.1.3");
    }
    chk(@"1.0.4", [NSDictionary dictionaryWithObject:@"1.0.4" forKey:k], @"v1.0.4");
    chk(@"2.3 (altra versione, niente scritto nel codice)", [NSDictionary dictionaryWithObject:@"2.3" forKey:k], @"v2.3");
    chk(@"spazi intorno", [NSDictionary dictionaryWithObject:@" 1.0.4\n" forKey:k], @"v1.0.4");
    chk(@"chiave mancante", [NSDictionary dictionary], @"");
    chk(@"info nil", nil, @"");
    chk(@"vuota", [NSDictionary dictionaryWithObject:@"" forKey:k], @"");
    chk(@"non stringa", [NSDictionary dictionaryWithObject:[NSNumber numberWithInt:4] forKey:k], @"");
    chk(@"troppo lunga", [NSDictionary dictionaryWithObject:@"1.0.4-xxxxxxxxxxxxxxxxxx" forKey:k], @"");
    printf("\n%d/%d prove superate\n", n - bad, n);
    [pool release];
    return bad ? 1 : 0;
}
