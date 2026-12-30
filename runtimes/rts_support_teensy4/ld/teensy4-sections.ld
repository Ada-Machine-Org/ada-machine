/* SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
 *
 * What the boot ROM of the i.MX RT1062 wants at the start of the flash, and
 * the sections of a Teensy 4 that other Cortex-M do not have:
 *
 *   .itcm, .ramfunc   code that runs in the ITCM, wherever the program runs
 *   .ocram            variables in the 512 KB of OCRAM; not cleared at start
 */
ENTRY(__boot)

SECTIONS
{
  .boot_config __flash_start          : { KEEP(*(.boot_config)) } > flash
  .boot_ivt    __flash_start + 0x1000 : { KEEP(*(.boot_ivt)) }    > flash
  .boot        __flash_start + 0x2000 : { KEEP(*(.boot)) }        > flash

  /* Nothing is unwound in these profiles, and an entry of the table cannot
   * reach from the flash to a routine in the ITCM. */
  /DISCARD/ : { *(.ARM.exidx .ARM.exidx.* .ARM.extab .ARM.extab.*) }

  .itcm : ALIGN(4)
  {
    __itcm_start = .;
    *(.itcm .itcm.* .ramfunc .ramfunc.*)
    . = ALIGN(4);
    __itcm_end = .;
  } > itcm AT> LOAD
  __itcm_load = LOADADDR(.itcm);

  .ocram (NOLOAD) : ALIGN(32)
  {
    *(.ocram .ocram.*)
    . = ALIGN(32);
  } > ocram
}

INCLUDE cortexm-sections.ld

/* What boot.S copies if the program does not run where it is stored */
__code_start = ADDR(.text);
__code_end   = ADDR(.text) + SIZEOF(.text);
__code_load  = LOADADDR(.text);

__image_size = __image_end - __flash_start;

ASSERT(SIZEOF(.boot_config) == 0x200, "the FlexSPI configuration block is missing")
ASSERT(SIZEOF(.boot_ivt) == 0x30, "the image vector table is missing")
ASSERT(__vectors % 0x400 == 0, "the vector table is not aligned")
ASSERT(__image_size <= __flash_usable_size, "the program does not fit into the flash")
