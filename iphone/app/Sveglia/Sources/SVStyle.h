// Costanti grafiche condivise (le stesse sono riprese da tools/render_mockup.py).
#import <UIKit/UIKit.h>

#define SV_RGB(r, g, b) [UIColor colorWithRed:(r) / 255.0 green:(g) / 255.0 blue:(b) / 255.0 alpha:1]
#define SV_MARGIN        24.0
#define SV_STITCH_INSET  9.0
#define SV_BTN_GAP       14.0
#define SV_BTN_RADIUS    12.0
#define SV_BTN_H         52.0    // solo orizzontale (568 x 320 pt)
#define SV_BTN_W_MAX     230.0
#define SV_BTN_BOTTOM    18.0
#define SV_CLOCK_WEIGHT  UIFontWeightLight     // 1.0.0: UIFontWeightThin
#define SV_DATE_WEIGHT   UIFontWeightRegular   // 1.0.0: UIFontWeightLight
#define SV_NIGHT_ALPHA   0.62    // velo nero di notte
#define SV_WAKE_SECONDS  20.0    // dopo un tocco di notte, luminosita' piena per 20 s

#define SV_COLOR_OK    SV_RGB(160, 214, 160)
#define SV_COLOR_WARN  SV_RGB(232, 196, 106)
#define SV_COLOR_ERR   SV_RGB(236, 140, 124)
#define SV_COLOR_TEXT  SV_RGB(196, 198, 202)
#define SV_COLOR_DIM   SV_RGB(120, 122, 126)
