#import "SVSettingsViewController.h"
#import "SVSettings.h"
#import "SVMetalButton.h"
#import "SVHubClient.h"
#import "SVStyle.h"
#import "SVVersion.h"
#import "SVAlarmListViewController.h"
#import "SVAlarmCenter.h"

@interface SVSettingsViewController () <UITextFieldDelegate>
@end

@implementation SVSettingsViewController {
    UIScrollView *_scroll;
    UILabel *_title, *_version, *_lToken, *_lHub, *_lNotte, *_lDalle, *_lAlle, *_test, *_note;
    UITextField *_token, *_hub;
    UIButton *_show, *_clear;
    UISwitch *_notte, *_bg;
    UILabel *_lAlba, *_lBg;
    UISegmentedControl *_alba;
    UIStepper *_dalle, *_alle;
    SVMetalButton *_btnTest, *_btnSave, *_btnCancel, *_btnAlarms;
    BOOL _clearToken;
}

- (UILabel *)label:(NSString *)t size:(CGFloat)s color:(UIColor *)c {
    UILabel *l = [[UILabel alloc] init];
    l.text = t;
    l.font = [UIFont systemFontOfSize:s];
    l.textColor = c;
    l.numberOfLines = 0;
    [_scroll addSubview:l];
    return l;
}

