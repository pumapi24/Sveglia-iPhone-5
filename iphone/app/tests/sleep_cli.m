// Test sul box (GNUstep) di SVSleepSources.m (elenco sorgenti e migrazione della preferenza salvata) (la whitelist SVHubURL e' provata in test_static.py).
#import <Foundation/Foundation.h>
#import "../Sveglia/Sources/SVSleepSources.h"

static int pass = 0, fail = 0;
static void check(BOOL ok, NSString *name) { printf("%s %s\n", ok ? "PASS" : "FAIL", [name UTF8String]); if (ok) pass++; else fail++; }
static void mig(NSInteger stored, NSInteger schema, NSInteger want, NSString *why) {
    NSInteger got = [SVSleepSources sourceForStored:stored schema:schema];
    check(got == want, [NSString stringWithFormat:@"preferenza %ld schema %ld -> %ld (atteso %ld): %@", (long)stored, (long)schema, (long)got, (long)want, why]);
}
int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *t = [SVSleepSources titles];
    check([t isEqualToArray:[NSArray arrayWithObjects:@"Pioggia", @"Mare", @"Rumore bianco", @"Radio Swiss Classic", @"Ambient Sleeping Pill", nil]], @"etichette: Pioggia, Mare, Rumore bianco, Radio Swiss Classic, Ambient Sleeping Pill");
    check(![t containsObject:@"Rai Radio 3"], @"Rai Radio 3 non e' piu' nell'elenco");
    check([[SVSleepSources files] isEqualToArray:[NSArray arrayWithObjects:@"pioggia.wav", @"mare.wav", @"rumore.wav", nil]], @"file: pioggia, mare, rumore");
    check([[SVSleepSources radioPaths] isEqualToArray:[NSArray arrayWithObjects:@"/radio/swissclassic", @"/radio/asp", nil]], @"percorsi radio: /radio/swissclassic, /radio/asp");
    check(![SVSleepSources isRadio:0] && ![SVSleepSources isRadio:1] && ![SVSleepSources isRadio:2] && [SVSleepSources isRadio:3] && [SVSleepSources isRadio:4] && ![SVSleepSources isRadio:5] && ![SVSleepSources isRadio:-1], @"isRadio: solo 3 e 4");
    check([[SVSleepSources titles] count] - 3 == [[SVSleepSources radioPaths] count], @"una voce di percorso per ogni radio");
    for (NSInteger i = 0; i < 3; i++) mig(i, 1, i, @"vecchio schema, suoni invariati");
    mig(3, 1, 3, @"vecchio schema, Swiss Classic resta");
    mig(4, 1, 3, @"vecchio schema, Rai Radio 3 -> Radio Swiss Classic");
    mig(4, 0, 3, @"schema assente (1.1.0-1.1.2), Rai Radio 3 -> Radio Swiss Classic");
    mig(4, 2, 4, @"schema nuovo: 4 = Ambient Sleeping Pill, resta");
    mig(3, 2, 3, @"schema nuovo: Swiss Classic");
    mig(0, 2, 0, @"schema nuovo: pioggia");
    mig(7, 1, 0, @"fuori elenco -> 0");
    mig(-3, 2, 0, @"negativo -> 0");
    mig(99, 2, 0, @"fuori elenco, schema nuovo -> 0");
    printf("%d passati, %d falliti\n", pass, fail);
    [pool drain];
    return fail ? 1 : 0;
}
