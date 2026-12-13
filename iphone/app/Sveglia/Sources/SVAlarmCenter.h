// Collega motore delle sveglie, salvataggio e notifiche locali di riserva (UNUserNotificationCenter, iOS 10).
// Le notifiche servono solo quando l'app e' in secondo piano; con l'app in primo piano suona l'app.
#import <Foundation/Foundation.h>
#import "SVAlarmStore.h"
#import "SVAlarmEngine.h"

@protocol SVAlarmCenterListener <NSObject>
- (void)alarmCenterShouldCheck;     // e' arrivata/toccata una notifica (o scatta il timer in secondo piano): controlla subito le sveglie
- (void)alarmCenterStopRequested;      // tasto «Stop» della notifica muta (anche a schermo bloccato)
- (void)alarmCenterSnoozeRequested;    // tasto «Posticipa 9 min» della notifica muta
@end

@interface SVAlarmCenter : NSObject
+ (SVAlarmCenter *)shared;
@property (nonatomic, readonly) SVAlarmStore *store;
@property (nonatomic, readonly) SVAlarmEngine *engine;
@property (nonatomic, weak) id<SVAlarmCenterListener> listener;
@property (nonatomic, readonly) NSInteger authState;     // -1 non ancora deciso, 0 negato, 1 consentito
- (void)start;                    // al lancio: delegato, stato del permesso, riprogramma
- (void)alarmsChanged;            // dopo ogni modifica: riprogramma le notifiche
- (void)requestAuthorizationIfNeeded;   // la prima volta che si attiva una sveglia
- (void)refreshAuthState;
- (void)clearDelivered;           // toglie dal centro notifiche quelle gia' arrivate
// 1.0.7 - suoneria in-process (anche in secondo piano): chiamati da chi mostra la schermata di suoneria
- (void)ringBegan:(NSDate *)fire;     // il suono e' partito: la notifica col suono di questa occorrenza e' gia' sostituita; la rete di sicurezza si sposta in avanti
- (void)ringFailed;                   // il suono NON e' partito: la notifica col suono arriva subito (dopo ~3 s)
- (void)ringEnded;                    // Stop o Posticipa: cancella muta e rete, riprogramma tutto com'era (e il posticipo)
@property (nonatomic, readonly) BOOL ringing;
@end
