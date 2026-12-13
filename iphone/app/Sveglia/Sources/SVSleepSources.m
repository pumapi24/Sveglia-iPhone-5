#import "SVSleepSources.h"

@implementation SVSleepSources
+ (NSArray *)titles { return [NSArray arrayWithObjects:@"Pioggia", @"Mare", @"Rumore bianco", @"Radio Swiss Classic", @"Ambient Sleeping Pill", nil]; }
+ (NSArray *)files { return [NSArray arrayWithObjects:@"pioggia.wav", @"mare.wav", @"rumore.wav", nil]; }
+ (NSArray *)radioPaths { return [NSArray arrayWithObjects:@"/radio/swissclassic", @"/radio/asp", nil]; }
+ (BOOL)isRadio:(NSInteger)i { return i >= 3 && i < (NSInteger)[[self titles] count]; }

+ (NSInteger)sourceForStored:(NSInteger)stored schema:(NSInteger)schema {
    NSInteger n = (NSInteger)[[self titles] count];
    if (schema < SV_SLEEP_SCHEMA && stored == 4) return 3;     // era Rai Radio 3: ripiega su Radio Swiss Classic
    return (stored >= 0 && stored < n) ? stored : 0;
}
@end
