#!/usr/bin/env bash
set -euo pipefail

# Reproducible cross-build for static OpenSSL + OpenSSH (Kindle / armv7hf)
# using Bootlin's armv7-eabihf--musl toolchain.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CROSS_COMPILE="arm-buildroot-linux-musleabihf-"
HOST_TRIPLET="arm-buildroot-linux-musleabihf"
OPENSSL_TARGET="linux-armv4"

TOOLCHAIN=""
for candidate in "${HOME}/toolchains/armv7-eabihf--musl" "/opt/toolchains/armv7-eabihf--musl"; do
    if [[ -x "${candidate}/bin/${CROSS_COMPILE}gcc" ]]; then
        TOOLCHAIN="${candidate}"
        break
    fi
done

# Load pinned versions and SHA-256 checksums (env overrides still take precedence)
_env_openssl_ver="${OPENSSL_VERSION:-}"
_env_openssh_ver="${OPENSSH_VERSION:-}"
source "${ROOT_DIR}/versions.env"
PINNED_OPENSSL_VERSION="${OPENSSL_VERSION}"
PINNED_OPENSSH_VERSION="${OPENSSH_VERSION}"
OPENSSL_VERSION="${_env_openssl_ver:-${OPENSSL_VERSION}}"
OPENSSH_VERSION="${_env_openssh_ver:-${OPENSSH_VERSION}}"

OPENSSL_URL="https://github.com/openssl/openssl/releases/download/openssl-${OPENSSL_VERSION}/openssl-${OPENSSL_VERSION}.tar.gz"
OPENSSH_URL="https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/openssh-${OPENSSH_VERSION}.tar.gz"

# Target paths baked into OpenSSH
PREFIX="${PREFIX:-/mnt/base-us/usbnet}"
PRIVSEP_USER="${PRIVSEP_USER:-nobody}"
PRIVSEP_PATH="${PRIVSEP_PATH:-/var/empty}"
SANDBOX="${SANDBOX:-no}"

JOBS="${JOBS:-$(nproc)}"

DOWNLOAD_DIR="${ROOT_DIR}/downloads"
BUILD_DIR="${ROOT_DIR}/build"
DEPS_DIR="${ROOT_DIR}/deps/openssl"
OUT_DIR="${ROOT_DIR}/out/usbnet"

setup_toolchain() {
    local tool
    for tool in curl tar make perl file sed sha256sum; do
        if ! command -v "${tool}" >/dev/null 2>&1; then
            echo "error: required host tool not found: ${tool}" >&2
            exit 1
        fi
    done

    if [[ -z "${TOOLCHAIN}" ]]; then
        echo "error: Bootlin armv7-eabihf--musl toolchain not found." >&2
        echo "Extract it to ~/toolchains/armv7-eabihf--musl or /opt/toolchains/armv7-eabihf--musl." >&2
        exit 1
    fi

    export PATH="${TOOLCHAIN}/bin:${PATH}"
    export CC="${CROSS_COMPILE}gcc"
    export CXX="${CROSS_COMPILE}g++"
    export AR="${CROSS_COMPILE}ar"
    export AS="${CROSS_COMPILE}as"
    export RANLIB="${CROSS_COMPILE}ranlib"
    export STRIP="${CROSS_COMPILE}strip"

    # Avoid leaking host flags or raw ld (OpenSSH expects LD to be the gcc driver)
    unset LD CFLAGS CPPFLAGS CXXFLAGS LDFLAGS PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR

    local cc_version cc_machine
    if ! cc_version="$("${CC}" --version | head -n 1)"; then
        echo "error: failed to execute ${CC}" >&2
        echo "On NixOS, run inside 'nix-shell' (see shell.nix) so Bootlin's binaries can execute." >&2
        exit 1
    fi
    cc_machine="$("${CC}" -dumpmachine)"

    echo "==> Toolchain: ${cc_version}"
    echo "==> Target:    ${cc_machine}"
}

