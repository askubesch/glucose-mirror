#include "libre3_data_cipher.h"
#include "tinycrypt/aes.h"
#include "tinycrypt/ccm_mode.h"
#include <string.h>

/* Same table bcrypt.cpp uses to place a 3-byte descriptor into the nonce. */
static const uint8_t L3_PACKET_DESCRIPTOR[8][3] = {
    {0x00,0x00,0x00},{0x00,0x00,0x0F},{0x00,0x00,0xF0},{0x00,0x0F,0x00},
    {0x00,0xF0,0x00},{0x0F,0x00,0x00},{0xF0,0x00,0x00},{0x44,0x00,0x00}
};

int l3_data_cipher_decrypt(const uint8_t key16[16], const uint8_t iv8[8],
                           int kind, const uint8_t *packet, int packetLen,
                           uint8_t *out, int outCap) {
    if (!key16 || !iv8 || !packet || !out) return -1;
    if (kind < 0 || kind > 7) return -1;
    if (packetLen < 2 + 4) return -1;          /* need seq(2) + tag(4) */
    const int cipherLen = packetLen - 2;        /* ciphertext + 4-byte tag */
    const int plainLen  = cipherLen - 4;
    if (plainLen < 0 || plainLen > outCap) return -1;

    uint8_t nonce[13];
    nonce[0] = packet[packetLen - 2];           /* sequence low  */
    nonce[1] = packet[packetLen - 1];           /* sequence high */
    memcpy(nonce + 2, L3_PACKET_DESCRIPTOR[kind], 3);
    memcpy(nonce + 5, iv8, 8);

    struct tc_aes_key_sched_struct sched;
    struct tc_ccm_mode_struct c;
    if (tc_aes128_set_encrypt_key(&sched, key16) == 0) return -1;
    if (tc_ccm_config(&c, &sched, nonce, 13, 4) == 0) return -1;
    if (tc_ccm_decryption_verification(out, plainLen, 0, 0,
                                       packet, cipherLen, &c) == 0) return -1;
    return plainLen;
}
