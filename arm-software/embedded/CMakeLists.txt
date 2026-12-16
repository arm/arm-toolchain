#
# Copyright (c) 2022-2025, Arm Limited and affiliates.
#
# Part of the Arm Toolchain project, under the Apache License v2.0 with LLVM Exceptions.
# See https://llvm.org/LICENSE.txt for license information.
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#


# How to use this file
#
# This file is used to build Arm Toolchain for Embedded.
# Recent versions of the following tools are pre-requisites:
# * A toolchain such as gcc & binutils
# * cmake
# * meson
# * ninja
# * python3
# * make and qemu to run tests
#
# Commands to build:
#   mkdir build
#   cd build
#   cmake .. -GNinja -DFETCHCONTENT_QUIET=OFF
#   ninja
#   ninja check-llvm-toolchain
#
# To make it easy to get started, the above command checks out
# the picolibc Git repos automatically.
#
# If the repos are checked out automatically then cmake will fetch the
# latest changes and check them out every time it runs. To disable this
# behaviour run:
#   cmake . -DFETCHCONTENT_FULLY_DISCONNECTED=ON
#
# If you prefer you can check out and patch the repos manually and use those:
#   mkdir repos
#   git -C repos clone https://github.com/picolibc/picolibc.git
#   git -C repos/picolibc am -k $PWD/patches/picolibc/*.patch
#   mkdir build
#   cd build
#   cmake .. -GNinja -DFETCHCONTENT_SOURCE_DIR_PICOLIBC=../repos/picolibc
#   ninja
#   ninja check-llvm-toolchain
#
# To install the toolchain run:
#   cmake . --install-prefix /absolute/path/to/install/directory
#   ninja install-llvm-toolchain
#
#
# This file is designed to be used in a way that will be familiar to
# LLVM developers. Targets like clang and check-all can be built as usual.
# In addition there are targets to build picolibc & runtimes variants.
#
#
# Cross-building from Linux to Windows MinGW is supported.
# Note that a build created this way includes MinGW runtime DLLs which
# come under a different license. See building-from-source.md for
# details.
#
# To enable cross-building with GCC-based Mingw-w64 run:
#   cmake . -DLLVM_TOOLCHAIN_CROSS_BUILD_MINGW=ON -DCMAKE_INSTALL_PREFIX=$(pwd)/install-mingw
#
# To cross-build with LLVM MinGW toolchain, set:
#   -DLLVM_TOOLCHAIN_CROSS_BUILD_LLVM_MINGW=ON
# and specify the target triple
# (x86_64-w64-mingw32 is the default for both MinGW toolchains):
#   -DLLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE=x86_64-w64-mingw32
# or:
#   -DLLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE=aarch64-w64-mingw32
#
# If cross-building, there will be two toolchains built:
# 1. The "build" toolchain. This is used to build the libraries.
# 2. The "host" toolchain. This is the toolchain that will be packaged
#    up into "Arm Toolchain for Embedded".
# For "native" builds the "build" toolchain is also used as the "host"
# toolchain.
#
# The terminology can be pretty confusing when you've got
# toolchains building toolchains. There's a good explanation at
# https://docs.conan.io/en/latest/systems_cross_building/cross_building.html
#
# To build the "build" toolchain we add the llvm source as a
# subdirectory. This means you can build all its targets such
# as check-llvm directly.
# If cross-building, a "host" toolchain is built. It is built as a
# separate project.
#
# When libraries are built, they are always copied into the "build"
# toolchain. The primary reason for this is to minimise the number of
# if/else statements in the CMake code, but it has the nice side-effect
# that a cross-build is almost a superset of a native build.
# It is only at install time that one of either the "build" or "host"
# toolchain is copied to the install location.
# This makes it easy to switch back and forth between native and cross
# builds with:
#   cmake . -DLLVM_TOOLCHAIN_CROSS_BUILD_MINGW=<ON or OFF> --install-prefix=...
#
#
# When building the toolchain repeatedly, the most time-consuming part
# can be building the libraries since each one is configured separately.
# To work around this, the variants that get built can be limited using
# the LLVM_TOOLCHAIN_LIBRARY_VARIANTS option e.g.:
#   cmake . '-DLLVM_TOOLCHAIN_LIBRARY_VARIANTS=aarch64;armv6m_soft_nofp_size'


# CONFIGURE_HANDLED_BY_BUILD was introduced in CMake 3.20 and it
# greatly speeds up incremental builds.
cmake_minimum_required(VERSION 3.20)

option(
    LLVM_TOOLCHAIN_CROSS_BUILD_MINGW
    "Cross-build for Windows. Using this option implies that you accept the MinGW runtime licenses."
)
option(
    LLVM_TOOLCHAIN_CROSS_BUILD_LLVM_MINGW
    "Use LLVM MinGW instead of the GCC-based toolchain when cross-building for Windows."
)
if(LLVM_TOOLCHAIN_CROSS_BUILD_LLVM_MINGW AND NOT LLVM_TOOLCHAIN_CROSS_BUILD_MINGW)
    set(LLVM_TOOLCHAIN_CROSS_BUILD_MINGW ON CACHE BOOL "" FORCE)
endif()

set(LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE
    "x86_64-w64-mingw32" CACHE STRING
    "MinGW target triple to use when cross-building Windows packages."
)
set_property(CACHE LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE
    PROPERTY STRINGS x86_64-w64-mingw32 aarch64-w64-mingw32)

option(
    PREBUILT_TARGET_LIBRARIES
    "Target libraries are prebuilt so no need to build them"
)
set(TARGET_LIBRARIES_DIR
    "lib/clang-runtimes" CACHE STRING
    "Directory containing the target libraries."
)
set(LLVM_TOOLCHAIN_MULTILIB_JSON
    "${CMAKE_CURRENT_SOURCE_DIR}/arm-multilib/json/multilib.json" CACHE STRING
    "JSON file defining the multilib."
)
set(LLVM_TOOLCHAIN_LIBRARY_VARIANTS
    "all" CACHE STRING
    "Build only the specified library variants, or \"all\"."
)
option(
    LIBS_DEPEND_ON_TOOLS
    "Automatically ensure tools like clang are up to date before building libraries.
    Set this to OFF if you're working on the libraries and want to avoid rebuilding
    the tools every time you update llvm-project."
    ON
)
option(
    LIBS_USE_COMPILER_LAUNCHER
    "Pass CMAKE_C_COMPILER_LAUNCHER and CMAKE_CXX_COMPILER_LAUNCHER
    down to the library builds, so that programs such as ccache can
    be used to speed up repeated builds. This is not done by default,
    as it can also make the inital build slower due to the cold cache."
)
option(
    ENABLE_PARALLEL_LIB_CONFIG
    "Run the library variant configuration steps in parallel."
    ON
)
option(
    ENABLE_PARALLEL_LIB_BUILD
    "Run the library variant build steps in parallel."
    OFF
)
set(PARALLEL_LIB_BUILD_LEVELS
    "1" CACHE STRING
    "If ENABLE_PARALLEL_LIB_BUILD is ON, this number of processes will be assigned to each variant built."
)
option(
    ENABLE_QEMU_TESTING
    "Enable tests that use QEMU. This option is ON by default."
    ON
)
option(
    ENABLE_FVP_TESTING
    "Enable tests that use FVPs. This option is OFF by default."
)
set(
    FVP_INSTALL_DIR
    "${CMAKE_CURRENT_SOURCE_DIR}/fvp/install" CACHE STRING
    "The directory in which the FVP models are installed. These are not
    included in this repository, but can be downloaded by the script
    fvp/get_fvps.sh"
)
set(FVP_CONFIG_DIR "${CMAKE_CURRENT_SOURCE_DIR}/fvp/config")

