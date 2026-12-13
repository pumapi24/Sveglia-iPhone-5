#import "SVSleepViewController.h"
#import "SVSleepPlayer.h"
#import "SVSettings.h"
#import "SVMetalButton.h"
#import "SVStyle.h"

@implementation SVSleepViewController {
    UILabel *_title, *_lTimer, *_status;
    NSArray *_sources;           // SVMetalButton
    UISegmentedControl *_timer;
    SVMetalButton *_btnGo, *_btnStop, *_btnClose;
    NSInteger _sel;
}

+ (NSArray *)minutes { return @[@15, @30, @45, @60, @90]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SV_RGB(12, 12, 13);
    _title = [[UILabel alloc] init];
    _title.text = @"Suoni per dormire";
    _title.font = [UIFont systemFontOfSize:22];
    _title.textColor = SV_COLOR_TEXT;
    [self.view addSubview:_title];
    NSMutableArray *b = [NSMutableArray array];
    NSInteger i = 0;
    for (NSString *t in [SVSleepPlayer titles]) {
        SVMetalButton *m = [[SVMetalButton alloc] initWithTitle:t];
        m.titleSize = 16;
        m.tag = i++;
        [m addTarget:self action:@selector(pick:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:m];
        [b addObject:m];
    }
    _sources = b;
    _lTimer = [[UILabel alloc] init];
    _lTimer.text = @"Si spegne da solo dopo (minuti):";
    _lTimer.font = [UIFont systemFontOfSize:14];
    _lTimer.textColor = SV_COLOR_DIM;
    [self.view addSubview:_lTimer];
    NSMutableArray *items = [NSMutableArray array];
    for (NSNumber *n in [SVSleepViewController minutes]) [items addObject:[n stringValue]];
    _timer = [[UISegmentedControl alloc] initWithItems:items];
    _timer.tintColor = SV_COLOR_TEXT;
    NSUInteger idx = [[SVSleepViewController minutes] indexOfObject:@([SVSettings sonnoMinuti])];
    _timer.selectedSegmentIndex = idx == NSNotFound ? 1 : (NSInteger)idx;
    [self.view addSubview:_timer];
    _btnGo = [[SVMetalButton alloc] initWithTitle:@"Avvia"];
    _btnGo.titleSize = 18;
    [_btnGo addTarget:self action:@selector(go) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_btnGo];
    _btnStop = [[SVMetalButton alloc] initWithTitle:@"Ferma"];
    _btnStop.titleSize = 18;
    [_btnStop addTarget:self action:@selector(stop) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_btnStop];
    _btnClose = [[SVMetalButton alloc] initWithTitle:@"Chiudi"];
    _btnClose.titleSize = 16;
    [_btnClose addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_btnClose];
    _status = [[UILabel alloc] init];
    _status.font = [UIFont systemFontOfSize:14];
    _status.textColor = SV_COLOR_TEXT;
    _status.numberOfLines = 2;
    _status.adjustsFontSizeToFitWidth = YES;
    [self.view addSubview:_status];
    SVSleepPlayer *p = [SVSleepPlayer shared];
    _sel = p.active ? p.source : MIN([SVSettings sonnoSorgente], (NSInteger)[_sources count] - 1);
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refresh)
                                                 name:SVSleepStateChangedNotification object:nil];
    [self refresh];
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)shouldAutorotate { return YES; }                 // gira tra i due versi orizzontali (muovendo il telefono)
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation { return UIInterfaceOrientationLandscapeLeft; }   // 1.1.2: di partenza, telefono fermo/piatto: tasto Home a SINISTRA = tasti volume IN ALTO

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width, m = 20, gap = 20;
    CGFloat cw = floor((W - 2 * m - gap) / 2), lx = m, rx = m + cw + gap;
    _title.frame = CGRectMake(lx, 10, cw, 28);
    CGFloat y = 46, bh = 44;
    for (SVMetalButton *b in _sources) { b.frame = CGRectMake(lx, y, cw, bh); y += bh + 9; }
    y = 46;
    _lTimer.frame = CGRectMake(rx, y, cw, 18); y += 24;
    _timer.frame = CGRectMake(rx, y, cw, 32); y += 46;
    CGFloat bw = (cw - 12) / 2;
    _btnGo.frame = CGRectMake(rx, y, bw, 52);
    _btnStop.frame = CGRectMake(rx + bw + 12, y, bw, 52); y += 62;
    _status.frame = CGRectMake(rx, y, cw, 40); y += 48;
    _btnClose.frame = CGRectMake(rx, MAX(y, self.view.bounds.size.height - 62), cw, 44);
}

- (void)refresh {
    SVSleepPlayer *p = [SVSleepPlayer shared];
    for (SVMetalButton *b in _sources) {
        BOOL on = b.tag == _sel;
        b.subtitle = on ? (p.active && p.source == _sel ? @"in riproduzione" : @"scelto") : nil;
        b.alpha = on ? 1.0 : 0.6;
    }
    _status.text = p.status ?: @"Scegli un suono e premi Avvia.";
    _btnStop.enabled = p.active;
    _btnStop.alpha = p.active ? 1 : 0.5;
}

- (void)pick:(SVMetalButton *)b {
    _sel = b.tag;
    [SVSettings setSonnoSorgente:_sel];
    if ([SVSleepPlayer shared].active) [self go];      // cambio al volo
    [self refresh];
}

- (void)go {
    NSInteger mins = [[[SVSleepViewController minutes] objectAtIndex:MAX(0, _timer.selectedSegmentIndex)] integerValue];
    [SVSettings setSonnoMinuti:mins];
    [SVSettings setSonnoSorgente:_sel];
    [[SVSleepPlayer shared] start:_sel minutes:mins];
    [self refresh];
}

- (void)stop { [[SVSleepPlayer shared] stopFading:YES]; [self refresh]; }

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
@end
