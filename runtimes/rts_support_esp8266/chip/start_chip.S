/* SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
 *
 * What the ESP8266 needs before the common start code (start.S of
 * rts_core_xtensa) goes on: watchdog off, flash in the address space.
 *
 * WDT_CTL: components/esp8266/include/esp8266/eagle_soc.h of
 * ESP8266_RTOS_SDK, commit 858c7c2. Espressif does not document the control of
 * the flash cache; the registers, bits and their order are those of
 * src/system/start.c in teatime-os (MIT), which its author runs on
 * the chip.
 */
#define WDT_CTL		0x60000900
#define CACHE_CTRL	0x3FF0000C
#define CACHE_FLUSH	0x00000001
#define CACHE_FLUSHED	0x00000002
#define CACHE_ENABLE	0x00000100
#define CACHE_BLOCK	0x07070000	/* which megabyte, and how many */
#define CACHE_ONE_BLOCK	0x04000000
#define CACHE_CTRL2	0x3FF00024
#define CACHE_IRAM	0x18		/* 32 KB of internal memory as cache */
#define SPI0_CTRL	0x60000208
#define SPI0_ARBITER	0x00020000	/* the cache may use the SPI bus */

#define TRIES		100000

	.macro	clear register, bits
	l32i	a5, \register, 0
	movi	a6, ~(\bits)
	and	a5, a5, a6
	s32i	a5, \register, 0
	memw
	.endm

	.macro	set register, bits
	l32i	a5, \register, 0
	movi	a6, \bits
	or	a5, a5, a6
	s32i	a5, \register, 0
	memw
	.endm

	/* Until (register and bit) = value, but not for ever */
	.macro	wait register, bit, branch
	movi	a7, TRIES
	movi	a6, \bit
1:	memw
	l32i	a5, \register, 0
	and	a5, a5, a6
	\branch	a5, 2f
	addi	a7, a7, -1
	bnez	a7, 1b
2:
	.endm

	.section .iram1.__chip_early_init,"ax",@progbits
	.literal_position
	.balign	4
	.globl	__chip_early_init
	.type	__chip_early_init, @function
__chip_early_init:
	movi	a2, WDT_CTL
	clear	a2, 1

	movi	a2, __mapped_flash_size
	beqz	a2, 9f
	movi	a2, CACHE_CTRL
	movi	a3, CACHE_CTRL2
	movi	a4, SPI0_CTRL
	clear	a2, CACHE_ENABLE
	wait	a2, CACHE_ENABLE, beqz
	clear	a4, SPI0_ARBITER
	clear	a2, CACHE_FLUSH
	set	a2, CACHE_FLUSH
	wait	a2, CACHE_FLUSHED, bnez
	clear	a2, CACHE_FLUSH
	set	a4, SPI0_ARBITER
	clear	a2, CACHE_BLOCK
	set	a2, CACHE_ONE_BLOCK
	set	a3, CACHE_IRAM
	set	a2, CACHE_ENABLE
	wait	a2, CACHE_ENABLE, bnez
	isync
9:	ret
	.size	__chip_early_init, . - __chip_early_init

	/* For System.Esp_Clocks: writes a register of the analogue parts.
	 * (Block, Host, Register, Value) */
	.globl	rom_i2c_writeReg
	.set	rom_i2c_writeReg, 0x400072D8
