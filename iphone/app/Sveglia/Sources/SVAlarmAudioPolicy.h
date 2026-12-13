// Decisioni della sveglia in secondo piano (1.0.7): solo Foundation, senza rete, senza UIKit e senza orologio
// interno (l'ora e' sempre un argomento): si provano sul box.
//  1) quando serve tenere vivo l'app con l'audio silenzioso (keep-alive);
//  2) quando "armare" una suoneria in-process (la notifica col suono viene sostituita da una muta + una rete di sicurezza);
//  3) la macchina a stati delle interruzioni audio (telefonate, Siri, reset dei servizi multimediali, cambio di uscita).
#import <Foundation/Foundation.h>

#define SV_ARM_LEAD_SECONDS      5.0     // la suoneria viene "armata" 5 s prima dell'ora
#define SV_SAFETY_SECONDS        60.0    // rete di sicurezza: notifica con suono 60 s dopo l'ora (si sposta in avanti mentre suona)
#define SV_SAFETY_PUSH_SECONDS   20.0    // mentre suona, la rete si sposta in avanti ogni 20 s
#define SV_BEAT_SECONDS          5.0     // controllo periodico in secondo piano
#define SV_FAIL_SAFETY_SECONDS   3.0     // se il suono non parte: la notifica col suono arriva dopo 3 s

// azioni decise dalla macchina a stati
#define SVAudioActResumeKeepAlive  1
#define SVAudioActResumeRing       2
#define SVAudioActRebuild          4     // i servizi multimediali sono stati riavviati: ricrea i player

@interface SVAlarmAudioPolicy : NSObject
// keep-alive acceso solo se c'e' almeno una sveglia accesa o un posticipo non ancora scaduto
+ (BOOL)keepAliveWantedForAlarms:(NSArray *)alarms snooze:(NSDictionary *)snooze now:(NSDate *)now;
// va armata la suoneria `fire`? solo se il keep-alive e' sano, l'ora e' entro SV_ARM_LEAD_SECONDS e non e' gia' armata
+ (BOOL)shouldArmFire:(NSDate *)fire now:(NSDate *)now armed:(NSDate *)armed keepAliveHealthy:(BOOL)healthy;
+ (BOOL)safetyPushDueAt:(NSDate *)now lastPush:(NSDate *)last;
@end

// Macchina a stati dell'audio: restituisce cosa fare a ogni evento. Il flag "ringing" lo imposta chi chiama
// (suona davvero una sveglia e non e' stata fermata); la suoneria riparte solo se ringing e' ancora vero.
@interface SVAudioStateMachine : NSObject {
    BOOL _wantKeepAlive, _ringing, _interrupted;
}
@property (nonatomic, assign) BOOL wantKeepAlive;
@property (nonatomic, assign) BOOL ringing;
@property (nonatomic, readonly) BOOL interrupted;
- (NSUInteger)interruptionBegan;
- (NSUInteger)interruptionEnded;                     // la suoneria riparte sempre; il keep-alive se serve
- (NSUInteger)mediaServicesReset;                    // ricrea tutto, poi riparte quel che serve
- (NSUInteger)routeChangeWithReason:(NSUInteger)r;   // AVAudioSessionRouteChangeReason*
@end

// Stato della "suoneria armata" (solo date e flag, senza notifiche): usato da SVAlarmCenter e provato sul box.
//   armata -> (suona) -> fine, oppure armata -> (non parte) -> notifica col suono dopo SV_FAIL_SAFETY_SECONDS.
@interface SVRingGuard : NSObject {
    NSDate *_armed, *_safety, *_lastPush;
    BOOL _ringing;
}
@property (nonatomic, retain) NSDate *armed;        // occorrenza che l'app suonera' da sola (nil = nessuna)
@property (nonatomic, retain) NSDate *safety;       // quando arriverebbe la rete di sicurezza (notifica col suono)
@property (nonatomic, retain) NSDate *lastPush;     // ultima volta che la rete e' stata spostata in avanti
@property (nonatomic, readonly) BOOL ringing;
- (BOOL)armIfDue:(NSDate *)fire now:(NSDate *)now healthy:(BOOL)healthy;   // YES = appena armata (va riprogrammato il piano)
- (BOOL)beganFire:(NSDate *)fire now:(NSDate *)now;       // il suono e' partito; YES = non era armata e lo e' diventata ora (piano da rifare)
- (NSDate *)pushIfDueAt:(NSDate *)now;                    // mentre suona: nuova data della rete (now + 60 s) ogni 20 s, altrimenti nil
- (NSDate *)failedAt:(NSDate *)now;                       // il suono non e' partito: la rete scatta fra 3 s (restituisce la data)
- (void)expireStaleAt:(NSDate *)now;                      // armata ma non e' successo nulla entro 5 s dall'ora: la rete fa il suo
- (void)reset;                                            // fine suoneria (Stop/Posticipa)
@end
