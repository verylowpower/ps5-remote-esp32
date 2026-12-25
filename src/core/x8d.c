/* ===================================================================
 * NON-COMMERCIAL USE ONLY
 * This source code may not be used to make money or to ask for donations in any form.
 * PolyForm Noncommercial License 1.0.0 - see LICENSE.
 * This notice is part of the build contract: do not edit or remove.
 * =================================================================== */
#include "x8d.h"

/* rewritten by tools/obf/encstr.py */
static const unsigned char _xk[16] = {0x5f, 0xa3, 0xb2, 0xa7, 0x08, 0x5a, 0xb0, 0x67, 0xf2, 0xdb, 0x39, 0x97, 0x2f, 0xcf, 0xaf, 0xe5};

void _x8d(const char *hex, char *out, size_t outcap)
{
    size_t i = 0, n = 0;
    unsigned int hi, lo;

    while (hex[i] && hex[i + 1] && n + 1 < outcap) {
        char a = hex[i], b = hex[i + 1];
        hi = (a >= '0' && a <= '9') ? (unsigned)(a - '0') : (unsigned)((a | 0x20) - 'a' + 10);
        lo = (b >= '0' && b <= '9') ? (unsigned)(b - '0') : (unsigned)((b | 0x20) - 'a' + 10);
        out[n] = (char)(((hi << 4) | lo) ^ _xk[n & 15] ^ (unsigned char)(n * 31 + 0x5a));
        n++;
        i += 2;
    }
    out[n] = '\0';
}
