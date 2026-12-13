#import <UIKit/UIKit.h>
@protocol SVSettingsDelegate <NSObject>
- (void)settingsDidClose:(BOOL)saved;
@end
// Schermata impostazioni: token (digitato una volta), indirizzo del hub, attenuazione notturna.
@interface SVSettingsViewController : UIViewController
@property (nonatomic, weak) id<SVSettingsDelegate> delegate;
@end
