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
function(read_test_target variant_file variant_definition executor target_json_out)
    string(TOUPPER "${executor}" executor_upper)
    string(JSON target_reference GET "${variant_definition}" args common "${executor_upper}_TEST_TARGET")

    get_filename_component(variant_directory "${variant_file}" ABSOLUTE)
    get_filename_component(variant_directory "${variant_directory}" DIRECTORY)
    get_filename_component(target_file "${target_reference}" ABSOLUTE BASE_DIR "${variant_directory}")
    file(READ "${target_file}" target_definition)

    string(JSON target_executor GET "${target_definition}" TEST_EXECUTOR)
    if(NOT target_executor STREQUAL executor)
        message(FATAL_ERROR "Expected ${executor} target in ${target_file}, got ${target_executor}")
    endif()
    set(required_fields
        BOOT_FLASH_ADDRESS BOOT_FLASH_SIZE FLASH_ADDRESS FLASH_SIZE
        RAM_ADDRESS RAM_SIZE STACK_SIZE)
    if(executor STREQUAL "qemu")
        list(APPEND required_fields QEMU_MACHINE)
    elseif(executor STREQUAL "fvp")
        list(APPEND required_fields FVP_MODEL)
    else()
        message(FATAL_ERROR "Unknown TEST_EXECUTOR '${executor}' in ${target_file}")
    endif()
    foreach(field IN LISTS required_fields)
        string(JSON value GET "${target_definition}" "${field}")
        if(value STREQUAL "")
            message(FATAL_ERROR "Empty ${field} in ${target_file}")
        endif()
    endforeach()
    set(${target_json_out} "${target_definition}" PARENT_SCOPE)
endfunction()

# Prefer QEMU when both runners are enabled. Even if no testing is enabled,
# extract a declared target's memory map to generate the linker scripts.
function(select_test_target variant_file variant_definition target_json_out testing_enabled_out)
    set(fallback_for_memory_map "")
    foreach(executor qemu fvp)
        string(TOUPPER "${executor}" executor_upper)
        string(JSON reference ERROR_VARIABLE error
            GET "${variant_definition}" args common "${executor_upper}_TEST_TARGET")
        if(error)
            continue()
        endif()
        if(NOT fallback_for_memory_map)
            set(fallback_for_memory_map "${executor}")
        endif()
        if(ENABLE_${executor_upper}_TESTING)
            read_test_target("${variant_file}" "${variant_definition}" "${executor}" target)
            set(${target_json_out} "${target}" PARENT_SCOPE)
            set(${testing_enabled_out} ON PARENT_SCOPE)
            return()
        endif()
    endforeach()
    if(NOT fallback_for_memory_map)
        message(FATAL_ERROR "No QEMU_TEST_TARGET or FVP_TEST_TARGET in ${variant_file}")
    endif()
    read_test_target("${variant_file}" "${variant_definition}" "${fallback_for_memory_map}" target)
    set(${target_json_out} "${target}" PARENT_SCOPE)
    set(${testing_enabled_out} OFF PARENT_SCOPE)
endfunction()
