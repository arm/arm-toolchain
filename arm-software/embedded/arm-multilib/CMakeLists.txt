#
# Copyright (c) 2024-2025, Arm Limited and affiliates.
#
# Part of the Arm Toolchain project, under the Apache License v2.0 with LLVM Exceptions.
# See https://llvm.org/LICENSE.txt for license information.
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#

# CMake build for a multilib layout of library variants, with each
# variant in a subdirectory and a multilib.yaml file to map flags to
# a variant.

cmake_minimum_required(VERSION 3.20)

project(arm-multilib)

# Root directory of the ATfE CMake scripts.
set(TOOLCHAIN_SOURCE_DIR ${CMAKE_CURRENT_SOURCE_DIR}/..)
# Root directory of the llvm-project source.
set(llvmproject_src_dir ${TOOLCHAIN_SOURCE_DIR}/../..)

# Cache variables to be set by user
set(MULTILIB_JSON "" CACHE STRING "JSON file to load library definitions from.")
set(ENABLE_VARIANTS "all" CACHE STRING "Semicolon separated list of variants to build, or \"all\". Must match entries in the json.")
set(C_LIBRARY "llvmlibc" CACHE STRING "Which C library to use.")
set_property(CACHE C_LIBRARY PROPERTY STRINGS picolibc newlib newlib-nano llvmlibc)
set(PROJECT_PREFIX "${CMAKE_BINARY_DIR}/lib-builds" CACHE STRING "Directory to build subprojects in.")
set(LLVM_LIBC_TEST_SYSROOT "${PROJECT_PREFIX}/test-sysroot" CACHE PATH "Build-tree package-style sysroot for LLVM libc tests.")
option(
    NUMERICAL_BUILD_NAMES
    "Instead of using the full variant name to label build directories, use an index number. This may help shorten paths."
    OFF
)
set(LLVM_BINARY_DIR "" CACHE PATH "Path to LLVM toolchain build or install root.")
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
    "" CACHE STRING
    "The directory in which the FVP models are installed. These are not
    included in this repository, but can be downloaded by the script
    fvp/get_fvps.sh"
)
set(FVP_CONFIG_DIR "${TOOLCHAIN_SOURCE_DIR}/fvp/config" CACHE STRING "The directory in which the FVP models are installed.")
option(ENABLE_MULTILIB_HEADER_OPTIMISATION "Enable multilib header optimisation phase" ON)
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
if(NOT CMAKE_GENERATOR MATCHES "Ninja")
    if (ENABLE_PARALLEL_LIB_CONFIG OR ENABLE_PARALLEL_LIB_BUILD)
        message(WARNING "Library build parallelization should only be enabled with the Ninja generator.")
    endif()
endif()

# If a compiler launcher such as ccache has been set, it should be
# passed down to each subproject build.
set(compiler_launcher_cmake_args "")
if(CMAKE_C_COMPILER_LAUNCHER)
    list(APPEND compiler_launcher_cmake_args "-DCMAKE_C_COMPILER_LAUNCHER=${CMAKE_C_COMPILER_LAUNCHER}")
endif()
if(CMAKE_CXX_COMPILER_LAUNCHER)
    list(APPEND compiler_launcher_cmake_args "-DCMAKE_CXX_COMPILER_LAUNCHER=${CMAKE_CXX_COMPILER_LAUNCHER}")
endif()

# Arguments to pass down to the library projects.
foreach(arg
    LLVM_BINARY_DIR
    FVP_INSTALL_DIR
    FVP_CONFIG_DIR
)
    if(${arg})
        list(APPEND passthrough_dirs "-D${arg}=${${arg}}")
    endif()
endforeach()

find_package(Python3 REQUIRED COMPONENTS Interpreter) # needed by fetch_*.cmake

include(ExternalProject)
if(C_LIBRARY STREQUAL picolibc)
    include(${TOOLCHAIN_SOURCE_DIR}/cmake/fetch_picolibc.cmake)
    list(APPEND passthrough_dirs "-DFETCHCONTENT_SOURCE_DIR_PICOLIBC=${FETCHCONTENT_SOURCE_DIR_PICOLIBC}")
elseif(C_LIBRARY MATCHES "^newlib")
    include(${TOOLCHAIN_SOURCE_DIR}/cmake/fetch_newlib.cmake)
    list(APPEND passthrough_dirs "-DFETCHCONTENT_SOURCE_DIR_NEWLIB=${FETCHCONTENT_SOURCE_DIR_NEWLIB}")
