set(VCPKG_TARGET_ARCHITECTURE arm64)
set(VCPKG_CRT_LINKAGE dynamic)
set(VCPKG_LIBRARY_LINKAGE static)
set(VCPKG_CMAKE_SYSTEM_NAME Linux)
# autoconf's config.sub (even Ubuntu 24.04's) does not know the OS name "ohos", so autotools
# ports reject --host=aarch64-linux-ohos. OHOS's libc is musl-derived, and the real compiler
# flags come from the chainload toolchain regardless of what host string configure infers,
# so musl is both accepted and semantically close enough.
# Host only: vcpkg passes --build itself, and this whole string is handed to configure as the
# single --host value, so embedding --build here makes config.sub fail with "too many arguments".
set(VCPKG_MAKE_BUILD_TRIPLET "--host=aarch64-linux-musl")
set(VCPKG_CMAKE_CONFIGURE_OPTIONS -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64)

# vcpkg has no first-class OpenHarmony support, so the cross compilers are injected through a
# chainload toolchain rather than a CMAKE_SYSTEM_NAME vcpkg understands. build_ohos_deps.sh
# exports OHOS_VCPKG_TOOLCHAIN; doing it here by env keeps the path out of this committed file.
if(DEFINED ENV{OHOS_VCPKG_TOOLCHAIN})
	set(VCPKG_CHAINLOAD_TOOLCHAIN_FILE "$ENV{OHOS_VCPKG_TOOLCHAIN}")
else()
	message(FATAL_ERROR
		"OHOS_VCPKG_TOOLCHAIN is not set. Run flutter/build_ohos_deps.sh, which exports it, "
		"or point it at res/vcpkg/ohos/toolchain-ohos.cmake yourself.")
endif()
