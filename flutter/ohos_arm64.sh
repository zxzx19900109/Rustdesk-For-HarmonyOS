#!/usr/bin/env bash
# Build the RustDesk core as a cdylib for HarmonyOS / OpenHarmony (aarch64).
#
# Counterpart of flutter/ndk_arm64.sh. Requires:
#   1. OHOS_NDK_HOME  -> the NDK "native" dir, i.e. the one containing llvm/ and sysroot/
#   2. VCPKG_ROOT     -> vcpkg checkout, with arm64-ohos libs built (see build_ohos_deps.sh)
#   3. libclang       -> bindgen needs it to generate the libvpx/aom/libyuv FFI
#
# Deliberately no `hwcodec`: the first milestone is software decode (libvpx + aom) only,
# so the OHOS hardware-codec backend does not block the connection loop.
set -e -o pipefail

OHOS_TARGET=aarch64-unknown-linux-ohos
TRIPLE=aarch64_unknown_linux_ohos

if [ -z "${OHOS_NDK_HOME}" ]; then
	echo "ERROR: set OHOS_NDK_HOME to the NDK's native/ directory" >&2
	exit 1
fi
if [ ! -d "${OHOS_NDK_HOME}/sysroot" ]; then
	echo "ERROR: ${OHOS_NDK_HOME}/sysroot not found" >&2
	exit 1
fi

CLANG="${OHOS_NDK_HOME}/llvm/bin/clang"
CLANG_CXX="${OHOS_NDK_HOME}/llvm/bin/clang++"
LLD_AR="${OHOS_NDK_HOME}/llvm/bin/llvm-ar"
SYSROOT="${OHOS_NDK_HOME}/sysroot"
# clang must be told the triple explicitly: the driver is a generic LLVM clang,
# not a prefixed aarch64-...-gcc, so it cannot infer the target from its own name.
TARGET_ARGS="--target=aarch64-linux-ohos --sysroot=${SYSROOT}"

export CC_${TRIPLE}="${CLANG}"
export CXX_${TRIPLE}="${CLANG_CXX}"
export AR_${TRIPLE}="${LLD_AR}"
export CFLAGS_${TRIPLE}="${TARGET_ARGS}"
export CXXFLAGS_${TRIPLE}="${TARGET_ARGS} -std=c++14"

export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_LINKER="${CLANG}"
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_RUSTFLAGS="\
-C link-arg=--target=aarch64-linux-ohos \
-C link-arg=--sysroot=${SYSROOT} \
-C link-arg=-Wl,--build-id=sha1 \
-C link-arg=-Wl,--allow-shlib-undefined"

# libsodium comes from vcpkg; libsodium-sys otherwise tries to build its own copy.
export SODIUM_LIB_DIR="${VCPKG_ROOT}/installed/arm64-ohos/lib"

# Compatibility alias for crates that build their vcpkg triplet name as "{arch}-{target_os}" --
# magnum-opus is a git dependency, so its build.rs cannot be patched from here, and it derives
# arm64-linux because OHOS reports target_os = "linux". Nothing in this build targets real Linux, so
# pointing that name at the OHOS tree is unambiguous.
if [ -d "${VCPKG_ROOT}/installed/arm64-ohos" ] && [ ! -e "${VCPKG_ROOT}/installed/arm64-linux" ]; then
	ln -s arm64-ohos "${VCPKG_ROOT}/installed/arm64-linux"
fi

# bindgen drives libclang, which does not inherit the cross compiler's flags; without these it
# parses headers against the host toolchain's includes. Covers scrap and kcp-sys alike.
export BINDGEN_EXTRA_CLANG_ARGS="--target=aarch64-linux-ohos --sysroot=${SYSROOT}"

# No PKG_CONFIG_ALLOW_CROSS / PKG_CONFIG_SYSROOT_DIR here on purpose: host and target build
# scripts share one environment, so a sysroot override also breaks the *host* pkg-config
# (x11, reached via hbb_common as a build-dependency). OHOS C libs come from vcpkg.

# rdev is vendored at libs/rdev instead of the git source (docs/harmonyos-port.md explains why), so
# Cargo.lock must name that path before --locked will accept it: run once without --locked after
# changing the manifest, then keep the regenerated lock with the source.
cargo build --locked --release --features flutter --target "${OHOS_TARGET}" "$@"

echo
# "lib" + lib name "librustdesk": cargo's output really is liblibrustdesk.so, the same name
# build_fdroid.sh:478 copies to jniLibs/<abi>/librustdesk.so for Android. Same rename here.
echo "artifact: target/${OHOS_TARGET}/release/liblibrustdesk.so"
echo "copy it to <flutter app>/ohos/entry/libs/arm64-v8a/ as librustdesk.so"
