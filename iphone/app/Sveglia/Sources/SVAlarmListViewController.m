#import "SVAlarmListViewController.h"
#import "SVAlarmEditorViewController.h"
#import "SVAlarmCenter.h"
#import "SVAlarmPlayer.h"
#import "SVAlarmVolume.h"
#import "SVMetalButton.h"
#import "SVStyle.h"

#define ROW_H 50.0
#define ROW_GAP 6.0
#define VOL_H 62.0

// Una riga dell'elenco: ora grande, giorni, suono, interruttore. Tocco = modifica.
@interface SVAlarmRow : UIControl
@property (nonatomic, strong) UISwitch *sw;
@property (nonatomic, strong) UILabel *time, *sub;
@property (nonatomic, strong) NSArray *letters;
@end
@implementation SVAlarmRow
- (instancetype)initWithAlarm:(SVAlarm *)a {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.backgroundColor = SV_RGB(28, 29, 31);
        self.layer.cornerRadius = 10; self.layer.borderWidth = 1; self.layer.borderColor = SV_RGB(80, 82, 86).CGColor;
        BOOL on = a.enabled;
        _time = [[UILabel alloc] init];
        _time.font = [UIFont monospacedDigitSystemFontOfSize:32 weight:UIFontWeightLight];
        _time.text = [a timeString];
        _time.textColor = on ? SV_COLOR_TEXT : SV_RGB(90, 92, 96);
        _time.userInteractionEnabled = NO;
        [self addSubview:_time];
        NSMutableArray *ls = [NSMutableArray array];
        NSInteger i;
        for (i = 0; i < 7; i++) {
            UILabel *l = [[UILabel alloc] init];
            l.text = [SVAlarm dayLetter:i]; l.textAlignment = NSTextAlignmentCenter;
            l.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
            BOOL d = (a.days & (1 << i)) != 0;
            l.textColor = !on ? SV_RGB(70, 72, 76) : d ? SV_COLOR_TEXT : SV_RGB(78, 80, 84);
            l.userInteractionEnabled = NO;
            [self addSubview:l]; [ls addObject:l];
        }
        _letters = ls;
        _sub = [[UILabel alloc] init];
        _sub.font = [UIFont systemFontOfSize:12];
        _sub.textColor = SV_COLOR_DIM;
        _sub.text = [NSString stringWithFormat:@"%@  \u00b7  %@", [a daysSummary], [SVAlarm soundTitle:a.sound]];
        _sub.userInteractionEnabled = NO;
        [self addSubview:_sub];
        _sw = [[UISwitch alloc] init];
        _sw.on = on; _sw.onTintColor = SV_RGB(150, 152, 156);
        [self addSubview:_sw];
        self.isAccessibilityElement = NO;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    _time.frame = CGRectMake(14, 0, 96, H);
    CGSize sz = _sw.intrinsicContentSize;
    _sw.frame = CGRectMake(W - sz.width - 12, (H - sz.height) / 2, sz.width, sz.height);
    CGFloat x0 = 120, w = 24, i;
    for (i = 0; i < 7; i++) ((UILabel *)_letters[(NSUInteger)i]).frame = CGRectMake(x0 + i * w, 7, w, 18);
    _sub.frame = CGRectMake(x0, 27, W - x0 - sz.width - 24, 16);
}
@end

@interface SVAlarmListViewController () <SVAlarmEditorDelegate>
@end

@implementation SVAlarmListViewController {
    UIScrollView *_scroll;
    UILabel *_title, *_warn;
    SVMetalButton *_done, *_add, *_volTest;
    NSMutableArray *_rows;
    UIView *_volBox;                       // "Volume sveglia" (1.0.6): cursore globale + Prova volume
    UILabel *_volName, *_volPct, *_volNote;
    UISlider *_volSlider;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SV_RGB(12, 12, 13);
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];
    _title = [[UILabel alloc] init];
    _title.text = @"Sveglie"; _title.font = [UIFont systemFontOfSize:24]; _title.textColor = SV_COLOR_TEXT;
    [_scroll addSubview:_title];
    _done = [[SVMetalButton alloc] initWithTitle:@"Fatto"];
    _done.titleSize = 15;
    [_done addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:_done];
    _add = [[SVMetalButton alloc] initWithTitle:@"Aggiungi sveglia"];
    _add.titleSize = 16;
    [_add addTarget:self action:@selector(addAlarm) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:_add];
    [self buildVolumeBox];
    _warn = [[UILabel alloc] init];
    _warn.font = [UIFont systemFontOfSize:12]; _warn.numberOfLines = 0;
    [_scroll addSubview:_warn];
    _rows = [NSMutableArray array];
    [self reload];
    [[SVAlarmCenter shared] refreshAuthState];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reload]; }
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [[SVAlarmPlayer shared] stop]; }   // niente prova che continua sotto l'editor

