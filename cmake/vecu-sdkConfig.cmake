# Package file for find_package(vecu-sdk).
# A layer that was configured with this toolchain already has the helpers via
# include(VecuLayer); this file is for tools that prefer find_package().
set(VECU_SDK_CMAKE_DIR "${CMAKE_CURRENT_LIST_DIR}")
set(VECU_SDK_TOOLCHAIN_FILE "${CMAKE_CURRENT_LIST_DIR}/qnx-aarch64le.cmake")
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_LIST_DIR}")
include("${CMAKE_CURRENT_LIST_DIR}/VecuLayer.cmake")