endif()

# Target for any dependencies to build the runtimes project.
add_custom_target(runtimes-depends)

# Create one target to run all the tests.
add_custom_target(check-${C_LIBRARY})
add_custom_target(check-compiler-rt)
add_custom_target(check-cxx)
add_custom_target(check-cxxabi)
add_custom_target(check-unwind)

add_custom_target(check-all)
add_dependencies(
    check-all
    check-${C_LIBRARY}
    check-compiler-rt
    check-cxx
    check-cxxabi
    check-unwind
)

if(C_LIBRARY STREQUAL llvmlibc)
    if(ENABLE_MULTILIB_HEADER_OPTIMISATION)
        set(LLVM_LIBC_TEST_SYSROOT_SOURCE_DIR "${CMAKE_CURRENT_BINARY_DIR}/multilib-optimised")
    else()
        set(LLVM_LIBC_TEST_SYSROOT_SOURCE_DIR "${CMAKE_CURRENT_BINARY_DIR}/multilib")
    endif()
    list(APPEND passthrough_dirs "-DLLVM_LIBC_TEST_SYSROOT=${LLVM_LIBC_TEST_SYSROOT}")
    add_custom_target(
        llvmlibc-test-sysroot
        COMMAND ${CMAKE_COMMAND} -E rm -rf "${LLVM_LIBC_TEST_SYSROOT}"
        COMMAND ${CMAKE_COMMAND} -E make_directory "${LLVM_LIBC_TEST_SYSROOT}"
        COMMAND ${CMAKE_COMMAND} -E copy_directory
            "${LLVM_LIBC_TEST_SYSROOT_SOURCE_DIR}"
            "${LLVM_LIBC_TEST_SYSROOT}"
        COMMENT "Generating llvm-libc test sysroot"
    )
endif()

if(ENABLE_PARALLEL_LIB_CONFIG OR ENABLE_PARALLEL_LIB_BUILD)
    # Additional targets to build the variant subprojects in parallel.
    # The build steps can use multible jobs to compile in parallel, but
    # the configuration steps are largely single threaded. This creates a
    # bottleneck if each variant is built in series.
    # It is significantly faster to run all the subproject configuration
    # steps in parallel, run the build steps, then run the next set of
    # configuration steps in parallel, etc.
    set(
        subtargets
        compiler_rt-configure
        compiler_rt-build
        clib-configure
        clib-build
        compiler_rt_profile-configure
        compiler_rt_profile-build
        cxxlibs-configure
        cxxlibs-build
    )
    list(LENGTH subtargets subtarget_count)
    set(subtarget_deps none ${subtargets})
    list(REMOVE_AT subtarget_deps ${subtarget_count})

    foreach(subtarget subtarget_dep IN ZIP_LISTS subtargets subtarget_deps)
        add_custom_target(${subtarget}-all)
        if(NOT subtarget_dep STREQUAL "none")
            add_dependencies(${subtarget}-all ${subtarget_dep}-all)
        endif()
    endforeach()
endif()

# Read the JSON file to load a multilib configuration.
file(READ ${MULTILIB_JSON} multilib_json_str)
string(JSON multilib_defs GET ${multilib_json_str} "libs")

string(JSON lib_count LENGTH ${multilib_defs})
math(EXPR lib_count_dec "${lib_count} - 1")

