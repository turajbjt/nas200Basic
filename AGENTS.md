# NAS200 Basic Repository Rules & Release Policy

**Project Scope:** NAS200 Basic is a modernized, drop-in standalone 8 MiB NOR flash replacement for the stock Linksys NAS200 firmware. Keep it true to the original firmware's abilities brought to modern equivalents—do **not** add unnecessary extra services/features or exceed the 8 MiB flash limits (`mtd0` <= 1.75 MiB kernel, `mtd1` <= ~6.00 MiB SquashFS + 70-byte SerComm PID footer, `mtd3` RedBoot read-only).

Every change made in this repository MUST follow this end-to-end release pipeline so users always have an up-to-date, verified, downloadable firmware release and accurate documentation:

1. **Auto-Increment Release Version on Every Change**
   - Any time code, scripts, kernel/Buildroot configs, or Web UI files are changed, auto-increment the semantic version in `VERSION` using `python3 tools/bump_release.py` (patch bump by default, or `--minor` / `--major` when appropriate).
2. **Update Documentation Automatically**
   - Always keep `CHANGELOG.md`, `README.md`, and relevant `docs/*.md` (`docs/INSTALL.md`, `docs/HARDWARE.md`, `docs/STORAGE.md`, `docs/RECOVERY.md`, `docs/WEBUI.md`, `docs/CLI.md`) updated to reflect every user-visible or operational change and the new release version.
3. **Complete Testing Before Releasing**
   - Run all syntax & static checks (`sh -n`, `bash -n`, `shellcheck -S error`, `python3 -m py_compile`, `node --check webui/app.js`), hardened C compilation (`-O2 -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=3 -fstack-protector-strong -D_FILE_OFFSET_BITS=64 -Wall -Wextra -Werror -Wformat=2 -Wshadow`), unit tests (`make test-unit`), ELF dependency audit (`tools/check_elf_deps.py`), and the full **11-stage QEMU `i486` / 32 MB (`no387` + RedBoot `0x0201`) verification suite** (`make test-qemu`).
4. **Build New Downloadable Firmware Artifacts**
   - Rebuild any modified Buildroot packages/overlays, pack the stock-compatible 8 MiB `.bin` image (`make all release-bundle`), verify it fits comfortably inside `mtd0` + `mtd1`, and verify `out/release/SHA256SUMS.txt` before publishing.
5. **Publish & Tag Automatically**
   - Commit the code + version + documentation updates, tag `v<VERSION>`, and push to `origin/master` and `origin v<VERSION>` (GitHub Actions in `.github/workflows/ci.yml` also auto-bumps, builds, verifies in QEMU, and publishes a downloadable GitHub Release at `releases/latest` on pushes to `master`).
6. **Web UI & Input Security**
   - Every Web UI/CGI input must be strictly allowlisted and length-bounded server-side (`webui/cgi-bin/api`, `webui/cgi-bin/stream`, and downstream `nas200-*` / `init.d/*` scripts), all state-mutating endpoints (including `logout`) must require `POST` + CSRF token + same-origin validation, `webui/index.html` must enforce a strict Content-Security-Policy, and `webui/app.js` must never use `innerHTML` or unsafe DOM sinks.
