// Calcolo dell'ora di suoneria in ora locale (fuso iniettabile: i test usano Europe/Zurich).
// Tutto con aritmetica sui secondi + NSTimeZone: nessun NSCalendar, quindi identico sul box e su iOS.
// Ora legale: un'ora che non esiste (02:30 nel passaggio di marzo) suona spostata in avanti (03:30);
// un'ora che esiste due volte (02:30 nel passaggio di ottobre) suona la prima volta.
#import <Foundation/Foundation.h>
#import "SVAlarm.h"

@interface SVAlarmTime : NSObject
+ (NSInteger)dayNumberForDate:(NSDate *)d tz:(NSTimeZone *)tz;       // giorni locali dal 1970
+ (NSInteger)secondOfDayForDate:(NSDate *)d tz:(NSTimeZone *)tz;     // secondi dalla mezzanotte locale
+ (NSInteger)weekdayForDayNumber:(NSInteger)day;                     // 0 = lunedi' ... 6 = domenica
+ (NSDate *)instantForDay:(NSInteger)day hour:(NSInteger)h minute:(NSInteger)m tz:(NSTimeZone *)tz;
// Prima suoneria della sveglia STRETTAMENTE dopo ref (nil se spenta).
+ (NSDate *)nextFireForAlarm:(SVAlarm *)a after:(NSDate *)ref tz:(NSTimeZone *)tz;
// Data civile (anno, mese, giorno) di un numero di giorno locale.
+ (void)civilFromDayNumber:(NSInteger)day year:(NSInteger *)y month:(NSInteger *)m day:(NSInteger *)d;
// "Sveglia: mar 06:30" / "Sveglia: oggi 06:30" / "Posticipata: 06:39" / "Nessuna sveglia"
+ (NSString *)labelForNext:(NSDate *)fire snoozed:(BOOL)snoozed now:(NSDate *)now tz:(NSTimeZone *)tz;
@end
