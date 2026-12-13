#import "SVSettings.h"
#import "SVSleepSources.h"

#define K_TOKEN  @"hubToken"
#define K_HUB    @"hubURL"
#define K_NOTTE  @"notteAttiva"
#define K_DALLE  @"notteDalle"
#define K_ALLE   @"notteAlle"
#define K_ALBA   @"albaMinuti"
#define K_BG     @"buongiorno"
#define K_SSRC   @"sonnoSorgente"
#define K_SSCH   @"sonnoSorgenteSchema"
#define K_SMIN   @"sonnoMinuti"

@implementation SVSettings

+ (NSUserDefaults *)ud {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [[NSUserDefaults standardUserDefaults] registerDefaults:
            @{K_HUB: SV_DEFAULT_HUB, K_NOTTE: @YES, K_DALLE: @22, K_ALLE: @7,
              K_ALBA: @30, K_BG: @YES, K_SSRC: @0, K_SMIN: @30}];
    });
    return [NSUserDefaults standardUserDefaults];
}

+ (NSString *)token {
    NSString *t = [[self ud] stringForKey:K_TOKEN];
    return [t length] ? t : nil;
}
+ (void)setToken:(NSString *)t {
    t = [t stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([t length]) [[self ud] setObject:t forKey:K_TOKEN];
    else [[self ud] removeObjectForKey:K_TOKEN];
    [[self ud] synchronize];
}
+ (NSString *)hubURL {
    NSString *u = [[self ud] stringForKey:K_HUB];
    return [u length] ? u : SV_DEFAULT_HUB;
}
+ (BOOL)setHubURL:(NSString *)u {
    NSString *c = [SVHubURL canonicalAllowed:u];
    if (!c) return NO;
    [[self ud] setObject:c forKey:K_HUB];
    [[self ud] synchronize];
    return YES;
}
+ (BOOL)notteAttiva { return [[self ud] boolForKey:K_NOTTE]; }
+ (void)setNotteAttiva:(BOOL)b { [[self ud] setBool:b forKey:K_NOTTE]; [[self ud] synchronize]; }
+ (NSInteger)notteDalle { return [[self ud] integerForKey:K_DALLE] % 24; }
+ (void)setNotteDalle:(NSInteger)h { [[self ud] setInteger:(h + 24) % 24 forKey:K_DALLE]; [[self ud] synchronize]; }
+ (NSInteger)notteAlle { return [[self ud] integerForKey:K_ALLE] % 24; }
+ (void)setNotteAlle:(NSInteger)h { [[self ud] setInteger:(h + 24) % 24 forKey:K_ALLE]; [[self ud] synchronize]; }

+ (NSInteger)albaMinuti { NSInteger m = [[self ud] integerForKey:K_ALBA]; return (m >= 0 && m <= 60) ? m : 30; }
+ (void)setAlbaMinuti:(NSInteger)m { [[self ud] setInteger:MAX(0, MIN(60, m)) forKey:K_ALBA]; [[self ud] synchronize]; }
+ (BOOL)buongiorno { return [[self ud] boolForKey:K_BG]; }
+ (void)setBuongiorno:(BOOL)b { [[self ud] setBool:b forKey:K_BG]; [[self ud] synchronize]; }
// 1.1.3: l'indice 4 non e' piu' Rai Radio 3 ma Ambient Sleeping Pill. Una preferenza salvata con lo schema vecchio
// (chiave assente) viene migrata una volta sola: Rai Radio 3 -> Radio Swiss Classic, senza errori.
+ (NSInteger)sonnoSorgente {
    NSUserDefaults *ud = [self ud];
    NSInteger schema = [ud integerForKey:K_SSCH];
    NSInteger v = [SVSleepSources sourceForStored:[ud integerForKey:K_SSRC] schema:schema];
    if (schema < SV_SLEEP_SCHEMA) { [ud setInteger:v forKey:K_SSRC]; [ud setInteger:SV_SLEEP_SCHEMA forKey:K_SSCH]; [ud synchronize]; }
    return v;
}
+ (void)setSonnoSorgente:(NSInteger)i {
    [[self ud] setInteger:[SVSleepSources sourceForStored:i schema:SV_SLEEP_SCHEMA] forKey:K_SSRC];
    [[self ud] setInteger:SV_SLEEP_SCHEMA forKey:K_SSCH];
    [[self ud] synchronize];
}
+ (NSInteger)sonnoMinuti { NSInteger m = [[self ud] integerForKey:K_SMIN]; return m > 0 ? m : 30; }
+ (void)setSonnoMinuti:(NSInteger)m { [[self ud] setInteger:m forKey:K_SMIN]; [[self ud] synchronize]; }

+ (BOOL)eNotteAdesso:(NSDate *)now {
    if (![self notteAttiva]) return NO;
    NSInteger h = [[NSCalendar currentCalendar] component:NSCalendarUnitHour fromDate:now];
    NSInteger a = [self notteDalle], b = [self notteAlle];
    if (a == b) return NO;
    if (a < b) return h >= a && h < b;
    return h >= a || h < b;           // a cavallo della mezzanotte (es. 22 -> 7)
}
@end
