// Test sul box (GNUstep) di SVTokenImport.m - lo stesso file dell'app.
// uso: import_cli <file> [token_atteso]   -> stampa {"esito":N,"salvato":bool,"uguale":bool,"file_rimasto":bool,"msg":...}
// Non stampa mai il token.
#import <Foundation/Foundation.h>
#import "../Sveglia/Sources/SVTokenImport.h"

@interface FakeSaver : NSObject <SVTokenSaver> { @public NSString *saved; }
@end
@implementation FakeSaver
- (void)saveImportedToken:(NSString *)t { saved = [t copy]; }
@end

int main(int argc, const char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *path = [NSString stringWithUTF8String:argv[1]];
    NSString *want = argc > 2 ? [NSString stringWithUTF8String:argv[2]] : nil;
    FakeSaver *s = [[FakeSaver alloc] init];
    SVImportEsito e = [SVTokenImport importFromPath:path saver:s];
    NSString *msg = [SVTokenImport messaggioPerEsito:e];
    NSDictionary *out = [NSDictionary dictionaryWithObjectsAndKeys:
        [NSNumber numberWithInt:e], @"esito",
        [NSNumber numberWithBool:s->saved != nil], @"salvato",
        [NSNumber numberWithBool:(want && [s->saved isEqualToString:want])], @"uguale",
        [NSNumber numberWithBool:[[NSFileManager defaultManager] fileExistsAtPath:path]], @"file_rimasto",
        msg ? msg : @"", @"msg", nil];
    NSData *j = [NSJSONSerialization dataWithJSONObject:out options:0 error:NULL];
    fwrite([j bytes], 1, [j length], stdout); fputc('\n', stdout);
    [pool release];
    return 0;
}