#pragma mark - Volume sveglia

- (void)buildVolumeBox {
    _volBox = [[UIView alloc] init];
    _volBox.backgroundColor = SV_RGB(28, 29, 31);
    _volBox.layer.cornerRadius = 10; _volBox.layer.borderWidth = 1; _volBox.layer.borderColor = SV_RGB(80, 82, 86).CGColor;
    [_scroll addSubview:_volBox];
    _volName = [[UILabel alloc] init];
    _volName.text = @"Volume sveglia"; _volName.font = [UIFont systemFontOfSize:15]; _volName.textColor = SV_COLOR_TEXT;
    [_volBox addSubview:_volName];
    _volPct = [[UILabel alloc] init];
    _volPct.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightMedium]; _volPct.textColor = SV_COLOR_TEXT;
    [_volBox addSubview:_volPct];
    _volSlider = [[UISlider alloc] init];
    _volSlider.minimumValue = SV_VOLUME_SLIDER_MIN; _volSlider.maximumValue = 1.0f;
    _volSlider.minimumTrackTintColor = SV_RGB(170, 172, 176);
    _volSlider.maximumTrackTintColor = SV_RGB(60, 62, 66);
    _volSlider.value = [[SVAlarmCenter shared].store volume];
    _volSlider.accessibilityLabel = @"Volume sveglia";
    [_volSlider addTarget:self action:@selector(volDragging) forControlEvents:UIControlEventValueChanged];
    [_volSlider addTarget:self action:@selector(volSave) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [_volBox addSubview:_volSlider];
    _volNote = [[UILabel alloc] init];
    _volNote.font = [UIFont systemFontOfSize:11]; _volNote.textColor = SV_COLOR_DIM;
    [_volBox addSubview:_volNote];
    _volTest = [[SVMetalButton alloc] initWithTitle:@"Prova volume"];
    _volTest.titleSize = 15;
    [_volTest addTarget:self action:@selector(volTest) forControlEvents:UIControlEventTouchUpInside];
    [_volBox addSubview:_volTest];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(volTestEnded)
        name:SVAlarmPlayerStateChangedNotification object:nil];
    [self volDragging];
    [self volNoteDefault];
}

- (void)volNoteDefault {
    _volNote.text = @"Quando suona, il volume del telefono sale piano piano fino a qui; poi torna com'era.";
    _volNote.textColor = SV_COLOR_DIM;
}

- (void)volDragging { _volPct.text = [NSString stringWithFormat:@"%d%%", (int)lroundf(_volSlider.value * 100)]; }

- (void)volSave {
    [self volDragging];
    [[SVAlarmCenter shared].store setVolume:_volSlider.value];     // limitato a 0...1 e salvato
}

// "Prova volume": suona la sveglia accesa (o la prima) a questo livello, ~5 s; un secondo tocco ferma
- (void)volTest {
    [self volSave];
    SVAlarmPlayer *p = [SVAlarmPlayer shared];
    NSInteger snd = 0;
    NSArray *alarms = [[SVAlarmCenter shared].store alarms];
    NSUInteger i;
    BOOL found = NO;
    for (i = 0; i < alarms.count && !found; i++) if ([alarms[i] enabled]) { snd = [alarms[i] sound]; found = YES; }
    if (!found && alarms.count) snd = [alarms[0] sound];
    BOOL was = p.volumePreviewing;
    [p previewVolume:snd];
    if (was || !p.volumePreviewing) { [self volTestEnded]; return; }
    _volTest.title = @"Ferma prova";
    NSString *path = p.volumePath;
    _volNote.text = path ? [NSString stringWithFormat:@"Volume del telefono regolato con: %@.", path]
                         : @"Non riesco a cambiare il volume del telefono: regolalo a mano.";
    _volNote.textColor = path ? SV_COLOR_DIM : SV_COLOR_WARN;
}

- (void)volTestEnded { _volTest.title = @"Prova volume"; }