# Expected potential libc names, used for options and cache variables.
set(libc_names picolibc newlib newlib-nano llvmlibc)
option(LLVM_TOOLCHAIN_ENABLE_LLVMLIBC "Enable building LLVM libc runtime" ON)
option(LLVM_TOOLCHAIN_ENABLE_NEWLIB "Enable building newlib runtime" OFF)
option(LLVM_TOOLCHAIN_ENABLE_NEWLIB_NANO "Enable building newlib-nano runtime" OFF)
option(LLVM_TOOLCHAIN_ENABLE_PICOLIBC "Enable building picolibc runtime" OFF)
set(LLVM_TOOLCHAIN_CLANG_RUNTIMES_LIBC
    "" CACHE STRING
    "When building multible libc options, select which libc to install to
    clang-runtimes. Any additional enabled libraries will go into
    subdirectories. When building a single libc, that will always be
    selected by default."
)
set_property(CACHE LLVM_TOOLCHAIN_CLANG_RUNTIMES_LIBC
    PROPERTY STRINGS "${libc_names}")

if(ENABLE_PARALLEL_LIB_CONFIG
    AND LLVM_TOOLCHAIN_ENABLE_LLVMLIBC
    AND CMAKE_VERSION VERSION_LESS 4.3.0)
    message(FATAL_ERROR
        "Parallel configuration of LLVM libc requires CMake 4.3.0 or later. "
        "Older CMake versions can run out of memory during configuration. "
        "Upgrade CMake or disable parallel configuration with "
        "-DENABLE_PARALLEL_LIB_CONFIG=OFF.")
endif()

option(
    SHORT_BUILD_PATHS
    "Shorten the lengths of internal build paths, which may help with OS path
    length limits. This replaces the variant suffixes in build directories with
    index numbers, which is shorter but less descriptive."
    OFF
)

option(
    ENABLE_MULTILIB_HEADER_OPTIMISATION "Enable multilib header optimisation phase"
    ON
)

option(LLVM_TOOLCHAIN_LIBRARY_OVERLAY_INSTALL
    "Make cpack build an overlay package that can be unpacked over the main toolchain to install a secondary set of libraries based on newlib or llvm-libc."
    OFF)

set(enabled_libcs "")
if(LLVM_TOOLCHAIN_ENABLE_LLVMLIBC)
    list(APPEND enabled_libcs llvmlibc)
endif()
if(LLVM_TOOLCHAIN_ENABLE_PICOLIBC)
    list(APPEND enabled_libcs picolibc)
endif()
if(LLVM_TOOLCHAIN_ENABLE_NEWLIB)
    list(APPEND enabled_libcs newlib)
endif()
if(LLVM_TOOLCHAIN_ENABLE_NEWLIB_NANO)
    list(APPEND enabled_libcs newlib-nano)
endif()

list(LENGTH enabled_libcs enabled_libc_count)
if(enabled_libc_count EQUAL 0)
    message(WARNING
        "No C libraries are enabled. Only the compiler will be built. "
        "Set LLVM_TOOLCHAIN_ENABLE_PICOLIBC, LLVM_TOOLCHAIN_ENABLE_NEWLIB, "
        "LLVM_TOOLCHAIN_ENABLE_NEWLIB_NANO, "
        "or LLVM_TOOLCHAIN_ENABLE_LLVMLIBC to ON to build runtimes.")
elseif(enabled_libc_count EQUAL 1)
    list(GET enabled_libcs 0 only_enabled_libc)
endif()

if(LLVM_TOOLCHAIN_LIBRARY_OVERLAY_INSTALL)
    if (NOT enabled_libc_count EQUAL 1)
        message(FATAL_ERROR
            "Overlay builds require exactly one enabled C library. "
            "Enable a single LLVM_TOOLCHAIN_ENABLE_* option when using overlays.")
    elseif(LLVM_TOOLCHAIN_CLANG_RUNTIMES_LIBC)
        message(FATAL_ERROR
            "Overlay builds cannot install to clang-runtimes root.")
    endif()
elseif(enabled_libc_count EQUAL 1)
    if(NOT LLVM_TOOLCHAIN_CLANG_RUNTIMES_LIBC)
        set(LLVM_TOOLCHAIN_CLANG_RUNTIMES_LIBC ${only_enabled_libc} CACHE STRING "" FORCE)
    elseif(NOT LLVM_TOOLCHAIN_CLANG_RUNTIMES_LIBC IN_LIST enabled_libcs)
        message(FATAL_ERROR
            "Cannot install ${LLVM_TOOLCHAIN_CLANG_RUNTIMES_LIBC} to "
            "clang-runtimes as it is not enabled. Change cache variable "
            "LLVM_TOOLCHAIN_CLANG_RUNTIMES_LIBC to an enabled libc.")
    endif()
elseif(enabled_libc_count GREATER 1 AND NOT LLVM_TOOLCHAIN_CLANG_RUNTIMES_LIBC)
    message(WARNING
        "LLVM_TOOLCHAIN_CLANG_RUNTIMES_LIBC unset: no libc will be "
        "installed to the root clang-runtimes.")
endif()

set(BUG_REPORT_URL "https://github.com/arm/arm-toolchain/issues" CACHE STRING "")
set(LLVM_DISTRIBUTION_COMPONENTS
    clang-resource-headers
    clang
    clangd
    clang-check
    clang-format
    clang-scan-deps
    dsymutil
    elf2bin
    lld
    llvm-ar
    llvm-config
    llvm-cov
    llvm-cxxfilt
    llvm-dwarfdump
    llvm-mc
    llvm-mca
    llvm-nm
    llvm-objcopy
    llvm-objdump
    llvm-profdata
    llvm-ranlib
    llvm-readelf
    llvm-readobj
    llvm-size
    llvm-strings
    llvm-strip
    llvm-symbolizer
    LTO
    CACHE STRING ""
)
set(LLVM_TOOLCHAIN_DISTRIBUTION_COMPONENTS
    llvm-toolchain-config-files
    llvm-toolchain-docs
    llvm-toolchain-libs
    llvm-toolchain-samples
    llvm-toolchain-third-party-licenses
    CACHE STRING "Components defined by this CMakeLists that should be
installed by the install-llvm-toolchain target"
)
set(LLVM_ENABLE_PROJECTS clang;clang-tools-extra;lld CACHE STRING "")
set(LLVM_TARGETS_TO_BUILD AArch64;ARM CACHE STRING "")
set(LLVM_DEFAULT_TARGET_TRIPLE aarch64-unknown-linux-gnu CACHE STRING "")
set(LLVM_APPEND_VC_REV OFF CACHE BOOL "")
set(LLVM_ENABLE_TERMINFO OFF CACHE BOOL "")
set(LLVM_ENABLE_ZSTD OFF CACHE BOOL "")
set(LLVM_ENABLE_LIBXML2 OFF CACHE BOOL "")
set(CLANG_DEFAULT_LINKER lld CACHE STRING "")
set(CLANG_ENABLE_CIR OFF CACHE BOOL "")

# Default to a release build
# (CMAKE_BUILD_TYPE is a special CMake variable so if you want to set
# it then you have to FORCE it).
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release CACHE BOOL "" FORCE)
endif()

set(CMAKE_OSX_ARCHITECTURES arm64 CACHE STRING "")

find_package(Python3 REQUIRED COMPONENTS Interpreter)

if(NOT CMAKE_C_COMPILER_LAUNCHER AND NOT CMAKE_CXX_COMPILER_LAUNCHER)
    # If ccache is available then use it by default.
    find_program(CCACHE_EXECUTABLE ccache)
    if(CCACHE_EXECUTABLE)
        set(CMAKE_C_COMPILER_LAUNCHER "${CCACHE_EXECUTABLE}" CACHE FILEPATH "" FORCE)
        set(CMAKE_CXX_COMPILER_LAUNCHER "${CCACHE_EXECUTABLE}" CACHE FILEPATH "" FORCE)
    endif()
endif()

# If lld is available then use it by default.
find_program(LLD_EXECUTABLE lld)
if(LLD_EXECUTABLE)
    set(LLVM_USE_LINKER lld CACHE STRING "")
