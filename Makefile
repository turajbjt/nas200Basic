VERSION ?= $(shell cat VERSION 2>/dev/null || echo 1.0.0)
IMAGE   := nas200basic-builder
UID     := $(shell id -u)
GID     := $(shell id -g)
WORKDIR := $(CURDIR)

DOCKER_RUN := docker run --rm \
	-v "$(WORKDIR):/work" \
	-e NAS200_VERSION="$(VERSION)" \
	-w /work \
	$(IMAGE)

OUT_DIR := out/build
REL_DIR := out/release
FW_BIN  := $(REL_DIR)/nas200-basic-v$(VERSION).bin

.PHONY: all docker build pack release-bundle bump rebuild-kernel test-unit test-qemu clean help

help:
	@echo "NAS200 Basic Firmware Build Targets:"
	@echo "  make docker          Build reproducible Buildroot 2026.02 LTS Docker image"
	@echo "  make all             Build kernel + rootfs and pack stock-uploadable 8 MiB .bin"
	@echo "  make pack            Re-pack $(FW_BIN) from existing build outputs"
	@echo "  make release-bundle  Verify $(FW_BIN) and generate $(REL_DIR)/SHA256SUMS.txt"
	@echo "  make bump            Auto-increment patch version in VERSION, README.md, index.html & CHANGELOG.md"
	@echo "  make rebuild-kernel  Clean and rebuild Linux kernel after editing linux.config"
	@echo "  make test-unit       Run firmware packer & release bumper unit tests"
	@echo "  make test-qemu       Boot built firmware in QEMU (-cpu 486 -m 32, no387 + RedBoot 0x0201) and run 11-stage tests"
	@echo "  make clean           Remove out/ (preserves dl/ and .ccache/)"

all: build pack
	@echo "=== NAS200 Basic Firmware v$(VERSION) ready ==="
	@ls -lh $(FW_BIN)

docker:
	docker build --build-arg UID=$(UID) --build-arg GID=$(GID) -t $(IMAGE) -f docker/Dockerfile docker

$(OUT_DIR)/.config: buildroot/configs/nas200_basic_defconfig buildroot/board/nas200/linux.config buildroot/board/nas200/busybox.config
	mkdir -p $(OUT_DIR) dl .ccache
	$(DOCKER_RUN) make -C /opt/buildroot \
		O=/work/$(OUT_DIR) \
		BR2_EXTERNAL=/work/buildroot \
		nas200_basic_defconfig

build: $(OUT_DIR)/.config
	$(DOCKER_RUN) make -C /opt/buildroot \
		O=/work/$(OUT_DIR) \
		BR2_EXTERNAL=/work/buildroot

pack:
	python3 tools/check_elf_deps.py $(OUT_DIR)/target $(OUT_DIR)/host/bin/i486-buildroot-linux-musl-readelf
	mkdir -p $(REL_DIR)
	python3 tools/mkfw.py pack \
		--kernel $(OUT_DIR)/images/bzImage \
		--rootfs $(OUT_DIR)/images/rootfs.squashfs \
		--redboot assets/redboot.bin \
		--pid assets/nd51.pid \
		--output $(FW_BIN)
	python3 tools/mkfw.py verify $(FW_BIN) --pid assets/nd51.pid

release-bundle: pack
	cd $(REL_DIR) && sha256sum "nas200-basic-v$(VERSION).bin" > SHA256SUMS.txt
	cd $(REL_DIR) && sha256sum -c SHA256SUMS.txt
	@ls -lh $(FW_BIN) $(REL_DIR)/SHA256SUMS.txt

bump:
	python3 tools/bump_release.py

rebuild-kernel:
	rm -rf $(OUT_DIR)/build/linux-[0-9]*
	$(MAKE) all

test-unit:
	python3 -m unittest -v tools/test_mkfw.py

test-qemu:
	@if command -v qemu-system-i386 >/dev/null 2>&1; then \
		bash tools/qemu_test.sh "$(VERSION)"; \
	else \
		docker build -q -t nas200basic-qemu -f docker/Dockerfile.qemu docker && \
		docker run --rm -v "$(WORKDIR):/work" -w /work nas200basic-qemu bash tools/qemu_test.sh "$(VERSION)"; \
	fi

clean:
	rm -rf out/
