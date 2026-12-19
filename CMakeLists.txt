# vecu-sdk: layer 0 of the vECU, the build framework.
#
# It compiles nothing and nothing in it boots. It packages the build system
# that every other layer uses:
#   cmake/qnx-aarch64le.cmake   the QNX cross-compile toolchain file
#   cmake/VecuLayer.cmake       the shared vecu_* helpers
#   cmake/vecu-sdkConfig.cmake  so a layer can also find_package(vecu-sdk)
#
# Build = install those files into the package folder:
#   cmake -S . -B out/build
#   cmake --install out/build --prefix out/sdk      -> out/sdk/cmake/...
cmake_minimum_required(VERSION 3.22)
project(vecu-sdk VERSION 0.2.0 LANGUAGES NONE)   # NONE: no compiler needed for this layer

set(VECU_SDK_FILES
  cmake/qnx-aarch64le.cmake
  cmake/VecuLayer.cmake
  cmake/vecu-sdkConfig.cmake)
install(FILES ${VECU_SDK_FILES} DESTINATION cmake)

# Self-test: build tests/consumer (a tiny pretend layer) against the files
# above, exactly as a real layer would. Needs the QNX SDP. Run with
#   ctest --test-dir out/build     (after configuring with -DVECU_SDK_SELFTEST=ON)
option(VECU_SDK_SELFTEST "Add a test that builds tests/consumer with the QNX toolchain" OFF)
if(VECU_SDK_SELFTEST)
  enable_testing()
  add_test(NAME consumer-layer
    COMMAND ${CMAKE_COMMAND}
      -DSRC=${CMAKE_CURRENT_SOURCE_DIR}
      -DOUT=${CMAKE_CURRENT_BINARY_DIR}/selftest
      -P ${CMAKE_CURRENT_SOURCE_DIR}/tests/run-consumer.cmake)
endif()
