# Builds tests/consumer as if it were an upper layer: configure with the sdk's
# toolchain file, build, install. Called by ctest (see top CMakeLists.txt).
file(REMOVE_RECURSE "${OUT}")
execute_process(COMMAND ${CMAKE_COMMAND} -S "${SRC}/tests/consumer" -B "${OUT}/build" -G Ninja
                  "-DCMAKE_TOOLCHAIN_FILE=${SRC}/cmake/qnx-aarch64le.cmake"
                RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "configure failed")
endif()
execute_process(COMMAND ${CMAKE_COMMAND} --build "${OUT}/build" RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "build failed")
endif()
execute_process(COMMAND ${CMAKE_COMMAND} --install "${OUT}/build" --prefix "${OUT}/stage" RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "install failed")
endif()
foreach(f aarch64le/bin/vecu-hello aarch64le/usr/lib/libvecu-greet.so usr/include/vecu/greet.h
          lib/cmake/vecu-consumer/vecu-consumerConfig.cmake)
  if(NOT EXISTS "${OUT}/stage/${f}")
    message(FATAL_ERROR "missing in stage: ${f}")
  endif()
endforeach()
message(STATUS "consumer layer built and staged in ${OUT}/stage")
