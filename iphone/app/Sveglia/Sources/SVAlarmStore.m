#import "SVAlarmStore.h"
#import "SVAlarmVolume.h"

#define K_ALARMS  @"sveglie.v1"
#define K_SNOOZE  @"sveglie.posticipo.v1"
#define K_ASKED   @"sveglie.permessoChiesto"
#define K_VOLUME  @"sveglie.volume.v1"
#define K_SAVEDV  @"sveglie.volumeSalvato.v1"

@implementation SVAlarmStore

- (id)initWithStorage:(id)storage {
    if ((self = [super init])) _storage = storage;
    return self;
}

- (void)flush { if ([_storage isKindOfClass:[NSUserDefaults class]]) [(NSUserDefaults *)_storage synchronize]; }

- (NSArray *)alarms {
    id raw = [_storage objectForKey:K_ALARMS];
    NSMutableArray *out = [NSMutableArray array];
    if (![raw isKindOfClass:[NSArray class]]) return out;
    NSUInteger i;
    for (i = 0; i < [raw count] && [out count] < SV_ALARM_MAX; i++) {
        SVAlarm *a = [SVAlarm alarmFromDictionary:[raw objectAtIndex:i]];
        if (a) [out addObject:a];
    }
    return out;
}

- (void)saveAlarms:(NSArray *)alarms {
    NSMutableArray *raw = [NSMutableArray array];
    NSUInteger i;
    for (i = 0; i < [alarms count] && [raw count] < SV_ALARM_MAX; i++)
        [raw addObject:[[alarms objectAtIndex:i] dictionary]];
    [_storage setObject:raw forKey:K_ALARMS];
    [self flush];
}

- (NSDictionary *)snooze {
    id s = [_storage objectForKey:K_SNOOZE];
    if (![s isKindOfClass:[NSDictionary class]]) return nil;
    id f = [s objectForKey:@"fire"], h = [s objectForKey:@"h"], m = [s objectForKey:@"m"], n = [s objectForKey:@"snd"];
    if (![f isKindOfClass:[NSNumber class]] || ![h isKindOfClass:[NSNumber class]] ||
        ![m isKindOfClass:[NSNumber class]] || ![n isKindOfClass:[NSNumber class]]) return nil;
    return s;
}

- (void)setSnooze:(NSDictionary *)s {
    if (s) [_storage setObject:s forKey:K_SNOOZE]; else [_storage removeObjectForKey:K_SNOOZE];
    [self flush];
}

- (BOOL)authAsked { return [[_storage objectForKey:K_ASKED] boolValue]; }
- (void)setAuthAsked:(BOOL)b { [_storage setObject:[NSNumber numberWithBool:b] forKey:K_ASKED]; [self flush]; }

- (float)volume {
    id v = [_storage objectForKey:K_VOLUME];
    if (![v isKindOfClass:[NSNumber class]]) return SV_VOLUME_DEFAULT;
    return [SVVolumeSession clamp:[v floatValue]];
}

- (void)setVolume:(float)v {
    [_storage setObject:[NSNumber numberWithFloat:[SVVolumeSession clamp:v]] forKey:K_VOLUME];
    [self flush];
}

- (float)savedVolume {
    id v = [_storage objectForKey:K_SAVEDV];
    if (![v isKindOfClass:[NSNumber class]]) return -1;
    float f = [v floatValue];
    if (f != f || f < 0 || f > 1) return -1;       // NaN o fuori scala: ignorato
    return f;
}

- (void)setSavedVolume:(float)v {
    if (v < 0 || v != v) [_storage removeObjectForKey:K_SAVEDV];
    else [_storage setObject:[NSNumber numberWithFloat:[SVVolumeSession clamp:v]] forKey:K_SAVEDV];
    [self flush];
}
@end
