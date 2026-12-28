#ifndef L3_OPENSSL_FUNCTION_REDIRECTS_H
#define L3_OPENSSL_FUNCTION_REDIRECTS_H
/* iOS build: route the crypto's RAND_bytes() calls to the function pointer that
 * ios_entropy.c wires to Security.framework's secure RNG. */
#include "openssl_symbols.h"
#define RAND_bytes RAND_bytesptr
#endif
