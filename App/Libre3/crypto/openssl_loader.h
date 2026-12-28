#ifndef L3_OPENSSL_LOADER_H
#define L3_OPENSSL_LOADER_H
#include <stdbool.h>
#ifdef __cplusplus
extern "C" {
#endif
/* iOS build: the entropy pointer is wired to the system secure RNG
 * (SecRandomCopyBytes) instead of being dlopen'd from Android's libcrypto. */
bool l3_openssl_symbols_init(void);
void l3_openssl_symbols_reset_for_test(void);
#ifdef __cplusplus
}
#endif
#endif