- (void)reload {
    for (UIView *r in _rows) [r removeFromSuperview];
    [_rows removeAllObjects];
    NSArray *alarms = [[SVAlarmCenter shared].store alarms];
    NSUInteger i;
    for (i = 0; i < alarms.count; i++) {
        SVAlarmRow *r = [[SVAlarmRow alloc] initWithAlarm:alarms[i]];
        r.tag = (NSInteger)i;
        [r addTarget:self action:@selector(editRow:) forControlEvents:UIControlEventTouchUpInside];
        [r.sw addTarget:self action:@selector(switched:) forControlEvents:UIControlEventValueChanged];
        r.sw.tag = (NSInteger)i;
        [_scroll addSubview:r]; [_rows addObject:r];
    }
    _add.hidden = alarms.count >= SV_ALARM_MAX;
    NSInteger st = [SVAlarmCenter shared].authState;
    BOOL anyOn = NO;
    for (SVAlarm *a in alarms) if (a.enabled) anyOn = YES;
    if (st == 0 && anyOn) {
        _warn.text = @"Le notifiche sono disattivate: con l'app in secondo piano la sveglia non suona. Attivale in Impostazioni di iOS \u2192 Notifiche \u2192 Sveglia.";
        _warn.textColor = SV_COLOR_WARN;
    } else {
        _warn.text = @"Le modifiche si salvano subito. Con una sveglia accesa l'app resta attiva anche in secondo piano: non chiuderla dal selettore delle app. Se viene chiusa suona solo la notifica (max 30 s, segue silenzioso e volume).";
        _warn.textColor = SV_COLOR_DIM;
    }
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width, m = 20;
    _title.frame = CGRectMake(m, 12, 200, 28);
    _done.frame = CGRectMake(W - m - 110, 8, 110, 34);
    _volBox.frame = CGRectMake(m, 50, W - 2 * m, VOL_H);
    {
        CGFloat bw = W - 2 * m, bx = 124 + 14;
        _volTest.frame = CGRectMake(bw - 14 - 124, 10, 124, 34);
        _volName.frame = CGRectMake(14, 5, 150, 20);
        _volPct.frame = CGRectMake(bw - bx - 14 - 52, 5, 52, 20); _volPct.textAlignment = NSTextAlignmentRight;
        _volSlider.frame = CGRectMake(14, 24, bw - bx - 28, 22);
        _volNote.frame = CGRectMake(14, 45, bw - 28, 14);
    }
    CGFloat y = 50 + VOL_H + 8;
    for (UIView *r in _rows) { r.frame = CGRectMake(m, y, W - 2 * m, ROW_H); y += ROW_H + ROW_GAP; }
    if (!_add.hidden) { _add.frame = CGRectMake(m, y, W - 2 * m, 44); y += 44 + ROW_GAP; }
    CGFloat wh = ceil([_warn sizeThatFits:CGSizeMake(W - 2 * m, 100)].height);
    _warn.frame = CGRectMake(m, y + 2, W - 2 * m, wh);
    _scroll.contentSize = CGSizeMake(W, y + wh + 12);
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)presentEditor:(SVAlarm *)a index:(NSInteger)i {
    SVAlarmEditorViewController *e = [[SVAlarmEditorViewController alloc] initWithAlarm:a index:i];
    e.delegate = self;
    [self presentViewController:e animated:YES completion:nil];
}

- (void)addAlarm {
    SVAlarm *a = [[SVAlarm alloc] init];
    a.hour = 7; a.minute = 0; a.days = 1 | 2 | 4 | 8 | 16; a.sound = 0; a.enabled = YES;     // lun-ven 07:00
    [self presentEditor:a index:-1];
}

- (void)editRow:(SVAlarmRow *)r {
    NSArray *alarms = [[SVAlarmCenter shared].store alarms];
    if ((NSUInteger)r.tag < alarms.count) [self presentEditor:[alarms[(NSUInteger)r.tag] clone] index:r.tag];
}

- (void)switched:(UISwitch *)s {
    SVAlarmCenter *c = [SVAlarmCenter shared];
    NSMutableArray *alarms = [NSMutableArray arrayWithArray:[c.store alarms]];
    if ((NSUInteger)s.tag >= alarms.count) return;
    SVAlarm *a = alarms[(NSUInteger)s.tag];
    a.enabled = s.on;
    if (s.on) { [a armAt:[NSDate date]]; [c requestAuthorizationIfNeeded]; }
    [c.store saveAlarms:alarms];
    [c alarmsChanged];
    [self reload];
}

- (void)alarmEditorDidFinish {
    [self dismissViewControllerAnimated:YES completion:nil];
    [self reload];
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)shouldAutorotate { return YES; }                 // gira tra i due versi orizzontali (muovendo il telefono)
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation { return UIInterfaceOrientationLandscapeLeft; }   // 1.1.2: di partenza, telefono fermo/piatto: tasto Home a SINISTRA = tasti volume IN ALTO
@end
