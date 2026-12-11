#!/bin/bash

# Copyright (c) 2026, Arm Limited and affiliates.
# Part of the Arm Toolchain project, under the Apache License v2.0 with LLVM Exceptions.
# See https://llvm.org/LICENSE.txt for license information.
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception

# Install the Ubuntu build dependencies and LLVM MinGW for Windows Arm64.

set -euo pipefail

# Follow symlinks to find the directory containing this script
SCRIPT_PATH="$(realpath -e -- "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname -- "${SCRIPT_PATH}")"

# Keep this release and both checksums in sync with the ATfE Jenkins builder.
llvm_mingw_version=20260616
host_arch="$(uname -m)"
case "${host_arch}" in
    aarch64)
        llvm_mingw_sha256=e7e5d135d93d3f2a3beaaea633a5b0e66ac75391a53feae654391913dd76102b
        ;;
    x86_64)
        llvm_mingw_sha256=534b92e067b22a6b4441f48ae9240a3341b17825d04d577eab0cf85c44b4deda
        ;;
    *)
        echo "Unsupported Linux host architecture for LLVM MinGW: ${host_arch}" >&2
        exit 1
        ;;
esac

# Install the shared ATfE build dependencies, including Clang, Ninja and CMake.
"${SCRIPT_DIR}/install_dependencies.sh"

# Install the tools needed to download and unpack LLVM MinGW.
sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates curl tar xz-utils

# Use a fresh install directory so a retry cannot reuse an incomplete toolchain.
install_dir="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/atfe-llvm-mingw.XXXXXX")"
trap 'rm -rf -- "${install_dir}"' EXIT

# Download the archive for this Linux host and verify it before extracting it.
archive="llvm-mingw-${llvm_mingw_version}-ucrt-ubuntu-22.04-${host_arch}.tar.xz"
curl -fsSL --retry 3 \
    "https://github.com/mstorsjo/llvm-mingw/releases/download/${llvm_mingw_version}/${archive}" \
    -o "${install_dir}/${archive}"
printf '%s  %s\n' "${llvm_mingw_sha256}" "${install_dir}/${archive}" | sha256sum -c -
tar -xJf "${install_dir}/${archive}" -C "${install_dir}" --strip-components=1
rm -- "${install_dir}/${archive}"
"${install_dir}/bin/aarch64-w64-mingw32-clang" --version

# Pass the install location to build_windows_arm64.sh in the next workflow step.
if [[ -n "${GITHUB_ENV:-}" ]]; then
    printf 'LLVM_MINGW_ROOT=%s\n' "${install_dir}" >> "${GITHUB_ENV}"
else
    printf 'Before building, run: export LLVM_MINGW_ROOT=%q\n' "${install_dir}"
fi
trap - EXIT
