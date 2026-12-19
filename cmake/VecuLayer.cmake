# VecuLayer.cmake: the shared build helpers every vECU layer uses.
#
# vecu-sdk ships this file next to the toolchain file, in its package's
# cmake/ folder. Every layer builds the same way:
#
#   cmake -S . -B out/build -DCMAKE_TOOLCHAIN_FILE=<sdk>/cmake/qnx-aarch64le.cmake [-DVECU_STAGE=<dir>]
#   cmake --build out/build
#   cmake --install out/build --prefix out
#
# and its CMakeLists.txt starts with:
#
#   cmake_minimum_required(VERSION 3.22)
#   project(vecu-vos C)
#   include(VecuLayer)          # found through the toolchain file
#   vecu_layer(vos)
#
# What a layer installs (its "stage", the --prefix folder) mirrors a QNX
# target tree, so lower and upper layers fit together like one filesystem:
#
#   aarch64le/bin, sbin, lib, usr/lib   target binaries and libraries
#   usr/include                         headers for upper layers
#   boot/                               startup + kernel (bsp-ext only)
#   share/vecu/<layer>/                 buildfile fragments, configs
#   lib/cmake/vecu-<layer>/             CMake package for upper layers
#
# VECU_STAGE: a folder holding the lower layers, one sub-folder per layer
# (<VECU_STAGE>/<layer>/artifacts/...; the orchestrator fills it). Every
# folder found there is added to CMAKE_PREFIX_PATH, so an upper layer just
# calls find_package(vecu-bsp-ext) and links vecu::<lib>.

include_guard(GLOBAL)
include(GNUInstallDirs)

if(NOT DEFINED VECU_TARGET_ARCH)
  set(VECU_TARGET_ARCH aarch64le)
endif()
if(NOT DEFINED VECU_QNX_TARGET)
  set(VECU_QNX_TARGET "$ENV{QNX_TARGET}")
endif()

# Lower layers: every <VECU_STAGE>/<layer>/artifacts (and its direct
# sub-folders) becomes a place where find_package() and mkifs look.
set(VECU_STAGE "" CACHE PATH "Folder with the lower layers' unpacked packages (<layer>/artifacts/...)")
set(VECU_LOWER_STAGES "")
if(VECU_STAGE)
  file(GLOB _vecu_arts LIST_DIRECTORIES true "${VECU_STAGE}/*/artifacts" "${VECU_STAGE}/*/artifacts/*")
  foreach(_d IN LISTS _vecu_arts)
    if(IS_DIRECTORY "${_d}")
      list(APPEND VECU_LOWER_STAGES "${_d}")
    endif()
  endforeach()
  list(APPEND CMAKE_PREFIX_PATH ${VECU_LOWER_STAGES})
endif()

# Install locations inside the stage, as a QNX target tree.
set(VECU_STAGE_BIN   "${VECU_TARGET_ARCH}/bin")
set(VECU_STAGE_SBIN  "${VECU_TARGET_ARCH}/sbin")
set(VECU_STAGE_LIB   "${VECU_TARGET_ARCH}/lib")
set(VECU_STAGE_ULIB  "${VECU_TARGET_ARCH}/usr/lib")
set(VECU_STAGE_INC   "usr/include")
set(VECU_STAGE_BOOT  "boot")
set(VECU_STAGE_SHARE "share/vecu")

# ---------------------------------------------------------------------------
# vecu_layer(<name>)
#   Declares which layer this project is (bsp-ext, vos, p1).
#   Sets VECU_LAYER, the share dir for this layer's fragments, and makes the
#   default install folder <repo>/out.
# ---------------------------------------------------------------------------
macro(vecu_layer name)
  set(VECU_LAYER "${name}")
  set(VECU_LAYER_SHARE "${VECU_STAGE_SHARE}/${name}")
  # Default install folder = <repo>/out, the same place `--install --prefix out` uses.
  if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
    set(CMAKE_INSTALL_PREFIX "${CMAKE_SOURCE_DIR}/out" CACHE PATH "Stage folder" FORCE)
  endif()
  message(STATUS "vECU layer '${VECU_LAYER}', lower layers: ${VECU_LOWER_STAGES}")
