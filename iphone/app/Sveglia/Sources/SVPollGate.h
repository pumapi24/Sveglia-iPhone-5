// Decide se il controllo periodico GET /ora puo' girare.
// Dopo un 401 o 403 (da qualsiasi chiamata) si ferma finche' token o indirizzo non cambiano.
// Solo Foundation: testato anche sul box.
#import <Foundation/Foundation.h>

@interface SVPollGate : NSObject {
    NSInteger _bloccatoDa;     // 0 = libero, altrimenti 401 o 403
}
@property (nonatomic, readonly) NSInteger bloccatoDa;
- (void)noteStatus:(NSInteger)httpStatus;   // dopo ogni risposta del hub
- (void)credentialsChanged;                 // token o indirizzo cambiati: si riparte
- (BOOL)shouldPoll;
@end
