/* iOS replacement for Juggluco's Android openssl_loader.cpp.
 * The Libre 3 crypto needs libcrypto only for secure random bytes; on iOS we
 * serve that from Security.framework and leave all the actual crypto to the
 * vendored process/ code. */
#include "openssl_loader.h"
#include "openssl_symbols.h"
#include <Security/SecRandom.h>

static int ios_rand_bytes(unsigned char *buf, int num) {
    if (num <= 0) return num == 0 ? 1 : 0;
    return SecRandomCopyBytes(kSecRandomDefault, (size_t)num, buf) == errSecSuccess ? 1 : 0;
}

bool l3_openssl_symbols_init(void) {
    RAND_bytesptr = ios_rand_bytes;
    return true;
}

void l3_openssl_symbols_reset_for_test(void) {
    RAND_bytesptr = 0;
}