endmacro()

# ---------------------------------------------------------------------------
# vecu_add_executable(<name> SOURCES ... [LIBS ...] [DEST bin|sbin|usr/bin])
#   Builds a target program and installs it into the stage.
#   Drivers and daemons go to sbin, user tools to bin (QNX convention).
# ---------------------------------------------------------------------------
function(vecu_add_executable name)
  cmake_parse_arguments(A "" "DEST" "SOURCES;LIBS" ${ARGN})
  if(NOT A_SOURCES)
    message(FATAL_ERROR "vecu_add_executable(${name}): SOURCES is required")
  endif()
  if(NOT A_DEST)
    set(A_DEST bin)
  endif()
  add_executable(${name} ${A_SOURCES})
  target_compile_options(${name} PRIVATE -Wall -Wextra)
  if(A_LIBS)
    target_link_libraries(${name} PRIVATE ${A_LIBS})
  endif()
  install(TARGETS ${name} RUNTIME DESTINATION "${VECU_TARGET_ARCH}/${A_DEST}")
endfunction()

# ---------------------------------------------------------------------------
# vecu_add_library(<name> [SHARED|STATIC] SOURCES ... [HEADERS dir] [LIBS ...])
#   Builds a library, installs it and its public headers into the stage, and
#   exports it so upper layers can link it as vecu::<name>.
# ---------------------------------------------------------------------------
function(vecu_add_library name)
  cmake_parse_arguments(A "SHARED;STATIC" "HEADERS" "SOURCES;LIBS" ${ARGN})
  set(kind SHARED)
  if(A_STATIC)
    set(kind STATIC)
  endif()
  add_library(${name} ${kind} ${A_SOURCES})
  add_library(vecu::${name} ALIAS ${name})
  target_compile_options(${name} PRIVATE -Wall -Wextra)
  if(A_HEADERS)
    target_include_directories(${name} PUBLIC
      "$<BUILD_INTERFACE:${A_HEADERS}>"
      "$<INSTALL_INTERFACE:${VECU_STAGE_INC}>")
    install(DIRECTORY "${A_HEADERS}/" DESTINATION "${VECU_STAGE_INC}")
  endif()
  if(A_LIBS)
    target_link_libraries(${name} PUBLIC ${A_LIBS})
  endif()
  install(TARGETS ${name} EXPORT vecu-${VECU_LAYER}-targets
    LIBRARY DESTINATION "${VECU_STAGE_ULIB}"
    ARCHIVE DESTINATION "${VECU_STAGE_ULIB}")
  set_property(GLOBAL APPEND PROPERTY VECU_EXPORTED_TARGETS ${name})
endfunction()

# ---------------------------------------------------------------------------
# vecu_stage_target_files(DEST <dir-in-stage> FILES <paths relative to $QNX_TARGET>...)
#   Copies prebuilt files from the QNX SDP into the stage, so that a layer's
#   stage holds everything it "delivers". bsp-ext uses this to package the
#   startup program, kernel and drivers it selected for the board.
#   Each file is checked at configure time, so a wrong name fails early.
# ---------------------------------------------------------------------------
function(vecu_stage_target_files)
  cmake_parse_arguments(A "OPTIONAL" "DEST" "FILES" ${ARGN})
  foreach(rel IN LISTS A_FILES)
    set(src "${VECU_QNX_TARGET}/${rel}")
    if(NOT EXISTS "${src}")
      if(A_OPTIONAL)
        message(WARNING "vECU: optional SDP file not found, skipped: ${src}")
        continue()
      endif()
      message(FATAL_ERROR
        "vECU: SDP file not found: ${src}\n"
        "Check the name against QNX's reference image (mkqnximage output).")
    endif()
    get_filename_component(sub "${rel}" DIRECTORY)
    if(A_DEST)
      set(dst "${A_DEST}")
    else()
      set(dst "${sub}")       # keep the SDP's layout, e.g. aarch64le/sbin
    endif()
    install(PROGRAMS "${src}" DESTINATION "${dst}")
  endforeach()
