#
# Copyright (c) 2024-2025, Arm Limited and affiliates.
#
# Part of the Arm Toolchain project, under the Apache License v2.0 with LLVM Exceptions.
# See https://llvm.org/LICENSE.txt for license information.
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#

# CMake build for a library variant, combining a chosen C library
# with builtins from compiler-rt and libcx/libcxxabi/libunwind

cmake_minimum_required(VERSION 3.20)

project(arm-runtimes)

# Root directory of the ATfE CMake scrpts.
set(TOOLCHAIN_SOURCE_DIR ${CMAKE_CURRENT_SOURCE_DIR}/..)
# Root directory of the llvm-project source.
set(llvmproject_src_dir ${TOOLCHAIN_SOURCE_DIR}/../..)
get_filename_component(llvmproject_src_dir_abs "${llvmproject_src_dir}" ABSOLUTE)

# CMake arguments are loaded from the JSON file depending on which C
# library is used, so this must be set before the JSON is processed.
set(C_LIBRARY "llvmlibc" CACHE STRING "Which C library to use.")
set_property(CACHE C_LIBRARY PROPERTY STRINGS picolibc newlib newlib-nano llvmlibc)

set(LLVM_LIBC_ENABLE_MINOR_VARIANT_def OFF)
set(LLVM_LIBC_SUBARCHIVE_NAME_def "")
set(LLVM_LIBC_SUBARCHIVE_ENTRYPOINTS_def "")
set(LLVM_LIBC_ENTRYPOINT_CONFIG_PATH_def "")

set(VARIANT_JSON "" CACHE STRING "JSON file to load args from.")
option(ENABLE_QEMU_TESTING "Enable tests that use QEMU." ON)
option(ENABLE_FVP_TESTING "Enable tests that use FVPs." OFF)
set(test_memory_fields
    BOOT_FLASH_ADDRESS BOOT_FLASH_SIZE FLASH_ADDRESS FLASH_SIZE
    RAM_ADDRESS RAM_SIZE STACK_SIZE)
if(VARIANT_JSON)
    include(${TOOLCHAIN_SOURCE_DIR}/cmake/read_test_platform.cmake)
    file(READ "${VARIANT_JSON}" variant_json_read)
    select_test_platform("${VARIANT_JSON}" "${variant_json_read}" test_platform_json testing_enabled)
    string(JSON TEST_EXECUTOR GET "${test_platform_json}" TEST_EXECUTOR)
    # Load defaults for both runners so their cached memory maps stay separate.
    foreach(executor QEMU FVP)
        string(JSON reference ERROR_VARIABLE missing GET "${variant_json_read}" args common "${executor}_TEST_PLATFORM")
        if(missing)
            continue()
        endif()
        string(TOLOWER "${executor}" executor_lower)
        if(executor_lower STREQUAL TEST_EXECUTOR)
            set(platform_json "${test_platform_json}")
        else()
            read_test_platform("${VARIANT_JSON}" "${variant_json_read}" "${executor_lower}" platform_json)
        endif()
        string(JSON platform_len LENGTH "${platform_json}")
        math(EXPR platform_len_dec "${platform_len} - 1")
        foreach(json_idx RANGE ${platform_len_dec})
            string(JSON json_param MEMBER "${platform_json}" ${json_idx})
            string(JSON json_val GET "${platform_json}" "${json_param}")
            if(json_param IN_LIST test_memory_fields)
                set(${executor}_${json_param}_def "${json_val}")
            elseif(NOT json_param STREQUAL "TEST_EXECUTOR")
                set(${json_param}_def "${json_val}")
            endif()
        endforeach()
    endforeach()
    if(C_LIBRARY MATCHES "^newlib")
        # The JSON config shares one section for newlib and newlib-nano.
        set(json_c_library newlib)
    else()
        set(json_c_library ${C_LIBRARY})
    endif()
    # Load common defaults first, then library-specific overrides.
    foreach(json_section common ${json_c_library})
        string(JSON json_args GET "${variant_json_read}" args "${json_section}")
        string(JSON json_args_len LENGTH "${json_args}")
        math(EXPR json_args_len_dec "${json_args_len} - 1")
        foreach(json_idx RANGE ${json_args_len_dec})
            string(JSON json_param MEMBER "${json_args}" ${json_idx})
            string(JSON json_val GET "${json_args}" "${json_param}")
            set(${json_param}_def "${json_val}")
        endforeach()
    endforeach()
endif()

# The target JSON supplies defaults; explicit cache values override them.
set(QEMU_BOOT_FLASH_ADDRESS "${QEMU_BOOT_FLASH_ADDRESS_def}" CACHE STRING
    "Start address of the boot flash region for QEMU test executables.")
set(QEMU_BOOT_FLASH_SIZE "${QEMU_BOOT_FLASH_SIZE_def}" CACHE STRING
    "Size of the boot flash region for QEMU test executables, in bytes or with a K/M suffix.")
set(QEMU_FLASH_ADDRESS "${QEMU_FLASH_ADDRESS_def}" CACHE STRING
    "Start address of the flash region for QEMU test executables.")
set(QEMU_FLASH_SIZE "${QEMU_FLASH_SIZE_def}" CACHE STRING
    "Size of the flash region for QEMU test executables, in bytes or with a K/M suffix.")
set(QEMU_RAM_ADDRESS "${QEMU_RAM_ADDRESS_def}" CACHE STRING
    "Start address of the RAM region for QEMU test executables.")
set(QEMU_RAM_SIZE "${QEMU_RAM_SIZE_def}" CACHE STRING
    "Size of the RAM region for QEMU test executables, in bytes or with a K/M suffix.")
set(QEMU_STACK_SIZE "${QEMU_STACK_SIZE_def}" CACHE STRING
    "Stack space reserved for QEMU test executables, in bytes or with a K/M suffix.")

set(FVP_BOOT_FLASH_ADDRESS "${FVP_BOOT_FLASH_ADDRESS_def}" CACHE STRING
    "Start address of the boot flash region for FVP test executables.")
set(FVP_BOOT_FLASH_SIZE "${FVP_BOOT_FLASH_SIZE_def}" CACHE STRING
    "Size of the boot flash region for FVP test executables, in bytes or with a K/M suffix.")
set(FVP_FLASH_ADDRESS "${FVP_FLASH_ADDRESS_def}" CACHE STRING
    "Start address of the flash region for FVP test executables.")
set(FVP_FLASH_SIZE "${FVP_FLASH_SIZE_def}" CACHE STRING
    "Size of the flash region for FVP test executables, in bytes or with a K/M suffix.")
set(FVP_RAM_ADDRESS "${FVP_RAM_ADDRESS_def}" CACHE STRING
    "Start address of the RAM region for FVP test executables.")
set(FVP_RAM_SIZE "${FVP_RAM_SIZE_def}" CACHE STRING
    "Size of the RAM region for FVP test executables, in bytes or with a K/M suffix.")
set(FVP_STACK_SIZE "${FVP_STACK_SIZE_def}" CACHE STRING
    "Stack space reserved for FVP test executables, in bytes or with a K/M suffix.")

# Only the selected map supplies the linker-script generators' inputs.
if(VARIANT_JSON)
    string(TOUPPER "${TEST_EXECUTOR}" selected_executor)
    foreach(field IN LISTS test_memory_fields)
        set(${field} "${${selected_executor}_${field}}")
    endforeach()
endif()
set(QEMU_MACHINE "${QEMU_MACHINE_def}" CACHE STRING "Machine for QEMU to emulate.")
set(QEMU_CPU "${QEMU_CPU_def}" CACHE STRING "CPU for QEMU to emulate.")
set(QEMU_PARAMS "${QEMU_PARAMS_def}" CACHE STRING "Additional parameters to pass to QEMU.")
set(FVP_MODEL "${FVP_MODEL_def}" CACHE STRING "FVP model used for tests.")

# Default values will be populated by the json above.
# Any user specified options will override the default.
set(TARGET_ARCH ${TARGET_ARCH_def} CACHE STRING "Architecture being targetted.")
set(VARIANT ${VARIANT_def} CACHE STRING "Name for the variant, usually architecture + suffix.")
set(COMPILE_FLAGS ${COMPILE_FLAGS_def} CACHE STRING "Flags required to build the variant.")
set(LLVM_LIBC_TEST_COMPILE_AND_LINK_OPTIONS "" CACHE STRING "Additional compiler and linker options for LLVM libc tests.")
set(FVP_TEST_CONFIG ${FVP_TEST_CONFIG_def} CACHE STRING "FVP config to use, if FVP is the test executor.")
set(
    FVP_INSTALL_DIR
    "" CACHE STRING
    "The directory in which the FVP models are installed. These are not
    included in this repository, but can be downloaded by the script
    fvp/get_fvps.sh"
)
set(FVP_CONFIG_DIR "${TOOLCHAIN_SOURCE_DIR}/fvp/config" CACHE STRING "The directory in which the FVP models are installed.")

set(ENABLE_EXCEPTIONS ${ENABLE_EXCEPTIONS_def} CACHE BOOL "Enable C++ exceptions.")
set(ENABLE_RTTI ${ENABLE_RTTI_def} CACHE BOOL "Enable C++ exceptions.")

set(SUPPORTED_LIBRARY_BUILD_TYPES minsizerelease release releasewithdebuginfo)
if(NOT LIBRARY_BUILD_TYPE_def IN_LIST SUPPORTED_LIBRARY_BUILD_TYPES)
    string(REPLACE ";" ", " SUPPORTED_LIBRARY_BUILD_TYPES_STR "${SUPPORTED_LIBRARY_BUILD_TYPES}")
    message(FATAL_ERROR "Unsupported LIBRARY_BUILD_TYPE value. Supported values are: ${SUPPORTED_LIBRARY_BUILD_TYPES_STR}")
endif()
set(LIBRARY_BUILD_TYPE ${LIBRARY_BUILD_TYPE_def} CACHE STRING "Build type to use in library builds.")
set_property(CACHE LIBRARY_BUILD_TYPE PROPERTY STRINGS ${SUPPORTED_LIBRARY_BUILD_TYPES})

set(ENABLE_CXX_LIBS ${ENABLE_CXX_LIBS_def} CACHE BOOL "Build CXX libs")
set(ENABLE_LIBC_TESTS ${ENABLE_LIBC_TESTS_def} CACHE BOOL "Enable libc tests (picolibc, newlib, newlib-nano or llvm-libc).")
set(ENABLE_COMPILER_RT_TESTS ${ENABLE_COMPILER_RT_TESTS_def} CACHE BOOL "Enable compiler-rt tests.")
set(ENABLE_LIBCXX_TESTS ${ENABLE_LIBCXX_TESTS_def} CACHE BOOL "Enable libcxx tests.")
if(VARIANT_JSON AND NOT testing_enabled)
    set(ENABLE_LIBC_TESTS OFF)
    set(ENABLE_COMPILER_RT_TESTS OFF)
    set(ENABLE_LIBCXX_TESTS OFF)
