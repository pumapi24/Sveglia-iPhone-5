#import "SVPollGate.h"

@implementation SVPollGate
@synthesize bloccatoDa = _bloccatoDa;
- (void)noteStatus:(NSInteger)s {
    if (s == 401 || s == 403) _bloccatoDa = s;
    // un successo dopo un tasto premuto a mano vuol dire che token/indirizzo vanno di nuovo bene
    else if (s >= 200 && s < 300) _bloccatoDa = 0;
}
- (void)credentialsChanged { _bloccatoDa = 0; }
- (BOOL)shouldPoll { return _bloccatoDa == 0; }
@end
