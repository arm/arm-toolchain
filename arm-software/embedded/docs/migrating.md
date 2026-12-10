# Migrating from Arm GNU Toolchain

## Overview

[Arm GNU Toolchain](https://developer.arm.com/Tools%20and%20Software/GNU%20Toolchain)
is the GNU Toolchain for the Arm® architecture released by Arm and traditionally
used for embedded development.

Generally the LLVM toolchain tries to be a drop in replacement for the GNU toolchain,
however there may be some missing features or small incompatibilities.

Some known differences and migration strategies are summarized below.

## Benefits

Using multiple toolchains to build a project benefits from different checks
and warnings present in different compilers to catch more issues,
particularly C and C++ standards compliance, during build time.

Arm Toolchain for Embedded provides support for multiple sanitizers
and memory safety features to also catch typical issues at runtime during testing,
see the [Clang documentation](https://clang.llvm.org/docs/index.html)
and [samples](https://github.com/arm/arm-toolchain/-/blob/arm-software/embedded/samples/src).

Arm Toolchain for Embedded provides superior performance when targeting the
Armv8-M or later architecture, including the
[Arm® Helium™ technology](https://www.arm.com/technologies/helium)
(M-Profile Vector Extension, MVE).

## Key toolchain components

|Component|GNU toolchain (`arm-none-eabi-`)|LLVM toolchain|
|---------|-------------|--------------|
|C, C++ compiler​|`gcc`, `g++`|`clang`, `clang++`​|​
|Assembler​|`as`​|`clang` integrated assembler​|
|Linker​|`ld`​|`lld`​|
|Binutils​|`objdump`, `readelf`, ...|`llvm-objdump`, `llvm-readelf`, ...|
|Compiler runtime library​|`libgcc​`|`compiler-rt`​|
|Unwinder​|`libgcc`​|`libunwind`​|
|C standard library​|`newlib`, `newlib-nano`|`llvmlibc` (default\*), `picolibc` (or `newlib`/`newlib-nano` as overlay)|​
|C++ ABI library​|`libsupc++.a`|`libc++abi`​|​
|C++ standard library​|`libstdc++​`|`libc++`​|

\* Add `--config=<library name>.cfg` to the compiler command line to select a
specific C library to use.

## Toolchain identification

Toolchain version macros:

|Version number|GNU macro|LLVM macro|
|-------|---------|----------|
|Major|`__GNUC__`|`__clang_major__`|
|Minor|`__GNUC_MINOR__`|`__clang_minor__`|
|Patch level|`__GNUC_PATCHLEVEL__`|`__clang_patchlevel__`|

Note that `clang` defines GNU macros for compatibility too:
`__GNUC__` equal to `4`, `__GNUC_MINOR__` equal to `2`,
and `__GNUC_PATCHLEVEL__` equal to `1`.

## C and C++ language extensions

Clang supports the majority of GNU C and C++ extensions as described in
[Clang Language Extensions](https://clang.llvm.org/docs/LanguageExtensions.html).

The following feature checking macros can be used to test whether a particular
feature is supported:
* [`__has_builtin`](https://clang.llvm.org/docs/LanguageExtensions.html#has-builtin)
* [`__has_feature`](https://clang.llvm.org/docs/LanguageExtensions.html#has-feature-and-has-extension)
* [`__has_extension`](https://clang.llvm.org/docs/LanguageExtensions.html#has-feature-and-has-extension)
* [`__has_attribute`](https://clang.llvm.org/docs/LanguageExtensions.html#has-attribute)

## Assembly language

`clang` should be used instead of `arm-none-eabi-as` to compile assembly
(`.s` and `.S`) files.

There are minor differences in the assembly syntax between GNU and LLVM
compilers, however most of the time it is possible to write code that is
accepted by both.

For example, GNU and LLVM compilers differ in:
* Use of `.N` and `.W` suffixes for Thumb instructions.
* Use of `S` suffix for flag setting instructions.

## Multilib support

LLVM toolchain for Arm provides multilib support similar to the GNU toolchain,
see _Using the toolchain_ section in the [README](https://github.com/arm/arm-toolchain/-/blob/arm-software/embedded/README.md#using-the-toolchain),
however uses different command line options to control selection of semihosting.

|Use case|GNU options|LLVM options|
|--------|-----------|------------|
|No semihosting|`--specs=nosys.specs`|
|Semihosting|`--specs=rdimon.specs`|`-nostartfiles -lcrt0-semihost -lsemihost`|
|Newlib-nano|`--specs=nano.specs`|`--config=newlib-nano.cfg` (with [`newlib-nano` overlay](./newlib.md) installed)|

## Linker

`lld` is designed as a drop in replacement for GNU `ld`,
however there are some known differences to take into account, see:
* [Linker Script implementation notes and policy](https://lld.llvm.org/ELF/linker_script.html)
in the LLD documentation.
* The [LLD and GNU linker incompatibilities](https://maskray.me/blog/2020-12-19-lld-and-gnu-linker-incompatibilities)
blog post.
* When selecting the printf/scanf picolibc implementation variant with `--defsym from=to`, see
[Printf and Scanf levels in Picolibc](https://github.com/picolibc/picolibc/blob/main/doc/printf.md#printf-and-scanf-levels-in-picolibc),
LLD includes not only the printf/scanf implementation variant from picolibc specified through `--defsym`, but
also the default PICOLIBC_DOUBLE_PRINTF_SCANF variant. To avoid linking the default variant into the application, you
must include the `--gc-sections` linker flag.

### Custom linker scripts

#### GOT placement on AArch64

On AArch64, weak references to data use the Global Offset Table (GOT), so even a
statically linked application can contain a `.got` section.

If a custom linker script does not place `.got`, LLD treats it as an orphan
section and can place it after `.tbss`. The default linker script layout places
`.tdata` and `.tbss` between `.data` and `.bss`, and startup initialization can
therefore overwrite a GOT placed there.

Always place the GOT explicitly in a custom AArch64 linker script and,
if `.tdata` is present, arrange the GOT before it, for example:

```text
.got : { *(.got.plt) *(.got) }
```

#### RELRO

LLD classifies `.got` as relocation read-only (RELRO).

* For a bare-metal application with no program loader that supports RELRO,
  disable RELRO with `-z norelro` (`-Wl,-z,norelro` when invoking the linker
  through Clang). This is the recommended solution because RELRO provides no
  benefit without a loader that applies the requested memory protection.
* If the linker script uses the `PHDRS` command to define all program headers,
  omitting a `PT_GNU_RELRO` header also disables RELRO. Use this approach when
  the script already controls its program headers explicitly.
* If the application is loaded by an operating environment that supports RELRO,
  keep RELRO enabled and keep the RELRO sections contiguous.
  
  Typical examples of RELRO sections include `.got`, writable TLS sections
  such as `.tdata` and `.tbss`, initialization and finalization arrays,
  `.dynamic`, and `.data.rel.ro`.
  See LLD’s `isRelroSection` implementation for the complete classification.
  
  With the linker script layout described above, place `.got` before `.tdata`.
  
  > **Note:** LLD can emit multiple `PT_GNU_RELRO` program headers for
  > discontiguous regions, but some loaders process only the first one, thus
  > contiguous layout is recommended.
  

## Startup code

### LLVM libc

Refer to [LLVM libc support](llvmlibc.md#llvm-libc-initialization).

### picolibc

Refer to [Using Picolibc in Embedded Systems](https://github.com/picolibc/picolibc/blob/main/doc/using.md)
for the details of how `picolibc` handles initialization.

By default, `picolibc` provides an interrupt vector table. To replace it,
the application interrupt vector table should be placed into the `init`
[linker script](https://github.com/picolibc/picolibc/blob/main/doc/linking.md)
section and referenced by the `__interrupt_vector` symbol.

## Standard input and output

### LLVM libc

Refer to [LLVM libc support](llvmlibc.md#io-retargeting).

### picolibc

See [Picolibc and Operating Systems](https://github.com/picolibc/picolibc/blob/main/doc/os.md)
for the details on redirecting `stdin`, `stdout` and `stderr`.

The `baremetal-uart` [sample](https://github.com/arm/arm-toolchain/-/blob/arm-software/embedded/samples/src/baremetal-uart)
provides a basic code example for redirecting `stdout`.