fetch() {
    local url="$1"
    local dest="$2"
    local expected_sha256="${3:-}"
    mkdir -p "${DOWNLOAD_DIR}"
    if [[ ! -f "${dest}" ]]; then
        echo "==> Downloading $(basename "${dest}")"
        curl -fL --retry 3 -o "${dest}.part" "${url}"
        mv "${dest}.part" "${dest}"
    else
        echo "==> Using cached $(basename "${dest}")"
    fi

    if [[ -n "${expected_sha256}" ]]; then
        local actual_sha256
        actual_sha256="$(sha256sum "${dest}" | awk '{print $1}')"
        if [[ "${actual_sha256}" != "${expected_sha256}" ]]; then
            echo "error: SHA-256 mismatch for $(basename "${dest}")" >&2
            echo "  expected: ${expected_sha256}" >&2
            echo "  actual:   ${actual_sha256}" >&2
            echo "Delete ${dest} and retry (or update versions.env)." >&2
            exit 1
        fi
        echo "==> Verified SHA-256 for $(basename "${dest}")"
    fi
}

build_openssl() {
    setup_toolchain

    local tarball="${DOWNLOAD_DIR}/openssl-${OPENSSL_VERSION}.tar.gz"
    local src="${BUILD_DIR}/openssl-${OPENSSL_VERSION}"

    local expected_sha=""
    [[ "${OPENSSL_VERSION}" == "${PINNED_OPENSSL_VERSION}" ]] && expected_sha="${OPENSSL_SHA256}"
    fetch "${OPENSSL_URL}" "${tarball}" "${expected_sha}"

    rm -rf "${src}" "${DEPS_DIR}"
    mkdir -p "${BUILD_DIR}" "${DEPS_DIR}"
    echo "==> Extracting openssl-${OPENSSL_VERSION}"
    tar -xzf "${tarball}" -C "${BUILD_DIR}"

    echo "==> Configuring OpenSSL (${OPENSSL_TARGET}, static)"
    (
        cd "${src}"
        # OpenSSL prepends --cross-compile-prefix to CC/AR/RANLIB/etc. itself
        unset CC CXX AR AS RANLIB STRIP
        ./Configure "${OPENSSL_TARGET}" \
            no-shared \
            no-async \
            no-tests \
            --prefix="${DEPS_DIR}" \
            --libdir=lib \
            --cross-compile-prefix="${CROSS_COMPILE}" \
            CFLAGS="-O2 -fPIC"

        echo "==> Building OpenSSL libraries"
        make -j"${JOBS}" build_libs
        make install_dev
    )

    echo "==> OpenSSL installed to ${DEPS_DIR}"
    ls -lh "${DEPS_DIR}/lib/libcrypto.a"
}

build_openssh() {
    setup_toolchain

    if [[ ! -f "${DEPS_DIR}/lib/libcrypto.a" ]]; then
        echo "error: ${DEPS_DIR}/lib/libcrypto.a not found. Run './build.sh openssl' first." >&2
        exit 1
    fi

    local tarball="${DOWNLOAD_DIR}/openssh-${OPENSSH_VERSION}.tar.gz"
    local src="${BUILD_DIR}/openssh-${OPENSSH_VERSION}"

    local expected_sha=""
    [[ "${OPENSSH_VERSION}" == "${PINNED_OPENSSH_VERSION}" ]] && expected_sha="${OPENSSH_SHA256}"
    fetch "${OPENSSH_URL}" "${tarball}" "${expected_sha}"

    rm -rf "${src}" "${OUT_DIR}"
    mkdir -p "${BUILD_DIR}" "${OUT_DIR}/sbin" "${OUT_DIR}/bin" "${OUT_DIR}/libexec"
    echo "==> Extracting openssh-${OPENSSH_VERSION}"
    tar -xzf "${tarball}" -C "${BUILD_DIR}"

    echo "==> Configuring OpenSSH (static, prefix=${PREFIX})"
    (
        cd "${src}"
        ./configure \
            --host="${HOST_TRIPLET}" \
            --prefix="${PREFIX}" \
            --sysconfdir="${PREFIX}/etc/ssh" \
            --libexecdir="${PREFIX}/libexec" \
            --with-pid-dir="${PREFIX}/run" \
            --with-ssl-dir="${DEPS_DIR}" \
            --with-privsep-path="${PRIVSEP_PATH}" \
            --with-privsep-user="${PRIVSEP_USER}" \
            --with-sandbox="${SANDBOX}" \
            --without-pam \
            --without-shadow \
            --without-zlib \
            --without-pie \
            --disable-lastlog \
            --disable-utmp \
            --disable-wtmp \
            LDFLAGS="-static" \
            CFLAGS="-O2"

        # Strip GCC flag unsupported by some older ARM cross-compilers
        sed -i 's/-fzero-call-used-regs=used//g' Makefile openbsd-compat/Makefile

        echo "==> Building OpenSSH binaries"
        make -j"${JOBS}" sshd sshd-session sshd-auth sftp-server ssh-keygen

        "${STRIP}" sshd sshd-session sshd-auth sftp-server ssh-keygen

        cp sshd "${OUT_DIR}/sbin/"
        cp ssh-keygen "${OUT_DIR}/bin/"
        cp sshd-session sshd-auth sftp-server "${OUT_DIR}/libexec/"
    )

    echo "==> Staged OpenSSH in ${OUT_DIR}:"
    file "${OUT_DIR}/sbin/sshd" \
         "${OUT_DIR}/bin/ssh-keygen" \
         "${OUT_DIR}/libexec/sshd-session" \
         "${OUT_DIR}/libexec/sshd-auth" \
         "${OUT_DIR}/libexec/sftp-server"
}

