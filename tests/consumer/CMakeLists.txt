# A pretend layer used to test vecu-sdk. Real layers start exactly like this.
cmake_minimum_required(VERSION 3.22)
project(vecu-consumer C)

include(VecuLayer)          # found next to the toolchain file
vecu_layer(consumer)

# A shared library with a public header, exported as vecu::vecu-greet
vecu_add_library(vecu-greet SHARED SOURCES greet.c HEADERS "${CMAKE_CURRENT_SOURCE_DIR}/include")

# A program that links it, installed to aarch64le/bin
vecu_add_executable(vecu-hello SOURCES hello.c LIBS vecu-greet)

vecu_export_layer()