endif()

# A lot of files get installed which makes the install messages too
# noisy to be useful so default to disabling them.
set(CMAKE_INSTALL_MESSAGE NEVER CACHE STRING "")

include(ExternalProject)
include(FetchContent)
include(ProcessorCount)

# Check out and patch picolibc or newlib if required.
#
# If you'd rather check out and patch manually then run cmake with
# -DFETCHCONTENT_SOURCE_DIR_PICOLIBC=/path/to/picolibc
# -DFETCHCONTENT_SOURCE_DIR_NEWLIB=/path/to/newlib
#
# By default check out will be silent but this can be changed by running
# cmake with -DFETCHCONTENT_QUIET=OFF
#
# If you want to stop cmake updating the repos then run
# cmake . -DFETCHCONTENT_FULLY_DISCONNECTED=ON
if(LLVM_TOOLCHAIN_ENABLE_PICOLIBC)
    include(${CMAKE_CURRENT_SOURCE_DIR}/cmake/fetch_picolibc.cmake)
endif()
if(LLVM_TOOLCHAIN_ENABLE_NEWLIB OR LLVM_TOOLCHAIN_ENABLE_NEWLIB_NANO)
    include(${CMAKE_CURRENT_SOURCE_DIR}/cmake/fetch_newlib.cmake)
endif()

##################################################################################################
# We set all project properties later, this call is just to enable the
# CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT check
project(ArmToolchainForEmbedded)
# We generally want to install to a local directory to see what the
# output will look like rather than install into the system, so change
# the default accordingly.
# See https://cmake.org/cmake/help/latest/variable/CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT.html
# Note that THIS CODE ONLY WORKS AFTER THE FIRST CALL TO PROJECT so it
# can't be moved after the add_subdirectory(<llvm>) command below as it will be too late -
# the llvm project will set it to the default system install directory.
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
    set(CMAKE_INSTALL_PREFIX
        "${CMAKE_BINARY_DIR}/install"
        CACHE PATH "" FORCE
    )
endif()
##################################################################################################

install(
    FILES
    ${CMAKE_CURRENT_SOURCE_DIR}/Omax.cfg
    ${CMAKE_CURRENT_SOURCE_DIR}/OmaxLTO.cfg
    ${CMAKE_CURRENT_SOURCE_DIR}/Osize.cfg
    DESTINATION bin
    COMPONENT llvm-toolchain-config-files
)

set(llvmproject_src_dir ${CMAKE_CURRENT_SOURCE_DIR}/../..)
if(LLVM_TOOLCHAIN_ENABLE_LLVMLIBC)
    install(
        FILES
        ${CMAKE_CURRENT_SOURCE_DIR}/ATfE-SBOM-llvmlibc.spdx.json
        DESTINATION .
        COMPONENT llvm-toolchain-libs
    )
endif()
if(LLVM_TOOLCHAIN_ENABLE_NEWLIB OR LLVM_TOOLCHAIN_ENABLE_NEWLIB_NANO)
    install(
        FILES
        ${CMAKE_CURRENT_SOURCE_DIR}/ATfE-SBOM-newlib.spdx.json
        DESTINATION .
        COMPONENT llvm-toolchain-libs
    )
    install(
        DIRECTORY
        ${CMAKE_CURRENT_SOURCE_DIR}/newlib-samples/
        DESTINATION samples
        COMPONENT llvm-toolchain-libs
    )
endif()
if(LLVM_TOOLCHAIN_ENABLE_PICOLIBC)
    install(
        FILES
        ${CMAKE_CURRENT_SOURCE_DIR}/ATfE-SBOM-picolibc.spdx.json
        DESTINATION .
        COMPONENT llvm-toolchain-libs
    )
endif()

# Include elf2bin
set(LLVM_EXTERNAL_PROJECTS elf2bin)
set(LLVM_EXTERNAL_ELF2BIN_SOURCE_DIR ${CMAKE_CURRENT_SOURCE_DIR}/../shared/elf2bin)

set(clang_lit_xfails_path "${CMAKE_CURRENT_BINARY_DIR}/clang_lit_xfails.txt")
set(CLANG_TEST_EXTRA_ARGS "@${clang_lit_xfails_path}")

# Generate a toolchain ID.
# Product code 'E' for Embedded.
# This must be done before the llvm directory is included.
set(LLVM_TOOLCHAIN_PROJECT_CODE "E")
include(${CMAKE_CURRENT_SOURCE_DIR}/../shared/cmake/generate_toolchain_id.cmake)

add_subdirectory(
    ${llvmproject_src_dir}/llvm llvm
)

add_dependencies(check-all check-elf2bin)

# Update the xfail/xfail-not list before running the tests.
add_custom_target(
    clang-xfail-lit-args
    COMMAND ${Python3_EXECUTABLE}
        ${CMAKE_CURRENT_SOURCE_DIR}/arm-runtimes/test-support/xfails.py
        --project clang
        --clang ${LLVM_BINARY_DIR}/bin/clang
        --output-args ${clang_lit_xfails_path}
    DEPENDS
        clang
)
add_dependencies(check-clang clang-xfail-lit-args)
add_dependencies(check-all clang-xfail-lit-args)

get_directory_property(LLVM_VERSION_MAJOR DIRECTORY ${llvmproject_src_dir}/llvm DEFINITION LLVM_VERSION_MAJOR)
get_directory_property(LLVM_VERSION_MINOR DIRECTORY ${llvmproject_src_dir}/llvm DEFINITION LLVM_VERSION_MINOR)
get_directory_property(LLVM_VERSION_PATCH DIRECTORY ${llvmproject_src_dir}/llvm DEFINITION LLVM_VERSION_PATCH)

project(
    ArmToolchainForEmbedded
    VERSION ${LLVM_VERSION_MAJOR}.${LLVM_VERSION_MINOR}.${LLVM_VERSION_PATCH}
    DESCRIPTION "Arm Toolchain for Embedded"
    HOMEPAGE_URL "https://github.com/arm/arm-toolchain"
)

# Set package name for shorter archive file name
set(SHORT_PACKAGE_NAME "ATfE")

# Set directory name containing CFI ignore file
set(TARGET_CFI_DIR
    "lib/clang/${LLVM_VERSION_MAJOR}/share" CACHE STRING
    "Directory containing the CFI ignore file."
)

# Set package name and version.
if(DEFINED LLVM_TOOLCHAIN_PACKAGE_NAME)
    set(PACKAGE_NAME ${LLVM_TOOLCHAIN_PACKAGE_NAME})
else()
    set(PACKAGE_NAME ${SHORT_PACKAGE_NAME})
endif()
set(CPACK_PACKAGE_NAME ${PACKAGE_NAME})
set(PACKAGE_VERSION "${LLVM_VERSION_MAJOR}.${LLVM_VERSION_MINOR}.${LLVM_VERSION_PATCH}")
if(DEFINED LLVM_TOOLCHAIN_VERSION_SUFFIX)
    set(PACKAGE_VERSION "${PACKAGE_VERSION}-${LLVM_TOOLCHAIN_VERSION_SUFFIX}")
endif()

# Restrict which LLVM components are installed.
if(LLVM_TOOLCHAIN_LIBRARY_OVERLAY_INSTALL)
    set(CPACK_COMPONENTS_ALL
        llvm-toolchain-libs
        llvm-toolchain-third-party-licenses)
elseif(LLVM_TOOLCHAIN_CROSS_BUILD_MINGW)
    set(CPACK_COMPONENTS_ALL ${LLVM_TOOLCHAIN_DISTRIBUTION_COMPONENTS} llvm-toolchain-mingw)
else()
    set(CPACK_COMPONENTS_ALL ${LLVM_TOOLCHAIN_DISTRIBUTION_COMPONENTS} ${LLVM_DISTRIBUTION_COMPONENTS})
