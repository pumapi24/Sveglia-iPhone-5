#import "SVAlarmEditorViewController.h"
#import "SVAlarmCenter.h"
#import "SVAlarmPlayer.h"
#import "SVMetalButton.h"
#import "SVStyle.h"

@interface SVAlarmEditorViewController () <UIPickerViewDataSource, UIPickerViewDelegate>
@end

@implementation SVAlarmEditorViewController {
    SVAlarm *_alarm;
    NSInteger _index;
    UILabel *_title, *_lDays, *_hint, *_lSound, *_colon;
    UIPickerView *_picker;
    UIButton *_day[7], *_snd[SV_SOUND_COUNT], *_delete;
    SVMetalButton *_btnSave, *_btnCancel;
}

- (instancetype)initWithAlarm:(SVAlarm *)alarm index:(NSInteger)index {
    if ((self = [super init])) { _alarm = alarm; _index = index; }
    return self;
}

- (UILabel *)label:(NSString *)t size:(CGFloat)s color:(UIColor *)c {
    UILabel *l = [[UILabel alloc] init];
    l.text = t; l.font = [UIFont systemFontOfSize:s]; l.textColor = c; l.numberOfLines = 0;
    [self.view addSubview:l];
    return l;
}

- (UIButton *)chip:(NSString *)title size:(CGFloat)size tag:(NSInteger)tag action:(SEL)a {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    b.layer.borderWidth = 1;
    b.tag = tag;
    [b addTarget:self action:a forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:b];
    return b;
}

- (void)styleChip:(UIButton *)b on:(BOOL)on {
    b.backgroundColor = on ? SV_RGB(196, 198, 202) : SV_RGB(28, 29, 31);
    b.layer.borderColor = (on ? SV_RGB(235, 236, 238) : SV_RGB(80, 82, 86)).CGColor;
    [b setTitleColor:on ? SV_RGB(30, 31, 34) : SV_COLOR_DIM forState:UIControlStateNormal];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SV_RGB(12, 12, 13);
    _title = [self label:(_index < 0 ? @"Nuova sveglia" : @"Modifica sveglia") size:24 color:SV_COLOR_TEXT];
    _picker = [[UIPickerView alloc] init];
    _picker.dataSource = self; _picker.delegate = self;
    [_picker selectRow:_alarm.hour inComponent:0 animated:NO];
    [_picker selectRow:_alarm.minute inComponent:1 animated:NO];
    [self.view addSubview:_picker];
    _colon = [self label:@":" size:30 color:SV_COLOR_TEXT];
    _colon.textAlignment = NSTextAlignmentCenter;
    _colon.userInteractionEnabled = NO;

    _lDays = [self label:@"Giorni" size:14 color:SV_COLOR_DIM];
    NSInteger i;
    static NSString *const full[7] = {@"luned\u00ec", @"marted\u00ec", @"mercoled\u00ec", @"gioved\u00ec", @"venerd\u00ec", @"sabato", @"domenica"};
    for (i = 0; i < 7; i++) {
        _day[i] = [self chip:[SVAlarm dayLetter:i] size:15 tag:i action:@selector(toggleDay:)];
        _day[i].layer.cornerRadius = 16;
        _day[i].accessibilityLabel = full[i];
    }
    _hint = [self label:@"" size:12 color:SV_COLOR_DIM];
    _lSound = [self label:@"Suono (tocca per sentirlo)" size:14 color:SV_COLOR_DIM];
    for (i = 0; i < SV_SOUND_COUNT; i++) {
        _snd[i] = [self chip:[SVAlarm soundTitle:i] size:14 tag:i action:@selector(pickSound:)];
        _snd[i].layer.cornerRadius = 8;
    }
    _btnCancel = [[SVMetalButton alloc] initWithTitle:@"Annulla"];
    _btnCancel.titleSize = 17;
    [_btnCancel addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_btnCancel];
    _btnSave = [[SVMetalButton alloc] initWithTitle:@"Salva"];
    _btnSave.titleSize = 17;
    [_btnSave addTarget:self action:@selector(save) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_btnSave];
    _delete = [UIButton buttonWithType:UIButtonTypeSystem];
    [_delete setTitle:@"Elimina sveglia" forState:UIControlStateNormal];
    [_delete setTitleColor:SV_COLOR_ERR forState:UIControlStateNormal];
    _delete.titleLabel.font = [UIFont systemFontOfSize:14];
    _delete.hidden = _index < 0;
    [_delete addTarget:self action:@selector(confirmDelete) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_delete];
    [self refresh];
}

- (void)refresh {
    NSInteger i;
    for (i = 0; i < 7; i++) {
        BOOL on = (_alarm.days & (1 << i)) != 0;
        [self styleChip:_day[i] on:on];
        _day[i].accessibilityTraits = on ? (UIAccessibilityTraitButton | UIAccessibilityTraitSelected) : UIAccessibilityTraitButton;
    }
    for (i = 0; i < SV_SOUND_COUNT; i++) [self styleChip:_snd[i] on:i == _alarm.sound];
    _hint.text = [_alarm isOneTime]
        ? @"Nessun giorno: suona una sola volta e poi si spegne."
        : [@"Si ripete: " stringByAppendingString:[_alarm daysSummary]];
}

