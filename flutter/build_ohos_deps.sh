#!/usr/bin/env bash
# Cross-compile the C dependencies RustDesk's OHOS core needs, into a vcpkg install root
# that libs/scrap/build.rs can find through VCPKG_ROOT + the arm64-ohos triplet.
#
# Counterpart of flutter/build_android_deps.sh. Requires:
#   1. VCPKG_ROOT      -> vcpkg checkout (git clone --recurse-submodules https://github.com/microsoft/vcpkg)
#   2. OHOS_NDK_HOME   -> the NDK "native" directory
#
# The ports are named explicitly with --no-manifest instead of letting vcpkg resolve
# vcpkg.json: that manifest's platform expressions were written for the upstream targets, and its
# ffmpeg entry matches `linux & !arm32`, so a manifest install would drag ffmpeg into an OHOS arm64
# build for no reason. Software decode only needs libvpx + aom + libyuv.
set -e -o pipefail

TRIPLET=arm64-ohos

if [ -z "${VCPKG_ROOT}" ]; then
	echo "ERROR: set VCPKG_ROOT" >&2
	exit 1
fi
if [ -z "${OHOS_NDK_HOME}" ]; then
	echo "ERROR: set OHOS_NDK_HOME to the NDK's native/ directory" >&2
	exit 1
fi

SCRIPTDIR="$(readlink -f "$0")"
SCRIPTDIR="$(dirname "${SCRIPTDIR}")"
TOOLCHAIN="${SCRIPTDIR}/../res/vcpkg/ohos/toolchain-ohos.cmake"
TRIPLETS="${SCRIPTDIR}/../res/vcpkg-triplets"

if [ ! -f "${TOOLCHAIN}" ]; then
	echo "ERROR: ${TOOLCHAIN} not found" >&2
	exit 1
fi

export OHOS_VCPKG_TOOLCHAIN="${TOOLCHAIN}"

pushd "${SCRIPTDIR}/.."

"${VCPKG_ROOT}/vcpkg" install \
	--triplet "${TRIPLET}" \
	--no-manifest \
	--overlay-triplets="${TRIPLETS}" \
	--x-install-root="${VCPKG_ROOT}/installed" \
	libvpx aom libyuv libsodium

popd

echo "INFO: OHOS vcpkg dependencies installed under ${VCPKG_ROOT}/installed/${TRIPLET}"
echo "      ohos_arm64.sh reads them via VCPKG_ROOT; libsodium also needs SODIUM_LIB_DIR,"
echo "      which that script does not yet export (see docs/harmonyos-port.md, open items)."