endif()
set(LLVM_LIBC_ENABLE_MINOR_VARIANT ${LLVM_LIBC_ENABLE_MINOR_VARIANT_def} CACHE BOOL "Install only the llvm-libc minor variant payload for this variant.")
set(LLVM_LIBC_SUBARCHIVE_NAME ${LLVM_LIBC_SUBARCHIVE_NAME_def} CACHE STRING "llvm-libc subarchive to install when LLVM_LIBC_ENABLE_MINOR_VARIANT is enabled.")
set(LLVM_LIBC_SUBARCHIVE_ENTRYPOINTS ${LLVM_LIBC_SUBARCHIVE_ENTRYPOINTS_def} CACHE STRING "Semicolon-separated routine names for the llvm-libc minor variant, or '*' for all configured routines.")
set(LLVM_LIBC_ENTRYPOINT_CONFIG_PATH ${LLVM_LIBC_ENTRYPOINT_CONFIG_PATH_def} CACHE PATH "Downstream LLVM-libc entrypoint configuration used to resolve minor-variant routine names.")
set(LLVM_BINARY_DIR "" CACHE PATH "Path to LLVM toolchain root to build libraries with")
set(LLVM_LIBC_TEST_SYSROOT "" CACHE PATH "Build-tree package-style sysroot for LLVM libc tests.")

# Temporary location to collect the libraries as they are built.
set(TEMP_LIB_DIR "${CMAKE_CURRENT_BINARY_DIR}/tmp_install")

set(
    LIBC_TEST_BUILTINS_LIBRARY
    "${TEMP_LIB_DIR}/lib/libclang_rt.builtins.a"
    CACHE FILEPATH "Compiler runtime builtins library used by LLVM libc tests."
)
option(LLVM_USE_RELATIVE_PATHS_IN_MACROS "Use relative paths in macro expansions" ON)

set(PROJECT_PREFIX "subproj" CACHE STRING "Directory to build subprojects in.")
set(VARIANT_BUILD_ID "${VARIANT}" CACHE STRING "Name to use to identify build directories." )

# A '.' character is used in junit xml to split classes/groups.
# Variants such as armv8m.main need to be renamed.
string(REPLACE "." "_" variant_xml_name ${VARIANT})

find_package(Python3 REQUIRED COMPONENTS Interpreter)

include(ExternalProject)

# If a compiler launcher such as ccache has been set, it should be
# passed down to each subproject build.
set(compiler_launcher_cmake_args "")
if(CMAKE_C_COMPILER_LAUNCHER)
    list(APPEND compiler_launcher_cmake_args "-DCMAKE_C_COMPILER_LAUNCHER=${CMAKE_C_COMPILER_LAUNCHER}")
endif()
if(CMAKE_CXX_COMPILER_LAUNCHER)
    list(APPEND compiler_launcher_cmake_args "-DCMAKE_CXX_COMPILER_LAUNCHER=${CMAKE_CXX_COMPILER_LAUNCHER}")
endif()

if(TARGET_ARCH MATCHES "^aarch64")
    set(target_triple "aarch64-none-elf")
    set(cpu_family aarch64)
else()
    # Choose the target triple so that compiler-rt will do the
    # right thing. We can't always put the exact target
    # architecture in the triple, because compiler-rt's cmake
    # system doesn't recognize every possible Arm architecture
    # version. So mostly we just say 'arm' and control the arch
    # version via -march=armv7m (or whatever).
    # Exceptions are architectures pre-armv7, which compiler-rt expects to
    # see in the triple because that's where it looks to decide whether to
    # use specific assembly sources.
    if(TARGET_ARCH MATCHES "^armv[4-6]")
        set(target_triple "${TARGET_ARCH}-none-eabi")
    else()
        set(target_triple "arm-none-eabi")
    endif()
    if(COMPILE_FLAGS MATCHES "-mfloat-abi=hard")
        # Also, compiler-rt looks in the ABI component of the
        # triple to decide whether to use the hard float ABI.
        set(target_triple "${target_triple}hf")
    endif()
    set(cpu_family arm)
endif()

# Some llvm-libc variants are packaged as minor layers. The subprojects
# are still built as normal, but the installed payload is restricted to
# the files that differ from the base layer.
if(LLVM_LIBC_ENABLE_MINOR_VARIANT)
    if(NOT C_LIBRARY STREQUAL llvmlibc)
        message(FATAL_ERROR "LLVM_LIBC_ENABLE_MINOR_VARIANT is only supported with C_LIBRARY=llvmlibc.")
    endif()
    if(NOT LLVM_LIBC_SUBARCHIVE_NAME)
        message(FATAL_ERROR
            "LLVM_LIBC_ENABLE_MINOR_VARIANT requires LLVM_LIBC_SUBARCHIVE_NAME to be set")
    endif()
    if(NOT LLVM_LIBC_SUBARCHIVE_ENTRYPOINTS)
        message(FATAL_ERROR
            "LLVM_LIBC_ENABLE_MINOR_VARIANT requires LLVM_LIBC_SUBARCHIVE_ENTRYPOINTS to be set")
    endif()
    if(NOT LLVM_LIBC_ENTRYPOINT_CONFIG_PATH)
        message(FATAL_ERROR
            "LLVM_LIBC_ENABLE_MINOR_VARIANT requires LLVM_LIBC_ENTRYPOINT_CONFIG_PATH to be set")
    endif()
endif()
if(LLVM_LIBC_ENABLE_MINOR_VARIANT)
    if(ENABLE_COMPILER_RT_TESTS)
        message(FATAL_ERROR
            "ENABLE_COMPILER_RT_TESTS is not supported for an llvm-libc minor variant.")
    endif()
    if(ENABLE_CXX_LIBS)
        message(FATAL_ERROR
            "ENABLE_CXX_LIBS is not supported for an llvm-libc minor variant.")
    endif()
endif()
# compiler-rt's upstream atomic builtins require lock-free pointer-size
# compare/exchange. Armv6K and Armv6ZK have load/store exclusive support, but
# earlier Arm architectures and Armv6-M use the weak libatomic-fallback from
# shared-support instead.
set(target_supports_lock_free_atomics ON)
if(TARGET_ARCH MATCHES "^(arm|armeb)v[45]")
    set(target_supports_lock_free_atomics OFF)
elseif(TARGET_ARCH MATCHES "^(arm|armeb)v6" AND NOT TARGET_ARCH MATCHES "^(arm|armeb)v6z?k")
    set(target_supports_lock_free_atomics OFF)
endif()

# Prepare LLVM libc test link options before configuring compiler-rt, which
# also uses them to link its tests. All runtime tests use the semihosting
# startup object, including libc tests configured with internal startup disabled.
if(C_LIBRARY STREQUAL llvmlibc)
    set(enable_dummypackeys OFF)
    set(llvmlibc_test_link_options
        -nostartfiles
        -lcrt0-semihost
        -lsemihost
        -T
        llvmlibc.ld
    )
    set(llvmlibc_test_compile_options "")
    if(LLVM_LIBC_TEST_SYSROOT)
        set(llvmlibc_test_sysroot "--sysroot=${LLVM_LIBC_TEST_SYSROOT}")
        list(APPEND llvmlibc_test_compile_options ${llvmlibc_test_sysroot})
        list(APPEND llvmlibc_test_link_options ${llvmlibc_test_sysroot})
    endif()
    list(APPEND llvmlibc_test_compile_options ${LLVM_LIBC_TEST_COMPILE_AND_LINK_OPTIONS})
    list(APPEND llvmlibc_test_link_options ${LLVM_LIBC_TEST_COMPILE_AND_LINK_OPTIONS})
    list(JOIN llvmlibc_test_compile_options "," llvmlibc_test_compile_options_default)
    if(NOT target_supports_lock_free_atomics)
        list(APPEND llvmlibc_test_link_options -latomic-fallback)
    endif()
    if(VARIANT MATCHES "(^|_)pacret_bti(_|$)")
        set(enable_dummypackeys ON)
        list(APPEND llvmlibc_test_link_options -ldummypackeys)
    endif()
    list(JOIN llvmlibc_test_link_options "," llvmlibc_test_link_options_default)

    list(JOIN llvmlibc_test_link_options " " runtime_test_link_flags)
endif()

# Create a single target for all testing. If no testing is enabled, this
# will simply do nothing.
add_custom_target(check-all)

# If any testing is enabled, prepare test executor settings.
if(ENABLE_LIBC_TESTS OR ENABLE_COMPILER_RT_TESTS OR ENABLE_LIBCXX_TESTS)
    # Flags required to link tests.
    if(C_LIBRARY STREQUAL picolibc)
        # AArch64 uses the FVP-specific startup object.
        if(TEST_EXECUTOR STREQUAL fvp AND TARGET_ARCH MATCHES "^aarch64")
            set(picocrt "crt0-semihost-fvp")
        else()
            set(picocrt "crt0-semihost")
        endif()
        set(runtime_test_link_options
            -nostartfiles
            -l${picocrt}
            -lsemihost
        )
        if(NOT target_supports_lock_free_atomics)
            list(APPEND runtime_test_link_options -latomic-fallback)
        endif()
        list(APPEND runtime_test_link_options -T picolibcpp.ld)
        list(JOIN runtime_test_link_options " " runtime_test_link_flags)
    elseif(C_LIBRARY STREQUAL llvmlibc)
        # LLVM libc flags were prepared above because compiler-rt needs them.
    else()
        message(FATAL_ERROR "Tests can only be enabled using picolibc or llvmlibc.")
    endif()

    set(external_lit_path "${LLVM_BINARY_DIR}/bin/llvm-lit")
    set(default_lit_args "-sv --show-xfail --show-unsupported --show-excluded")
    if (MSVC OR XCODE)
        set(default_lit_args "${default_lit_args} --no-progress-bar")
    endif()
    set(LLVM_LIT_ARGS "${default_lit_args}" CACHE STRING "Default options for lit")

    if(TEST_EXECUTOR STREQUAL qemu)
        if(TARGET_ARCH MATCHES "^aarch64")
            find_program(QEMU_EXECUTABLE qemu-system-aarch64 REQUIRED)
        else()
            find_program(QEMU_EXECUTABLE qemu-system-arm REQUIRED)
        endif()

        # Use colon as a separator because comma and semicolon are used for
        # other purposes in CMake.
        string(REPLACE " " ":" qemu_params_list "${QEMU_PARAMS}")

        set(test_executor_params --qemu-command ${QEMU_EXECUTABLE} --qemu-machine ${QEMU_MACHINE})
        if(QEMU_CPU)
            list(APPEND test_executor_params --qemu-cpu ${QEMU_CPU})
        endif()
        if(qemu_params_list)
            list(APPEND test_executor_params "--qemu-params=${qemu_params_list}")
        endif()
        set(
            lit_test_executor
            ${CMAKE_CURRENT_SOURCE_DIR}/test-support/lit-exec-qemu.py
            ${test_executor_params}
        )
    elseif(TEST_EXECUTOR STREQUAL fvp)
        if(NOT EXISTS "${FVP_INSTALL_DIR}")
            message(FATAL_ERROR "FVPs must be installed to run tests using FVPs.")
        endif()
        set(
            test_executor_params
            --fvp-install-dir ${FVP_INSTALL_DIR}
            --fvp-config-dir ${FVP_CONFIG_DIR}
            --fvp-model ${FVP_MODEL}
        )
        string(REPLACE " " ";" fvp_config_list ${FVP_TEST_CONFIG})
        foreach(cfg ${fvp_config_list})
            set(
                test_executor_params
                ${test_executor_params}
                --fvp-config ${cfg}
            )
        endforeach()
        set(
            lit_test_executor
            ${CMAKE_CURRENT_SOURCE_DIR}/test-support/lit-exec-fvp.py
            ${test_executor_params}
        )
    endif()
    list(JOIN lit_test_executor " " lit_test_executor)