- (UITextField *)field {
    UITextField *f = [[UITextField alloc] init];
    f.borderStyle = UITextBorderStyleNone;
    f.backgroundColor = SV_RGB(28, 29, 31);
    f.layer.cornerRadius = 8;
    f.layer.borderColor = SV_RGB(80, 82, 86).CGColor;
    f.layer.borderWidth = 1;
    f.textColor = SV_RGB(230, 231, 233);
    f.font = [UIFont fontWithName:@"Menlo-Regular" size:15] ?: [UIFont systemFontOfSize:15];
    f.autocorrectionType = UITextAutocorrectionTypeNo;
    f.autocapitalizationType = UITextAutocapitalizationTypeNone;
    f.spellCheckingType = UITextSpellCheckingTypeNo;
    f.keyboardAppearance = UIKeyboardAppearanceDark;
    f.clearButtonMode = UITextFieldViewModeWhileEditing;
    f.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 10)];
    f.leftViewMode = UITextFieldViewModeAlways;
    f.delegate = self;
    [_scroll addSubview:f];
    return f;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SV_RGB(12, 12, 13);
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];

    _title = [self label:@"Impostazioni" size:24 color:SV_COLOR_TEXT];
    _version = [self label:[SVVersion currentLabel] size:12 color:SV_RGB(100, 102, 106)];   // da CFBundleShortVersionString
    _version.numberOfLines = 1;
    _version.textAlignment = NSTextAlignmentRight;
    BOOL has = [SVSettings token] != nil;
    _lToken = [self label:@"Token del hub (permesso \u00absveglia\u00bb)" size:14 color:SV_COLOR_DIM];
    _token = [self field];
    _token.secureTextEntry = YES;
    _token.placeholder = has ? @"token salvato" : @"digita il token";
    _token.attributedPlaceholder = [[NSAttributedString alloc] initWithString:_token.placeholder
        attributes:@{NSForegroundColorAttributeName: SV_RGB(100, 102, 106)}];
    _token.returnKeyType = UIReturnKeyDone;
    _show = [UIButton buttonWithType:UIButtonTypeSystem];
    [_show setTitle:@"Mostra" forState:UIControlStateNormal];
    [_show setTitleColor:SV_COLOR_TEXT forState:UIControlStateNormal];
    [_show addTarget:self action:@selector(toggleShow) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:_show];
    _clear = [UIButton buttonWithType:UIButtonTypeSystem];
    [_clear setTitle:@"Cancella token salvato" forState:UIControlStateNormal];
    [_clear setTitleColor:SV_COLOR_ERR forState:UIControlStateNormal];
    _clear.titleLabel.font = [UIFont systemFontOfSize:14];
    _clear.hidden = !has;
    [_clear addTarget:self action:@selector(clearToken) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:_clear];

    _lHub = [self label:@"Indirizzo del hub" size:14 color:SV_COLOR_DIM];
    _hub = [self field];
    _hub.text = [SVSettings hubURL];
    _hub.keyboardType = UIKeyboardTypeURL;
    _hub.returnKeyType = UIReturnKeyDone;

    _lNotte = [self label:@"Attenuazione notturna" size:17 color:SV_COLOR_TEXT];
    _notte = [[UISwitch alloc] init];
    _notte.on = [SVSettings notteAttiva];
    _notte.onTintColor = SV_RGB(150, 152, 156);
    [_notte addTarget:self action:@selector(refreshNight) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_notte];
    _lDalle = [self label:@"" size:17 color:SV_COLOR_TEXT];
    _lAlle = [self label:@"" size:17 color:SV_COLOR_TEXT];
    _dalle = [self stepper:[SVSettings notteDalle]];
    _alle = [self stepper:[SVSettings notteAlle]];
    _note = [self label:@"Di notte lo schermo va al minimo e un velo nero copre i tasti: il primo tocco "
                         "riaccende per 20 secondi, poi puoi premere i tasti."
                   size:13 color:SV_COLOR_DIM];

    // 1.1: mattino (alba con le luci Hue, buongiorno parlato)
    _lAlba = [self label:@"Alba con le luci (minuti prima)" size:15 color:SV_COLOR_TEXT];
    _alba = [[UISegmentedControl alloc] initWithItems:@[@"No", @"15", @"30", @"45"]];
    _alba.tintColor = SV_COLOR_TEXT;
    NSInteger am = [SVSettings albaMinuti];
    _alba.selectedSegmentIndex = am <= 0 ? 0 : am <= 15 ? 1 : am <= 30 ? 2 : 3;
    [_scroll addSubview:_alba];
    _lBg = [self label:@"Buongiorno parlato dopo Stop" size:15 color:SV_COLOR_TEXT];
    _bg = [[UISwitch alloc] init];
    _bg.on = [SVSettings buongiorno];
    _bg.onTintColor = SV_RGB(150, 152, 156);
    [_scroll addSubview:_bg];

    _btnAlarms = [[SVMetalButton alloc] initWithTitle:@"Sveglie"];
    _btnAlarms.titleSize = 15;
    [_btnAlarms addTarget:self action:@selector(openAlarms) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:_btnAlarms];

    _btnTest = [[SVMetalButton alloc] initWithTitle:@"Prova collegamento"];
    _btnTest.titleSize = 17;
    [_btnTest addTarget:self action:@selector(testHub) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:_btnTest];
    _test = [self label:@"" size:14 color:SV_COLOR_TEXT];
    _btnCancel = [[SVMetalButton alloc] initWithTitle:@"Annulla"];
    _btnCancel.titleSize = 17;
    [_btnCancel addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:_btnCancel];
    _btnSave = [[SVMetalButton alloc] initWithTitle:@"Salva"];
    _btnSave.titleSize = 17;
    [_btnSave addTarget:self action:@selector(save) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:_btnSave];
    [self refreshNight];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(kb:)
                                                 name:UIKeyboardWillChangeFrameNotification object:nil];
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)shouldAutorotate { return YES; }                 // gira tra i due versi orizzontali (muovendo il telefono)
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation { return UIInterfaceOrientationLandscapeLeft; }   // 1.1.2: di partenza, telefono fermo/piatto: tasto Home a SINISTRA = tasti volume IN ALTO

- (UIStepper *)stepper:(NSInteger)v {
    UIStepper *s = [[UIStepper alloc] init];
    s.minimumValue = 0; s.maximumValue = 23; s.wraps = YES; s.value = v;
    s.tintColor = SV_COLOR_TEXT;
    [s addTarget:self action:@selector(refreshNight) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:s];
    return s;
}

