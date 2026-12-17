// SvegliaLuci: due azioni Activator dentro SpringBoard.
//   volume giu' tenuto -> POST /spegni-camera  (solo le Hue della camera; NIENTE Scrivania/Tuya: stacca l'iPhone)
//   volume su  tenuto  -> POST /camera         (16 dic 2026: scambiato con il tasto Camera dell'app; prima /luce-soffusa)
// Mentre la sveglia suona (notifiche Darwin dall'app) i tasti tornano normali:
// l'evento non viene consumato, nessuna chiamata al hub.
// Token e indirizzo del hub: dalle impostazioni dell'app (ch.isan.sveglia), mai scritti nel log.
#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <notify.h>

#define HUB_HOTSPOT   @"http://10.77.0.1:8077"
#define HUB_TAILSCALE @"http://[IP_TAILSCALE_HUB]:8077"
#define L_SPEGNI  @"ch.isan.sveglia.luci.spegni"
#define L_SOFFUSA @"ch.isan.sveglia.luci.soffusa"
#define RING_MAX  (20 * 60)          // se l'app non manda "fine", dopo 20 min i tasti tornano attivi

@interface LAEvent : NSObject
+ (id)eventWithName:(NSString *)name mode:(NSString *)mode;
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, getter=isHandled) BOOL handled;
@end
@interface LAActivator : NSObject
+ (instancetype)sharedInstance;
- (void)registerListener:(id)listener forName:(NSString *)name;
- (BOOL)hasSeenListenerWithName:(NSString *)name;
- (void)assignEvent:(LAEvent *)event toListenerWithName:(NSString *)name;
- (id)listenerForEvent:(LAEvent *)event;
@end

static NSTimeInterval gRingSince = 0;     // 0 = non suona

static NSString *Str(const char *sym) {
    NSString * const *p = (NSString * const *)dlsym(RTLD_DEFAULT, sym);
    return p ? *p : nil;
}

static BOOL Squilla(void) {
    if (gRingSince <= 0) return NO;
    if ([NSDate timeIntervalSinceReferenceDate] - gRingSince > RING_MAX) { gRingSince = 0; return NO; }
    return YES;
}

static NSString *Pref(NSString *key) {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key, CFSTR("ch.isan.sveglia"));
    id o = CFBridgingRelease(v);
    if (![o isKindOfClass:[NSString class]]) {
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/ch.isan.sveglia.plist"];
        o = [d objectForKey:key];
    }
    return [o isKindOfClass:[NSString class]] ? [o stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : nil;
}

static NSArray *Hubs(void) {
    NSString *h = [[Pref(@"hubURL") lowercaseString] copy];
    while ([h hasSuffix:@"/"]) h = [h substringToIndex:h.length - 1];
    // solo i due indirizzi noti (stessa whitelist dell'app); quello scelto per primo
    if ([h isEqualToString:HUB_TAILSCALE]) return @[HUB_TAILSCALE, HUB_HOTSPOT];
    return @[HUB_HOTSPOT, HUB_TAILSCALE];
}

static void Post(NSString *path, NSArray *hubs, NSUInteger i) {
    NSString *tok = Pref(@"hubToken");
    if (![tok length] || i >= hubs.count) { NSLog(@"[SvegliaLuci] %@: hub non raggiunto o token assente", path); return; }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[hubs[i] stringByAppendingString:path]]
                                                     cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:6];
    r.HTTPMethod = @"POST";
    [r setValue:[@"Bearer " stringByAppendingString:tok] forHTTPHeaderField:@"Authorization"];
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    r.HTTPBody = [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
    [[[NSURLSession sharedSession] dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *resp, NSError *e) {
        NSInteger st = [resp isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)resp statusCode] : 0;
        NSLog(@"[SvegliaLuci] %@ via %@ -> %ld", path, hubs[i], (long)st);
        if (st >= 200 && st < 300) {
            dispatch_async(dispatch_get_main_queue(), ^{ AudioServicesPlaySystemSound(kSystemSoundID_Vibrate); });
        } else if (st == 0) {
            Post(path, hubs, i + 1);          // rete giu': prova l'altro indirizzo
        }
    }] resume];
}