endif()
list(REMOVE_DUPLICATES CPACK_COMPONENTS_ALL)
# Enable limiting the installed components in TGZ and ZIP packages.
set(CPACK_ARCHIVE_COMPONENT_INSTALL TRUE)
# Don't create a separate archive for each component.
set(CPACK_COMPONENTS_GROUPING ALL_COMPONENTS_IN_ONE)
# When extracting the files put them in an ArmCompiler-.../ directory.
# Exception: the overlay packages do not do this, because they have
# to be able to unpack over the top of an existing installation on all
# platforms, and each platform has a different top-level directory name.
if(LLVM_TOOLCHAIN_LIBRARY_OVERLAY_INSTALL)
    set(CPACK_COMPONENT_INCLUDE_TOPLEVEL_DIRECTORY FALSE)
else()
    set(CPACK_COMPONENT_INCLUDE_TOPLEVEL_DIRECTORY TRUE)
endif()
# Compress package in parallel.
set(CPACK_THREADS 0 CACHE STRING "")

# set processor_name
if(LLVM_TOOLCHAIN_CROSS_BUILD_MINGW)
    if(LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE MATCHES "^x86_64-")
        set(processor_name "x86_64")
        set(LLVM_TOOLCHAIN_MINGW_CMAKE_SYSTEM_PROCESSOR "x86_64")
    elseif(LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE MATCHES "^aarch64-")
        set(processor_name "Arm64")
        set(LLVM_TOOLCHAIN_MINGW_CMAKE_SYSTEM_PROCESSOR "aarch64")
    else()
        message(FATAL_ERROR
            "Unsupported LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE "
            "'${LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE}'. Supported values are "
            "x86_64-w64-mingw32 and aarch64-w64-mingw32.")
    endif()
elseif(${CMAKE_SYSTEM_NAME} MATCHES "Darwin")
    string(TOLOWER ${CMAKE_SYSTEM_PROCESSOR} processor_name)
    # If we're compiling on OSX we need to understand what targets we're
    #  building for.
    string(FIND "${CMAKE_OSX_ARCHITECTURES}" "x86_64" x86_result)
    string(FIND "${CMAKE_OSX_ARCHITECTURES}" "arm64" arm64_result)

    if((NOT ${x86_result} EQUAL -1) AND (NOT ${arm64_result} EQUAL -1))
        set(processor_name "universal")
    elseif(NOT ${x86_result} EQUAL -1)
        set(processor_name "x86_64")
    elseif(NOT ${arm64_result} EQUAL -1)
        set(processor_name "arm64")
    # CMAKE_OSX_ARCHITECTURES wasn't set or malformed
    # if it was malformed, we'll catch that later in the process
    # otherwise processor_name is already the system processor name
    endif()
else()
    string(TOLOWER ${CMAKE_SYSTEM_PROCESSOR} processor_name)
    string(REGEX MATCH "amd64|x64|x86" x86_match ${processor_name})
    if(x86_match)
        set(processor_name "x86_64")
    else()
        set(processor_name "AArch64")
    endif()
endif()

if(LLVM_TOOLCHAIN_CROSS_BUILD_MINGW)
    set(CPACK_SYSTEM_NAME "Windows-${processor_name}")
else()
    # If a specific system name is supplied, use that instead.
    if (PACKAGE_SYSTEM_NAME)
        set(CPACK_SYSTEM_NAME "${PACKAGE_SYSTEM_NAME}-${processor_name}")
    else()
        set(CPACK_SYSTEM_NAME "${CMAKE_SYSTEM_NAME}-${processor_name}")
    endif()
endif()

set(CPACK_PACKAGE_VERSION ${PACKAGE_VERSION})

if(LLVM_TOOLCHAIN_LIBRARY_OVERLAY_INSTALL)
    set(PACKAGE_FILE_NAME ${PACKAGE_NAME}-${only_enabled_libc}-overlay-${PACKAGE_VERSION})
else()
    set(PACKAGE_FILE_NAME ${PACKAGE_NAME}-${PACKAGE_VERSION}-${CPACK_SYSTEM_NAME})
endif()
set(CPACK_PACKAGE_FILE_NAME ${PACKAGE_FILE_NAME})

# Including CPack again after llvm CMakeLists.txt included it
# resets CPACK_PACKAGE_VERSION to the default MAJOR.MINOR.PATCH format.
include(CPack)

# Ensure LLVM tool symlinks are installed.
list(APPEND CMAKE_MODULE_PATH ${llvmproject_src_dir}/llvm/cmake/modules)
llvm_install_symlink(LLVM llvm-ranlib llvm-ar ALWAYS_GENERATE)
llvm_install_symlink(LLVM llvm-readelf llvm-readobj ALWAYS_GENERATE)
llvm_install_symlink(LLVM llvm-strip llvm-objcopy ALWAYS_GENERATE)

# Generate VERSION.txt
# Use add_custom_target instead of add_custom_command so that the target
# is always considered out-of-date, ensuring that VERSION.txt will be
# updated when the git revision changes.
add_custom_target(
    version_txt
    COMMAND
    "${CMAKE_COMMAND}"
    -DArmToolchainForEmbedded_VERSION=${ArmToolchainForEmbedded_VERSION}
    -DArmToolchainForEmbedded_SOURCE_DIR=${CMAKE_CURRENT_SOURCE_DIR}
    -Dllvmproject_src_dir=${llvmproject_src_dir}
    # at most one of picolibc and newlib options is needed, but easiest to
    # specify both definitions
    -Dpicolibc_SOURCE_DIR=${picolibc_SOURCE_DIR}
    -Dpicolibc_URL=${picolibc_URL}
    -Dnewlib_SOURCE_DIR=${newlib_SOURCE_DIR}
    -Dnewlib_URL=${newlib_URL}
    "-DLLVM_TOOLCHAIN_ENABLED_LIBCS=\"${enabled_libcs}\""
    -P ${CMAKE_CURRENT_SOURCE_DIR}/cmake/generate_version_txt.cmake
    BYPRODUCTS ${CMAKE_CURRENT_BINARY_DIR}/VERSION.txt
)
if(LLVM_TOOLCHAIN_LIBRARY_OVERLAY_INSTALL)
    install(
        FILES "${CMAKE_CURRENT_BINARY_DIR}/VERSION.txt"
        DESTINATION .
        RENAME VERSION_${only_enabled_libc}.txt
        COMPONENT llvm-toolchain-third-party-licenses
    )
else()
    install(
        FILES "${CMAKE_CURRENT_BINARY_DIR}/VERSION.txt"
        DESTINATION .
        COMPONENT llvm-toolchain-third-party-licenses
    )
endif()


# Groups all the targets that comprise the toolchain.
add_custom_target(llvm-toolchain ALL)

# Groups all the runtime targets
add_custom_target(llvm-toolchain-runtimes)

if(NOT LLVM_TOOLCHAIN_CROSS_BUILD_MINGW)
    add_dependencies(
        llvm-toolchain
        ${LLVM_DISTRIBUTION_COMPONENTS}
    )
endif()

add_dependencies(
    llvm-toolchain
    llvm-toolchain-runtimes
    version_txt
)

# Set LLVM_DEFAULT_EXTERNAL_LIT to the directory of clang
# which was build in previous step. This path is not exported
# by add_subdirectory of llvm project
set(LLVM_DEFAULT_EXTERNAL_LIT "${LLVM_BINARY_DIR}/bin/llvm-lit")

add_custom_target(check-llvm-toolchain-runtimes)
add_custom_target(check-libc)
add_custom_target(check-compiler-rt)
add_custom_target(check-cxx)
add_custom_target(check-cxxabi)
add_custom_target(check-unwind)

