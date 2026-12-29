#ifndef LIBRE3_BRIDGE_H
#define LIBRE3_BRIDGE_H
/* Exposes Juggluco's vendored Libre 3 security-handshake C API to Swift,
 * plus the AES-128-CCM data cipher and the one-time entropy init.
 * The crypto is unchanged; only the entropy source is shimmed to iOS. */
#include "crypto/sensor_security_context.h"
#include "crypto/libre3_app_core.h"
#include "crypto/libre3_data_cipher.h"
#include "crypto/openssl_loader.h"
#endif
