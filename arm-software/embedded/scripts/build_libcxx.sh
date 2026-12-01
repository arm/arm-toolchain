#!/bin/bash

# Copyright (c) 2025, Arm Limited and affiliates.
# Part of the Arm Toolchain project, under the Apache License v2.0 with LLVM Exceptions.
# See https://llvm.org/LICENSE.txt for license information.
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception

# A bash script to build the Arm Toolchain for Embedded

# The script creates a build of the toolchain in the 'build' directory, inside
# the repository tree.

# If FVPs have been installed, the environment variable `FVP_INSTALL_DIR`
# should be set to their install location to enable their use in tests.

set -ex

SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )
REPO_ROOT=$( git -C "${SCRIPT_DIR}" rev-parse --show-toplevel )

clang --version

export CC=clang
export CXX=clang++

VARIANTS=(
    aarch64a
    aarch64a_be_exn_rtti
    aarch64a_exn_rtti
    aarch64r_soft_nofp_exn_rtti
    armebv7m_hard_fpv4_sp_d16_exn_rtti_size
    armv6m_soft_nofp_exn_rtti_size
    armv7a_soft_vfpv3_d16_exn_rtti
    armv7m_hard_fpv4_sp_d16_exn_rtti_size
    armv7m_hard_fpv4_sp_d16_size
    armv7m_soft_nofp_exn_rtti_size
    armv7r_hard_vfpv3xd_exn_rtti
    armv8.1m.main_hard_fpdp_nomve_pacret_bti_exn_rtti_size
)
LIBRARY_VARIANTS=$( IFS=';'; echo "${VARIANTS[*]}" )

if [[ ! -z "${FVP_INSTALL_DIR}" ]]; then
    EXTRA_CMAKE_ARGS="${EXTRA_CMAKE_ARGS} -DENABLE_FVP_TESTING=ON -DFVP_INSTALL_DIR=${FVP_INSTALL_DIR}"
fi

mkdir -p "${REPO_ROOT}"/build
cd "${REPO_ROOT}"/build

cmake ../arm-software/embedded \
    -GNinja \
    -DFETCHCONTENT_QUIET=OFF \
    -DCPACK_PACKAGE_DIRECTORY=atfe_packages \
    -DLLVM_TOOLCHAIN_ENABLE_PICOLIBC=OFF \
    -DLLVM_TOOLCHAIN_ENABLE_LLVMLIBC=ON \
    -DLLVM_TOOLCHAIN_CLANG_RUNTIMES_LIBC=llvmlibc \
    "-DLLVM_TOOLCHAIN_LIBRARY_VARIANTS=${LIBRARY_VARIANTS}" \
    ${EXTRA_CMAKE_ARGS}
ninja package-llvm-toolchain

# Remove CPack working directory.
rm -rf atfe_packages/_CPack_Packages
