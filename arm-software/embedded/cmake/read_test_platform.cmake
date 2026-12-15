#
# Copyright (c) 2026, Arm Limited and affiliates.
#
# Part of the Arm Toolchain project, under the Apache License v2.0 with LLVM Exceptions.
# See https://llvm.org/LICENSE.txt for license information.
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
#

# Read the model and memory defaults referenced by a variant. References are
# relative to the variant JSON.
# The caller supplies both the variant file path and its already-read contents
# to avoid re-reading it many times.
function(read_test_platform variant_file variant_definition executor platform_json_out)
    string(TOUPPER "${executor}" executor_upper)
    string(JSON platform_reference GET "${variant_definition}" args common "${executor_upper}_TEST_PLATFORM")

    get_filename_component(variant_directory "${variant_file}" ABSOLUTE)
    get_filename_component(variant_directory "${variant_directory}" DIRECTORY)
    get_filename_component(platform_file "${platform_reference}" ABSOLUTE BASE_DIR "${variant_directory}")
    file(READ "${platform_file}" platform_definition)

    string(JSON platform_executor GET "${platform_definition}" TEST_EXECUTOR)
    if(NOT platform_executor STREQUAL executor)
        message(FATAL_ERROR "Expected ${executor} platform in ${platform_file}, got ${platform_executor}")
    endif()
    set(required_fields
        BOOT_FLASH_ADDRESS BOOT_FLASH_SIZE FLASH_ADDRESS FLASH_SIZE
        RAM_ADDRESS RAM_SIZE STACK_SIZE)
    if(executor STREQUAL "qemu")
        list(APPEND required_fields QEMU_MACHINE)
    elseif(executor STREQUAL "fvp")
        list(APPEND required_fields FVP_MODEL)
    else()
        message(FATAL_ERROR "Unknown TEST_EXECUTOR '${executor}' in ${platform_file}")
    endif()
    foreach(field IN LISTS required_fields)
        string(JSON value GET "${platform_definition}" "${field}")
        if(value STREQUAL "")
            message(FATAL_ERROR "Empty ${field} in ${platform_file}")
        endif()
    endforeach()
    set(${platform_json_out} "${platform_definition}" PARENT_SCOPE)
endfunction()

# Prefer QEMU when both runners are enabled. Even if no testing is enabled,
# extract a declared platform's memory map to generate the linker scripts.
function(select_test_platform variant_file variant_definition platform_json_out testing_enabled_out)
    set(fallback_for_memory_map "")
    foreach(executor qemu fvp)
        string(TOUPPER "${executor}" executor_upper)
        string(JSON reference ERROR_VARIABLE error
            GET "${variant_definition}" args common "${executor_upper}_TEST_PLATFORM")
        if(error)
            continue()
        endif()
        if(NOT fallback_for_memory_map)
            set(fallback_for_memory_map "${executor}")
        endif()
        if(ENABLE_${executor_upper}_TESTING)
            read_test_platform("${variant_file}" "${variant_definition}" "${executor}" platform)
            set(${platform_json_out} "${platform}" PARENT_SCOPE)
            set(${testing_enabled_out} ON PARENT_SCOPE)
            return()
        endif()
    endforeach()
    if(NOT fallback_for_memory_map)
        message(FATAL_ERROR "No QEMU_TEST_PLATFORM or FVP_TEST_PLATFORM in ${variant_file}")
    endif()
    read_test_platform("${variant_file}" "${variant_definition}" "${fallback_for_memory_map}" platform)
    set(${platform_json_out} "${platform}" PARENT_SCOPE)
    set(${testing_enabled_out} OFF PARENT_SCOPE)
endfunction()
