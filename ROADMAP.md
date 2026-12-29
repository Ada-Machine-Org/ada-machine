# Ada Machine — Open questions and roadmap

Part of the [Ada Machine concept document](README.md), Draft 0.5. Section numbers are shared by all parts; the [section map](README.md#documents) says where each one is.

## 19. Open questions and roadmap

**Open questions**

1. Root package naming: strictly crate-derived (`RP2040.GPIO`) vs. a fixed alias (`MCU.GPIO` via project-level renaming) for copy-paste-portable *application* code — leaning crate-derived + BSP-provided renames, needs prototyping.
2. [Alire](GLOSSARY.md#g-alire) `provides` semantics for virtual "conforming HAL" dependencies — validate with current Alire.
3. Async signature details (scatter-gather? completion status payload?) — prototype on RP2040 (IRQ + [DMA](GLOSSARY.md#g-dma)) and ATmega328 (IRQ only) before freezing.
4. 9-bit UART frames, SPI 16-bit words: separate signatures vs. formal `Frame is mod <>` — sketch says formal type; verify codegen on AVR.
5. Board description format (§13): TOML schema vs. an Ada-based DSL vs. gpr metadata ([startup_gen](https://github.com/AdaCore/startup-gen) precedent); how driver crates declare their instantiation template to `boardgen`; where pin-mux validity data comes from (PAC metadata?).
6. Conformance test suite (hardware-in-the-loop, per [ADL #401](https://github.com/AdaCore/Ada_Drivers_Library/issues/401) discussion) — separate concept document.
7. Relationship to existing crates: coexistence is automatic (different namespaces); active migration guidance deferred.
8. Runtime composition tooling (§10.2): can GNAT/Alire assemble a runtime from a core crate + board-layer crate cleanly, or does generation-into-one-crate remain the practical route? `Runtime ("Ada")` expects a single directory tree; coordinate with damaki and the [bb-runtimes](https://github.com/AdaCore/bb-runtimes) maintainers (see also [Porting the GNAT RTS](https://forum.ada-lang.io/t/porting-the-gnat-rts/4397)).
9. Log event interning (§14.2): how to assemble the host-side rendering table for [defmt](GLOSSARY.md#g-defmt)-style deferred formatting without proc macros — convention (enum + comment pragma harvested by a tool), a `boardgen` sibling, or plain per-crate event documentation? Also: wire format of `Machine.Log.Arg` (single scalar vs. fixed tuple vs. per-event record).
10. svd2ada gap analysis (§9): which of the required capabilities (array folding, `Volatile_Full_Access`/`Object_Size` steering, plain-word views, SPARK aspects from SVD access attributes, vendor-extension annotations) exist today, which to upstream, and whether an svdtools-equivalent patch tool must be written for the Ada pipeline or [svdtools](https://github.com/rust-embedded/svdtools) itself can be reused as-is (it is generator-agnostic — it patches SVD, not Rust). Note the existing `<name>.svd2ada` helper-file hook as the natural attachment point for annotations.
11. Remote register maps (§15.4): schema for the bus-binding annotation (I2C/SPI, address encoding, auto-increment, endianness per register); whether `--unlocated` becomes an svd2ada mode or a separate back-end sharing its SVD front end; interaction of generated `Modify` shadows with SPARK state abstraction.
12. Bus claims (§8.5). Settled by the blocking arbiter (`TODO.md` #13):
    - `Machine.I2C.Config` is the bus speed (standard/fast/fast-plus).
    - `Machine.SPI.Config` is the mode 0–3, a clock upper bound in Hz and the bit order.
    - `Try_Acquire` has the same profile as `Acquire` and reports `Busy` at once.

    - The async arbiter queues one request per device (a pending flag each), granted round-robin through an `On_Grant` formal: no queue-depth parameter, no overflow (§8.5).
    - The tasking arbiter's ceiling is a generic formal `Ceiling`, default `System.Priority'Last`: it covers every task and masks no interrupt. A board whose interrupt handler calls `Try_Acquire`/`Release` raises it to that handler's `Interrupt_Priority`. `Apply` and `Is_Idle` run outside the protected object, so a protected action is one scan over the device flags and a high ceiling costs little. GNATprove checks the ceiling statically; whether a runtime raises `Program_Error` on a violation varies (the native macOS one does not).

    Contention is exercised in `host_test` (two drivers, one mock bus) and, with real tasks, in `tasking_test`. No spike has a second device on a real bus yet.

13. Multi-interface peripherals (§8.6).

    Answered (`TODO.md` #14):
    - Microwire is its own signature, not a `Generic_Master` variant. Per the RP2040 datasheet, the PL022 sends a fixed 8-bit control word, receives nothing meanwhile, and gets one 4–16-bit RX entry per control word after a fixed one-clock wait state (§8.6).
    - On AVR, `Is_Idle` is shared on the parent. It is built from TXC0, which the data phases clear when they start a frame (as the datasheet requires when TXC0 is used this way). TXC0 has a gap: it is only set by a completed frame, so a freshly enabled, still unused interface reads "not idle".
    - AVR does not require TX/RX to be off before UMSEL changes; it requires that no transmission is ongoing while the registers change (datasheet 7810D §20.5.1). Clearing TXEN0 does not stop a frame in flight (§19.6.5), so `Is_Idle` must be checked before `Disable`. The MSPIM initialization order matches the datasheet's example.

    Still open:
    - whether SSP-style BSY semantics fit the same parent shape;
    - whether raw dual/quad becomes a `Config` field.


**Roadmap sketch**

1. `machine` 0.x with `Digital_Out/In`, `UART`, `Clock`, `Delays` signatures + `machine_blocking`.
2. Two proving-ground implementations far apart: [`rp2040_hal`](https://github.com/JeremyGrosser/rp2040_hal)-based L2 (Cortex-M0+, light + light-tasking) and `atmega328p_hal` (AVR [ZFP](GLOSSARY.md#g-zfp)) — port one real driver (e.g. SSD1306) across both; measure code size vs. hand-written. Stand up the SVD patch pipeline (§9) on `rp2040_pac` in the same step, including the svd2ada gap analysis (open question 10).
3. Add `SPI_Master`, `I2C_Master`; add `machine_async` prototype on RP2040; [A0B](GLOSSARY.md#g-a0b) interop review with godunko.
4. `maker` + `maker_pico`; Hub IDE integration ([thread 4296](https://forum.ada-lang.io/t/an-embedded-ecosystem-for-beginners/4296)).
5. `boardgen` prototype: TOML → generated `Board` package for the Pico, consumed by `maker_pico`.
6. PolarFire SoC bare-metal: `mpfs_pac` + `mpfs_hal` on the [bb-runtimes](https://github.com/AdaCore/bb-runtimes) `polarfiresoc` targets to validate the top of the range (SMP stays a runtime concern).
7. **Write the Ada Machine Reference Manual (AMRM) and Rationale.** The spec must ultimately be defined the way the Ada standard library is — by a normative document in the style of the [Ada RM](http://www.ada-auth.org/standards/22rm/html/RM-TOC.html)'s library annexes and the accompanying [Rationale](http://www.ada-auth.org/standards/rationale12.html), **not by the Ada sources of the `machine` crate**. RM-style clause structure per convention package and signature: name and visible part, Static Semantics, Dynamic Semantics (bounded-time and never-blocking obligations, chained-status semantics), Legality/conformance rules, Implementation Requirements, Implementation Advice (e.g. `Inline_Always` expectations, code-size guidance), Documentation Requirements (what a `<mcu>_hal` must state in `HAL_Info`). The `machine` crate thereby becomes the *reference implementation that conforms to* the AMRM rather than the definition itself — implementations can be verified against prose semantics, disputes are settled by the manual not by GNAT behavior, and the document (not code) is what a future standardization effort (à la Ravenscar's path into RM D.13) would build on. The Rationale is seeded by this concept document and the §18 decision record; its form is fixed in §14.6 and D22.
8. **Start the Ada Machine Book (§14.6, D22).** Set up its repository with the style guide, the `verify/` listing project compiled in CI against the pinned crate set, and the first chapters drawn from this document and the spike appendices. It grows with the crates; edition 1 ships with `machine` 1.0.
9. `machine` 1.0 freeze — defined as AMRM 1.0 plus a conforming reference implementation (and the matching book edition); RFC on [forum.ada-lang.io](https://forum.ada-lang.io) with both documents.