endfunction()

# ---------------------------------------------------------------------------
# vecu_install_fragment(<file.build.in>)
#   Installs a buildfile fragment into share/vecu/<layer>/ so the image layer
#   (vecu-bsp-ext) can include it. @VAR@ placeholders are filled in later,
#   by vecu_add_ifs, with the final values.
# ---------------------------------------------------------------------------
function(vecu_install_fragment file)
  install(FILES "${file}" DESTINATION "${VECU_LAYER_SHARE}")
endfunction()

# ---------------------------------------------------------------------------
# vecu_add_ifs(<name> FRAGMENTS f1.build.in f2.build.in ... [SEARCH dir ...] OUTPUT <file>)
#   Makes a boot image (IFS) with mkifs.
#   1. Each fragment is passed through configure_file (@VAR@ -> value).
#   2. They are concatenated, in order, into one buildfile:
#      the BSP fragment (bootstrap: startup + kernel) must come first.
#   3. mkifs runs with MKIFS_PATH = SEARCH dirs, this layer's build and stage
#      dirs, the lower layers (VECU_STAGE), then the SDP. So a file is taken
#      from the highest layer that has it, and from QNX last.
#   Used from bsp-ext upward. Defined in the sdk so every layer packs images alike.
# ---------------------------------------------------------------------------
function(vecu_add_ifs name)
  cmake_parse_arguments(A "" "OUTPUT" "FRAGMENTS;SEARCH;DEPENDS" ${ARGN})
  if(NOT A_FRAGMENTS OR NOT A_OUTPUT)
    message(FATAL_ERROR "vecu_add_ifs(${name}): FRAGMENTS and OUTPUT are required")
  endif()
  set(gen_dir "${CMAKE_CURRENT_BINARY_DIR}/${name}.d")
  set(buildfile "${CMAKE_CURRENT_BINARY_DIR}/${name}.build")
  set(parts "")
  set(i 0)
  foreach(frag IN LISTS A_FRAGMENTS)
    math(EXPR i "${i}+1")
    get_filename_component(fname "${frag}" NAME)
    string(REGEX REPLACE "\\.in$" "" fname "${fname}")
    set(out "${gen_dir}/${i}-${fname}")
    configure_file("${frag}" "${out}" @ONLY)
    list(APPEND parts "${out}")
  endforeach()
  # Concatenate at configure time (re-runs whenever a fragment changes).
  file(WRITE "${buildfile}" "# Generated by vecu_add_ifs(${name}) from:\n")
  foreach(p IN LISTS parts)
    file(APPEND "${buildfile}" "#   ${p}\n")
  endforeach()
  foreach(p IN LISTS parts)
    file(READ "${p}" content)
    file(APPEND "${buildfile}" "\n# ---- ${p}\n${content}")
  endforeach()

  # This layer's own programs are found where they were built.
  set(search ${A_SEARCH} "${CMAKE_CURRENT_BINARY_DIR}" "${CMAKE_BINARY_DIR}")
  # Lower layers: their staged target tree and boot folder, if they have one.
  foreach(p IN LISTS VECU_LOWER_STAGES)
    foreach(sub "${VECU_TARGET_ARCH}" "${VECU_STAGE_BOOT}")
      if(IS_DIRECTORY "${p}/${sub}")
        list(APPEND search "${p}/${sub}")
      endif()
    endforeach()
  endforeach()
  # QNX itself, last.
  list(APPEND search
      "${VECU_QNX_TARGET}/${VECU_TARGET_ARCH}"
      "${VECU_QNX_TARGET}/${VECU_TARGET_ARCH}/boot/sys")
  list(REMOVE_DUPLICATES search)
  list(JOIN search ":" mkifs_path)

  add_custom_command(
    OUTPUT "${A_OUTPUT}"
    COMMAND ${CMAKE_COMMAND} -E env "MKIFS_PATH=${mkifs_path}"
            "${VECU_MKIFS}" -v "${buildfile}" "${A_OUTPUT}"
    DEPENDS "${buildfile}" ${A_FRAGMENTS} ${A_DEPENDS}
    COMMENT "mkifs: packing ${name} -> ${A_OUTPUT}"
    VERBATIM)
  add_custom_target(${name} ALL DEPENDS "${A_OUTPUT}")