endif()

set(compile_arch_flags "--target=${target_triple} ${COMPILE_FLAGS} --sysroot ${TEMP_LIB_DIR} -I${TEMP_LIB_DIR}/include")
# Compiling the libraries benefits from some extra optimization
# flags, and requires a sysroot or include folder for LLVM libc build.
set(lib_compile_flags "${compile_arch_flags} -ffunction-sections -fdata-sections -fno-ident")
if(LLVM_USE_RELATIVE_PATHS_IN_MACROS)
    get_filename_component(project_prefix_abs "${PROJECT_PREFIX}" ABSOLUTE BASE_DIR "${CMAKE_CURRENT_BINARY_DIR}")
    set(lib_compile_flags
        "${lib_compile_flags} -fmacro-prefix-map=${project_prefix_abs}/= -fmacro-prefix-map=${CMAKE_CURRENT_BINARY_DIR}/= -fmacro-prefix-map=${llvmproject_src_dir_abs}/="
    )
endif()

# Generic target names for the C library.
# Declare these now, since compiler-rt requires the 'install' dependency.
add_custom_target(clib-configure)
add_custom_target(clib-build)
add_custom_target(clib-install)

# At this point it's been asserted that LIBRARY_BUILD_TYPE value is valid.
if(LIBRARY_BUILD_TYPE STREQUAL minsizerelease)
    set(LIBRARY_CMAKE_BUILD_TYPE MinSizeRel)
    set(LIBRARY_MESON_BUILD_TYPE minsize)
elseif(LIBRARY_BUILD_TYPE STREQUAL release)
    set(LIBRARY_CMAKE_BUILD_TYPE Release)
    set(LIBRARY_MESON_BUILD_TYPE release)
elseif(LIBRARY_BUILD_TYPE STREQUAL releasewithdebuginfo)
    set(LIBRARY_CMAKE_BUILD_TYPE RelWithDebInfo)
    set(LIBRARY_MESON_BUILD_TYPE debugoptimized)
endif()

###############################################################################
# compiler-rt
###############################################################################