if(NOT PREBUILT_TARGET_LIBRARIES)
    if(LIBS_DEPEND_ON_TOOLS)
        set(lib_tool_dependencies
            clang
            lld
            llvm-ar
            llvm-config
            llvm-nm
            llvm-ranlib
            llvm-strip
        )
    endif()


    add_dependencies(
        check-llvm-toolchain-runtimes
        check-libc
        check-compiler-rt
        check-cxx
        check-cxxabi
        check-unwind
    )

    if(LIBS_USE_COMPILER_LAUNCHER)
        if(CMAKE_C_COMPILER_LAUNCHER)
            list(APPEND compiler_launcher_cmake_args "-DCMAKE_C_COMPILER_LAUNCHER=${CMAKE_C_COMPILER_LAUNCHER}")
        endif()
        if(CMAKE_CXX_COMPILER_LAUNCHER)
            list(APPEND compiler_launcher_cmake_args "-DCMAKE_CXX_COMPILER_LAUNCHER=${CMAKE_CXX_COMPILER_LAUNCHER}")
        endif()
    endif()

    # ENABLE_VARIANTS expects a semi-colon separated list.
    # To prevent CMake expanding it automatically while passing it
    # down, switch to comma separated. Enabling the ExternalProject
    # LIST_SEPARATOR option will handle switching it back.
    string(REPLACE ";" "," ENABLE_VARIANTS_PASSTHROUGH "${LLVM_TOOLCHAIN_LIBRARY_VARIANTS}")

    # Read the json to generate variant specific target names for convenience.
    file(READ ${LLVM_TOOLCHAIN_MULTILIB_JSON} multilib_json_str)
    string(JSON multilib_defs GET ${multilib_json_str} "libs")
    string(JSON lib_count LENGTH ${multilib_defs})
    math(EXPR lib_count_dec "${lib_count} - 1")
    foreach(lib_idx RANGE ${lib_count_dec})
        string(JSON lib_def GET ${multilib_defs} ${lib_idx})
        string(JSON enabled_variant_name GET ${lib_def} "variant")
        list(APPEND enabled_variant_names ${enabled_variant_name})
        add_custom_target(check-libc-${enabled_variant_name})
        add_custom_target(check-compiler-rt-${enabled_variant_name})
        add_custom_target(check-cxx-${enabled_variant_name})
        add_custom_target(check-cxxabi-${enabled_variant_name})
        add_custom_target(check-unwind-${enabled_variant_name})
    endforeach()

    foreach(libc_name IN LISTS libc_names)
        string(TOUPPER "${libc_name}" libc_variable_name)
        string(REPLACE "-" "_" libc_variable_name "${libc_variable_name}")
        if(NOT LLVM_TOOLCHAIN_ENABLE_${libc_variable_name})
            continue()
        endif()

        set(multilib_project multilib-${libc_name})
        # Use a per-libc prefix to avoid subproject build dir conflicts.
        set(multilib_prefix ${CMAKE_BINARY_DIR}/${multilib_project}-builds/)
        set(libc_install_dir ${CMAKE_CURRENT_BINARY_DIR}/llvm/${TARGET_LIBRARIES_DIR})
        set(libc_cfg_dir "<CFGDIR>/../lib/clang-runtimes")
        # Only one libc can go in the clang-runtimes root, any others built
        # should be installed to subdirectories.
        if(LLVM_TOOLCHAIN_LIBRARY_OVERLAY_INSTALL OR NOT libc_name STREQUAL LLVM_TOOLCHAIN_CLANG_RUNTIMES_LIBC)
            string(APPEND libc_install_dir "/${libc_name}")
            string(APPEND libc_cfg_dir "/${libc_name}")
        endif()
        # Generate a cfg file for the libc
        set(libc_cfg_path ${CMAKE_CURRENT_BINARY_DIR}/${libc_name}.cfg)
        set(libc_cfg_text "# ${libc_name} config for ATfE\n--sysroot ${libc_cfg_dir}\n")
        file(WRITE ${libc_cfg_path} ${libc_cfg_text})
        install(
            FILES ${libc_cfg_path}
            DESTINATION bin
            COMPONENT llvm-toolchain-libs
        )

        ExternalProject_Add(
            ${multilib_project}
            SOURCE_DIR ${CMAKE_CURRENT_SOURCE_DIR}/arm-multilib
            STAMP_DIR ${multilib_prefix}/multilib/stamp
            BINARY_DIR ${multilib_prefix}/multilib/build
            DOWNLOAD_DIR ${multilib_prefix}/multilib/dl
            TMP_DIR ${multilib_prefix}/multilib/tmp
            INSTALL_DIR ${libc_install_dir}
            DEPENDS ${lib_tool_dependencies}
            CMAKE_ARGS
            ${compiler_launcher_cmake_args}
            -DC_LIBRARY=${libc_name}
            -DLLVM_BINARY_DIR=${CMAKE_CURRENT_BINARY_DIR}/llvm
            -DMULTILIB_JSON=${LLVM_TOOLCHAIN_MULTILIB_JSON}
            -DENABLE_VARIANTS=${ENABLE_VARIANTS_PASSTHROUGH}
            -DENABLE_MULTILIB_HEADER_OPTIMISATION=${ENABLE_MULTILIB_HEADER_OPTIMISATION}
            -DENABLE_PARALLEL_LIB_CONFIG=${ENABLE_PARALLEL_LIB_CONFIG}
            -DENABLE_PARALLEL_LIB_BUILD=${ENABLE_PARALLEL_LIB_BUILD}
            -DPARALLEL_LIB_BUILD_LEVELS=${PARALLEL_LIB_BUILD_LEVELS}
            -DFVP_INSTALL_DIR=${FVP_INSTALL_DIR}
            -DENABLE_QEMU_TESTING=${ENABLE_QEMU_TESTING}
            -DENABLE_FVP_TESTING=${ENABLE_FVP_TESTING}
            -DFVP_CONFIG_DIR=${CMAKE_CURRENT_SOURCE_DIR}/fvp/config
            -DFETCHCONTENT_SOURCE_DIR_PICOLIBC=${FETCHCONTENT_SOURCE_DIR_PICOLIBC}
            -DFETCHCONTENT_SOURCE_DIR_NEWLIB=${FETCHCONTENT_SOURCE_DIR_NEWLIB}
            -DCMAKE_INSTALL_PREFIX=<INSTALL_DIR>
            -DPROJECT_PREFIX=${multilib_prefix}
            -DNUMERICAL_BUILD_NAMES=${SHORT_BUILD_PATHS}
            USES_TERMINAL_CONFIGURE TRUE
            USES_TERMINAL_BUILD TRUE
            LIST_SEPARATOR ,
            CONFIGURE_HANDLED_BY_BUILD TRUE
            TEST_EXCLUDE_FROM_MAIN TRUE
            STEP_TARGETS build install
        )

        add_dependencies(
            llvm-toolchain-runtimes
            ${multilib_project}-install
        )

        add_custom_target(check-${multilib_project})
        set(multilib_check_targets check-${libc_name} check-compiler-rt check-cxx check-cxxabi check-unwind)
        foreach(check_target IN LISTS multilib_check_targets)
            ExternalProject_Add_Step(
                ${multilib_project}
                ${check_target}
                COMMAND "${CMAKE_COMMAND}" --build <BINARY_DIR> --target ${check_target}
                USES_TERMINAL TRUE
                EXCLUDE_FROM_MAIN TRUE
                ALWAYS TRUE
            )
            ExternalProject_Add_StepTargets(${multilib_project} ${check_target})
            ExternalProject_Add_StepDependencies(
                ${multilib_project}
                ${check_target}
                ${multilib_project}-install
            )
            add_dependencies(check-${multilib_project} ${multilib_project}-${check_target})
        endforeach()
        add_dependencies(check-libc ${multilib_project}-check-${libc_name})
        add_dependencies(check-compiler-rt ${multilib_project}-check-compiler-rt)
        add_dependencies(check-cxx ${multilib_project}-check-cxx)
        add_dependencies(check-cxxabi ${multilib_project}-check-cxxabi)
        add_dependencies(check-unwind ${multilib_project}-check-unwind)

        foreach(enabled_variant_name IN LISTS enabled_variant_names)
            foreach(check_target IN LISTS multilib_check_targets)
                set(variant_target ${check_target}-${enabled_variant_name})
                ExternalProject_Add_Step(
                    ${multilib_project}
                    ${variant_target}
                    COMMAND "${CMAKE_COMMAND}" --build <BINARY_DIR> --target ${variant_target}
                    USES_TERMINAL TRUE
                    EXCLUDE_FROM_MAIN TRUE
                    ALWAYS TRUE
                )
                ExternalProject_Add_StepTargets(${multilib_project} ${variant_target})
                ExternalProject_Add_StepDependencies(
                    ${multilib_project}
                    ${variant_target}
                    ${multilib_project}-install
                )
            endforeach()
            add_dependencies(check-libc-${enabled_variant_name} ${multilib_project}-check-${libc_name}-${enabled_variant_name})
            add_dependencies(check-compiler-rt-${enabled_variant_name} ${multilib_project}-check-compiler-rt-${enabled_variant_name})
            add_dependencies(check-cxx-${enabled_variant_name} ${multilib_project}-check-cxx-${enabled_variant_name})
            add_dependencies(check-cxxabi-${enabled_variant_name} ${multilib_project}-check-cxxabi-${enabled_variant_name})
            add_dependencies(check-unwind-${enabled_variant_name} ${multilib_project}-check-unwind-${enabled_variant_name})
        endforeach()
    endforeach()
