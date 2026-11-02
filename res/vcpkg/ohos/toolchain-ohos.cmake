# CMake toolchain for OpenHarmony / HarmonyOS aarch64, used by vcpkg via
# VCPKG_CHAINLOAD_TOOLCHAIN_FILE (see res/vcpkg-triplets/arm64-ohos.cmake).
#
# Requires OHOS_NDK_HOME to point at the NDK's "native" directory, i.e. the one that
# contains llvm/ and sysroot/. DevEco Studio installs it under
#   <sdk>/default/openharmony/native
# and the standalone command-line tools under
#   <commandline-tools>/sdk/.../native

if(NOT DEFINED ENV{OHOS_NDK_HOME})
	message(FATAL_ERROR "OHOS_NDK_HOME must point at the OpenHarmony NDK 'native' directory")
endif()
set(_ohos_native "$ENV{OHOS_NDK_HOME}")

if(NOT IS_DIRECTORY "${_ohos_native}/sysroot")
	message(FATAL_ERROR "${_ohos_native}/sysroot does not exist")
endif()

set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_OHOS 1)

# Ports that bypass CMake and hand a bare $CC to a shell configure script (libvpx, libsodium)
# lose the --target/--sysroot flags that CMAKE_C_FLAGS_INIT carries. A wrapper that bakes the
# flags into the compiler itself makes that class of port fail-safe: a port calling the compiler
# directly can no longer silently build host-arch objects.
set(_ohos_wrap "${_ohos_native}/wrap")
if(IS_DIRECTORY "${_ohos_wrap}")
	set(_ohos_cc "${_ohos_wrap}/clang")
	set(_ohos_cxx "${_ohos_wrap}/clang++")
	message(STATUS "OHOS: using flag-baked compiler wrappers from ${_ohos_wrap}")
else()
	set(_ohos_cc "${_ohos_native}/llvm/bin/clang")
	set(_ohos_cxx "${_ohos_native}/llvm/bin/clang++")
endif()

set(CMAKE_AR "${_ohos_native}/llvm/bin/llvm-ar" CACHE FILEPATH "archiver" FORCE)
set(CMAKE_RANLIB "${_ohos_native}/llvm/bin/llvm-ranlib" CACHE FILEPATH "ranlib" FORCE)
set(CMAKE_STRIP "${_ohos_native}/llvm/bin/llvm-strip" CACHE FILEPATH "strip" FORCE)
set(CMAKE_NM "${_ohos_native}/llvm/bin/llvm-nm" CACHE FILEPATH "nm" FORCE)
set(CMAKE_C_COMPILER "${_ohos_cc}" CACHE FILEPATH "C compiler" FORCE)
set(CMAKE_CXX_COMPILER "${_ohos_cxx}" CACHE FILEPATH "C++ compiler" FORCE)
set(CMAKE_ASM_COMPILER "${_ohos_cc}" CACHE FILEPATH "assembler" FORCE)

# The clang driver is generic, so every invocation has to name the triple.
set(_ohos_common "--target=aarch64-linux-ohos --sysroot=${_ohos_native}/sysroot")
set(CMAKE_C_FLAGS_INIT "${_ohos_common}")
set(CMAKE_CXX_FLAGS_INIT "${_ohos_common} -std=c++14")
set(CMAKE_EXE_LINKER_FLAGS_INIT "${_ohos_common}")
set(CMAKE_SHARED_LINKER_FLAGS_INIT "${_ohos_common}")

set(CMAKE_FIND_ROOT_PATH "${_ohos_native}/sysroot")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH)
