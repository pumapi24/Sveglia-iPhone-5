#import "SVAppDelegate.h"
#import "SVClockViewController.h"
#import "SVAlarmCenter.h"
#import "SVAlarmPlayer.h"

@implementation SVAppDelegate {
    SVClockViewController *_clock;
}

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts {
    [[SVAlarmPlayer shared] restorePendingVolumeAtLaunch];   // chiusa con il volume alzato? rimettilo
    [[SVAlarmCenter shared] start];     // delegato delle notifiche (dev'essere impostato al lancio) e riprogrammazione
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.backgroundColor = [UIColor blackColor];
    _clock = [[SVClockViewController alloc] init];
    [SVAlarmCenter shared].listener = (id<SVAlarmCenterListener>)_clock;   // conformità dichiarata nel .m del controller
    self.window.rootViewController = _clock;
    [self.window makeKeyAndVisible];
    [_clock checkTokenImport];          // all'avvio (e di nuovo a ogni ritorno in primo piano)
    return YES;
}

- (void)applicationDidBecomeActive:(UIApplication *)app { [_clock appDidBecomeActive]; }
- (void)applicationWillResignActive:(UIApplication *)app { [_clock appWillResignActive]; }
@end