@interface SVLuciListener : NSObject
@end
@implementation SVLuciListener
- (void)activator:(LAActivator *)a receiveEvent:(LAEvent *)event forListenerName:(NSString *)name {
    if (Squilla()) { NSLog(@"[SvegliaLuci] sveglia in corso: tasto lasciato al sistema"); return; }
    event.handled = YES;
    Post([name isEqualToString:L_SPEGNI] ? @"/spegni-camera" : @"/camera", Hubs(), 0);
}
- (NSString *)activator:(LAActivator *)a requiresLocalizedTitleForListenerName:(NSString *)name {
    return [name isEqualToString:L_SPEGNI] ? @"Luci: camera spenta" : @"Luci: camera accendi/spegni";
}
- (NSString *)activator:(LAActivator *)a requiresLocalizedDescriptionForListenerName:(NSString *)name {
    return [name isEqualToString:L_SPEGNI] ? @"Spegne le luci Hue della camera (non la Scrivania)" : @"Accende o spegne le luci Hue della camera (come il tasto Camera di prima)";
}
- (NSString *)activator:(LAActivator *)a requiresLocalizedGroupForListenerName:(NSString *)name { return @"Sveglia"; }
- (NSArray *)activator:(LAActivator *)a requiresCompatibleEventModesForListenerWithName:(NSString *)name {
    NSMutableArray *m = [NSMutableArray array];
    for (NSString *s in @[Str("LAEventModeSpringBoard") ?: @"", Str("LAEventModeApplication") ?: @"", Str("LAEventModeLockScreen") ?: @""])
        if (s.length) [m addObject:s];
    return m;
}
- (BOOL)activator:(LAActivator *)a requiresNeedsPoweredDisplayForListenerName:(NSString *)name { return NO; }
@end

static SVLuciListener *gListener;

static void AssignDefaults(LAActivator *la, NSString *eventSym, NSString *listener) {
    NSString *ev = Str([eventSym UTF8String]);
    if (!ev) { NSLog(@"[SvegliaLuci] evento %@ non trovato", eventSym); return; }
    Class E = objc_getClass("LAEvent");
    static const char *modes[] = {"LAEventModeSpringBoard", "LAEventModeApplication", "LAEventModeLockScreen"};
    for (int k = 0; k < 3; k++) {
        NSString *mode = Str(modes[k]); if (!mode) continue;
        LAEvent *e = [E eventWithName:ev mode:mode];
        if (![la listenerForEvent:e]) [la assignEvent:e toListenerWithName:listener];   // non tocca gesti gia' usati
    }
}

static void Register(void) {
    Class C = objc_getClass("LAActivator");
    if (!C || gListener) return;
    LAActivator *la = [C sharedInstance];
    gListener = [SVLuciListener new];
    BOOL first = ![la hasSeenListenerWithName:L_SPEGNI];
    [la registerListener:gListener forName:L_SPEGNI];
    [la registerListener:gListener forName:L_SOFFUSA];
    if (first) {   // solo la prima volta: poi decide l'utente nelle impostazioni di Activator
        AssignDefaults(la, @"LAEventNameVolumeDownHoldShort", L_SPEGNI);
        AssignDefaults(la, @"LAEventNameVolumeUpHoldShort", L_SOFFUSA);
    }
    NSLog(@"[SvegliaLuci] pronto (prima volta: %d)", first);
}

__attribute__((constructor)) static void SvegliaLuciInit(void) {
    @autoreleasepool {
        int tok;
        notify_register_dispatch("ch.isan.sveglia.squillo.inizio", &tok, dispatch_get_main_queue(), ^(int t) {
            gRingSince = [NSDate timeIntervalSinceReferenceDate]; });
        notify_register_dispatch("ch.isan.sveglia.squillo.fine", &tok, dispatch_get_main_queue(), ^(int t) {
            gRingSince = 0; });
        dlopen("/usr/lib/libactivator.dylib", RTLD_LAZY);
        [[NSNotificationCenter defaultCenter] addObserverForName:@"UIApplicationDidFinishLaunchingNotification" object:nil
                                                           queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) { Register(); }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ Register(); });
    }
}
