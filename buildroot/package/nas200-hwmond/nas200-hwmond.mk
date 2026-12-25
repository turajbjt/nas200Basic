NAS200_HWMOND_VERSION = 1.0.0
NAS200_HWMOND_SITE = $(BR2_EXTERNAL_NAS200BASIC_PATH)/package/nas200-hwmond/src
NAS200_HWMOND_SITE_METHOD = local
NAS200_HWMOND_LICENSE = GPL-2.0-only
NAS200_HWMOND_DEPENDENCIES = mbedtls

define NAS200_HWMOND_BUILD_CMDS
	$(TARGET_CC) $(TARGET_CFLAGS) -Wall -Wextra -Os $(@D)/nas200-hwmond.c -o $(@D)/nas200-hwmond
	$(TARGET_CC) $(TARGET_CFLAGS) -Wall -Wextra -Os $(@D)/nas200-led.c -o $(@D)/nas200-led
	$(TARGET_CC) $(TARGET_CFLAGS) -Wall -Wextra -Os $(@D)/nas200-gencert.c -o $(@D)/nas200-gencert -lmbedx509 -lmbedtls -lmbedcrypto
endef

define NAS200_HWMOND_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/nas200-hwmond $(TARGET_DIR)/usr/sbin/nas200-hwmond
	$(INSTALL) -D -m 0755 $(@D)/nas200-led $(TARGET_DIR)/usr/bin/nas200-led
	$(INSTALL) -D -m 0755 $(@D)/nas200-gencert $(TARGET_DIR)/usr/sbin/nas200-gencert
endef

$(eval $(generic-package))
