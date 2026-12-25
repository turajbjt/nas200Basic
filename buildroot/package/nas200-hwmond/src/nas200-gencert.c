/*
 * nas200-gencert - Generate a self-signed ECDSA P-256 X.509 certificate + key
 * using the system's mbedTLS library (avoids shipping OpenSSL CLI in 6 MiB flash).
 *
 * Usage: nas200-gencert <cert.pem> <key.pem> [hostname]
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <mbedtls/ctr_drbg.h>
#include <mbedtls/ecp.h>
#include <mbedtls/entropy.h>
#include <mbedtls/error.h>
#include <mbedtls/md.h>
#include <mbedtls/pk.h>
#include <mbedtls/x509_crt.h>

static void print_err(const char *step, int ret) {
    char buf[128];
    mbedtls_strerror(ret, buf, sizeof(buf));
    fprintf(stderr, "nas200-gencert: %s failed (-0x%04x): %s\n", step, (unsigned)(-ret), buf);
}

static int write_file(const char *path, const unsigned char *buf, size_t len) {
    FILE *f = fopen(path, "wb");
    if (!f) {
        perror(path);
        return -1;
    }
    if (fwrite(buf, 1, len, f) != len) {
        fclose(f);
        return -1;
    }
    fclose(f);
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "Usage: %s <cert.pem> <key.pem> [hostname]\n", argv[0]);
        return 1;
    }

    const char *cert_path = argv[1];
    const char *key_path = argv[2];
    const char *host = (argc >= 4 && argv[3][0]) ? argv[3] : "NAS200";

    char subject[128];
    snprintf(subject, sizeof(subject), "CN=%.48s,O=Linksys NAS200,C=US", host);

    int ret = 1;
    mbedtls_pk_context key;
    mbedtls_entropy_context entropy;
    mbedtls_ctr_drbg_context ctr_drbg;
    mbedtls_x509write_cert crt;
    unsigned char key_pem[2048];
    unsigned char crt_pem[4096];
    unsigned char serial[8];

    mbedtls_pk_init(&key);
    mbedtls_entropy_init(&entropy);
    mbedtls_ctr_drbg_init(&ctr_drbg);
    mbedtls_x509write_crt_init(&crt);

    const char *pers = "nas200_gencert";
    if ((ret = mbedtls_ctr_drbg_seed(&ctr_drbg, mbedtls_entropy_func, &entropy,
                                     (const unsigned char *)pers, strlen(pers))) != 0) {
        print_err("ctr_drbg_seed", ret);
        goto cleanup;
    }

    if ((ret = mbedtls_pk_setup(&key, mbedtls_pk_info_from_type(MBEDTLS_PK_ECKEY))) != 0) {
        print_err("pk_setup", ret);
        goto cleanup;
    }

    if ((ret = mbedtls_ecp_gen_key(MBEDTLS_ECP_DP_SECP256R1, mbedtls_pk_ec(key),
                                   mbedtls_ctr_drbg_random, &ctr_drbg)) != 0) {
        print_err("ecp_gen_key", ret);
        goto cleanup;
    }

    mbedtls_x509write_crt_set_version(&crt, MBEDTLS_X509_CRT_VERSION_3);
    mbedtls_x509write_crt_set_md_alg(&crt, MBEDTLS_MD_SHA256);
    mbedtls_x509write_crt_set_subject_key(&crt, &key);
    mbedtls_x509write_crt_set_issuer_key(&crt, &key);

    if ((ret = mbedtls_x509write_crt_set_subject_name(&crt, subject)) != 0 ||
        (ret = mbedtls_x509write_crt_set_issuer_name(&crt, subject)) != 0) {
        print_err("set_name", ret);
        goto cleanup;
    }

    if ((ret = mbedtls_ctr_drbg_random(&ctr_drbg, serial, sizeof(serial))) != 0) {
        print_err("serial_random", ret);
        goto cleanup;
    }
    serial[0] &= 0x7F;
    serial[0] |= 0x01;
    if ((ret = mbedtls_x509write_crt_set_serial_raw(&crt, serial, sizeof(serial))) != 0) {
        print_err("set_serial_raw", ret);
        goto cleanup;
    }

    /* 20-year validity spanning 2024..2044 so it works even before NTP sync */
    if ((ret = mbedtls_x509write_crt_set_validity(&crt, "20240101000000", "20440101000000")) != 0) {
        print_err("set_validity", ret);
        goto cleanup;
    }

    if ((ret = mbedtls_x509write_crt_set_basic_constraints(&crt, 0, -1)) != 0) {
        print_err("set_basic_constraints", ret);
        goto cleanup;
    }

    memset(key_pem, 0, sizeof(key_pem));
    if ((ret = mbedtls_pk_write_key_pem(&key, key_pem, sizeof(key_pem))) != 0) {
        print_err("write_key_pem", ret);
        goto cleanup;
    }

    memset(crt_pem, 0, sizeof(crt_pem));
    if ((ret = mbedtls_x509write_crt_pem(&crt, crt_pem, sizeof(crt_pem),
                                         mbedtls_ctr_drbg_random, &ctr_drbg)) != 0) {
        print_err("write_crt_pem", ret);
        goto cleanup;
    }

    if (write_file(key_path, key_pem, strlen((char *)key_pem)) != 0 ||
        write_file(cert_path, crt_pem, strlen((char *)crt_pem)) != 0) {
        ret = 1;
        goto cleanup;
    }

    ret = 0;

cleanup:
    mbedtls_x509write_crt_free(&crt);
    mbedtls_pk_free(&key);
    mbedtls_ctr_drbg_free(&ctr_drbg);
    mbedtls_entropy_free(&entropy);
    return ret ? 1 : 0;
}