endfunction()

# ---------------------------------------------------------------------------
# vecu_add_partition(<name> BUILDFILE <file> OUTPUT <img> [DEPENDS ...])
#   Makes a QNX6 filesystem image with mkqnx6fsimg (a disk partition).
#   Used from layer 1 upward for "flashing" (system/data/vOS partitions).
# ---------------------------------------------------------------------------
function(vecu_add_partition name)
  cmake_parse_arguments(A "" "BUILDFILE;OUTPUT" "DEPENDS" ${ARGN})
  add_custom_command(
    OUTPUT "${A_OUTPUT}"
    COMMAND "${VECU_MKQNX6FSIMG}" "${A_BUILDFILE}" "${A_OUTPUT}"
    DEPENDS "${A_BUILDFILE}" ${A_DEPENDS}
    COMMENT "mkqnx6fsimg: ${name} -> ${A_OUTPUT}"
    VERBATIM)
  add_custom_target(${name} ALL DEPENDS "${A_OUTPUT}")
endfunction()

# ---------------------------------------------------------------------------
# vecu_export_layer([CONFIG_VARS var ...])
#   Writes stage/lib/cmake/vecu-<layer>/vecu-<layer>Config.cmake so the next
#   layer can find_package() this one. Listed variables (e.g. the BSP's
#   startup name) are recorded so upper layers see the same values.
# ---------------------------------------------------------------------------
function(vecu_export_layer)
  cmake_parse_arguments(A "" "" "CONFIG_VARS;CMAKE_FILES" ${ARGN})
  set(pkg "vecu-${VECU_LAYER}")
  set(dest "lib/cmake/${pkg}")
  set(cfg "${CMAKE_CURRENT_BINARY_DIR}/${pkg}Config.cmake")
  string(TOUPPER "${VECU_LAYER}" up)
  string(REPLACE "-" "_" up "${up}")

  file(WRITE "${cfg}" "# Generated by vecu_export_layer() for layer '${VECU_LAYER}'\n")
  file(APPEND "${cfg}" "get_filename_component(_stage \"\${CMAKE_CURRENT_LIST_DIR}/../../..\" ABSOLUTE)\n")
  file(APPEND "${cfg}" "set(VECU_${up}_STAGE \"\${_stage}\")\n")
  foreach(v IN LISTS A_CONFIG_VARS)
    file(APPEND "${cfg}" "set(${v} \"${${v}}\")\n")
  endforeach()
  foreach(f IN LISTS A_CMAKE_FILES)
    get_filename_component(fn "${f}" NAME)
    file(APPEND "${cfg}" "include(\"\${CMAKE_CURRENT_LIST_DIR}/${fn}\")\n")
  endforeach()
  get_property(exported GLOBAL PROPERTY VECU_EXPORTED_TARGETS)
  if(exported)
    install(EXPORT ${pkg}-targets NAMESPACE vecu:: DESTINATION "${dest}")
    file(APPEND "${cfg}" "include(\"\${CMAKE_CURRENT_LIST_DIR}/${pkg}-targets.cmake\")\n")
  endif()
  install(FILES "${cfg}" ${A_CMAKE_FILES} DESTINATION "${dest}")
endfunction()
