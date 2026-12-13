#import "SVVersion.h"

@implementation SVVersion

+ (NSString *)labelForInfo:(NSDictionary *)info {
    id v = [info objectForKey:@"CFBundleShortVersionString"];
    if (![v isKindOfClass:[NSString class]]) return @"";
    NSString *s = [(NSString *)v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([s length] == 0 || [s length] > 16) return @"";
    return [@"v" stringByAppendingString:s];
}

+ (NSString *)currentLabel {
    id v = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return [self labelForInfo:(v ? [NSDictionary dictionaryWithObject:v forKey:@"CFBundleShortVersionString"] : nil)];
}

@end
