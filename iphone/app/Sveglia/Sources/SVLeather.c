#include "SVLeather.h"
#include <math.h>

#define CELLS 22                       /* celle per lato (grana) */

static uint32_t lcg(uint32_t *s) { *s = *s * 1664525u + 1013904223u; return *s; }
static float frand(uint32_t *s) { return (lcg(s) >> 8) * (1.0f / 16777216.0f); }

void sv_leather_tile(uint8_t *rgba, uint32_t seed)
{
    const int N = SV_LEATHER_TILE;
    const float cell = (float)N / CELLS;
    float px[CELLS][CELLS], py[CELLS][CELLS], tone[CELLS][CELLS];
    uint32_t s = seed ? seed : 0x5e1e5e1eu;
    for (int j = 0; j < CELLS; j++)
        for (int i = 0; i < CELLS; i++) {
            px[j][i] = (i + 0.15f + 0.7f * frand(&s)) * cell;
            py[j][i] = (j + 0.15f + 0.7f * frand(&s)) * cell;
            tone[j][i] = frand(&s);
        }
    uint32_t g = seed ^ 0x9e3779b9u;
    for (int y = 0; y < N; y++) {
        int cy = (int)(y / cell);
        for (int x = 0; x < N; x++) {
            int cx = (int)(x / cell);
            float f1 = 1e9f, f2 = 1e9f, t1 = 0.f, dx1 = 0.f, dy1 = 0.f;
            for (int dj = -1; dj <= 1; dj++)
                for (int di = -1; di <= 1; di++) {
                    int jj = cy + dj, ii = cx + di;
                    float ox = 0.f, oy = 0.f;          /* ripetizione ai bordi */
                    if (ii < 0) { ii += CELLS; ox = -N; } else if (ii >= CELLS) { ii -= CELLS; ox = N; }
                    if (jj < 0) { jj += CELLS; oy = -N; } else if (jj >= CELLS) { jj -= CELLS; oy = N; }
                    float ddx = x + 0.5f - (px[jj][ii] + ox), ddy = y + 0.5f - (py[jj][ii] + oy);
                    float d = sqrtf(ddx * ddx + ddy * ddy);
                    if (d < f1) { f2 = f1; f1 = d; t1 = tone[jj][ii]; dx1 = ddx; dy1 = ddy; }
                    else if (d < f2) { f2 = d; }
                }
            float edge = (f2 - f1) / cell;            /* 0 = solco tra i "sassolini" */
            float h = edge * 4.5f; if (h > 1.f) h = 1.f;
            h = h * h * (3.f - 2.f * h);              /* smoothstep: bordo morbido */
            /* luce dall'alto a sinistra: il sassolino e' piu' chiaro in alto */
            float lit = 0.f;
            if (f1 > 0.01f) lit = -(dx1 + dy1) / (f1 * 1.414f) * 0.5f * h;
            float v = 9.f + 15.f * h + 5.f * lit + 4.f * t1;
            v += (frand(&g) - 0.5f) * 5.f;            /* grana fine */
            if (v < 0.f) v = 0.f;
            if (v > 255.f) v = 255.f;
            uint8_t *p = rgba + 4 * (y * N + x);
            float r = v * 1.06f; if (r > 255.f) r = 255.f;
            p[0] = (uint8_t)r; p[1] = (uint8_t)v; p[2] = (uint8_t)(v * 0.96f); p[3] = 255;
        }
    }
}
