#import <UIKit/UIKit.h>
#import "SVAlarm.h"

@protocol SVAlarmEditorDelegate <NSObject>
- (void)alarmEditorDidFinish;      // salvata, eliminata o annullata: ricarica l'elenco
@end

// Editor di una sveglia: ora, giorni (L M M G V S D), suono con anteprima.
@interface SVAlarmEditorViewController : UIViewController
@property (nonatomic, weak) id<SVAlarmEditorDelegate> delegate;
- (instancetype)initWithAlarm:(SVAlarm *)alarm index:(NSInteger)index;   // index -1 = nuova
@end