# We can't always put the exact target
# architecture in the triple, because compiler-rt's cmake
# system doesn't recognize every possible Arm architecture
# version. So mostly we just say 'arm' and control the arch
# version via -march=armv7m (or whatever).
# Exceptions are architectures pre-armv7, which compiler-rt expects to
# see in the triple because that's where it looks to decide whether to
# use specific assembly sources.
if(NOT target_triple MATCHES "^(aarch64-none-elf|arm-none-eabi|armv[4-6])")
    message(FATAL_ERROR "\
Target triple name \"${target_triple}\" not compatible with compiler-rt.
Use -march to specify the architecture.")
endif()
# Also, compiler-rt looks in the ABI component of the
# triple to decide whether to use the hard float ABI.
if(flags MATCHES "-mfloat-abi=hard" AND NOT target_triple MATCHES "-eabihf$")
    message(FATAL_ERROR "\
Hard-float library with target triple \"${target_triple}\" must end \"-eabihf\"")
endif()
string(REPLACE "-none-" "-unknown-none-" normalized_target_triple ${target_triple})

if(ENABLE_COMPILER_RT_TESTS)
    # Generate xfails for compiler-rt.
    set(compiler_rt_lit_xfails_path "${CMAKE_CURRENT_BINARY_DIR}/${VARIANT}_compiler-rt_lit_xfails.txt")
    set(compiler_rt_lit_args "--path=${LLVM_BINARY_DIR}/bin @${compiler_rt_lit_xfails_path} ${LLVM_LIT_ARGS}")
    add_custom_target(
        compiler-rt-xfail-lit-args
        COMMAND ${Python3_EXECUTABLE}
            ${CMAKE_CURRENT_SOURCE_DIR}/test-support/xfails.py
            --variant ${VARIANT}
            --project compiler-rt
            --libc ${C_LIBRARY}
            --output-args ${compiler_rt_lit_xfails_path}
    )

    set(compiler_rt_test_flags "${lib_compile_flags} ${runtime_test_link_flags}")
    set(
        compiler_rt_test_cmake_args
        -DCOMPILER_RT_INCLUDE_TESTS=ON
        -DCOMPILER_RT_EMULATOR=${lit_test_executor}
        -DCOMPILER_RT_TEST_COMPILER=${LLVM_BINARY_DIR}/bin/clang
        -DCOMPILER_RT_TEST_COMPILER_CFLAGS=${compiler_rt_test_flags}
        -DLLVM_INCLUDE_TESTS=ON
        -DLLVM_LIT_ARGS=${compiler_rt_lit_args}
        -DLLVM_EXTERNAL_LIT=${external_lit_path}
    )
endif()

set(compiler_rt_cmake_args)
if(NOT C_LIBRARY STREQUAL "llvmlibc")
    list(APPEND compiler_rt_cmake_args
        -DCOMPILER_RT_EXCLUDE_LIBC_PROVIDED_ARM_AEABI_BUILTINS=ON
    )
endif()
if(target_supports_lock_free_atomics)
    list(APPEND compiler_rt_cmake_args
        -DCOMPILER_RT_EXCLUDE_ATOMIC_BUILTIN=OFF
    )
else()
    list(APPEND compiler_rt_cmake_args
        -DCOMPILER_RT_EXCLUDE_ATOMIC_BUILTIN=ON
    )
endif()

# Common compiler_rt flags used by both builtins and profile builds
set(
    compiler_rt_common_flags
    -DCMAKE_AR=${LLVM_BINARY_DIR}/bin/llvm-ar${CMAKE_EXECUTABLE_SUFFIX}
    -DCMAKE_ASM_COMPILER_TARGET=${target_triple}
    -DCMAKE_ASM_FLAGS=${lib_compile_flags}
    -DCMAKE_BUILD_TYPE=${LIBRARY_CMAKE_BUILD_TYPE}
    -DCMAKE_CXX_COMPILER=${LLVM_BINARY_DIR}/bin/clang++${CMAKE_EXECUTABLE_SUFFIX}
    -DCMAKE_CXX_COMPILER_TARGET=${target_triple}
    -DCMAKE_CXX_FLAGS=${lib_compile_flags}
    -DCMAKE_C_COMPILER=${LLVM_BINARY_DIR}/bin/clang${CMAKE_EXECUTABLE_SUFFIX}
    -DCMAKE_C_COMPILER_TARGET=${target_triple}
    -DCMAKE_C_FLAGS=${lib_compile_flags}
    -DCMAKE_INSTALL_MESSAGE=${CMAKE_INSTALL_MESSAGE}
    -DCMAKE_INSTALL_PREFIX=<INSTALL_DIR>
    -DCMAKE_NM=${LLVM_BINARY_DIR}/bin/llvm-nm${CMAKE_EXECUTABLE_SUFFIX}
    -DCMAKE_RANLIB=${LLVM_BINARY_DIR}/bin/llvm-ranlib${CMAKE_EXECUTABLE_SUFFIX}
    -DCMAKE_SYSTEM_NAME=Generic
    -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY
    -DCOMPILER_RT_BAREMETAL_BUILD=ON
    -DCOMPILER_RT_BUILD_LIBFUZZER=OFF
    -DCOMPILER_RT_BUILD_SANITIZERS=OFF
    -DCOMPILER_RT_BUILD_XRAY=OFF
    -DCOMPILER_RT_DEFAULT_TARGET_ONLY=ON
    -DLLVM_ENABLE_RUNTIMES=compiler-rt
    -DRUNTIME_VARIANT_NAME=${VARIANT}
    -DLLVM_ENABLE_PER_TARGET_RUNTIME_DIR=ON
)

add_custom_target(check-compiler-rt)
add_dependencies(check-all check-compiler-rt)
if(NOT LLVM_LIBC_ENABLE_MINOR_VARIANT)
    ExternalProject_Add(
        compiler_rt
        STAMP_DIR ${PROJECT_PREFIX}/compiler_rt/${VARIANT_BUILD_ID}/stamp
        BINARY_DIR ${PROJECT_PREFIX}/compiler_rt/${VARIANT_BUILD_ID}/build
        DOWNLOAD_DIR ${PROJECT_PREFIX}/compiler_rt/${VARIANT_BUILD_ID}/dl
        TMP_DIR ${PROJECT_PREFIX}/compiler_rt/${VARIANT_BUILD_ID}/tmp
        SOURCE_DIR ${llvmproject_src_dir}/runtimes
        INSTALL_DIR compiler-rt/install
        CMAKE_ARGS
        ${compiler_rt_common_flags}
        ${compiler_launcher_cmake_args}
        ${compiler_rt_cmake_args}
        ${compiler_rt_test_cmake_args}
        -DCOMPILER_RT_BUILD_BUILTINS=ON
        -DCOMPILER_RT_BUILD_PROFILE=OFF
        STEP_TARGETS configure build install
        USES_TERMINAL_CONFIGURE TRUE
        USES_TERMINAL_BUILD TRUE
        USES_TERMINAL_INSTALL TRUE
        LIST_SEPARATOR ,
        CONFIGURE_HANDLED_BY_BUILD TRUE
        INSTALL_COMMAND ${CMAKE_COMMAND} --install .
        # Copy compiler-rt lib directory, moving libraries out of their
        # target-specific subdirectory.
        COMMAND
            ${CMAKE_COMMAND}
            -E copy_directory
            <INSTALL_DIR>/lib/${normalized_target_triple}
            "${TEMP_LIB_DIR}/lib"
    )

    if(ENABLE_COMPILER_RT_TESTS)
        ExternalProject_Add_Step(
            compiler_rt
            check-compiler-rt
            COMMAND "${CMAKE_COMMAND}" --build <BINARY_DIR> --target check-compiler-rt
            COMMAND ${Python3_EXECUTABLE}
            ${CMAKE_CURRENT_SOURCE_DIR}/test-support/update-xml-suitename.py
            --dir <BINARY_DIR>/compiler-rt/test
            --testsuite compiler-rt-${variant_xml_name}
            USES_TERMINAL TRUE
            EXCLUDE_FROM_MAIN TRUE
            ALWAYS TRUE
        )
        ExternalProject_Add_StepTargets(compiler_rt check-compiler-rt)
        ExternalProject_Add_StepDependencies(
            compiler_rt
            check-compiler-rt
            compiler_rt-build
            clib-install
            compiler-rt-xfail-lit-args
        )
        add_dependencies(check-compiler-rt compiler_rt-check-compiler-rt)
    endif()
endif()

# Build compiler-rt profile library after the C library is available.
if(NOT LLVM_LIBC_ENABLE_MINOR_VARIANT)
    ExternalProject_Add(
        compiler_rt_profile
        STAMP_DIR ${PROJECT_PREFIX}/compiler_rt_profile/${VARIANT_BUILD_ID}/stamp
        BINARY_DIR ${PROJECT_PREFIX}/compiler_rt_profile/${VARIANT_BUILD_ID}/build
        DOWNLOAD_DIR ${PROJECT_PREFIX}/compiler_rt_profile/${VARIANT_BUILD_ID}/dl
        TMP_DIR ${PROJECT_PREFIX}/compiler_rt_profile/${VARIANT_BUILD_ID}/tmp
        SOURCE_DIR ${llvmproject_src_dir}/runtimes
        INSTALL_DIR compiler-rt-profile/install
        DEPENDS compiler_rt-install clib-install
        CMAKE_ARGS
        ${compiler_rt_common_flags}
        ${compiler_launcher_cmake_args}
        ${compiler_rt_cmake_args}
        -DCOMPILER_RT_BUILD_BUILTINS=OFF
        -DCOMPILER_RT_BUILD_PROFILE=ON
        -DCOMPILER_RT_PROFILE_BAREMETAL=ON
        STEP_TARGETS configure build install
        USES_TERMINAL_CONFIGURE TRUE
        USES_TERMINAL_BUILD TRUE
        USES_TERMINAL_INSTALL TRUE
        LIST_SEPARATOR ,
        CONFIGURE_HANDLED_BY_BUILD TRUE
        INSTALL_COMMAND ${CMAKE_COMMAND} --install .
        COMMAND
            ${CMAKE_COMMAND}
            -E copy_directory
            <INSTALL_DIR>/lib/${normalized_target_triple}
            "${TEMP_LIB_DIR}/lib"
    )
endif()

###############################################################################
# picolibc
###############################################################################

if(C_LIBRARY STREQUAL picolibc)
    include(${TOOLCHAIN_SOURCE_DIR}/cmake/fetch_picolibc.cmake)
    include(${CMAKE_CURRENT_SOURCE_DIR}/to_meson_list.cmake)

    # For building picolibc use Meson.
    # Although picolibc has support for building with CMake, the Meson code
    # is more mature and works better with LLVM.
    find_program(MESON_EXECUTABLE meson REQUIRED)

    if(CMAKE_INSTALL_MESSAGE STREQUAL NEVER)
        set(MESON_INSTALL_QUIET "--quiet")
    endif()

    # TODO: xfail these tests instead of disabling.
    if(target_triple MATCHES "^aarch64")
        set(enable_picolibc_long_double_test false)
    else()
        set(enable_picolibc_long_double_test true)
    endif()

    # Set meson_c_args to a comma-separated list of the clang path
    # and flags e.g. 'path/to/clang', '--target=armv6m-none-eabi',
    # '-march=armv6m'
    set(picolibc_flags "${LLVM_BINARY_DIR}/bin/clang${CMAKE_EXECUTABLE_SUFFIX} ${lib_compile_flags}")
    set(picolibcpp_flags "${LLVM_BINARY_DIR}/bin/clang++${CMAKE_EXECUTABLE_SUFFIX} ${lib_compile_flags}")
    if(CMAKE_C_COMPILER_LAUNCHER)
        set(picolibc_flags "${CMAKE_C_COMPILER_LAUNCHER} ${picolibc_flags}")
    endif()
    separate_arguments(picolibc_flags)
    separate_arguments(picolibcpp_flags)
    to_meson_list("${picolibc_flags}" picolibc_meson_flags)
    to_meson_list("${picolibcpp_flags}" picolibcpp_meson_flags)

    if(ENABLE_LIBC_TESTS)
        set(picolibc_test_executor_bin ${CMAKE_CURRENT_SOURCE_DIR}/test-support/picolibc-test-wrapper.py)
        to_meson_list("${test_executor_params}" meson_test_executor_params)
    endif()

    configure_file(${CMAKE_CURRENT_SOURCE_DIR}/meson-cross-build.txt.in ${CMAKE_CURRENT_BINARY_DIR}/meson-cross-build.txt @ONLY)

    ExternalProject_Add(
        picolibc
        STAMP_DIR ${PROJECT_PREFIX}/picolibc/${VARIANT_BUILD_ID}/stamp
        BINARY_DIR ${PROJECT_PREFIX}/picolibc/${VARIANT_BUILD_ID}/build
        DOWNLOAD_DIR ${PROJECT_PREFIX}/picolibc/${VARIANT_BUILD_ID}/dl
        TMP_DIR ${PROJECT_PREFIX}/picolibc/${VARIANT_BUILD_ID}/tmp
        SOURCE_DIR ${picolibc_SOURCE_DIR}
        INSTALL_DIR ${TEMP_LIB_DIR}
        DEPENDS compiler_rt-install
        CONFIGURE_COMMAND
            ${MESON_EXECUTABLE}
            setup
            -Dincludedir=include
            -Dlibdir=lib
            -Dspecsdir=none
            -Dmultilib=false
            -Ddebug=false
            -Dtests-enable-stack-protector=false
            -Dtest-long-double=${enable_picolibc_long_double_test}
            -Dtest-machine=${TEST_EXECUTOR}
            -Dtests=false
            # The prefix uses target paths; stage into the build host's
            # install directory with --destdir, including on Windows.
            --prefix /
            --cross-file ${CMAKE_CURRENT_BINARY_DIR}/meson-cross-build.txt
            --buildtype=${LIBRARY_MESON_BUILD_TYPE}
            <SOURCE_DIR>
        BUILD_COMMAND ${MESON_EXECUTABLE} compile
        INSTALL_COMMAND ${MESON_EXECUTABLE} install
            --destdir <INSTALL_DIR> ${MESON_INSTALL_QUIET}
        USES_TERMINAL_CONFIGURE TRUE
        USES_TERMINAL_BUILD TRUE
        USES_TERMINAL_INSTALL TRUE
        LIST_SEPARATOR ,
        CONFIGURE_HANDLED_BY_BUILD TRUE
        TEST_EXCLUDE_FROM_MAIN TRUE
        STEP_TARGETS configure build install
    )

    add_custom_target(check-picolibc)
    add_dependencies(check-all check-picolibc)
    if(ENABLE_LIBC_TESTS)
        # meson builds the tests at the same time as the library.
        # So reconfigure to enable tests at a later point.
        ExternalProject_Add_Step(
            picolibc
            compile-tests
            COMMAND ${MESON_EXECUTABLE} setup -Dtests=true --reconfigure <BINARY_DIR> <SOURCE_DIR>
            COMMAND ${MESON_EXECUTABLE} compile -C <BINARY_DIR>
            USES_TERMINAL TRUE
            EXCLUDE_FROM_MAIN TRUE
        )
        ExternalProject_Add_StepTargets(picolibc compile-tests)
        ExternalProject_Add_StepDependencies(
            picolibc
            compile-tests
            picolibc-build
            compiler_rt-install
        )

        # Timeout multipliers. The actual timeout value used in testing is:
        # Timeout in seconds (defined in the picolibc's testing specs) x Timeout multiplier
        # In general, tests execute slower with FVPs compared to qemu, but specific tests are
        # more impacted by the model performance than others due to significant looping. Running
        # the tests directly through meson only allows a timeout to be set for all tests, but
        # using the lit wrapper allows the timeout to be customized per test.
        # Certain variants can also be slower due to the particular model, or specific
        # features enabled, for example:
        # * Armv6m big-endian
        # * Armv7m big-endian
        # * Armv8.1-M Main PACBTI optimized for code size
        set(picolibc_timeout_arg --slow-tests-timeout-multiplier 5)

        # Step target to run the picolibc test via meson.
        ExternalProject_Add_Step(
            picolibc
            check-meson
            COMMAND ${MESON_EXECUTABLE} test -C <BINARY_DIR> --no-rebuild
            USES_TERMINAL TRUE
            EXCLUDE_FROM_MAIN TRUE
            ALWAYS TRUE
            DEPENDEES compile-tests
        )
        ExternalProject_Add_StepTargets(picolibc check-meson)

        # Generate lit wrappers for the tests.
        set(picolibc_lit_dir ${CMAKE_CURRENT_BINARY_DIR}/picolibc_lit)
        ExternalProject_Add_Step(
            picolibc
            gen-lit-tests
            COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/test-support/gen-picolibc-lit-tests.py
                --meson ${MESON_EXECUTABLE}
                --build <BINARY_DIR>
                --output ${picolibc_lit_dir}
                --name picolibc-${variant_xml_name}
                ${picolibc_timeout_arg}
            USES_TERMINAL TRUE
            EXCLUDE_FROM_MAIN TRUE
            DEPENDEES compile-tests
        )
        ExternalProject_Add_StepTargets(picolibc gen-lit-tests)

        # Generate xfails for picolibc.
        set(picolibc_lit_xfails_path "${picolibc_lit_dir}/${VARIANT}_picolibc_lit_xfails.txt")
        add_custom_target(
            picolibc-xfail-lit-args
            COMMAND ${Python3_EXECUTABLE}
                ${CMAKE_CURRENT_SOURCE_DIR}/test-support/xfails.py
                --variant ${VARIANT}
                --project picolibc
                --libc ${C_LIBRARY}
                --output-args ${picolibc_lit_xfails_path}
        )

        set(check_lit_cmd "${Python3_EXECUTABLE} ${external_lit_path} ${picolibc_lit_dir} ${LLVM_LIT_ARGS} @${picolibc_lit_xfails_path}")
        # LLVM_LIT_ARGS has space separated flags, but the
        # step COMMAND needs a list of arguments.
        separate_arguments(check_lit_cmd)

        # Step target to run the picolibc test via lit.
        ExternalProject_Add_Step(
            picolibc
            check-lit
            COMMAND ${check_lit_cmd}
            USES_TERMINAL TRUE
            EXCLUDE_FROM_MAIN TRUE
            ALWAYS TRUE
            DEPENDEES gen-lit-tests
        )
        ExternalProject_Add_StepTargets(picolibc check-lit)
        ExternalProject_Add_StepDependencies(
            picolibc
            check-lit
            picolibc-xfail-lit-args
        )
        add_dependencies(check-picolibc picolibc-check-lit)
        add_dependencies(clib-build ${C_LIBRARY}-compile-tests)
    endif()

endif()

###############################################################################
# newlib
###############################################################################

if(C_LIBRARY MATCHES "^newlib")
    if(ENABLE_LIBC_TESTS)
        message(FATAL_ERROR "Tests cannot yet be enabled using newlib libc.")
    endif()

    if(C_LIBRARY STREQUAL newlib-nano)
        set(newlib_optim_flags "-Oz")
        if(TARGET_ARCH MATCHES "^aarch64")
            # When trying to build newlib-nano on AArch64, fall back to regular newlib
            # See https://gitlab.arm.com/tooling/gnu-devtools-for-arm/-/blob/9e3db8c042400c9c59686dec8eda2e8c44e5fb5d/build-baremetal-toolchain.sh#L625
            # ARMGCC just skips building the nano libs for AArch64, but in order to not break integration and testing of multilib, we are building
            # regular newlib for AArch64 with extreme size optimisation and calling it newlib-nano.
            set(newlib_flags
                --enable-newlib-io-long-long
                --enable-newlib-register-fini
                --disable-newlib-supplied-syscalls
                --enable-newlib-io-c99-formats
                --disable-nls
                --enable-lite-exit
                --disable-multilib
                --enable-newlib-retargetable-locking)
        else()
            # Taken from https://gitlab.arm.com/tooling/gnu-devtools-for-arm/-/blob/9e3db8c042400c9c59686dec8eda2e8c44e5fb5d/build-baremetal-toolchain.sh#L582
            set(newlib_flags
                --disable-newlib-supplied-syscalls
                --disable-nls
                --enable-lite-exit
                --disable-multilib
                --enable-newlib-retargetable-locking
                --enable-newlib-nano-malloc
                --disable-newlib-unbuf-stream-opt
                --enable-newlib-reent-small
                --disable-newlib-fseek-optimization
                --enable-newlib-nano-formatted-io
                --disable-newlib-fvwrite-in-streamio
                --disable-newlib-wide-orient
                --enable-lite-exit
                --enable-newlib-global-atexit)
        endif()
    else()
        if(LIBRARY_BUILD_TYPE STREQUAL minsizerelease)
            set(newlib_optim_flags "-Os")
        elseif((LIBRARY_BUILD_TYPE STREQUAL release) OR (LIBRARY_BUILD_TYPE STREQUAL releasewithdebuginfo))
            set(newlib_optim_flags "-O3")
        endif()
        set(newlib_flags
            --enable-newlib-io-long-long
            --enable-newlib-register-fini
            --disable-newlib-supplied-syscalls
            --enable-newlib-io-c99-formats
            --disable-nls
            --enable-lite-exit
            --disable-multilib
            --enable-newlib-retargetable-locking)
    endif()

    include(${TOOLCHAIN_SOURCE_DIR}/cmake/fetch_newlib.cmake)
    set(build_env
        "CC_FOR_TARGET=${LLVM_BINARY_DIR}/bin/clang -target ${target_triple} -ffreestanding"
        "CXX_FOR_TARGET=${LLVM_BINARY_DIR}/bin/clang++ -target ${target_triple} -ffreestanding"
        "AR_FOR_TARGET=${LLVM_BINARY_DIR}/bin/llvm-ar"
        "NM_FOR_TARGET=${LLVM_BINARY_DIR}/bin/llvm-nm"
        "OBJDUMP_FOR_TARGET=${LLVM_BINARY_DIR}/bin/llvm-objdump"
        "RANLIB_FOR_TARGET=${LLVM_BINARY_DIR}/bin/llvm-ranlib"
        "READELF_FOR_TARGET=${LLVM_BINARY_DIR}/bin/llvm-readelf"
        "STRIP_FOR_TARGET=${LLVM_BINARY_DIR}/bin/llvm-strip"
        "CFLAGS_FOR_TARGET=${flags} ${newlib_optim_flags} ${lib_compile_flags} -Wno-error=implicit-function-declaration -D__USES_INITFINI__ -U_HAVE_INIT_FINI"
        "CCASFLAGS=${flags} ${newlib_optim_flags} ${lib_compile_flags} -Wno-error=implicit-function-declaration -D__USES_INITFINI__ -U_HAVE_INIT_FINI"
    )

    include(ProcessorCount)
    set(make_flags)
    ProcessorCount(nproc)
    if(NOT nproc EQUAL 0)
        set(make_flags -j${nproc})
    endif()

    # Newlib does not recognize the target triple spelled as it is, hence we
    # must correct it.
    if(target_triple STREQUAL "aarch64-unknown-none-elf")
      set(newlib_target_triple "aarch64-none-elf")
    else()
      set(newlib_target_triple "${target_triple}")
    endif()

    ExternalProject_Add(
        ${C_LIBRARY}
        STAMP_DIR ${PROJECT_PREFIX}/${C_LIBRARY}/${VARIANT_BUILD_ID}/stamp
        BINARY_DIR ${PROJECT_PREFIX}/${C_LIBRARY}/${VARIANT_BUILD_ID}/build
        DOWNLOAD_DIR ${PROJECT_PREFIX}/${C_LIBRARY}/${VARIANT_BUILD_ID}/dl
        TMP_DIR ${PROJECT_PREFIX}/${C_LIBRARY}/${VARIANT_BUILD_ID}/tmp
        SOURCE_DIR ${newlib_SOURCE_DIR}
        INSTALL_DIR ${TEMP_LIB_DIR}
        CONFIGURE_COMMAND
            ${CMAKE_COMMAND} -E env ${build_env}
            <SOURCE_DIR>/configure
            --target=${newlib_target_triple}
            --prefix "${TEMP_LIB_DIR}"
            --exec_prefix <BINARY_DIR>/tmpinstall
            ${newlib_flags}
        BUILD_COMMAND
            ${CMAKE_COMMAND} -E env ${build_env}
            make ${make_flags}
            &&
            "${LLVM_BINARY_DIR}/bin/llvm-ar" rcs
            <BINARY_DIR>/${newlib_target_triple}/libgloss/${cpu_family}/libcrt0-rdimon.a
            <BINARY_DIR>/${newlib_target_triple}/libgloss/${cpu_family}/rdimon-crt0.o
            &&
            "${LLVM_BINARY_DIR}/bin/llvm-ar" rcs
            <BINARY_DIR>/${newlib_target_triple}/libgloss/${cpu_family}/libcrt0-nosys.a
            <BINARY_DIR>/${newlib_target_triple}/libgloss/${cpu_family}/crt0.o
        INSTALL_COMMAND
            make install
            &&
            ${CMAKE_COMMAND} -E copy_directory
            <BINARY_DIR>/tmpinstall/${newlib_target_triple}
            ${TEMP_LIB_DIR}
            &&
            ${CMAKE_COMMAND} -E copy
            <BINARY_DIR>/${newlib_target_triple}/libgloss/${cpu_family}/libcrt0-rdimon.a
            ${TEMP_LIB_DIR}/lib
            &&
            ${CMAKE_COMMAND} -E copy
            <BINARY_DIR>/${newlib_target_triple}/libgloss/${cpu_family}/libcrt0-nosys.a
            ${TEMP_LIB_DIR}/lib
        # FIXME: TEST_COMMAND?
        USES_TERMINAL_CONFIGURE TRUE
        USES_TERMINAL_BUILD TRUE
        USES_TERMINAL_INSTALL TRUE
        # Always run the build command so that incremental builds are correct.
        CONFIGURE_HANDLED_BY_BUILD TRUE
        TEST_EXCLUDE_FROM_MAIN TRUE
        STEP_TARGETS configure build install # FIXME: test?
    )
endif()

###############################################################################
# llvmlibc
###############################################################################

# Load the configured LLVM-libc entrypoints and resolve the routines requested
# by LLVM_LIBC_SUBARCHIVE_ENTRYPOINTS to their fully qualified target names.
# The resulting list is returned to the caller through output_variable.
function(get_llvmlibc_subarchive_entrypoints output_variable)
    set(entrypoint_config_path
        "${TOOLCHAIN_SOURCE_DIR}/${LLVM_LIBC_ENTRYPOINT_CONFIG_PATH}")
    if(NOT EXISTS "${entrypoint_config_path}/entrypoints.txt")
        message(FATAL_ERROR
            "LLVM-libc entrypoint configuration not found: "
            "${entrypoint_config_path}/entrypoints.txt")
    endif()

    set(TARGET_LLVMLIBC_ENTRYPOINTS "")
    set(TARGET_LIBC_ENTRYPOINTS "")
    set(TARGET_LIBM_ENTRYPOINTS "")
    set(TARGET_LIBMVEC_ENTRYPOINTS "")
    set(LIBC_SOURCE_DIR "${llvmproject_src_dir}/libc")
    include("${entrypoint_config_path}/entrypoints.txt")

    set(resolved_entrypoints "")
    # Treat "*" as a request to include every entrypoint from the configuration.
    if("*" IN_LIST LLVM_LIBC_SUBARCHIVE_ENTRYPOINTS)
        set(resolved_entrypoints ${TARGET_LLVMLIBC_ENTRYPOINTS})
    else()
        # Match each requested routine name against the final component of the
        # fully qualified entrypoints provided by the configuration.
        foreach(routine IN LISTS LLVM_LIBC_SUBARCHIVE_ENTRYPOINTS)
            set(routine_matches "")
            foreach(entrypoint IN LISTS TARGET_LLVMLIBC_ENTRYPOINTS)
                string(REGEX REPLACE "^.*\\." "" entrypoint_routine
                    "${entrypoint}")
                if(entrypoint_routine STREQUAL routine)
                    list(APPEND routine_matches "${entrypoint}")
                endif()
            endforeach()
            # Reject unknown routines instead of silently creating an
            # incomplete subarchive.
            if(NOT routine_matches)
                message(FATAL_ERROR
                    "LLVM_LIBC_SUBARCHIVE_ENTRYPOINTS routine '${routine}' "
                    "is not present in ${entrypoint_config_path}/entrypoints.txt")
            endif()
            list(APPEND resolved_entrypoints ${routine_matches})
        endforeach()
    endif()
    list(REMOVE_DUPLICATES resolved_entrypoints)

    set(${output_variable} ${resolved_entrypoints} PARENT_SCOPE)
endfunction()

# Build the command used to run only the hermetic tests belonging to a minor
# LLVM-libc variant. Test targets and lit directories are derived from the
# resolved llvmlibc_subarchive_entrypoints list, and the command is returned
# to the caller through output_variable.
function(make_llvmlibc_minor_variant_lit_command output_variable)
    separate_arguments(lit_args_list NATIVE_COMMAND "${llvmlibc_lit_args}")

    set(lit_test_dirs "")
    set(lit_build_targets "")
    # Convert each fully qualified entrypoint into its corresponding source
    # directory, test name, and hermetic test build target.
    foreach(entrypoint IN LISTS llvmlibc_subarchive_entrypoints)
        if(entrypoint MATCHES "^libc\\.src\\.(.+)\\.[^.]+$")
            set(test_dir "${CMAKE_MATCH_1}")
            set(test_dir_for_target "${test_dir}")
            string(REPLACE "." "/" test_dir "${test_dir}")
            string(REGEX REPLACE "^.*\\.([^.]+)$" "\\1" test_name
                "${entrypoint}")
            set(test_cmake_path
                "${llvmproject_src_dir}/libc/test/src/${test_dir}/CMakeLists.txt")
            # Some entrypoints do not have a standalone test, so include only
            # tests that have both a source file and a CMake definition.
            if(EXISTS "${llvmproject_src_dir}/libc/test/src/${test_dir}/${test_name}_test.cpp"
                    AND EXISTS "${test_cmake_path}")
                set(test_target_name "${test_name}_test")
                list(APPEND lit_test_dirs
                    <BINARY_DIR>/libc/test/src/${test_dir})
                list(APPEND lit_build_targets
                    "libc.test.src.${test_dir_for_target}.${test_target_name}.__build__")
            endif()
        endif()
    endforeach()
    list(REMOVE_DUPLICATES lit_test_dirs)
    list(REMOVE_DUPLICATES lit_build_targets)

    if(NOT lit_build_targets)
        message(FATAL_ERROR
            "No LLVM-libc hermetic test targets could be derived from "
            "LLVM_LIBC_SUBARCHIVE_ENTRYPOINTS")
    endif()

    set(${output_variable}
        "${CMAKE_COMMAND}" --build <BINARY_DIR> --target ${lit_build_targets}
        # Match check-libc's working directory so relative lit output paths
        # also match the directory used by update-xml-suitename.py.
        COMMAND "${CMAKE_COMMAND}" -E chdir <BINARY_DIR>/libc/test
            ${Python3_EXECUTABLE} ${external_lit_path}
            ${lit_args_list} ${lit_test_dirs}
        PARENT_SCOPE
    )
endfunction()

if(C_LIBRARY STREQUAL llvmlibc)
    set(llvmlibc_subarchive_entrypoints "")
    if(LLVM_LIBC_ENABLE_MINOR_VARIANT)
        get_llvmlibc_subarchive_entrypoints(
            llvmlibc_subarchive_entrypoints
        )
    endif()

    set(test_cmd "${lit_test_executor} @BINARY@")
    set(lib_compile_flags "${lib_compile_flags} -Wno-error=atomic-alignment")

    # We want to set LIBC_MATH_ASSUME_ROUND_NEAREST_ONLY in the
    # LIBC_CONF_MATH_OPTIMIZATIONS setting, in addition to all the bit
    # flags set by the default baremetal/config.json. So find out what
    # those flags are.
    file(READ ${llvmproject_src_dir}/libc/config/baremetal/config.json
      baremetal_config_json)
    string(JSON libc_math_opt GET "${baremetal_config_json}"
      math LIBC_CONF_MATH_OPTIMIZATIONS value)
    set(libc_math_opt
      "(${libc_math_opt} | LIBC_MATH_ASSUME_ROUND_NEAREST_ONLY)")

    set(llvmlibc_lit_args "${LLVM_LIT_ARGS}")
    if(ENABLE_LIBC_TESTS)
        # Generate xfails for llvmlibc.
        set(llvmlibc_lit_xfails_path "${CMAKE_CURRENT_BINARY_DIR}/${VARIANT}_llvmlibc_lit_xfails.txt")
        add_custom_target(
            llvmlibc-xfail-lit-args
            COMMAND ${Python3_EXECUTABLE}
                ${CMAKE_CURRENT_SOURCE_DIR}/test-support/xfails.py
                --variant ${VARIANT}
                --project llvmlibc
                --libc ${C_LIBRARY}
                --output-args ${llvmlibc_lit_xfails_path}
        )
        set(llvmlibc_lit_args "@${llvmlibc_lit_xfails_path} ${llvmlibc_lit_args}")
    endif()

    set(common_llvmlibc_cmake_args
        -DCMAKE_AR=${LLVM_BINARY_DIR}/bin/llvm-ar${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_ASM_COMPILER=${LLVM_BINARY_DIR}/bin/clang${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_ASM_COMPILER_TARGET=${target_triple}
        -DCMAKE_ASM_FLAGS=${lib_compile_flags}
        -DCMAKE_BUILD_TYPE=${LIBRARY_CMAKE_BUILD_TYPE}
        -DCMAKE_CXX_COMPILER=${LLVM_BINARY_DIR}/bin/clang++${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_CXX_COMPILER_TARGET=${target_triple}
        -DCMAKE_CXX_FLAGS=${lib_compile_flags}
        -DCMAKE_C_COMPILER=${LLVM_BINARY_DIR}/bin/clang${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_C_COMPILER_TARGET=${target_triple}
        -DCMAKE_C_FLAGS=${lib_compile_flags}
        -DCMAKE_INSTALL_MESSAGE=${CMAKE_INSTALL_MESSAGE}
        -DCMAKE_INSTALL_PREFIX=<INSTALL_DIR>
        -DCMAKE_NM=${LLVM_BINARY_DIR}/bin/llvm-nm${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_RANLIB=${LLVM_BINARY_DIR}/bin/llvm-ranlib${CMAKE_EXECUTABLE_SUFFIX}
        # Let CMake know we're cross-compiling
        -DCMAKE_SYSTEM_NAME=Generic
        -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY
        -DLLVM_LIBC_ENABLE_MINOR_VARIANT=${LLVM_LIBC_ENABLE_MINOR_VARIANT}
    )
    if(LLVM_LIBC_ENABLE_MINOR_VARIANT)
        list(APPEND common_llvmlibc_cmake_args
            -DLLVM_LIBC_SUBARCHIVE_NAME=${LLVM_LIBC_SUBARCHIVE_NAME})
        # ExternalProject uses ',' as its list separator below. Encode the CMake
        # list here so it reaches the LLVM libc configure as one -D argument and
        # is restored to a semicolon-separated list there.
        list(JOIN llvmlibc_subarchive_entrypoints ","
            llvmlibc_subarchive_entrypoints_arg)
        list(APPEND common_llvmlibc_cmake_args
            -DLLVM_LIBC_SUBARCHIVE_ENTRYPOINTS=${llvmlibc_subarchive_entrypoints_arg})
    endif()

    ExternalProject_Add(
        llvmlibc
        STAMP_DIR ${PROJECT_PREFIX}/llvmlibc/${VARIANT_BUILD_ID}/stamp
        BINARY_DIR ${PROJECT_PREFIX}/llvmlibc/${VARIANT_BUILD_ID}/build
        DOWNLOAD_DIR ${PROJECT_PREFIX}/llvmlibc/${VARIANT_BUILD_ID}/dl
        TMP_DIR ${PROJECT_PREFIX}/llvmlibc/${VARIANT_BUILD_ID}/tmp
        SOURCE_DIR ${llvmproject_src_dir}/runtimes
        INSTALL_DIR llvmlibc/install
        CMAKE_ARGS
        ${compiler_launcher_cmake_args}
        ${common_llvmlibc_cmake_args}
        -DLIBC_TARGET_TRIPLE=${target_triple}
        -DLIBC_CONF_ERRNO_MODE=LIBC_ERRNO_MODE_SHARED
        -DLIBC_CONF_PRINTF_DISABLE_FLOAT=OFF
        -DLIBC_CONF_PRINTF_FLOAT_TO_STR_USE_FLOAT320=ON
        -DLIBC_CONF_PRINTF_MODULAR=ON
        "-DLIBC_CONF_MATH_OPTIMIZATIONS=${libc_math_opt}"
        -DLLVM_CMAKE_DIR=${LLVM_BINARY_DIR}/lib/cmake/llvm
        -DLLVM_ENABLE_PER_TARGET_RUNTIME_DIR=ON
        -DLLVM_ENABLE_RUNTIMES=libc
        -DLLVM_LIBC_ALL_HEADERS=ON
        -DLLVM_LIBC_FULL_BUILD=ON
        -DLLVM_LIBC_HERMETIC_TEST_USE_INTERNAL_STARTUP=OFF
        -DLIBC_TEST_COMPILE_OPTIONS_DEFAULT=${llvmlibc_test_compile_options_default}
        -DLIBC_TEST_LINK_OPTIONS_DEFAULT=${llvmlibc_test_link_options_default}
        -DLIBC_TEST_BUILTINS_LIBRARY=${LIBC_TEST_BUILTINS_LIBRARY}
        -DLIBC_TEST_CMD=${test_cmd}
        -DLIBC_TEST_HERMETIC_ONLY=ON
        -DLLVM_EXTERNAL_LIT=${external_lit_path}
        -DLLVM_LIT_ARGS=${llvmlibc_lit_args}
        STEP_TARGETS configure build install
        USES_TERMINAL_CONFIGURE TRUE
        USES_TERMINAL_BUILD TRUE
        USES_TERMINAL_INSTALL TRUE
        LIST_SEPARATOR ,
        CONFIGURE_HANDLED_BY_BUILD TRUE
        INSTALL_COMMAND ${CMAKE_COMMAND} --install .
        # Copy llvm-libc lib directory, moving libraries out of their
        # target-specific subdirectory.
        COMMAND
            ${CMAKE_COMMAND}
            -E copy_directory
            <INSTALL_DIR>/lib/${target_triple}
            "${TEMP_LIB_DIR}/lib"
        # Also copy the includes from their target-specific subdirectory.
        COMMAND
            ${CMAKE_COMMAND}
            -E copy_directory
            <INSTALL_DIR>/include/${target_triple}
            "${TEMP_LIB_DIR}/include"
    )

    ExternalProject_Add(
        llvmlibc-support
        STAMP_DIR ${PROJECT_PREFIX}/llvmlibc-support/${VARIANT_BUILD_ID}/stamp
        BINARY_DIR ${PROJECT_PREFIX}/llvmlibc-support/${VARIANT_BUILD_ID}/build
        DOWNLOAD_DIR ${PROJECT_PREFIX}/llvmlibc-support/${VARIANT_BUILD_ID}/dl
        TMP_DIR ${PROJECT_PREFIX}/llvmlibc-support/${VARIANT_BUILD_ID}/tmp
        SOURCE_DIR ${TOOLCHAIN_SOURCE_DIR}/llvmlibc-support
        INSTALL_DIR ${TEMP_LIB_DIR}
        DEPENDS ${lib_tool_dependencies} llvmlibc-install
        CMAKE_ARGS
        ${compiler_launcher_cmake_args}
        ${common_llvmlibc_cmake_args}
        -DBOOT_FLASH_ADDRESS=${BOOT_FLASH_ADDRESS}
        -DBOOT_FLASH_SIZE=${BOOT_FLASH_SIZE}
        -DFLASH_ADDRESS=${FLASH_ADDRESS}
        -DFLASH_SIZE=${FLASH_SIZE}
        -DRAM_ADDRESS=${RAM_ADDRESS}
        -DRAM_SIZE=${RAM_SIZE}
        -DSTACK_SIZE=${STACK_SIZE}
        -DLLVMLIBC_SUPPORT_ENABLE_DUMMYPACKEYS=${enable_dummypackeys}
        -DLLVM_USE_RELATIVE_PATHS_IN_MACROS=${LLVM_USE_RELATIVE_PATHS_IN_MACROS}
        STEP_TARGETS build install
        USES_TERMINAL_CONFIGURE TRUE
        USES_TERMINAL_BUILD TRUE
        USES_TERMINAL_INSTALL TRUE
        USES_TERMINAL_TEST TRUE
        LIST_SEPARATOR ,
        CONFIGURE_HANDLED_BY_BUILD TRUE
    )

    if(ENABLE_LIBC_TESTS)
        add_custom_target(check-llvmlibc)
        add_custom_target(check-llvmlibc-lit)
        add_dependencies(check-all check-llvmlibc)

        set(llvmlibc_check_lit_command
            "${CMAKE_COMMAND}" --build <BINARY_DIR> --target check-libc
        )
        if(LLVM_LIBC_ENABLE_MINOR_VARIANT)
            make_llvmlibc_minor_variant_lit_command(
                llvmlibc_check_lit_command
            )
        endif()

        ExternalProject_Add_Step(
            llvmlibc
            check
            COMMAND "${CMAKE_COMMAND}" --build <BINARY_DIR> --target libc-hermetic-tests -- -k 0 || true
            DEPENDEES install
            USES_TERMINAL TRUE
            EXCLUDE_FROM_MAIN TRUE
            ALWAYS TRUE
        )

        ExternalProject_Add_Step(
            llvmlibc
            check-lit
            COMMAND ${llvmlibc_check_lit_command}
            COMMAND ${Python3_EXECUTABLE}
            ${CMAKE_CURRENT_SOURCE_DIR}/test-support/update-xml-suitename.py
            --dir <BINARY_DIR>/libc/test
            --testsuite libc-${variant_xml_name}
            DEPENDEES install
            USES_TERMINAL TRUE
            EXCLUDE_FROM_MAIN TRUE
            ALWAYS TRUE
        )

        ExternalProject_Add_StepTargets(llvmlibc check)
        ExternalProject_Add_StepTargets(llvmlibc check-lit)
        set(llvmlibc_test_dependencies
            llvmlibc-build
            llvmlibc-support-build
            cxxlibs-install
        )
        if(NOT LLVM_LIBC_ENABLE_MINOR_VARIANT)
            list(APPEND llvmlibc_test_dependencies compiler_rt-install)
        endif()

        ExternalProject_Add_StepDependencies(
            llvmlibc
            check
            ${llvmlibc_test_dependencies}
        )
        ExternalProject_Add_StepDependencies(
            llvmlibc
            check-lit
            ${llvmlibc_test_dependencies}
            llvmlibc-xfail-lit-args
        )
        
        add_dependencies(check-llvmlibc llvmlibc-check-lit)
    endif()
endif()

add_dependencies(clib-configure ${C_LIBRARY}-configure)
add_dependencies(clib-build ${C_LIBRARY}-build)
add_dependencies(clib-install ${C_LIBRARY}-install)

###############################################################################
# runtimes (libcxx, libcxxabi, libunwind)
###############################################################################

if(ENABLE_CXX_LIBS)
    set(runtime_test_extra_compile_flags "")
    if(C_LIBRARY STREQUAL picolibc)
        set(runtime_test_extra_compile_flags "-include picolibc.h")
        set(cxxlibs_extra_cmake_options
            -DLIBCXXABI_ENABLE_THREADS=OFF
            -DLIBCXX_ENABLE_MONOTONIC_CLOCK=OFF
            -DLIBCXX_ENABLE_RANDOM_DEVICE=OFF
            -DLIBCXX_ENABLE_THREADS=OFF
            -DLIBCXX_ENABLE_WIDE_CHARACTERS=OFF
            -DLIBUNWIND_ENABLE_THREADS=OFF
            -DLIBCXXABI_ENABLE_EXCEPTIONS=${ENABLE_EXCEPTIONS}
            -DLIBCXXABI_ENABLE_STATIC_UNWINDER=${ENABLE_EXCEPTIONS}
            -DLIBCXX_ENABLE_EXCEPTIONS=${ENABLE_EXCEPTIONS}
            -DLIBCXX_ENABLE_RTTI=${ENABLE_RTTI}
            -DRUNTIMES_USE_LIBC=picolibc
        )
    elseif(C_LIBRARY STREQUAL llvmlibc)
        set(cxxlibs_extra_cmake_options
            -DLIBCXXABI_ENABLE_THREADS=OFF
            -DLIBCXX_ENABLE_MONOTONIC_CLOCK=OFF
            -DLIBCXX_ENABLE_RANDOM_DEVICE=OFF
            -DLIBCXX_ENABLE_THREADS=OFF
            -DLIBCXX_ENABLE_WIDE_CHARACTERS=OFF
            -DLIBCXX_ENABLE_FILESYSTEM=OFF
            -DLIBCXX_ENABLE_LOCALIZATION=ON
            -DLIBCXX_ENABLE_UNICODE=OFF
            -DLIBCXX_HAS_RT_LIB=OFF
            -DLIBUNWIND_ENABLE_THREADS=OFF
            -DLIBCXXABI_ENABLE_EXCEPTIONS=${ENABLE_EXCEPTIONS}
            -DLIBCXXABI_ENABLE_STATIC_UNWINDER=${ENABLE_EXCEPTIONS}
            -DLIBCXX_ENABLE_EXCEPTIONS=${ENABLE_EXCEPTIONS}
            -DLIBCXX_ENABLE_RTTI=${ENABLE_RTTI}
            -DRUNTIMES_USE_LIBC=llvm-libc
            )
            set(lib_compile_flags "${lib_compile_flags} -D_LIBCPP_PRINT=1")
    elseif(C_LIBRARY MATCHES "^newlib")
        set(cxxlibs_extra_cmake_options
            -DLIBCXXABI_ENABLE_THREADS=OFF
            -DLIBCXX_ENABLE_MONOTONIC_CLOCK=OFF
            -DLIBCXX_ENABLE_RANDOM_DEVICE=OFF
            -DLIBCXX_ENABLE_THREADS=OFF
            -DLIBUNWIND_ENABLE_THREADS=OFF
            -DLIBCXXABI_ENABLE_EXCEPTIONS=${ENABLE_EXCEPTIONS}
            -DLIBCXXABI_ENABLE_STATIC_UNWINDER=${ENABLE_EXCEPTIONS}
            -DLIBCXX_ENABLE_EXCEPTIONS=${ENABLE_EXCEPTIONS}
            -DLIBCXX_ENABLE_RTTI=${ENABLE_RTTI}
            -DRUNTIMES_USE_LIBC=newlib
        )

        if(C_LIBRARY STREQUAL newlib-nano)
            set(lib_compile_flags "${lib_compile_flags} -Oz")
        endif()

        if(C_LIBRARY STREQUAL newlib-nano AND NOT TARGET_ARCH MATCHES "^aarch64")
            set(cxxlibs_extra_cmake_options
                ${cxxlibs_extra_cmake_options}
                -DLIBCXX_ENABLE_WIDE_CHARACTERS=OFF
            )
        else()
            set(cxxlibs_extra_cmake_options
                ${cxxlibs_extra_cmake_options}
                -DLIBCXX_ENABLE_WIDE_CHARACTERS=ON
            )
        endif()
    endif()

    if(ENABLE_LIBCXX_TESTS AND (C_LIBRARY STREQUAL picolibc OR C_LIBRARY STREQUAL llvmlibc))
        set(libcxx_lit_xfails_path "${CMAKE_CURRENT_BINARY_DIR}/${VARIANT}_libcxx_lit_xfails.txt")
        set(libcxx_lit_args "@${libcxx_lit_xfails_path} ${LLVM_LIT_ARGS}")
        set(cxxlibs_test_cmake_options
            -DLIBCXX_TEST_CONFIG=${CMAKE_CURRENT_SOURCE_DIR}/test-support/llvm-libc++-embedded.cfg.in
            -DLIBCXX_TEST_PARAMS=executor=${lit_test_executor}
            -DLIBCXXABI_TEST_CONFIG=${CMAKE_CURRENT_SOURCE_DIR}/test-support/llvm-libc++abi-embedded.cfg.in
            -DLIBCXXABI_TEST_PARAMS=executor=${lit_test_executor}
            -DLIBUNWIND_TEST_CONFIG=${CMAKE_CURRENT_SOURCE_DIR}/test-support/llvm-libunwind-embedded.cfg.in
            -DLIBUNWIND_TEST_PARAMS=executor=${lit_test_executor}
            -DRUNTIME_TEST_ARCH_FLAGS=${compile_arch_flags}
            -DRUNTIME_LIBC=${C_LIBRARY}
            -DRUNTIME_TEST_LINK_FLAGS=${runtime_test_link_flags}
            -DRUNTIME_TEST_EXTRA_COMPILE_FLAGS=${runtime_test_extra_compile_flags}
            -DLLVM_LIT_ARGS=${libcxx_lit_args}
            -DLLVM_EXTERNAL_LIT=${external_lit_path}
        )
    endif()

    ExternalProject_Add(
        cxxlibs
        STAMP_DIR ${PROJECT_PREFIX}/cxxlibs/${VARIANT_BUILD_ID}/stamp
        BINARY_DIR ${PROJECT_PREFIX}/cxxlibs/${VARIANT_BUILD_ID}/build
        DOWNLOAD_DIR ${PROJECT_PREFIX}/cxxlibs/${VARIANT_BUILD_ID}/dl
        TMP_DIR ${PROJECT_PREFIX}/cxxlibs/${VARIANT_BUILD_ID}/tmp
        SOURCE_DIR ${llvmproject_src_dir}/runtimes
        INSTALL_DIR ${TEMP_LIB_DIR}
        DEPENDS compiler_rt-install clib-install
        CMAKE_ARGS
        ${compiler_launcher_cmake_args}
        -DCMAKE_AR=${LLVM_BINARY_DIR}/bin/llvm-ar${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_ASM_FLAGS=${lib_compile_flags}
        -DCMAKE_BUILD_TYPE=${LIBRARY_CMAKE_BUILD_TYPE}
        -DCMAKE_CXX_COMPILER=${LLVM_BINARY_DIR}/bin/clang++${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_CXX_COMPILER_TARGET=${target_triple}
        -DCMAKE_CXX_FLAGS=${lib_compile_flags}
        -DCMAKE_C_COMPILER=${LLVM_BINARY_DIR}/bin/clang${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_C_COMPILER_TARGET=${target_triple}
        -DCMAKE_C_FLAGS=${lib_compile_flags}
        -DCMAKE_INSTALL_MESSAGE=${CMAKE_INSTALL_MESSAGE}
        -DCMAKE_INSTALL_PREFIX=${TEMP_LIB_DIR}
        -DCMAKE_NM=${LLVM_BINARY_DIR}/bin/llvm-nm${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_RANLIB=${LLVM_BINARY_DIR}/bin/llvm-ranlib${CMAKE_EXECUTABLE_SUFFIX}
        # Let CMake know we're cross-compiling
        -DCMAKE_SYSTEM_NAME=Generic
        -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY
        -DLIBCXXABI_BAREMETAL=ON
        -DLIBCXXABI_SILENT_TERMINATE=ON
        -DLIBCXXABI_ENABLE_ASSERTIONS=OFF
        -DLIBCXXABI_ENABLE_SHARED=OFF
        -DLIBCXXABI_ENABLE_STATIC=ON
        -DLIBCXXABI_LIBCXX_INCLUDES="${TEMP_LIB_DIR}/include/c++/v1"
        -DLIBCXXABI_USE_COMPILER_RT=ON
        -DLIBCXXABI_USE_LLVM_UNWINDER=ON
        -DLIBCXXABI_SHARED_OUTPUT_NAME="c++abi-shared"
        -DLIBCXX_ABI_UNSTABLE=ON
        -DLIBCXX_CXX_ABI=libcxxabi
        -DLIBCXX_STATICALLY_LINK_ABI_IN_STATIC_LIBRARY=ON
        -DLIBCXX_ENABLE_FILESYSTEM=OFF
        -DLIBCXX_ENABLE_SHARED=OFF
        -DLIBCXX_ENABLE_STATIC=ON
        # Avoid using __libcpp_verbose_abort from libcxx/include/__verbose_abort
        # to save code size.
        # $<COMMA> keeps the comma from being replaced by LIST_SEPARATOR below.
        "-DLIBCXX_EXTRA_SITE_DEFINES=_LIBCPP_VERBOSE_ABORT(...)=(decltype((void)(__VA_ARGS__))()$<COMMA>__builtin_abort())"
        -DLIBCXX_INCLUDE_BENCHMARKS=OFF
        -DLIBCXX_SHARED_OUTPUT_NAME="c++-shared"
        -DLIBUNWIND_ENABLE_ASSERTIONS=OFF
        -DLIBUNWIND_ENABLE_SHARED=OFF
        -DLIBUNWIND_ENABLE_STATIC=ON
        -DLIBUNWIND_IS_BAREMETAL=ON
        -DLIBUNWIND_REMEMBER_HEAP_ALLOC=ON
        -DLIBUNWIND_USE_COMPILER_RT=ON
        -DLIBUNWIND_SHARED_OUTPUT_NAME="unwind-shared"
        -DLLVM_LIT_ARGS=${LLVM_LIT_ARGS}
        -DLLVM_ENABLE_RUNTIMES=libcxxabi,libcxx,libunwind
        -DRUNTIME_VARIANT_NAME=${VARIANT}
        -DRUNTIME_LIBC_NAME=${C_LIBRARY}
        ${cxxlibs_extra_cmake_options}
        ${cxxlibs_test_cmake_options}
        STEP_TARGETS configure build install
        USES_TERMINAL_CONFIGURE TRUE
        USES_TERMINAL_BUILD TRUE
        USES_TERMINAL_INSTALL TRUE
        LIST_SEPARATOR ,
        CONFIGURE_HANDLED_BY_BUILD TRUE
    )
    add_custom_target(check-cxx)
    add_dependencies(check-all check-cxx)
    add_custom_target(check-cxxabi)
    add_dependencies(check-all check-cxxabi)
    add_custom_target(check-unwind)
    add_dependencies(check-all check-unwind)
    if(ENABLE_LIBCXX_TESTS)
        foreach(check_target cxx cxxabi unwind)
            ExternalProject_Add_Step(
                cxxlibs
                check-${check_target}
                COMMAND ${Python3_EXECUTABLE}
                    ${CMAKE_CURRENT_SOURCE_DIR}/test-support/xfails.py
                    --variant ${VARIANT}
                    --project lib${check_target}
                    --libc ${C_LIBRARY}
                    --output-args ${libcxx_lit_xfails_path}
                COMMAND "${CMAKE_COMMAND}" --build <BINARY_DIR> --target check-${check_target}
                USES_TERMINAL TRUE
                EXCLUDE_FROM_MAIN TRUE
                ALWAYS TRUE
            )
            ExternalProject_Add_StepTargets(cxxlibs check-${check_target})
            ExternalProject_Add_StepDependencies(
                cxxlibs
                check-${check_target}
                cxxlibs-install
            )
            add_dependencies(check-${check_target} cxxlibs-check-${check_target})
        endforeach()
    endif()

else() # if not ENABLE_CXX_LIBS

    # The parent arm-multilib cmake script will still want to invoke
    # build targets like 'cxxlibs-configure', whether we actually have
    # C++ libraries or not. So we should define them, even if they
    # don't do anything.
    add_custom_target(cxxlibs-configure)
    add_custom_target(cxxlibs-build)
    add_custom_target(cxxlibs-install)
endif()

###############################################################################
# shared support libraries
###############################################################################

if(ENABLE_CXX_LIBS)
    set(shared_support_cmake_args)
    if(target_supports_lock_free_atomics)
        list(APPEND shared_support_cmake_args -DENABLE_SHARED_SUPPORT_ATOMIC_FALLBACK=OFF)
    else()
        list(APPEND shared_support_cmake_args -DENABLE_SHARED_SUPPORT_ATOMIC_FALLBACK=ON)
    endif()

    ExternalProject_Add(
        shared-support
        STAMP_DIR ${PROJECT_PREFIX}/shared-support/${VARIANT_BUILD_ID}/stamp
        BINARY_DIR ${PROJECT_PREFIX}/shared-support/${VARIANT_BUILD_ID}/build
        DOWNLOAD_DIR ${PROJECT_PREFIX}/shared-support/${VARIANT_BUILD_ID}/dl
        TMP_DIR ${PROJECT_PREFIX}/shared-support/${VARIANT_BUILD_ID}/tmp
        SOURCE_DIR ${TOOLCHAIN_SOURCE_DIR}/shared-support
        INSTALL_DIR ${TEMP_LIB_DIR}
        DEPENDS cxxlibs-install
        CMAKE_ARGS
        ${compiler_launcher_cmake_args}
        -DCMAKE_AR=${LLVM_BINARY_DIR}/bin/llvm-ar${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_ASM_COMPILER=${LLVM_BINARY_DIR}/bin/clang${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_ASM_COMPILER_TARGET=${target_triple}
        -DCMAKE_ASM_FLAGS=${lib_compile_flags}
        -DCMAKE_BUILD_TYPE=${LIBRARY_CMAKE_BUILD_TYPE}
        -DCMAKE_CXX_COMPILER=${LLVM_BINARY_DIR}/bin/clang++${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_CXX_COMPILER_TARGET=${target_triple}
        -DCMAKE_CXX_FLAGS=${lib_compile_flags}
        -DCMAKE_C_COMPILER=${LLVM_BINARY_DIR}/bin/clang${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_C_COMPILER_TARGET=${target_triple}
        -DCMAKE_C_FLAGS=${lib_compile_flags}
        -DCMAKE_INSTALL_MESSAGE=${CMAKE_INSTALL_MESSAGE}
        -DCMAKE_INSTALL_PREFIX=<INSTALL_DIR>
        -DCMAKE_NM=${LLVM_BINARY_DIR}/bin/llvm-nm${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_RANLIB=${LLVM_BINARY_DIR}/bin/llvm-ranlib${CMAKE_EXECUTABLE_SUFFIX}
        -DCMAKE_SYSTEM_NAME=Generic
        -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY
        ${shared_support_cmake_args}
        -DLLVM_USE_RELATIVE_PATHS_IN_MACROS=${LLVM_USE_RELATIVE_PATHS_IN_MACROS}
        STEP_TARGETS build install
        USES_TERMINAL_CONFIGURE TRUE
        USES_TERMINAL_BUILD TRUE
        USES_TERMINAL_INSTALL TRUE
        LIST_SEPARATOR ,
        CONFIGURE_HANDLED_BY_BUILD TRUE
    )
else()
    add_custom_target(shared-support-build)
    add_custom_target(shared-support-install)
endif()

if(ENABLE_COMPILER_RT_TESTS)
    ExternalProject_Add_StepDependencies(
        compiler_rt
        check-compiler-rt
        shared-support-install
    )
endif()

if(C_LIBRARY STREQUAL llvmlibc AND ENABLE_LIBC_TESTS)
    ExternalProject_Add_StepDependencies(
        llvmlibc
        check
        shared-support-install
    )
    ExternalProject_Add_StepDependencies(
        llvmlibc
        check-lit
        shared-support-install
    )
endif()

if(ENABLE_LIBCXX_TESTS)
    foreach(check_target check-cxx check-cxxabi check-unwind)
        ExternalProject_Add_StepDependencies(
            cxxlibs
            ${check_target}
            shared-support-install
        )
    endforeach()
endif()

install(
    DIRECTORY ${TEMP_LIB_DIR}/
    DESTINATION .
)
