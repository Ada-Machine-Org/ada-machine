/*  switch_probe.S -- drive the runtime's __gnat_context_switch between two
 *  hand-made contexts, A (the caller) and B (a coroutine), and record what each
 *  side finds in its callee-saved registers.
 *
 *    A: fs0..fs11 := probe_pattern_a, switch to B
 *    B: starts with s0..s11 and fs0..fs11 from ITS context; records both,
 *       overwrites fs0..fs11 with probe_clobber, switches back to A
 *    A: records fs0..fs11, which must be probe_pattern_a again
 *
 *  Context layout, from context_switch.S: ra, sp, s0..s11, fs0..fs11, eight
 *  bytes each. The integer half is the control: it shows that the hand-made
 *  context is laid out right, so a wrong FPU half is the switch's doing.
 *
 *  Assembly, not Ada: the compiler must not touch an FPU register in between.
 *  Hard-float only (fsd/fld); a soft-float build of this file fails to assemble.
 */

        .macro  each_fs op, base, first=0
        .irp    n, 0,1,2,3,4,5,6,7,8,9,10,11
        \op     fs\n, (\first + 8*\n)(\base)
        .endr
        .endm

        .text
        .globl  switch_probe
        .type   switch_probe, @function
switch_probe:
        addi    sp, sp, -112
        sd      ra, 0(sp)
        each_fs fsd, sp, 8              /* the ABI's fs0..fs11 are our caller's */

        la      t1, probe_context_b     /* where B starts, and on which stack */
        la      t2, coroutine_b
        sd      t2, 0(t1)
        la      t2, stack_b_top
        sd      t2, 8(t1)

        la      t1, probe_context_a     /* running := A; first := B */
        la      a0, running
        sd      t1, 0(a0)
        la      t1, probe_context_b
        la      a1, first
        sd      t1, 0(a1)

        la      t1, probe_pattern_a
        each_fs fld, t1
        call    __gnat_context_switch

        la      t1, probe_seen_a
        each_fs fsd, t1
        each_fs fld, sp, 8
        ld      ra, 0(sp)
        addi    sp, sp, 112
        ret
        .size   switch_probe, . - switch_probe

        .type   coroutine_b, @function
coroutine_b:
        la      t1, probe_seen_b
        each_fs fsd, t1
        la      t1, probe_seen_b_int
        .irp    n, 0,1,2,3,4,5,6,7,8,9,10,11
        sd      s\n, (8*\n)(t1)
        .endr

        la      t1, probe_clobber
        each_fs fld, t1

        la      a0, running             /* running is B now; first := A */
        la      a1, first
        la      t1, probe_context_a
        sd      t1, 0(a1)
        call    __gnat_context_switch
1:      j       1b                      /* nobody switches to B again */
        .size   coroutine_b, . - coroutine_b

        .bss
        .balign 16
running:        .space  8
first:          .space  8
stack_b:        .space  512
stack_b_top:
