/* SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
 *
 * Variables with the aspect Atomic, and locks. LLVM uses plain instructions
 * for objects of 1 and 2 bytes, and these routines to exchange or compare them
 * and for all objects of 4 bytes:
 *
 *   T __sync_lock_test_and_set_N     (T *object, T value)
 *   T __sync_val_compare_and_swap_N  (T *object, T expected, T value)
 *
 * Both return what the object held before. No interrupt comes between; an AVR
 * has only one processor. There is nothing for 8 bytes, and no comparison of 4
 * bytes for processors with 16 registers.
 */
#include "registers.inc"

#ifdef __AVR_TINY__
#  define saved r16
#else
#  define saved r0
#endif

	.macro	begin name
	.section .text.\name,"ax",@progbits
	.global	\name
	.type	\name, @function
\name:
	mov	r30, r24
	mov	r31, r25
	in	saved, SREG
	cli
	.endm

	.macro	end name
	.size	\name, . - \name
	.endm

	begin	__sync_lock_test_and_set_1
	ld	r24, Z
	st	Z, r22
	out	SREG, saved
	ret
	end	__sync_lock_test_and_set_1

	begin	__sync_lock_test_and_set_2
	ld	r24, Z+
	ld	r25, Z
	st	Z, r23
	st	-Z, r22
	out	SREG, saved
	ret
	end	__sync_lock_test_and_set_2

	begin	__sync_lock_test_and_set_4
	ld	r26, Z
	st	Z+, r20
	ld	r27, Z
	st	Z+, r21
	ld	r24, Z
	st	Z+, r22
	ld	r25, Z
	st	Z, r23
	out	SREG, saved
	mov	r22, r26
	mov	r23, r27
	ret
	end	__sync_lock_test_and_set_4

	begin	__sync_val_compare_and_swap_1
	ld	r24, Z
	cp	r24, r22
	brne	1f
	st	Z, r20
1:	out	SREG, saved
	ret
	end	__sync_val_compare_and_swap_1

	begin	__sync_val_compare_and_swap_2
	ld	r24, Z+
	ld	r25, Z
	cp	r24, r22
	cpc	r25, r23
	brne	1f
	st	Z, r21
	st	-Z, r20
1:	out	SREG, saved
	ret
	end	__sync_val_compare_and_swap_2

#ifndef __AVR_TINY__
	begin	__sync_val_compare_and_swap_4
	ld	r26, Z
	ldd	r27, Z+1
	ldd	r24, Z+2
	ldd	r25, Z+3
	cp	r26, r20
	cpc	r27, r21
	cpc	r24, r22
	cpc	r25, r23
	brne	1f
	st	Z, r16
	std	Z+1, r17
	std	Z+2, r18
	std	Z+3, r19
1:	out	SREG, saved
	mov	r22, r26
	mov	r23, r27
	ret
	end	__sync_val_compare_and_swap_4
#endif
