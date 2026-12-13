#import "SVAlarmAudioPolicy.h"
#import "SVAlarm.h"

@implementation SVAlarmAudioPolicy

+ (BOOL)keepAliveWantedForAlarms:(NSArray *)alarms snooze:(NSDictionary *)snooze now:(NSDate *)now {
    NSUInteger i;
    for (i = 0; i < [alarms count]; i++) {
        id a = [alarms objectAtIndex:i];
        if ([a isKindOfClass:[SVAlarm class]] && [(SVAlarm *)a enabled]) return YES;
    }
    id f = [snooze objectForKey:@"fire"];
    if ([f isKindOfClass:[NSNumber class]] && now) {
        // posticipo ancora da suonare (o scaduto da meno di SV_GRACE_SECONDS: l'app potrebbe doverlo ancora recuperare)
        if ([f doubleValue] > [now timeIntervalSince1970] - SV_GRACE_SECONDS) return YES;
    }
    return NO;
}

+ (BOOL)shouldArmFire:(NSDate *)fire now:(NSDate *)now armed:(NSDate *)armed keepAliveHealthy:(BOOL)healthy {
    if (!fire || !now || !healthy) return NO;
    NSTimeInterval dt = [fire timeIntervalSinceDate:now];
    if (dt < 0 || dt > SV_ARM_LEAD_SECONDS) return NO;                       // troppo presto o gia' passata
    if (armed && fabs([armed timeIntervalSinceDate:fire]) < 1.0) return NO;  // gia' armata
    return YES;
}

+ (BOOL)safetyPushDueAt:(NSDate *)now lastPush:(NSDate *)last {
    if (!last) return YES;
    return [now timeIntervalSinceDate:last] >= SV_SAFETY_PUSH_SECONDS;
}
@end

@implementation SVAudioStateMachine
@synthesize wantKeepAlive = _wantKeepAlive, ringing = _ringing, interrupted = _interrupted;

- (NSUInteger)resumeActions {
    NSUInteger a = 0;
    if (_ringing) a |= SVAudioActResumeRing;
    if (_wantKeepAlive) a |= SVAudioActResumeKeepAlive;
    return a;
}

- (NSUInteger)interruptionBegan { _interrupted = YES; return 0; }

- (NSUInteger)interruptionEnded {
    _interrupted = NO;
    return [self resumeActions];
}

- (NSUInteger)mediaServicesReset {
    _interrupted = NO;
    return SVAudioActRebuild | [self resumeActions];
}

- (NSUInteger)routeChangeWithReason:(NSUInteger)r {
    // 1 nuovo dispositivo, 2 dispositivo scomparso (cuffie staccate: l'audio si ferma da solo), 6 risveglio, 7 nessuna uscita adatta.
    // 3 (cambio di categoria) lo causiamo noi stessi: va ignorato, altrimenti si va in ciclo.
    if (_interrupted) return 0;                   // ci pensera' la fine dell'interruzione
    if (r == 1 || r == 2 || r == 6 || r == 7) return [self resumeActions];
    return 0;
}
@end

@implementation SVRingGuard
@synthesize armed = _armed, safety = _safety, lastPush = _lastPush, ringing = _ringing;

- (BOOL)armIfDue:(NSDate *)fire now:(NSDate *)now healthy:(BOOL)healthy {
    if (![SVAlarmAudioPolicy shouldArmFire:fire now:now armed:_armed keepAliveHealthy:healthy]) return NO;
    self.armed = fire;
    self.safety = [fire dateByAddingTimeInterval:SV_SAFETY_SECONDS];
    self.lastPush = nil;
    return YES;
}

- (BOOL)beganFire:(NSDate *)fire now:(NSDate *)now {
    BOOL late = !_armed || fabs([_armed timeIntervalSinceDate:fire]) >= 1.0;
    if (late) { self.armed = fire; }
    _ringing = YES;
    self.safety = [now dateByAddingTimeInterval:SV_SAFETY_SECONDS];
    self.lastPush = now;
    return late;
}

- (NSDate *)pushIfDueAt:(NSDate *)now {
    if (!_armed || !_ringing || ![SVAlarmAudioPolicy safetyPushDueAt:now lastPush:_lastPush]) return nil;
    self.safety = [now dateByAddingTimeInterval:SV_SAFETY_SECONDS];
    self.lastPush = now;
    return _safety;
}

- (NSDate *)failedAt:(NSDate *)now {
    _ringing = NO;
    self.safety = [now dateByAddingTimeInterval:SV_FAIL_SAFETY_SECONDS];
    self.armed = nil;
    return _safety;
}

- (void)expireStaleAt:(NSDate *)now {
    if (_armed && !_ringing && [now timeIntervalSinceDate:_armed] > SV_ARM_LEAD_SECONDS) self.armed = nil;
}

- (void)reset {
    _ringing = NO; self.armed = nil; self.safety = nil;
    self.lastPush = nil;
}
@end
