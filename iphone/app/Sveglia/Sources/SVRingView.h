// Schermata intera "sveglia che suona": stesso stile (pelle nera, cifre argento, tasti argento).
#import <UIKit/UIKit.h>
#import "SVMetalButton.h"
#import "SVAlarm.h"

@interface SVRingView : UIView
@property (nonatomic, readonly) SVMetalButton *snoozeButton;   // "Posticipa 9 min"
@property (nonatomic, readonly) SVMetalButton *stopButton;     // "Stop"
- (void)showEvent:(SVRingEvent *)e;
@end
