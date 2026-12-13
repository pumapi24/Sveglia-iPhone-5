#import <UIKit/UIKit.h>
// Pulsante in argento metallico disegnato in codice, con rotellina di attesa.
@interface SVMetalButton : UIControl
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, assign) CGFloat titleSize;
@property (nonatomic, assign, getter=isBusy) BOOL busy;
- (instancetype)initWithTitle:(NSString *)title;
@end