package() {
    if ! command -v zip >/dev/null 2>&1; then
        echo "error: required host tool not found: zip" >&2
        exit 1
    fi

    if [[ ! -f "${OUT_DIR}/sbin/sshd" ]]; then
        echo "error: ${OUT_DIR}/sbin/sshd not found. Run './build.sh openssh' first." >&2
        exit 1
    fi

    local stage="${BUILD_DIR}/package"
    local archive="${ROOT_DIR}/out/usbnet-openssh-${USBNET_VERSION}.zip"

    rm -rf "${stage}" "${archive}"
    mkdir -p "${stage}/usbnet" "${stage}/extensions/usbnet" "${stage}/koreader/plugins"

    cp -r "${OUT_DIR}/sbin" "${OUT_DIR}/bin" "${OUT_DIR}/libexec" "${stage}/usbnet/"
    cp -r "${ROOT_DIR}/extension/usbnet/"* "${stage}/usbnet/"
    cp -r "${ROOT_DIR}/extension/extensions/usbnet/"* "${stage}/extensions/usbnet/"
    cp -r "${ROOT_DIR}/koreader/usbnetopenssh.koplugin" "${stage}/koreader/plugins/"
    cp "${ROOT_DIR}/README.md" "${stage}/usbnet/README.md"

    # Stamp single source-of-truth version from versions.env into packaged files
    printf 'usbnet-openssh %s\n' "${USBNET_VERSION}" > "${stage}/usbnet/etc/VERSION"
    sed -i "s|<version>[^<]*</version>|<version>${USBNET_VERSION}</version>|" "${stage}/extensions/usbnet/config.xml"

    (
        cd "${stage}"
        zip -r "${archive}" usbnet extensions koreader
    )

    echo "==> Created ${archive}"
    ls -lh "${archive}"
}

clean() {
    rm -rf "${BUILD_DIR}" "${ROOT_DIR}/deps" "${ROOT_DIR}/out"
    echo "==> Cleaned build/, deps/, out/ (kept downloads/)"
}

distclean() {
    rm -rf "${DOWNLOAD_DIR}" "${BUILD_DIR}" "${ROOT_DIR}/deps" "${ROOT_DIR}/out"
    echo "==> Cleaned downloads/, build/, deps/, out/"
}

usage() {
    cat <<EOF
Usage: ./build.sh [openssl|openssh|package|all|clean|distclean]

  openssl     Download and build static OpenSSL (${OPENSSL_VERSION})
  openssh     Download and build static OpenSSH (${OPENSSH_VERSION})
  package     Bundle binaries, KUAL extension, KOReader plugin, and README into out/usbnet-openssh-${USBNET_VERSION}.zip
  all         Build OpenSSL, OpenSSH, and package zip (default)
  clean       Remove build/, deps/, out/ (keep cached tarballs)
  distclean   Remove downloads/ as well
EOF
}

case "${1:-all}" in
    openssl)   build_openssl ;;
    openssh)   build_openssh ;;
    package)   package ;;
    all)       build_openssl; build_openssh; package ;;
    clean)     clean ;;
    distclean) distclean ;;
    -h|--help) usage ;;
    *)         usage; exit 1 ;;
esac
