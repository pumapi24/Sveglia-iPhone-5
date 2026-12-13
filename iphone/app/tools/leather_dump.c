// Scrive la texture della pelle (stesso codice dell'app) come PPM, per il mockup.
#include <stdio.h>
#include <stdlib.h>
#include "../Sveglia/Sources/SVLeather.h"
int main(int argc, char **argv) {
    static uint8_t buf[SV_LEATHER_TILE * SV_LEATHER_TILE * 4];
    sv_leather_tile(buf, 0);
    FILE *f = fopen(argc > 1 ? argv[1] : "leather.ppm", "wb");
    fprintf(f, "P6 %d %d 255\n", SV_LEATHER_TILE, SV_LEATHER_TILE);
    for (int i = 0; i < SV_LEATHER_TILE * SV_LEATHER_TILE; i++) fwrite(buf + 4 * i, 1, 3, f);
    fclose(f); return 0;
}