foreach(lib_idx RANGE ${lib_count_dec})
    string(JSON lib_def GET ${multilib_defs} ${lib_idx})
    string(JSON variant GET ${lib_def} "variant")
    set(additional_cmake_args "")

    # If a variant doesn't support all possible C library
    # options, check if it should be skipped.
    string(JSON variant_support ERROR_VARIABLE json_error GET ${lib_def} "libraries_supported")
    if(NOT variant_support STREQUAL "libraries_supported-NOTFOUND")
        # Replace colons with semi-colons so CMake comprehends the list.
        string(REPLACE "," ";" variant_support ${variant_support})
        if(NOT C_LIBRARY IN_LIST variant_support)
            continue()
        endif()
    endif()

    if(variant IN_LIST ENABLE_VARIANTS OR ENABLE_VARIANTS STREQUAL "all")
        list(APPEND enabled_variants ${variant})
        string(JSON variant_multilib_flags GET ${lib_def} "flags")
        set(variant_group "base_libs")
        # Placeholder libraries won't have a json, so store the error in
        # a variable so a fatal error isn't generated.
        string(JSON variant_json ERROR_VARIABLE json_error GET ${lib_def} "json")

        if(NOT variant_json STREQUAL "json-NOTFOUND")
            # Sort by target triple
            if(variant MATCHES "^aarch64")
                set(parent_dir_name aarch64-none-elf)
            else()
                set(parent_dir_name arm-none-eabi)
            endif()
            set(destination_directory "${CMAKE_CURRENT_BINARY_DIR}/multilib/${parent_dir_name}/${variant}")
            if(NOT ENABLE_MULTILIB_HEADER_OPTIMISATION)
                install(
                    DIRECTORY ${destination_directory}
                    DESTINATION ${parent_dir_name}
                )
            endif()
            set(variant_json_file ${CMAKE_CURRENT_SOURCE_DIR}/json/variants/${variant_json})

            # Read info from the variant specific json.
            file(READ ${variant_json_file} variant_json_str)
            string(JSON test_executor GET ${variant_json_str} "args" "common" "TEST_EXECUTOR")
            if(C_LIBRARY MATCHES "^newlib")
                # Treat newlib variants as newlib for library compatibility.
                # The JSON config does not contain a separate "newlib-nano" section.
                set(json_c_library newlib)
            else()
                set(json_c_library ${C_LIBRARY})
            endif()

            # LLVM libc minor variants contain a subarchive rather than a base
            # C library, so place them in a group named after that subarchive.
            string(JSON llvm_libc_minor_variant ERROR_VARIABLE json_error
                GET ${variant_json_str} "args" ${json_c_library} "LLVM_LIBC_ENABLE_MINOR_VARIANT")
            if(llvm_libc_minor_variant)
                string(JSON llvm_libc_subarchive_name
                    GET ${variant_json_str} "args" ${json_c_library} "LLVM_LIBC_SUBARCHIVE_NAME")
                set(variant_group "${llvm_libc_subarchive_name}_libs")
                string(JSON llvm_libc_base_variant ERROR_VARIABLE json_error
                    GET ${variant_json_str} "args" ${json_c_library} "LLVM_LIBC_BASE_VARIANT")
                if(llvm_libc_base_variant STREQUAL "LLVM_LIBC_BASE_VARIANT-NOTFOUND")
                    message(FATAL_ERROR
                        "LLVM libc minor variant ${variant} does not specify LLVM_LIBC_BASE_VARIANT")
                endif()
                list(APPEND additional_cmake_args
                    "-DLIBC_TEST_BUILTINS_LIBRARY=${LLVM_LIBC_TEST_SYSROOT}/${parent_dir_name}/${llvm_libc_base_variant}/lib/libclang_rt.builtins.a"
                )
                list(APPEND llvm_libc_minor_variants ${variant})
                list(APPEND llvm_libc_base_variants ${llvm_libc_base_variant})
            endif()

            set(enable_vars
                ENABLE_CXX_LIBS
            )
            # The multilib project can be configured to disable QEMU and/or FVP
            # testing, which will need to override the settings from the json.
            if((test_executor STREQUAL "qemu" AND NOT ${ENABLE_QEMU_TESTING}) OR (test_executor STREQUAL "fvp" AND NOT ${ENABLE_FVP_TESTING}))
                list(APPEND additional_cmake_args "-DENABLE_LIBC_TESTS=OFF" "-DENABLE_COMPILER_RT_TESTS=OFF" "-DENABLE_LIBCXX_TESTS=OFF")
                set(read_ENABLE_LIBC_TESTS "OFF")
                set(read_ENABLE_COMPILER_RT_TESTS "OFF")
                set(read_ENABLE_LIBCXX_TESTS "OFF")
            else()
                list(APPEND enable_vars
                    ENABLE_LIBC_TESTS
                    ENABLE_COMPILER_RT_TESTS
                    ENABLE_LIBCXX_TESTS
                )
            endif()

            # From the json, check which library builds and tests are enabled.
            foreach(enable_var IN LISTS enable_vars)
                string(JSON read_${enable_var} ERROR_VARIABLE json_error GET ${variant_json_str} "args" ${json_c_library} ${enable_var})
                if(read_${enable_var} STREQUAL "json-NOTFOUND")
                    string(JSON read_${enable_var} ERROR_VARIABLE json_error GET ${variant_json_str} "args" "common" ${enable_var})
                    if(read_${enable_var} STREQUAL "json-NOTFOUND")
                        set(read_${enable_var} "OFF")
                    endif()
                endif()
            endforeach()

            # Only schedule subtargets that the variant build actually creates.
            set(variant_subtargets)
            if(NOT llvm_libc_minor_variant)
                list(APPEND variant_subtargets
                    compiler_rt-configure
                    compiler_rt-build
                )
            endif()
            list(APPEND variant_subtargets
                clib-configure
                clib-build
            )
            if(NOT llvm_libc_minor_variant)
                list(APPEND variant_subtargets
                    compiler_rt_profile-configure
                    compiler_rt_profile-build
                )
            endif()
            if(read_ENABLE_CXX_LIBS)
                list(APPEND variant_subtargets
                    cxxlibs-configure
                    cxxlibs-build
                )
            endif()

            if(NUMERICAL_BUILD_NAMES)
                set(runtimes_id ${lib_idx})
                list(APPEND additional_cmake_args "-DVARIANT_BUILD_ID=${lib_idx}")
            else()
                set(runtimes_id ${variant})
            endif()

            # COMPILE_FLAGS supplies the concrete architecture and extensions.
            # Multilib matching -march options may be synthetic (armvX+nofp),
            # or override that architecture and discard its extensions.
            separate_arguments(variant_test_compile_and_link_options NATIVE_COMMAND "${variant_multilib_flags}")
            list(FILTER variant_test_compile_and_link_options EXCLUDE REGEX "^-march=")
            # Encode the list for ExternalProject's LIST_SEPARATOR below.
            list(JOIN variant_test_compile_and_link_options "," variant_test_compile_and_link_options_arg)

            ExternalProject_Add(
                runtimes-${variant}
                STAMP_DIR ${PROJECT_PREFIX}/runtimes/${runtimes_id}/stamp
                BINARY_DIR ${PROJECT_PREFIX}/runtimes/${runtimes_id}/build
                DOWNLOAD_DIR ${PROJECT_PREFIX}/runtimes/${runtimes_id}/dl
                TMP_DIR ${PROJECT_PREFIX}/runtimes/${runtimes_id}/tmp
                SOURCE_DIR ${TOOLCHAIN_SOURCE_DIR}/arm-runtimes
                INSTALL_DIR ${destination_directory}
                DEPENDS runtimes-depends
                CMAKE_ARGS
                ${compiler_launcher_cmake_args}
                ${passthrough_dirs}
                ${additional_cmake_args}
                -DVARIANT_JSON=${variant_json_file}
                -DLLVM_LIBC_TEST_COMPILE_AND_LINK_OPTIONS=${variant_test_compile_and_link_options_arg}
                -DC_LIBRARY=${C_LIBRARY}
                -DCMAKE_INSTALL_PREFIX=<INSTALL_DIR>
                -DPROJECT_PREFIX=${PROJECT_PREFIX}
                STEP_TARGETS build install
                USES_TERMINAL_CONFIGURE FALSE
                USES_TERMINAL_BUILD TRUE
                LIST_SEPARATOR ,
                CONFIGURE_HANDLED_BY_BUILD TRUE
                TEST_EXCLUDE_FROM_MAIN TRUE
            )

            list(APPEND all_runtime_targets runtimes-${variant})

            if(ENABLE_PARALLEL_LIB_CONFIG OR ENABLE_PARALLEL_LIB_BUILD)
                # Create additional steps to configure/build the subprojects.
                # These are collected to be run together, so that all the
                # configuration steps can be run in parallel.
                # Each step should depend on the previous, with the first depending on the pre-defined
                # 'configure' step, and the pre-defined 'build' step depending on the last.
                list(LENGTH variant_subtargets variant_subtarget_count)
                set(subtarget_deps configure ${variant_subtargets} build)
                list(SUBLIST subtarget_deps 0 ${variant_subtarget_count} subtarget_dependees)
                list(SUBLIST subtarget_deps 2 ${variant_subtarget_count} subtarget_dependers)

                # First loop to add the steps and targets.
                foreach(subtarget subtarget_dependee IN ZIP_LISTS variant_subtargets subtarget_dependees)
                    # Enabling USES_TERMINAL puts the step in Ninja's "console" job pool, which
                    # prevents the steps from being run in parallel since each must be given
                    # exclusive access to the terminal. When disabled, the console won't be updated
                    # with any output from the step until it completes.
                    set(step_uses_terminal ON)
                    set(step_extra_env "")
                    if(${subtarget} MATCHES "-configure$" AND ENABLE_PARALLEL_LIB_CONFIG)
                        set(step_uses_terminal OFF)
                    elseif(${subtarget} MATCHES "-build$" AND ENABLE_PARALLEL_LIB_BUILD)
                        set(step_uses_terminal OFF)
                        set(step_extra_env ${CMAKE_COMMAND} -E env CMAKE_BUILD_PARALLEL_LEVEL=${PARALLEL_LIB_BUILD_LEVELS})
                    endif()
                    ExternalProject_Add_Step(
                        runtimes-${variant}
                        ${subtarget}
                        COMMAND ${step_extra_env} ${CMAKE_COMMAND} --build <BINARY_DIR> --target ${subtarget}
                        DEPENDEES ${subtarget_dependee}
                        DEPENDERS build
                        USES_TERMINAL ${step_uses_terminal}
                    )
                    ExternalProject_Add_StepTargets(runtimes-${variant} ${subtarget})
                    add_dependencies(${subtarget}-all runtimes-${variant}-${subtarget})
                endforeach()

                # Second loop to set the steps that will depend on the new targets.
                foreach(subtarget subtarget_depender IN ZIP_LISTS variant_subtargets subtarget_dependers)
                    ExternalProject_Add_StepDependencies(
                        runtimes-${variant}
                        ${subtarget_depender}
                        ${subtarget}-all
                    )
                endforeach()
            endif()

            # Add custom check targets.
            set(check_targets "")
            if(read_ENABLE_LIBC_TESTS)
                list(APPEND check_targets check-${C_LIBRARY})
            endif()
            if(read_ENABLE_COMPILER_RT_TESTS)
                list(APPEND check_targets check-compiler-rt)
            endif()
            if(read_ENABLE_LIBCXX_TESTS)
                list(APPEND check_targets check-cxx)
                list(APPEND check_targets check-cxxabi)
                list(APPEND check_targets check-unwind)
            endif()
            foreach(check_target ${check_targets})
                ExternalProject_Add_Step(
                    runtimes-${variant}
                    ${check_target}
                    COMMAND "${CMAKE_COMMAND}" --build <BINARY_DIR> --target ${check_target}
                    USES_TERMINAL TRUE
                    EXCLUDE_FROM_MAIN TRUE
                    ALWAYS TRUE
                )
                ExternalProject_Add_StepTargets(runtimes-${variant} ${check_target})
                ExternalProject_Add_StepDependencies(
                    runtimes-${variant}
                    ${check_target}
                    runtimes-${variant}-build
                )
                if(C_LIBRARY STREQUAL llvmlibc AND
                   (check_target STREQUAL check-llvmlibc OR check_target STREQUAL check-compiler-rt))
                    ExternalProject_Add_StepDependencies(
                        runtimes-${variant}
                        ${check_target}
                        llvmlibc-test-sysroot
                    )
                endif()
                add_custom_target(${check_target}-${variant})
                add_dependencies(${check_target} runtimes-${variant}-${check_target})
                add_dependencies(${check_target}-${variant} runtimes-${variant}-${check_target})
            endforeach()

            # Add the variant to the multilib yaml
            string(APPEND multilib_yaml_content "- Dir: ${parent_dir_name}/${variant}\n")
            string(APPEND multilib_yaml_content "  Flags:\n")
            string(REPLACE " " ";" multilib_flags_list ${variant_multilib_flags})
            foreach(flag ${multilib_flags_list})
                string(APPEND multilib_yaml_content "  - ${flag}\n")
            endforeach()
            if(ENABLE_MULTILIB_HEADER_OPTIMISATION AND variant_group STREQUAL "base_libs")
                string(APPEND multilib_yaml_content "  IncludeDirs:\n")
                string(APPEND multilib_yaml_content "  - ${parent_dir_name}/${variant}/include\n")
                string(APPEND multilib_yaml_content "  - ${parent_dir_name}/include\n")
            endif()
            string(APPEND multilib_yaml_content "  Group: ${variant_group}\n")
        else()
            # In place of a json, an error message is expected.
            string(JSON variant_error_msg GET ${lib_def} "error")

            string(APPEND multilib_yaml_content "- Error: \"${variant_error_msg}\"\n")
            string(APPEND multilib_yaml_content "  Flags:\n")
            string(REPLACE " " ";" multilib_flags_list ${variant_multilib_flags})
            foreach(flag ${multilib_flags_list})
                string(APPEND multilib_yaml_content "  - ${flag}\n")
            endforeach()
            string(APPEND multilib_yaml_content "  Group: ${variant_group}\n")
        endif()
    endif()

