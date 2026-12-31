;  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
;  In place of the C library's start code, whose table of interrupt vectors
;  alone would take 104 bytes. The loader has no interrupts.
;
;  A reset sets the stack pointer to the end of the RAM and turns interrupts
;  off, but does not touch R1, which has to be 0 for compiled code. Between
;  the two sections, the linker puts libgcc's loops that fill the variables.

        .section .init0,"ax",@progbits
        clr     r1

        .section .init9,"ax",@progbits
        jmp     main