- (void)refreshNight {
    _lDalle.text = [NSString stringWithFormat:@"dalle ore %ld", (long)_dalle.value];
    _lAlle.text = [NSString stringWithFormat:@"alle ore %ld", (long)_alle.value];
    _dalle.enabled = _alle.enabled = _notte.on;
    _lDalle.alpha = _lAlle.alpha = _notte.on ? 1 : 0.4;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // Orizzontale, due colonne: a sinistra token e indirizzo (in alto, cosi' la tastiera non li copre),
    // a destra notte e tasti.
    CGFloat W = self.view.bounds.size.width, m = 20, gap = 24;
    CGFloat cw = floor((W - 2 * m - gap) / 2), lx = m, rx = m + cw + gap;
    CGFloat y = 12;
    _title.frame = CGRectMake(lx, y, cw, 28);
    // versione: in alto a destra, sulla riga del titolo (colonna destra libera fino a y=46), scorre col contenuto
    _version.frame = CGRectMake(rx, y + 8, cw, 16); y += 34;
    _btnAlarms.frame = CGRectMake(rx, 8, cw - 56, 34);            // riga del titolo, colonna destra (libera fino a y=46)
    _lToken.frame = CGRectMake(lx, y, cw, 18); y += 20;
    _token.frame = CGRectMake(lx, y, cw - 72, 36);
    _show.frame = CGRectMake(lx + cw - 66, y, 66, 36); y += 38;
    _clear.frame = CGRectMake(lx, y, cw, 24);
    _clear.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft; y += 28;
    _lHub.frame = CGRectMake(lx, y, cw, 18); y += 20;
    _hub.frame = CGRectMake(lx, y, cw, 36); y += 46;
    _btnTest.frame = CGRectMake(lx, y, cw, 46); y += 50;
    CGFloat th = MAX(18, ceil([_test sizeThatFits:CGSizeMake(cw, 200)].height));
    _test.frame = CGRectMake(lx, y, cw, th); y += th + 8;
    _lAlba.frame = CGRectMake(lx, y, cw, 20); y += 22;
    _alba.frame = CGRectMake(lx, y, cw, 30); y += 40;
    CGSize bs = _bg.intrinsicContentSize;
    _lBg.frame = CGRectMake(lx, y, cw - bs.width - 8, 31);
    _bg.frame = CGRectMake(lx + cw - bs.width, y, bs.width, bs.height); y += 40;
    CGFloat yl = y;

    y = 46;
    CGSize sw = _notte.intrinsicContentSize;
    _lNotte.frame = CGRectMake(rx, y, cw - sw.width - 8, 31);
    _notte.frame = CGRectMake(rx + cw - sw.width, y, sw.width, sw.height); y += 40;
    CGSize st = _dalle.intrinsicContentSize;
    _lDalle.frame = CGRectMake(rx, y, cw - st.width, 29);
    _dalle.frame = CGRectMake(rx + cw - st.width, y, st.width, st.height); y += 36;
    _lAlle.frame = CGRectMake(rx, y, cw - st.width, 29);
    _alle.frame = CGRectMake(rx + cw - st.width, y, st.width, st.height); y += 36;
    CGFloat nh = ceil([_note sizeThatFits:CGSizeMake(cw, 200)].height);
    _note.frame = CGRectMake(rx, y, cw, nh); y += nh + 10;
    CGFloat bw = (cw - 12) / 2;
    _btnCancel.frame = CGRectMake(rx, y, bw, 46);
    _btnSave.frame = CGRectMake(rx + bw + 12, y, bw, 46); y += 56;
    _scroll.contentSize = CGSizeMake(W, MAX(yl, y) + 10);
}

- (void)kb:(NSNotification *)n {
    CGRect end = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    end = [self.view convertRect:end fromView:nil];
    CGFloat overlap = MAX(0, CGRectGetMaxY(self.view.bounds) - end.origin.y);
    _scroll.contentInset = UIEdgeInsetsMake(0, 0, overlap, 0);
    _scroll.scrollIndicatorInsets = _scroll.contentInset;
    [self scrollToActive];
}