endforeach()

# Tests for a minor LLVM libc variant use artifacts from its base variant.
# Build each required base before creating the test sysroot.
foreach(minor_variant base_variant IN ZIP_LISTS llvm_libc_minor_variants llvm_libc_base_variants)
    if(NOT base_variant IN_LIST enabled_variants)
        message(FATAL_ERROR
            "LLVM libc minor variant ${minor_variant} requires base variant "
            "${base_variant}, but ${base_variant} is not enabled")
    endif()
    add_dependencies(llvmlibc-test-sysroot runtimes-${base_variant}-build)
endforeach()

# Check that all variants that were configured to be enabled
# were actually enabled.
if(NOT ENABLE_VARIANTS STREQUAL "all")
    foreach(expected_variant ${ENABLE_VARIANTS})
        if(NOT expected_variant IN_LIST enabled_variants)
            message(FATAL_ERROR "Variant name ${expected_variant} not found in ${MULTILIB_JSON}")
        endif()
    endforeach()
endif()

# Multilib file is generated in two parts.
# 1. Template is filled with multilib flags from json
configure_file(
    ${CMAKE_CURRENT_SOURCE_DIR}/multilib.yaml.in
    ${CMAKE_CURRENT_BINARY_DIR}/multilib-without-fpus.yaml
    @ONLY
)

