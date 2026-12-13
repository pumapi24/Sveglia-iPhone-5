#import "SVAlarmSystemVolume.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#include <dlfcn.h>
#include <math.h>

// Categorie di volume di AVSystemController su iOS 10 (viste nei log di SpringBoard e in tweak noti):
//   @"Audio/Video" = musica/video/AVAudioPlayer (il nostro caso)   @"Ringtone" = suoneria/avvisi.
// "Audioplayer" non risulta come categoria reale e NON e' usato.
#define SV_VOL_CATEGORY @"Audio/Video"
#define SV_CELESTIAL_PATH "/System/Library/PrivateFrameworks/Celestial.framework/Celestial"

// dichiarazioni minime: servono solo al compilatore, la classe vera e' cercata a runtime
@protocol SVAVSCClass <NSObject>
+ (id)sharedAVSystemController;
@end
@protocol SVAVSC <NSObject>
- (BOOL)getVolume:(float *)volume forCategory:(NSString *)category;
- (BOOL)setVolumeTo:(float)volume forCategory:(NSString *)category;
@end

@implementation SVSystemVolume {
    NSInteger _avsc;               // 0 non ancora provato, 1 funziona, -1 non disponibile/non funziona
    MPVolumeView *_mpv;
    NSString *_path;
}

- (NSString *)pathName { return _path; }

- (id<SVAVSC>)controller {
    if (_avsc < 0) return nil;
    Class k = NSClassFromString(@"AVSystemController");
    if (!k) {                                              // non ancora caricata: apri Celestial a runtime
        dlopen(SV_CELESTIAL_PATH, RTLD_LAZY);
        k = NSClassFromString(@"AVSystemController");
    }
    if (!k || ![k respondsToSelector:@selector(sharedAVSystemController)]) return nil;
    id c = [(Class<SVAVSCClass>)k sharedAVSystemController];
    if (!c || ![c respondsToSelector:@selector(getVolume:forCategory:)] ||
        ![c respondsToSelector:@selector(setVolumeTo:forCategory:)]) return nil;
    return (id<SVAVSC>)c;
}

#pragma mark - MPVolumeView (ripiego)

- (UISlider *)findSlider:(UIView *)v {
    if ([v isKindOfClass:[UISlider class]]) return (UISlider *)v;
    for (UIView *s in v.subviews) { UISlider *r = [self findSlider:s]; if (r) return r; }
    return nil;
}

- (UISlider *)slider {
    if (!_mpv) {
        UIWindow *w = [UIApplication sharedApplication].keyWindow;
        if (!w) return nil;
        _mpv = [[MPVolumeView alloc] initWithFrame:CGRectMake(-2000, -2000, 200, 40)];   // fuori schermo ma NON nascosto
        _mpv.alpha = 0.01;                                                                // (nascosto non funziona / fa comparire il banner)
        _mpv.userInteractionEnabled = NO;
        [w addSubview:_mpv];
    }
    UISlider *s = [self findSlider:_mpv];
    if (!s) { [_mpv setNeedsLayout]; [_mpv layoutIfNeeded]; s = [self findSlider:_mpv]; }
    return s;
}

#pragma mark - SVVolumeBackend

- (BOOL)readVolume:(float *)v {
    id<SVAVSC> c = [self controller];
    float x = -1;
    if (c && [c getVolume:&x forCategory:SV_VOL_CATEGORY] && x == x && x >= 0 && x <= 1) { *v = x; return YES; }
    x = [AVAudioSession sharedInstance].outputVolume;          // pubblico: vale con la sessione audio attiva
    if (x == x && x >= 0 && x <= 1) { *v = x; return YES; }
    UISlider *s = [self slider];
    if (s) { *v = s.value; return YES; }
    return NO;
}

- (BOOL)writeVolume:(float)v {
    if (v != v) return NO;
    if (v < 0) { v = 0; }
    if (v > 1) { v = 1; }
    id<SVAVSC> c = [self controller];
    if (c && _avsc >= 0) {
        BOOL set = [c setVolumeTo:v forCategory:SV_VOL_CATEGORY];
        float back = -1;
        BOOL readBack = [c getVolume:&back forCategory:SV_VOL_CATEGORY];
        if (set && (!readBack || fabsf(back - v) < 0.08f)) { _avsc = 1; _path = @"AVSystemController"; return YES; }
        if (_avsc == 0) _avsc = -1;                            // non ha funzionato alla prima prova: da ora solo il ripiego
    }
    UISlider *s = [self slider];
    if (s) {
        [s setValue:v animated:NO];
        [s sendActionsForControlEvents:UIControlEventValueChanged];
        _path = @"MPVolumeView";
        return YES;
    }
    return NO;
}
@end
