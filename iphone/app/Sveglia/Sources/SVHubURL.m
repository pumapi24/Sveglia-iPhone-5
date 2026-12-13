#import "SVHubURL.h"

@implementation SVHubURL
// 1.1: anche alba, buongiorno, luce soffusa e radio (stazioni fisse, decise dal hub)
+ (NSSet *)allowedPaths {
    static NSSet *s; static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [NSSet setWithObjects:@"/ora", @"/spegni-tutto", @"/camera", @"/sveglie", @"/sveglia/stop", @"/luce-soffusa",
             @"/buongiorno", @"/buongiorno.wav", @"/radio/swissclassic", @"/radio/asp", nil];
    });
    return s;
}
+ (NSString *)canonicalAllowed:(NSString *)input {
    if (![input isKindOfClass:[NSString class]]) return nil;
    NSString *u = [[input stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
                   lowercaseString];
    while ([u hasSuffix:@"/"]) u = [u substringToIndex:[u length] - 1];
    if ([u isEqualToString:SV_HUB_HOTSPOT]) return SV_HUB_HOTSPOT;
    if ([u isEqualToString:SV_HUB_TAILSCALE]) return SV_HUB_TAILSCALE;
    return nil;
}
+ (NSURL *)requestURLForHub:(NSString *)hub path:(NSString *)path {
    NSString *c = [self canonicalAllowed:hub];
    if (!c) return nil;
    if (![[self allowedPaths] containsObject:path]) return nil;
    return [NSURL URLWithString:[c stringByAppendingString:path]];
}
@end