endif()

FILE(WRITE "${CMAKE_BINARY_DIR}/llvm/${TARGET_CFI_DIR}/cfi_ignorelist.txt" "")
install(
    FILES
    ${CMAKE_BINARY_DIR}/llvm/${TARGET_CFI_DIR}/cfi_ignorelist.txt
    DESTINATION ${TARGET_CFI_DIR}
    COMPONENT llvm-toolchain-libs
)
if(LLVM_TOOLCHAIN_ENABLE_LLVMLIBC
    OR LLVM_TOOLCHAIN_ENABLE_NEWLIB
    OR LLVM_TOOLCHAIN_ENABLE_NEWLIB_NANO
    OR LLVM_TOOLCHAIN_ENABLE_PICOLIBC)
    install(
        DIRECTORY ${LLVM_BINARY_DIR}/${TARGET_LIBRARIES_DIR}/.
        DESTINATION ${TARGET_LIBRARIES_DIR}
        COMPONENT llvm-toolchain-libs
    )
endif()
install(
    FILES CHANGELOG.md LICENSE.txt README.md ATfE-SBOM.spdx.json
    DESTINATION .
    COMPONENT llvm-toolchain-docs
)

install(
    FILES
        ../docs/arm-toolchain-features.md
        ../docs/arm-toolchain-for-embedded-features.md
        ../docs/elf2bin.md
    DESTINATION docs
    COMPONENT llvm-toolchain-docs
)

install(
    DIRECTORY docs
    DESTINATION .
    COMPONENT llvm-toolchain-docs
)


set(llvm_toolchain_license_text
   "This product embeds and uses the following pieces of software which have \n"
   "additional or alternate licenses:\n")

# Table of license files to be copied and renamed
#   Name        Source location                                  Destination                     Destination name
set(third_party_license_files
    LLVM        ${llvmproject_src_dir}/llvm/LICENSE.TXT          third-party-licenses            LLVM-LICENSE.txt
    Clang       ${llvmproject_src_dir}/clang/LICENSE.TXT         third-party-licenses            CLANG-LICENSE.txt
    lld         ${llvmproject_src_dir}/lld/LICENSE.TXT           third-party-licenses            LLD-LICENSE.txt
    compiler-rt ${llvmproject_src_dir}/compiler-rt/LICENSE.TXT   third-party-licenses            COMPILER-RT-LICENSE.txt
    libc++      ${llvmproject_src_dir}/libcxx/LICENSE.TXT        third-party-licenses            LIBCXX-LICENSE.txt
    libc++abi   ${llvmproject_src_dir}/libcxxabi/LICENSE.TXT     third-party-licenses            LIBCXXABI-LICENSE.txt
    libunwind   ${llvmproject_src_dir}/libunwind/LICENSE.TXT     third-party-licenses            LIBUNWIND-LICENSE.txt
)
set(llvmlibc_third_party_license_files
   "LLVM libc"  ${llvmproject_src_dir}/libc/LICENSE.TXT          third-party-licenses            LIBC-LICENSE.TXT
)
set(newlib_third_party_license_files
    Newlib      ${newlib_SOURCE_DIR}/COPYING.NEWLIB,${newlib_SOURCE_DIR}/COPYING.LIBGLOSS   third-party-licenses/newlib   COPYING.NEWLIB,COPYING.LIBGLOSS
)
set(picolibc_third_party_license_files
    Picolibc    ${picolibc_SOURCE_DIR}/COPYING.picolibc          third-party-licenses/picolibc   COPYING.picolibc
)

if(LLVM_TOOLCHAIN_ENABLE_LLVMLIBC)
    list(APPEND third_party_license_files ${llvmlibc_third_party_license_files})
endif()
if(LLVM_TOOLCHAIN_ENABLE_NEWLIB OR LLVM_TOOLCHAIN_ENABLE_NEWLIB_NANO)
    list(APPEND third_party_license_files ${newlib_third_party_license_files})
endif()
if(LLVM_TOOLCHAIN_ENABLE_PICOLIBC)
    list(APPEND third_party_license_files ${picolibc_third_party_license_files})
endif()

while(third_party_license_files)
    list(POP_FRONT third_party_license_files license_name license_source_files destination_location destination_filenames)
    if(LLVM_TOOLCHAIN_LIBRARY_OVERLAY_INSTALL)
        # Overlay packages licenses go in a subdirectory to avoid overwriting
        # any files in the base package.
        set(destination_location third-party-licenses/${only_enabled_libc})
    endif()
    string(REPLACE "," ";" license_source_files ${license_source_files})
    string(REPLACE "," ";" destination_filenames ${destination_filenames})
    set(license_destination_files "")
    foreach(license_source_file destination_filename IN ZIP_LISTS license_source_files destination_filenames)
        list(APPEND license_destination_files ${destination_location}/${destination_filename})
        install(
            FILES ${license_source_file}
            DESTINATION ${destination_location}
            COMPONENT llvm-toolchain-third-party-licenses
            RENAME ${destination_filename}
        )
    endforeach()
    string(JOIN ", " license_destination_files ${license_destination_files})
    string(APPEND llvm_toolchain_license_text " - ${license_name}: ${license_destination_files}\n")
endwhile()

if(LLVM_TOOLCHAIN_CROSS_BUILD_MINGW)
    if(LLVM_TOOLCHAIN_CROSS_BUILD_LLVM_MINGW)
        string(APPEND llvm_toolchain_license_text
            " - LLVM MinGW runtime DLLs: third-party-licenses/llvm-mingw/LICENSE.TXT, third-party-licenses/llvm-mingw/mingw32/\n")
    else()
        string(APPEND llvm_toolchain_license_text
            " - MinGW runtime DLLs: third-party-licenses/COPYING.MinGW-w64-runtime.txt, third-party-licenses/COPYING3.GCC, third-party-licenses/COPYING.RUNTIME\n")
    endif()
endif()

if(LLVM_TOOLCHAIN_LIBRARY_OVERLAY_INSTALL)
    set(llvm_toolchain_license_filename THIRD-PARTY-LICENSES_${only_enabled_libc}.txt)
    set(llvm_toolchain_version_filename VERSION_${only_enabled_libc}.txt)
else()
    set(llvm_toolchain_license_filename THIRD-PARTY-LICENSES.txt)
    set(llvm_toolchain_version_filename VERSION.txt)
endif()

