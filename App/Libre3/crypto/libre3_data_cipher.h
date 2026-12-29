#ifndef LIBRE3_DATA_CIPHER_H
#define LIBRE3_DATA_CIPHER_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
/* Decrypt one Libre 3 BLE payload (AES-128-CCM), matching Juggluco bcrypt.cpp.
 * key16  = kEnc (challenge-response bytes 32..48)
 * iv8    = ivEnc (challenge-response bytes 48..56)
 * kind   = packet descriptor index (5 = glucose data)
 * packet = ciphertext+tag followed by the 2-byte little-endian sequence
 * Returns plaintext length (packetLen-6) on success, or -1 on failure. */
int l3_data_cipher_decrypt(const uint8_t key16[16], const uint8_t iv8[8],
                           int kind, const uint8_t *packet, int packetLen,
                           uint8_t *out, int outCap);
#ifdef __cplusplus
}
#endif
#endif
