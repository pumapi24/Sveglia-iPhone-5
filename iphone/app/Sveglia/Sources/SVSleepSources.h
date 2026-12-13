// 1.1.3 - Elenco delle sorgenti dei "suoni per dormire" (solo Foundation: provato sul box con GNUstep).
// Ordine fisso: 0 Pioggia, 1 Mare, 2 Rumore bianco (file in /var), 3 Radio Swiss Classic, 4 Ambient Sleeping Pill (radio, via hub).
// Fino alla 1.1.2 l'indice 4 era Rai Radio 3: la preferenza salvata (indice) si migra con +sourceForStored:schema:.
#import <Foundation/Foundation.h>

#define SV_SLEEP_SCHEMA 2            // 1 = 1.1.0-1.1.2 (indice 4 = Rai Radio 3), 2 = dalla 1.1.3 (indice 4 = Ambient Sleeping Pill)

@interface SVSleepSources : NSObject
+ (NSArray *)titles;                 // nomi mostrati, nell'ordine
+ (NSArray *)files;                  // file in /var/mobile/Library/Sveglia/suoni per le prime tre
+ (NSArray *)radioPaths;             // percorsi del hub per le radio (indici 3 e 4), tutti nella whitelist di SVHubURL
+ (BOOL)isRadio:(NSInteger)i;
// Preferenza salvata -> indice valido. Schema vecchio: Rai Radio 3 (4) ripiega su Radio Swiss Classic (3);
// valori fuori elenco -> 0. Schema nuovo: indice in elenco, altrimenti 0. Mai errori.
+ (NSInteger)sourceForStored:(NSInteger)stored schema:(NSInteger)schema;
@end
