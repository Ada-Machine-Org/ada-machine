/* SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
 *
 * Code and constants of an image that runs where it is stored, or in the
 * memory it is loaded to: region CODE. Used inside of SECTIONS. The first
 * instruction of the image is _start.
 */
  .text :
  {
    KEEP(*(.start))
    KEEP(*(.vectors.table))
    *(.vectors.*)
    *(.text .text.*)
    . = ALIGN(16);
  } > CODE

  .rodata :
  {
    *(.rodata .rodata.* .srodata .srodata.*)
    . = ALIGN(16);
  } > CODE
