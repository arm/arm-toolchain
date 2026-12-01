# C++ library test variants

The variant JSON files enable C++ library tests against LLVM libc for the
representative set below.

| Variant | Bits | Profile | Endian | Executor | FP / ABI | Exceptions / RTTI | Extra Coverage |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `aarch64a_exn_rtti` | 64 | A | Little | QEMU | Hardware FP; AAPCS64 (LP64) | On / On | Armv8-A baseline |
| `aarch64a_be_exn_rtti` | 64 | A | Big | FVP (AEM-A) | Hardware FP; AAPCS64 (LP64) | On / On | Armv8-A; big-endian unwinding |
| `aarch64a` | 64 | A | Little | QEMU | Hardware FP; AAPCS64 (LP64) | Off / Off | Armv8-A baseline |
| `armv7m_hard_fpv4_sp_d16_exn_rtti_size` | 32 | M | Little | QEMU | Single precision (FPv4-SP-D16); hard-float | On / On | Thumb-2; size-optimized libraries |
| `armv7m_soft_nofp_exn_rtti_size` | 32 | M | Little | QEMU | No FPU; soft-float | On / On | Thumb-2; size-optimized libraries |
| `armv7m_hard_fpv4_sp_d16_size` | 32 | M | Little | QEMU | Single precision (FPv4-SP-D16); hard-float | Off / Off | Thumb-2; size-optimized libraries |
| `armebv7m_hard_fpv4_sp_d16_exn_rtti_size` | 32 | M | Big | FVP (Corstone-320) | Single precision (FPv4-SP-D16); hard-float | On / On | Thumb-2; size-optimized libraries |
| `armv7a_soft_vfpv3_d16_exn_rtti` | 32 | A | Little | QEMU | Single/double precision (VFPv3-D16); softfp | On / On | Thumb-2; A-profile unwinding |
| `armv7r_hard_vfpv3xd_exn_rtti` | 32 | R | Little | QEMU | Single precision (VFPv3xD); hard-float | On / On | Thumb-2; restricted FP registers; R-profile unwinding |
| `armv8.1m.main_hard_fpdp_nomve_pacret_bti_exn_rtti_size` | 32 | M | Little | FVP (Corstone-320) | Single/double precision (FP-Armv8); hard-float | On / On | Armv8.1-M; PAC/BTI unwinding; no MVE; size-optimized libraries |
| `aarch64r_soft_nofp_exn_rtti` | 64 | R | Little | FVP (AEM-R) | No FP/SIMD; AAPCS64 soft-float (LP64) | On / On | Armv8-R; AArch64 R-profile unwinding |
| `armv6m_soft_nofp_exn_rtti_size` | 32 | M | Little | QEMU | No FPU; soft-float | On / On | Thumb-1; fallback atomics; size-optimized libraries |