# 2. multilib-generate.py maps compiler command line options to flags
add_custom_command(
    OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/multilib-fpus.yaml
    COMMAND ${Python3_EXECUTABLE} "${CMAKE_CURRENT_SOURCE_DIR}/multilib-generate.py"
        "--clang=${LLVM_BINARY_DIR}/bin/clang${CMAKE_EXECUTABLE_SUFFIX}"
        "--llvm-source=${llvmproject_src_dir}"
    >> ${CMAKE_CURRENT_BINARY_DIR}/multilib-fpus.yaml
)

# Combine the two parts.
add_custom_command(
    OUTPUT
        ${CMAKE_CURRENT_BINARY_DIR}/multilib/multilib.yaml
    COMMAND
        ${CMAKE_COMMAND} -E cat
        ${CMAKE_CURRENT_BINARY_DIR}/multilib-without-fpus.yaml
        ${CMAKE_CURRENT_BINARY_DIR}/multilib-fpus.yaml
        > ${CMAKE_CURRENT_BINARY_DIR}/multilib/multilib.yaml
    DEPENDS
        ${CMAKE_CURRENT_BINARY_DIR}/multilib-without-fpus.yaml
        ${CMAKE_CURRENT_BINARY_DIR}/multilib-fpus.yaml
)

add_custom_target(multilib-yaml ALL DEPENDS ${CMAKE_CURRENT_BINARY_DIR}/multilib/multilib.yaml)
if(NOT ENABLE_MULTILIB_HEADER_OPTIMISATION)
    install(
        FILES ${CMAKE_CURRENT_BINARY_DIR}/multilib/multilib.yaml
        DESTINATION .
    )
endif()

# Extract common header files which spans across multilib variant directories.
if(ENABLE_MULTILIB_HEADER_OPTIMISATION)
    add_custom_target(generate-multilib-common-headers ALL
        COMMAND ${Python3_EXECUTABLE} "${CMAKE_CURRENT_SOURCE_DIR}/common-headers-generate.py"
                "${CMAKE_CURRENT_BINARY_DIR}/multilib"
                "${CMAKE_CURRENT_BINARY_DIR}/multilib-optimised"
        COMMENT "Generating common headers"
        DEPENDS ${all_runtime_targets} multilib-yaml
    )

    install(
        DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/multilib-optimised/"
        DESTINATION .
    )
endif()

if(C_LIBRARY STREQUAL llvmlibc)
    if(ENABLE_MULTILIB_HEADER_OPTIMISATION)
        add_dependencies(llvmlibc-test-sysroot generate-multilib-common-headers)
    else()
        add_dependencies(llvmlibc-test-sysroot ${all_runtime_targets} multilib-yaml)
    endif()
endif()
