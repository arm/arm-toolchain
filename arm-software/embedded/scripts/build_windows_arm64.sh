#!/bin/bash

# Copyright (c) 2026, Arm Limited and affiliates.
# Part of the Arm Toolchain project, under the Apache License v2.0 with LLVM Exceptions.
# See https://llvm.org/LICENSE.txt for license information.
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception

# Cross-build ATfE for Windows Arm64 from Linux with LLVM MinGW on PATH.
# Use a clean build directory when switching between native and cross-builds.

set -e

SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )

# The runner installer provides LLVM_MINGW_ROOT. Keep the native compiler first
# on PATH because build.sh also builds tools that run on Linux.
if [[ -n "${LLVM_MINGW_ROOT:-}" ]]; then
    export PATH="${PATH}:${LLVM_MINGW_ROOT}/bin"
fi

# Select Windows Arm64 as the package target on either Linux host architecture.
windows_arm64_cmake_args=(
    -DLLVM_TOOLCHAIN_CROSS_BUILD_LLVM_MINGW=ON
    -DLLVM_TOOLCHAIN_MINGW_TARGET_TRIPLE=aarch64-w64-mingw32
)

# Keep caller-supplied CMake options and reuse the standard ATfE packaging step.
export EXTRA_CMAKE_ARGS="${EXTRA_CMAKE_ARGS:+${EXTRA_CMAKE_ARGS} }${windows_arm64_cmake_args[*]}"
exec "${SCRIPT_DIR}/build.sh"