- (void)toggleDay:(UIButton *)b { _alarm.days ^= (1 << b.tag); [self refresh]; }
- (void)pickSound:(UIButton *)b { _alarm.sound = b.tag; [self refresh]; [[SVAlarmPlayer shared] preview:b.tag]; }

#pragma mark - selettore dell'ora (testo chiaro su fondo scuro, solo API pubbliche)

- (NSInteger)numberOfComponentsInPickerView:(UIPickerView *)p { return 2; }
- (NSInteger)pickerView:(UIPickerView *)p numberOfRowsInComponent:(NSInteger)c { return c == 0 ? 24 : 60; }
- (CGFloat)pickerView:(UIPickerView *)p widthForComponent:(NSInteger)c { return 90; }
- (NSAttributedString *)pickerView:(UIPickerView *)p attributedTitleForRow:(NSInteger)row forComponent:(NSInteger)c {
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = c == 0 ? NSTextAlignmentRight : NSTextAlignmentLeft;
    return [[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%02ld", (long)row]
        attributes:@{NSForegroundColorAttributeName: SV_COLOR_TEXT, NSParagraphStyleAttributeName: ps,
                     NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:26 weight:UIFontWeightLight]}];
}
- (void)pickerView:(UIPickerView *)p didSelectRow:(NSInteger)row inComponent:(NSInteger)c {
    if (c == 0) _alarm.hour = row; else _alarm.minute = row;
}

#pragma mark - azioni

- (void)finish { [[SVAlarmPlayer shared] stop]; [self.delegate alarmEditorDidFinish]; }

- (void)cancel { [self finish]; }

- (void)save {
    SVAlarmCenter *c = SVAlarmCenter.shared;
    NSMutableArray *all = [NSMutableArray arrayWithArray:[c.store alarms]];
    _alarm.hour = [_picker selectedRowInComponent:0];
    _alarm.minute = [_picker selectedRowInComponent:1];
    _alarm.enabled = YES;
    [_alarm armAt:[NSDate date]];                    // vale da adesso: l'ora di oggi gia' passata non suona
    if (_index >= 0 && _index < (NSInteger)all.count) [all replaceObjectAtIndex:_index withObject:_alarm];
    else if (all.count < SV_ALARM_MAX) [all addObject:_alarm];
    [c.store saveAlarms:all];
    [c requestAuthorizationIfNeeded];                // il permesso per le notifiche si chiede qui, alla prima sveglia
    [c alarmsChanged];
    [self finish];
}

- (void)confirmDelete {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Eliminare la sveglia?" message:nil
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Annulla" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Elimina" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        SVAlarmCenter *c = SVAlarmCenter.shared;
        NSMutableArray *all = [NSMutableArray arrayWithArray:[c.store alarms]];
        if (self->_index >= 0 && self->_index < (NSInteger)all.count) [all removeObjectAtIndex:self->_index];
        [c.store saveAlarms:all];
        [c alarmsChanged];
        [self finish];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [[SVAlarmPlayer shared] stop]; }

#pragma mark - disposizione (orizzontale 568 x 320: sinistra ora e tasti, destra giorni e suoni)

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width, m = 20, gap = 24;
    CGFloat cw = floor((W - 2 * m - gap) / 2), lx = m, rx = m + cw + gap;
    _title.frame = CGRectMake(lx, 12, W - 2 * m, 28);
    _picker.frame = CGRectMake(lx, 46, cw, 162);
    _colon.frame = CGRectMake(lx + cw / 2 - 12, 46 + 81 - 20, 24, 40);
    CGFloat by = 216, bw = (cw - 12) / 2;
    _btnCancel.frame = CGRectMake(lx, by, bw, 46);
    _btnSave.frame = CGRectMake(lx + bw + 12, by, bw, 46);
    _delete.frame = CGRectMake(lx, by + 52, cw, 26);
    _delete.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;

    _lDays.frame = CGRectMake(rx, 46, cw, 18);
    CGFloat step = (cw - 32) / 6.0;
    NSInteger i;
    for (i = 0; i < 7; i++) _day[i].frame = CGRectMake(rx + i * step, 66, 32, 32);
    _hint.frame = CGRectMake(rx, 104, cw, 34);
    _lSound.frame = CGRectMake(rx, 142, cw, 18);
    CGFloat sw = (cw - 8) / 2;
    for (i = 0; i < SV_SOUND_COUNT; i++)
        _snd[i].frame = CGRectMake(rx + (i % 2) * (sw + 8), 164 + (i / 2) * 36, sw, 30);
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)shouldAutorotate { return YES; }                 // gira tra i due versi orizzontali (muovendo il telefono)
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation { return UIInterfaceOrientationLandscapeLeft; }   // 1.1.2: di partenza, telefono fermo/piatto: tasto Home a SINISTRA = tasti volume IN ALTO
@end
