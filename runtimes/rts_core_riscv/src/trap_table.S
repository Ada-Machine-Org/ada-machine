/* SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
 *
 * The trap table, and what happens after a fault.
 *
 * mtvec is in vectored mode: exceptions go to entry 0, interrupt n to entry n.
 * An exception is the end of the program, so entry 0 goes straight to
 * System.Faults. With tasking, all interrupts go to trap_handler.S. In the
 * light profile nothing enables an interrupt, and one without a handler is a
 * fault; a program that wants interrupts there sets mtvec to a table of its own.
 */
	.section .vectors.table,"ax",@progbits
	.balign	256			/* ESP32-C3; others need less */
	.globl	__trap_table
	.option push
	.option norvc
	.option norelax
__trap_table:
	j	__gnat_fault_entry
	.rept	31
#if RTS_TASKING
	j	__gnat_trap_entry
#else
	j	__gnat_fault_entry
#endif
	.endr
	.option pop

	/* No register has to survive. The stack pointer may be the reason for the
	 * fault, so it is kept only if it still points into the memory. */
	.section .vectors.fault,"ax",@progbits
	.globl	__gnat_fault_entry
	.type	__gnat_fault_entry, @function
__gnat_fault_entry:
	csrr	t0, mscratch
	bnez	t0, 3f			/* a fault while reporting one */
	li	t0, 1
	csrw	mscratch, t0

	csrr	a0, mcause
	csrr	a1, mepc
	csrr	a2, mtval
	mv	a3, ra
	la	t0, __ram_start + 1024
	bltu	sp, t0, 1f
	la	t0, __ram_end
	bleu	sp, t0, 2f
1:	la	sp, __stack_end
2:	andi	sp, sp, -16
	call	__gnat_fault
3:	wfi
	j	3b
	.size	__gnat_fault_entry, . - __gnat_fault_entry
