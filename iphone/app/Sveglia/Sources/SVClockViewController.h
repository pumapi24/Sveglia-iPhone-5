#import <UIKit/UIKit.h>
@interface SVClockViewController : UIViewController
- (void)appDidBecomeActive;
- (void)appWillResignActive;
- (void)checkTokenImport;   // file del token messo via SSH (una tantum)
@end
