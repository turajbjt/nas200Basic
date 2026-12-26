/*
 * nas200-gencert - Generate a self-signed ECDSA P-256 X.509 certificate + key
 * using the system's mbedTLS library (avoids shipping OpenSSL CLI in 6 MiB flash).
 *
 * Usage: nas200-gencert <cert.pem> <key.pem> [hostname]
 */

#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include <mbedtls/ctr_drbg.h>
#include <mbedtls/ecp.h>
#include <mbedtls/entropy.h>
#include <mbedtls/error.h>
#include <mbedtls/md.h>
#include <mbedtls/pk.h>
#include <mbedtls/platform_util.h>
#include <mbedtls/x509_crt.h>

static void print_err(const char *step, int ret) {
    char buf[128];
    mbedtls_strerror(ret, buf, sizeof(buf));
    fprintf(stderr, "nas200-gencert: %s failed (-0x%04x): %s\n", step, (unsigned)(-ret), buf);
}

static int write_file_mode(const char *path, const unsigned char *buf, size_t len, mode_t mode) {
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, mode);
    if (fd < 0) {
        perror(path);
        return -1;
    }
    if (fchmod(fd, mode) != 0) {
        perror(path);
        close(fd);
        return -1;
    }
    size_t off = 0;
    while (off < len) {
        ssize_t n = write(fd, buf + off, len - off);
        if (n < 0) {
            if (errno == EINTR)
                continue;
            perror(path);
            close(fd);
            return -1;
        }
        off += (size_t)n;
    }
    if (close(fd) != 0) {
        perror(path);
        return -1;
    }
    return 0;
}

static void sanitize_cn(const char *in, char *out, size_t out_sz) {
    size_t j = 0;
    if (in) {
        for (size_t i = 0; in[i] != '\0' && j + 1 < out_sz; i++) {
            unsigned char c = (unsigned char)in[i];
            if (isalnum(c) || c == '-' || c == '.' || c == '_')
                out[j++] = (char)c;
        }
    }
    if (j == 0) {
        snprintf(out, out_sz, "NAS200");
        return;
    }
    out[j] = '\0';
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "Usage: %s <cert.pem> <key.pem> [hostname]\n", argv[0]);
        return 1;
    }

    const char *cert_path = argv[1];
    const char *key_path = argv[2];
    char safe_host[49];
    sanitize_cn((argc >= 4) ? argv[3] : "NAS200", safe_host, sizeof(safe_host));

    char subject[128];
    snprintf(subject, sizeof(subject), "CN=%s,O=Linksys NAS200,C=US", safe_host);

    int ret = 1;
    mbedtls_pk_context key;
    mbedtls_entropy_context entropy;
    mbedtls_ctr_drbg_context ctr_drbg;
    mbedtls_x509write_cert crt;
    unsigned char key_pem[2048];
    unsigned char crt_pem[4096];
    unsigned char serial[8];

    memset(key_pem, 0, sizeof(key_pem));
    memset(crt_pem, 0, sizeof(crt_pem));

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

    /* Include Subject Alternative Name (DNS:<hostname>, DNS:nas200.local) for modern browsers */
    char san_host_lower[64];
    size_t slen = strlen(safe_host);
    for (size_t i = 0; i < slen && i + 1 < sizeof(san_host_lower); i++)
        san_host_lower[i] = (char)tolower((unsigned char)safe_host[i]);
    san_host_lower[slen < sizeof(san_host_lower) ? slen : sizeof(san_host_lower) - 1] = '\0';

    char san_local[72];
    snprintf(san_local, sizeof(san_local), "%s.local", san_host_lower);

    mbedtls_x509_san_list san_entry2;
    mbedtls_x509_san_list san_entry1;
    memset(&san_entry1, 0, sizeof(san_entry1));
    memset(&san_entry2, 0, sizeof(san_entry2));

    san_entry1.node.type = MBEDTLS_X509_SAN_DNS_NAME;
    san_entry1.node.san.unstructured_name.p = (unsigned char *)san_host_lower;
    san_entry1.node.san.unstructured_name.len = strlen(san_host_lower);

    san_entry2.node.type = MBEDTLS_X509_SAN_DNS_NAME;
    san_entry2.node.san.unstructured_name.p = (unsigned char *)san_local;
    san_entry2.node.san.unstructured_name.len = strlen(san_local);
    san_entry1.next = &san_entry2;

    if ((ret = mbedtls_x509write_crt_set_subject_alternative_name(&crt, &san_entry1)) != 0) {
        print_err("set_subject_alternative_name", ret);
        goto cleanup;
    }

    if ((ret = mbedtls_pk_write_key_pem(&key, key_pem, sizeof(key_pem))) != 0) {
        print_err("write_key_pem", ret);
        goto cleanup;
    }

    if ((ret = mbedtls_x509write_crt_pem(&crt, crt_pem, sizeof(crt_pem),
                                         mbedtls_ctr_drbg_random, &ctr_drbg)) != 0) {
        print_err("write_crt_pem", ret);
        goto cleanup;
    }

    if (write_file_mode(key_path, key_pem, strlen((char *)key_pem), 0600) != 0 ||
        write_file_mode(cert_path, crt_pem, strlen((char *)crt_pem), 0644) != 0) {
        ret = 1;
        goto cleanup;
    }

    ret = 0;

cleanup:
    mbedtls_platform_zeroize(key_pem, sizeof(key_pem));
    mbedtls_x509write_crt_free(&crt);
    mbedtls_pk_free(&key);
    mbedtls_ctr_drbg_free(&ctr_drbg);
    mbedtls_entropy_free(&entropy);
    return ret ? 1 : 0;
}
