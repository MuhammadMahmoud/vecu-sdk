# CMake toolchain file: cross-compile for QNX 8.0 on aarch64 (little endian).
#
# What a toolchain file is: CMake normally builds for the machine it runs on.
# A toolchain file tells it "the target is a different OS/CPU; use these
# compilers and this sysroot". Every vECU layer uses this same file, so all
# layers are built with an identical compiler setup.
#
# Use (from any layer):
#   cmake -S . -B out/build -DCMAKE_TOOLCHAIN_FILE=<sdk package>/cmake/qnx-aarch64le.cmake
# After the toolchain is loaded, `include(VecuLayer)` gives the shared helpers,
# because this file adds its own folder to CMAKE_MODULE_PATH (see step 7).
#
# Needs the QNX SDP: either its environment is loaded
# (`source ~/qnx800/qnxsdp-env.sh` sets QNX_HOST and QNX_TARGET), or
# QNX_SDP_DIR points at the install (e.g. /opt/qnx800 in the builder container).

# 0. Find the SDP. qnxsdp-env.sh sets QNX_HOST/QNX_TARGET; if only QNX_SDP_DIR
#    is set, derive them from the SDP's standard layout.
if(NOT DEFINED ENV{QNX_HOST} OR NOT DEFINED ENV{QNX_TARGET})
  if(DEFINED ENV{QNX_SDP_DIR})
    set(ENV{QNX_HOST}   "$ENV{QNX_SDP_DIR}/host/linux/x86_64")
    set(ENV{QNX_TARGET} "$ENV{QNX_SDP_DIR}/target/qnx")
    # qcc itself reads QNX_HOST/QNX_TARGET when ninja runs it later, in a new
    # process that won't see the lines above. So wrap every compile and link
    # in `cmake -E env` to hand the two variables over.
    set(_qnx_env "${CMAKE_COMMAND}" -E env "QNX_HOST=$ENV{QNX_HOST}" "QNX_TARGET=$ENV{QNX_TARGET}")
    foreach(_lang C CXX ASM)
      set(CMAKE_${_lang}_COMPILER_LAUNCHER ${_qnx_env})
      set(CMAKE_${_lang}_LINKER_LAUNCHER   ${_qnx_env})
    endforeach()
  else()
    message(FATAL_ERROR
      "QNX SDP not found: set QNX_SDP_DIR, or run\n"
      "  source ~/qnx800/qnxsdp-env.sh")
  endif()
endif()
if(NOT EXISTS "$ENV{QNX_TARGET}/usr/include")
  message(FATAL_ERROR "QNX_TARGET=$ENV{QNX_TARGET} has no usr/include: is this a QNX SDP?")
endif()

# 1. The target system. 'QNX' is a platform CMake knows natively: it sets the
#    right library prefixes/suffixes and understands the qcc compiler driver.
set(CMAKE_SYSTEM_NAME      QNX)
set(CMAKE_SYSTEM_PROCESSOR aarch64)

# QNX's own name for the CPU variant. Used for target folders ($QNX_TARGET/aarch64le/...).
set(VECU_TARGET_ARCH aarch64le CACHE INTERNAL "QNX target CPU directory name")

# 2. The compilers. qcc/q++ are QNX's compiler drivers: wrappers around GCC
#    that add QNX's headers, libraries and linker settings. -V<target> picks
#    the back end; CMake passes it for us from *_COMPILER_TARGET.
set(_qnx_host "$ENV{QNX_HOST}")
set(_exe "")
if(CMAKE_HOST_WIN32)
  set(_exe ".exe")
endif()
set(CMAKE_C_COMPILER   "${_qnx_host}/usr/bin/qcc${_exe}")
set(CMAKE_CXX_COMPILER "${_qnx_host}/usr/bin/q++${_exe}")
set(CMAKE_ASM_COMPILER "${_qnx_host}/usr/bin/qcc${_exe}")
set(CMAKE_C_COMPILER_TARGET   gcc_ntoaarch64le)
set(CMAKE_CXX_COMPILER_TARGET gcc_ntoaarch64le)
set(CMAKE_ASM_COMPILER_TARGET gcc_ntoaarch64le)

# 3. The sysroot: where target headers and libraries live. QNX_TARGET holds
#    usr/include (headers, shared by all CPUs) and aarch64le/ (binaries).
set(CMAKE_SYSROOT "$ENV{QNX_TARGET}")

# 4. Search rules: find libraries/headers only in the target sysroot (and in
#    lower vECU layers' staging folders), but find programs on the host.
#    Without this, CMake could link an x86 Linux library into a QNX binary.
set(CMAKE_FIND_ROOT_PATH "$ENV{QNX_TARGET}" "$ENV{QNX_TARGET}/${VECU_TARGET_ARCH}")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH)   # BOTH: lower layers' stage dirs are on the host

# 5. Common flags. _QNX_SOURCE exposes QNX-specific APIs (resource managers,
#    message passing) in the system headers.
set(CMAKE_C_FLAGS_INIT   "-D_QNX_SOURCE")
set(CMAKE_CXX_FLAGS_INIT "-D_QNX_SOURCE")

# 6. Host tools we call from Vecu.cmake to make images.
set(VECU_MKIFS       "${_qnx_host}/usr/bin/mkifs${_exe}"       CACHE FILEPATH "mkifs (boot image builder)")
set(VECU_MKQNX6FSIMG "${_qnx_host}/usr/bin/mkqnx6fsimg${_exe}" CACHE FILEPATH "mkqnx6fsimg (QNX6 filesystem image builder)")
set(VECU_QNX_TARGET  "$ENV{QNX_TARGET}" CACHE PATH "QNX target directory")

# 7. Make `include(VecuLayer)` work: the helpers sit next to this file.
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_LIST_DIR}")
