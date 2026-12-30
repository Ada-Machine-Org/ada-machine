# rts_unwind

The unwinder behind `raise` in the `embedded` runtimes: LLVM's libunwind 21.1.8, compiled into `libgnat`. It reads the tables that the compiler writes, EHABI on Arm and DWARF elsewhere, and calls GNAT's personality routine (`rts_sources/gnat/embedded_only/raise-gcc.c`).

- `libunwind/`: the files of `libunwind/` in LLVM that these targets need. Seven of them have an addition for Xtensa, which LLVM lacks; `provenance.csv` marks them as modified.
- `shims/`: the few declarations of the C library it asks for. The functions are Ada units of the runtime.
- `ld/`: the symbols that lead it to DWARF tables. The linker script of the chip has to place the sections `.eh_frame_hdr`, `.eh_frame` and `.gcc_except_table`.
- `sets.toml`: which files each kind of table takes, and their switches.

It is C++, but uses no C++ library, no `malloc`, no exceptions of its own and no static constructors. Nothing has to be registered at start: it finds the tables through symbols of the linker script, `__exidx_start` and `__exidx_end` on Arm, `__eh_frame_start`, `__eh_frame_end`, `__eh_frame_hdr_start` and `__eh_frame_hdr_end` elsewhere. Several tasks may raise at the same time, because it keeps no state between calls.

Xtensa works with the call0 ABI only (ESP8266; ESP32 and ESP32-S3 without the feature `windowed`): the tables of LLVM do not say where the registers of a window are. Compiling for windows stops with an error.
