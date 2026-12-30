/* SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
 *
 * LLVM asks for this routine where System.Multiprocessors.Spin_Locks swaps the
 * byte of a lock. An AVR has no such instruction; with one processor it is
 * enough that no interrupt comes between.
 *
 * r24 = __sync_lock_test_and_set_1 (address r25:r24, value r22)
 */
	.section .text.__sync_lock_test_and_set_1,"ax",@progbits
	.global	__sync_lock_test_and_set_1
	.type	__sync_lock_test_and_set_1, @function
__sync_lock_test_and_set_1:
	movw	r30, r24
	in	r18, 0x3f
	cli
	ld	r24, Z
	st	Z, r22
	out	0x3f, r18
	ret
	.size	__sync_lock_test_and_set_1, . - __sync_lock_test_and_set_1
