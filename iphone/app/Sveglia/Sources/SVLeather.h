// Texture "pelle nera" generata in codice (nessuna immagine esterna).
// C puro: lo stesso file e' compilato anche sul box per il mockup.
#ifndef SV_LEATHER_H
#define SV_LEATHER_H
#include <stdint.h>

#define SV_LEATHER_TILE 256   /* lato del riquadro ripetibile, in pixel */

// Riempie rgba (SV_LEATHER_TILE*SV_LEATHER_TILE*4 byte, RGBA, alfa 255)
// con una grana di pelle scura, ripetibile senza cuciture. Deterministica.
void sv_leather_tile(uint8_t *rgba, uint32_t seed);

#endif