// porta il campo attivo sopra la tastiera (in orizzontale restano ~120 punti visibili)
- (void)scrollToActive {
    UIView *f = _token.isFirstResponder ? _token : _hub.isFirstResponder ? _hub : nil;
    if (f) [_scroll scrollRectToVisible:CGRectInset(f.frame, 0, -8) animated:YES];
}

- (void)textFieldDidBeginEditing:(UITextField *)f { [self scrollToActive]; }

- (BOOL)textFieldShouldReturn:(UITextField *)f { [f resignFirstResponder]; return YES; }

- (void)openAlarms {
    [self.view endEditing:YES];
    [self presentViewController:[[SVAlarmListViewController alloc] init] animated:YES completion:nil];
}

- (void)toggleShow {
    _token.secureTextEntry = !_token.secureTextEntry;
    [_show setTitle:_token.secureTextEntry ? @"Mostra" : @"Nascondi" forState:UIControlStateNormal];
}

- (void)clearToken {
    _clearToken = YES;
    _token.text = @"";
    _clear.hidden = YES;
    _token.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"cancellato con Salva"
        attributes:@{NSForegroundColorAttributeName: SV_COLOR_ERR}];
}

- (NSString *)enteredToken {
    NSString *t = [_token.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [t length] ? t : nil;
}

- (void)testHub {
    [self.view endEditing:YES];
    NSString *tok = [self enteredToken] ?: (_clearToken ? nil : [SVSettings token]);
    if (!tok) { _test.text = @"Prima digita il token."; _test.textColor = SV_COLOR_WARN; [self.view setNeedsLayout]; return; }
    NSString *hub = [SVHubURL canonicalAllowed:_hub.text];
    if (!hub) { [self showHubError]; return; }      // nessuna richiesta con il token
    _btnTest.busy = YES; _btnTest.enabled = NO;
    _test.text = @"Provo\u2026"; _test.textColor = SV_COLOR_TEXT;
    [[SVHubClient shared] call:@"GET" path:SV_PATH_ORA token:tok hub:hub done:^(SVHubResult *r) {
        self->_btnTest.busy = NO; self->_btnTest.enabled = YES;
        self->_test.text = [r testoCompleto];
        self->_test.textColor = r.esito == SVEsitoOK ? SV_COLOR_OK : SV_COLOR_ERR;
        [self.view setNeedsLayout];
    }];
}

- (void)save {
    [self.view endEditing:YES];
    if (![SVHubURL canonicalAllowed:_hub.text]) { [self showHubError]; return; }   // niente salvato
    NSString *tok = [self enteredToken];
    if (tok) [SVSettings setToken:tok];
    else if (_clearToken) [SVSettings setToken:nil];
    [SVSettings setHubURL:_hub.text];
    [SVSettings setNotteAttiva:_notte.on];
    [SVSettings setNotteDalle:(NSInteger)_dalle.value];
    [SVSettings setNotteAlle:(NSInteger)_alle.value];
    NSInteger albaVal[] = {0, 15, 30, 45};
    [SVSettings setAlbaMinuti:albaVal[MAX(0, MIN(3, _alba.selectedSegmentIndex))]];
    [SVSettings setBuongiorno:_bg.on];
    [[SVAlarmCenter shared] alarmsChanged];      // 1.1: le nuove scelte arrivano subito al hub
    [self.delegate settingsDidClose:YES];
}

- (void)showHubError {
    _test.text = @"Indirizzo del hub non consentito.\nSolo http://10.77.0.1:8077 o http://[IP_TAILSCALE_HUB]:8077";
    _test.textColor = SV_COLOR_ERR;
    _hub.layer.borderColor = SV_COLOR_ERR.CGColor;
    [self.view setNeedsLayout];
}

- (void)cancel {
    [self.view endEditing:YES];
    [self.delegate settingsDidClose:NO];
}
@end
