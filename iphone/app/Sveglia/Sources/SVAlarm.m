#import "SVAlarm.h"

@implementation SVAlarm
@synthesize hour = _hour, minute = _minute, days = _days, sound = _sound, enabled = _enabled,
            armedAt = _armedAt, lastRung = _lastRung;

static void SVNum(NSDictionary *d, NSString *k, double lo, double hi, BOOL *ok) {
    id v = [d objectForKey:k];
    if (![v isKindOfClass:[NSNumber class]] || [v doubleValue] < lo || [v doubleValue] > hi) *ok = NO;
}

+ (SVAlarm *)alarmFromDictionary:(NSDictionary *)d {
    if (![d isKindOfClass:[NSDictionary class]]) return nil;
    BOOL ok = YES;
    SVNum(d, @"h", 0, 23, &ok); SVNum(d, @"m", 0, 59, &ok); SVNum(d, @"days", 0, 127, &ok);
    SVNum(d, @"snd", 0, SV_SOUND_COUNT - 1, &ok); SVNum(d, @"on", 0, 1, &ok);
    if (!ok) return nil;
    SVAlarm *a = [[SVAlarm alloc] init];
    a.hour = [[d objectForKey:@"h"] integerValue];
    a.minute = [[d objectForKey:@"m"] integerValue];
    a.days = [[d objectForKey:@"days"] integerValue];
    a.sound = [[d objectForKey:@"snd"] integerValue];
    a.enabled = [[d objectForKey:@"on"] boolValue];
    id armed = [d objectForKey:@"armed"], rung = [d objectForKey:@"rung"];
    a.armedAt = [armed isKindOfClass:[NSNumber class]] ? [armed doubleValue] : 0;
    a.lastRung = [rung isKindOfClass:[NSNumber class]] ? [rung doubleValue] : 0;
    return a;
}

- (NSDictionary *)dictionary {
    return [NSDictionary dictionaryWithObjectsAndKeys:
        [NSNumber numberWithInteger:_hour], @"h", [NSNumber numberWithInteger:_minute], @"m",
        [NSNumber numberWithInteger:_days], @"days", [NSNumber numberWithInteger:_sound], @"snd",
        [NSNumber numberWithBool:_enabled], @"on", [NSNumber numberWithDouble:_armedAt], @"armed",
        [NSNumber numberWithDouble:_lastRung], @"rung", nil];
}

- (SVAlarm *)clone { return [SVAlarm alarmFromDictionary:[self dictionary]]; }

- (void)armAt:(NSDate *)now { _armedAt = [now timeIntervalSince1970]; _lastRung = 0; }
- (BOOL)isOneTime { return (_days & SV_DAYS_ALL) == 0; }
- (NSString *)timeString { return [NSString stringWithFormat:@"%02ld:%02ld", (long)_hour, (long)_minute]; }

- (NSString *)daysSummary {
    NSInteger d = _days & SV_DAYS_ALL;
    if (d == 0) return @"Una volta";
    if (d == SV_DAYS_ALL) return @"Ogni giorno";
    NSMutableArray *p = [NSMutableArray array];
    NSInteger i;
    for (i = 0; i < 7; i++) if (d & (1 << i)) [p addObject:[SVAlarm dayShort:i]];
    return [p componentsJoinedByString:@" "];
}

+ (NSString *)soundTitle:(NSInteger)i {
    static NSString *const t[SV_SOUND_COUNT] = {@"Campanelli", @"Bip dolce", @"Alba", @"Campana", @"Carillon", @"Marimba"};
    return (i >= 0 && i < SV_SOUND_COUNT) ? t[i] : t[0];
}
+ (NSString *)soundFile:(NSInteger)i {
    static NSString *const f[SV_SOUND_COUNT] = {@"sveglia_campanelli.wav", @"sveglia_bip.wav", @"sveglia_alba.wav",
        @"sveglia_campana.wav", @"sveglia_carillon.wav", @"sveglia_marimba.wav"};
    return (i >= 0 && i < SV_SOUND_COUNT) ? f[i] : f[0];
}
+ (NSString *)dayLetter:(NSInteger)i {
    static NSString *const l[7] = {@"L", @"M", @"M", @"G", @"V", @"S", @"D"};
    return (i >= 0 && i < 7) ? l[i] : @"";
}
+ (NSString *)dayShort:(NSInteger)i {
    static NSString *const l[7] = {@"lun", @"mar", @"mer", @"gio", @"ven", @"sab", @"dom"};
    return (i >= 0 && i < 7) ? l[i] : @"";
}
@end

@implementation SVRingEvent
@synthesize hour = _hour, minute = _minute, sound = _sound, fire = _fire, snoozed = _snoozed;
@end