if(LLVM_TOOLCHAIN_ENABLE_NEWLIB OR LLVM_TOOLCHAIN_ENABLE_NEWLIB_NANO OR LLVM_TOOLCHAIN_ENABLE_PICOLIBC)
    string(APPEND llvm_toolchain_license_text "\nLibc licenses refer to their source files. Sources are identified in ${llvm_toolchain_version_filename}.\n")
endif()

file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/${llvm_toolchain_license_filename} ${llvm_toolchain_license_text})
install(
    FILES ${CMAKE_CURRENT_BINARY_DIR}/${llvm_toolchain_license_filename}
    DESTINATION .
    COMPONENT llvm-toolchain-third-party-licenses
)

# Install samples
if(WIN32 OR LLVM_TOOLCHAIN_CROSS_BUILD_MINGW)
    set(sample_files_regex "Makefile|.*\\.(c|conf|cpp|h|ld|md|in|bat|py|s|S)")
else()
    set(sample_files_regex "Makefile|.*\\.(c|conf|cpp|h|ld|md|in|py|s|S)")
endif()
install(
    DIRECTORY samples
    DESTINATION .
    COMPONENT llvm-toolchain-samples
    FILES_MATCHING REGEX "${sample_files_regex}"
)

# The FVP sample uses these files directly from their normal locations in the
# source tree. Install matching copies alongside the sample for packaged use.
install(
    FILES
        arm-runtimes/test-support/lit-exec-fvp.py
        arm-runtimes/test-support/run_fvp.py
        fvp/config/cortex-m85.cfg
        fvp/config/v8a-aarch64.cfg
    DESTINATION samples/src/baremetal-semihosting-fvp
    COMPONENT llvm-toolchain-samples
)


# LLVM-style install
# To use it:
#   ninja install-llvm-toolchain
add_custom_target(
    install-llvm-toolchain
)
if(LLVM_TOOLCHAIN_CROSS_BUILD_MINGW)
    list(APPEND LLVM_TOOLCHAIN_DISTRIBUTION_COMPONENTS llvm-toolchain-mingw)
endif()
foreach(component ${LLVM_TOOLCHAIN_DISTRIBUTION_COMPONENTS})
    add_custom_target(
        install-${component}
        COMMAND
            "${CMAKE_COMMAND}"
            --install ${CMAKE_BINARY_DIR}
            --component ${component}
        USES_TERMINAL
    )
    add_dependencies(
        install-${component}
        llvm-toolchain
    )
    add_dependencies(
        install-llvm-toolchain
        install-${component}
    )
endforeach()
if(LLVM_TOOLCHAIN_CROSS_BUILD_MINGW)
    # No further action needed to install because the LLVM distributables
    # are copied as part of the llvm-toolchain-mingw component.
else()
    # Also run install-distribution to install the LLVM
    # binaries.
    add_dependencies(
        install-llvm-toolchain
        install-distribution
    )
endif()


# package-llvm-toolchain - target to create package
if(LLVM_TOOLCHAIN_CROSS_BUILD_MINGW OR WIN32)
    set(cpack_generator ZIP)
    set(package_filename_extension ".zip")
elseif(${CMAKE_SYSTEM_NAME} MATCHES "Darwin"
        AND NOT LLVM_TOOLCHAIN_LIBRARY_OVERLAY_INSTALL)
    set(cpack_generator DragNDrop)
    set(package_filename_extension ".dmg")
else()
    set(cpack_generator TXZ)
    set(package_filename_extension ".tar.xz")
endif()
# CPACK_PACKAGE_DIRECTORY can optionally set the location of the package.
# If unset, the location will default to CMAKE_BINARY_DIR.
if (CPACK_PACKAGE_DIRECTORY)
    # CPACK_PACKAGE_DIRECTORY may or may not be relative, so
    # resolve it to an absolute path first.
    cmake_path(ABSOLUTE_PATH CPACK_PACKAGE_DIRECTORY
        BASE_DIRECTORY ${CMAKE_BINARY_DIR}
        OUTPUT_VARIABLE absolute_package_dir)
    set(package_filepath ${absolute_package_dir}/${PACKAGE_FILE_NAME}${package_filename_extension})
else()
    set(package_filepath ${CMAKE_BINARY_DIR}/${PACKAGE_FILE_NAME}${package_filename_extension})
endif()
set(unpack_directory ${CMAKE_CURRENT_BINARY_DIR}/unpack/${PACKAGE_FILE_NAME})
add_custom_command(
    OUTPUT ${package_filepath}
    COMMAND "${CMAKE_COMMAND}" -E rm -f ${package_filepath}
    COMMAND cpack -G ${cpack_generator}
    DEPENDS llvm-toolchain
    USES_TERMINAL
    WORKING_DIRECTORY ${CMAKE_BINARY_DIR}
)
add_custom_target(
    package-llvm-toolchain
    DEPENDS ${package_filepath}
)
add_custom_target(
    clear-unpack-directory
    COMMAND "${CMAKE_COMMAND}" -E rm -rf unpack
    COMMAND "${CMAKE_COMMAND}" -E make_directory unpack
)
if(package_filename_extension STREQUAL ".dmg")
    # Extract only the toolchain directory from the .dmg file in ${package_filepath},
    # as the image also includes a symlink to the "Applications" directory.
    add_custom_target(
        unpack-llvm-toolchain
        COMMAND ${CMAKE_CURRENT_SOURCE_DIR}/scripts/extract_dmg.sh ${package_filepath} ${PACKAGE_FILE_NAME}
        DEPENDS ${package_filepath}
        USES_TERMINAL
        WORKING_DIRECTORY unpack
    )
else()
    add_custom_target(
        unpack-llvm-toolchain
        COMMAND "${CMAKE_COMMAND}" -E tar x ${package_filepath}
        DEPENDS ${package_filepath}
        USES_TERMINAL
        WORKING_DIRECTORY unpack
    )
endif()
add_dependencies(
    unpack-llvm-toolchain
    clear-unpack-directory
)

add_custom_target(check-llvm-toolchain)
add_dependencies(check-llvm-toolchain check-libc)
add_dependencies(check-llvm-toolchain check-compiler-rt)
add_subdirectory(test)
add_dependencies(check-llvm-toolchain check-llvm-toolchain-lit)
add_subdirectory(packagetest)

if(LLVM_TOOLCHAIN_CROSS_BUILD_MINGW)
    if(LLVM_TOOLCHAIN_CROSS_BUILD_LLVM_MINGW)
        find_program(LLVM_MINGW_C_EXECUTABLE
            ${LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE}-clang
            REQUIRED)
        find_program(LLVM_MINGW_CXX_EXECUTABLE
            ${LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE}-clang++
            REQUIRED)
        find_program(LLVM_MINGW_RC_EXECUTABLE
            ${LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE}-windres
            REQUIRED)
        find_program(LLVM_MINGW_AR_EXECUTABLE
            ${LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE}-llvm-ar
            REQUIRED)
        find_program(LLVM_MINGW_RANLIB_EXECUTABLE
            ${LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE}-llvm-ranlib
            REQUIRED)

        cmake_path(GET LLVM_MINGW_C_EXECUTABLE PARENT_PATH MINGW_TOOLCHAIN_BIN_DIR)
        cmake_path(GET MINGW_TOOLCHAIN_BIN_DIR PARENT_PATH MINGW_TOOLCHAIN_ROOT)
        set(MINGW_SYSROOT "${MINGW_TOOLCHAIN_ROOT}/${LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE}")
        if(NOT IS_DIRECTORY "${MINGW_SYSROOT}")
            message(FATAL_ERROR
                "LLVM MinGW sysroot '${MINGW_SYSROOT}' does not exist. "
                "Put a complete LLVM MinGW toolchain on PATH.")
        endif()

        file(GLOB MINGW_RUNTIME_DLLS "${MINGW_SYSROOT}/bin/*.dll")
        set(MINGW_RUNTIME_DLL_LOOKUP_EXECUTABLE ${LLVM_MINGW_C_EXECUTABLE})

        set(mingw_cmake_tool_args
            -DCMAKE_C_COMPILER=${LLVM_MINGW_C_EXECUTABLE}
            -DCMAKE_CXX_COMPILER=${LLVM_MINGW_CXX_EXECUTABLE}
            -DCMAKE_RC_COMPILER=${LLVM_MINGW_RC_EXECUTABLE}
            -DCMAKE_AR=${LLVM_MINGW_AR_EXECUTABLE}
            -DCMAKE_RANLIB=${LLVM_MINGW_RANLIB_EXECUTABLE}
            -DCMAKE_FIND_ROOT_PATH=${MINGW_SYSROOT}
            -DCMAKE_SYSTEM_PROCESSOR=${LLVM_TOOLCHAIN_MINGW_CMAKE_SYSTEM_PROCESSOR}
        )
    else()
        find_program(GCC_MINGW_C_EXECUTABLE
            NAMES
                ${LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE}-gcc-posix
                ${LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE}-gcc
            REQUIRED)
        find_program(GCC_MINGW_CXX_EXECUTABLE
            NAMES
                ${LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE}-g++-posix
                ${LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE}-g++
            REQUIRED)

        cmake_path(SET MINGW_SYSROOT NORMALIZE "${GCC_MINGW_C_EXECUTABLE}/../../${LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE}")
        set(MINGW_RUNTIME_DLLS
            libwinpthread-1.dll # POSIX thread API implementation
            libgcc_s_seh-1.dll  # GCC runtime
            libstdc++-6.dll     # C++ Standard Library
        )
        set(MINGW_RUNTIME_DLL_LOOKUP_EXECUTABLE ${GCC_MINGW_C_EXECUTABLE})

        set(mingw_cmake_tool_args
            -DCMAKE_C_COMPILER=${GCC_MINGW_C_EXECUTABLE}
            -DCMAKE_CXX_COMPILER=${GCC_MINGW_CXX_EXECUTABLE}
            -DCMAKE_FIND_ROOT_PATH=${MINGW_SYSROOT}
            -DCMAKE_SYSTEM_PROCESSOR=${LLVM_TOOLCHAIN_MINGW_CMAKE_SYSTEM_PROCESSOR}
        )
    endif()

    string(REPLACE ";" "," LLVM_ENABLE_PROJECTS_comma "${LLVM_ENABLE_PROJECTS}")
    string(REPLACE ";" "," LLVM_DISTRIBUTION_COMPONENTS_comma "${LLVM_DISTRIBUTION_COMPONENTS}")
    string(REPLACE ";" "," LLVM_TARGETS_TO_BUILD_comma "${LLVM_TARGETS_TO_BUILD}")
    ExternalProject_Add(
        mingw-llvm
        SOURCE_DIR ${llvmproject_src_dir}/llvm
        PREFIX mingw-llvm
        INSTALL_DIR mingw-llvm/install
        DEPENDS clang-tblgen llvm-config llvm-tblgen
        CMAKE_ARGS
        -DARM_TOOLCHAIN_ID:STRING=${ARM_TOOLCHAIN_ID}
        -DBUG_REPORT_URL=${BUG_REPORT_URL}
        -DCMAKE_BUILD_TYPE=${CMAKE_BUILD_TYPE}
        -DCMAKE_CROSSCOMPILING=ON
        -DCLANG_DEFAULT_LINKER=lld
        ${mingw_cmake_tool_args}
        -DLLVM_HOST_TRIPLE=${LLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE}
        -DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER
        -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY
        -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY
        -DCMAKE_INSTALL_PREFIX=<INSTALL_DIR>
        -DCMAKE_SYSTEM_NAME=Windows
        -DCLANG_TABLEGEN=${LLVM_BINARY_DIR}/bin/clang-tblgen${CMAKE_EXECUTABLE_SUFFIX}
        -DLLVM_CMAKE_DIR=${LLVM_BINARY_DIR}/lib/cmake/llvm
        -DLLVM_DISTRIBUTION_COMPONENTS=${LLVM_DISTRIBUTION_COMPONENTS_comma}
        -DLLVM_ENABLE_PROJECTS=${LLVM_ENABLE_PROJECTS_comma}
        -DLLVM_TABLEGEN=${LLVM_BINARY_DIR}/bin/llvm-tblgen${CMAKE_EXECUTABLE_SUFFIX}
        -DLLVM_TARGETS_TO_BUILD=${LLVM_TARGETS_TO_BUILD_comma}
        -DLLVM_DEFAULT_TARGET_TRIPLE=${LLVM_DEFAULT_TARGET_TRIPLE}
        -DLLVM_EXTERNAL_PROJECTS=elf2bin
        -DLLVM_EXTERNAL_ELF2BIN_SOURCE_DIR=${CMAKE_CURRENT_SOURCE_DIR}/../shared/elf2bin
        BUILD_COMMAND "" # Let the install command build whatever it needs
        INSTALL_COMMAND "${CMAKE_COMMAND}" --build <BINARY_DIR> --target install-distribution
        USES_TERMINAL_CONFIGURE TRUE
        USES_TERMINAL_BUILD TRUE
        USES_TERMINAL_INSTALL TRUE
        LIST_SEPARATOR ,
        # Always run the build command so that incremental builds are correct.
        BUILD_ALWAYS TRUE
        CONFIGURE_HANDLED_BY_BUILD TRUE
    )
    ExternalProject_Get_Property(mingw-llvm INSTALL_DIR)
    # Handle symlinks such as clang++.
    # CPack supports putting symlinks in zip files but to Windows they
    # just look like a file containing text like "clang".
    # Convert the required symlinks to regular files and remove the
    # remaining ones.
    add_custom_command(
        TARGET mingw-llvm
        POST_BUILD
        COMMAND ${CMAKE_CURRENT_SOURCE_DIR}/cmake/handle-windows-symlinks.sh
        WORKING_DIRECTORY ${INSTALL_DIR}
    )

    install(
        DIRECTORY ${INSTALL_DIR}/
        DESTINATION .
        COMPONENT llvm-toolchain-mingw
    )

    # Copy MinGW licenses
    if(LLVM_TOOLCHAIN_CROSS_BUILD_LLVM_MINGW)
        install(
            FILES "${MINGW_TOOLCHAIN_ROOT}/LICENSE.TXT"
            DESTINATION third-party-licenses/llvm-mingw
            COMPONENT llvm-toolchain-third-party-licenses
        )
        install(
            DIRECTORY "${MINGW_SYSROOT}/share/mingw32/"
            DESTINATION third-party-licenses/llvm-mingw/mingw32
            COMPONENT llvm-toolchain-third-party-licenses
            FILES_MATCHING
                PATTERN "COPYING*"
        )
    else()
        install(
            DIRECTORY mingw-licenses/
            DESTINATION third-party-licenses
            COMPONENT llvm-toolchain-third-party-licenses
        )
    endif()

    # Copy MinGW runtime DLLs
    foreach(mingw_runtime_dll IN LISTS MINGW_RUNTIME_DLLS)
        if(NOT IS_ABSOLUTE "${mingw_runtime_dll}")
            execute_process(
                COMMAND ${MINGW_RUNTIME_DLL_LOOKUP_EXECUTABLE} -print-file-name=${mingw_runtime_dll}
                OUTPUT_VARIABLE mingw_runtime_dll
                OUTPUT_STRIP_TRAILING_WHITESPACE
                COMMAND_ERROR_IS_FATAL ANY
            )
        endif()
        install(
            FILES ${mingw_runtime_dll}
            TYPE BIN
            COMPONENT llvm-toolchain-mingw
        )
    endforeach()

    add_dependencies(
        llvm-toolchain
        mingw-llvm
    )
endif()

add_custom_target(check-all-llvm-toolchain)

add_dependencies(
    check-all-llvm-toolchain
    check-all
    check-llvm-toolchain
    check-llvm-toolchain-runtimes
)
