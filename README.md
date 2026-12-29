# Ada Machine — An Opinionated Platform Architecture for Embedded Ada

<img src="assets/ada-machine.jpg" alt="Ada Machine" style="width: 100%; max-width: 1408px;">

- **Status:** Draft 0.5 — 2026-07-21
- **Author:** Manuel Stahl (with research assistance)
- **In scope:** 8-bit (ATtiny/ATmega AVR) through 32-bit (RP2040-class Cortex-M) to 64-bit (PolarFire SoC-class RISC-V); [MPU](GLOSSARY.md#g-mpu)-based memory protection; [SMP](GLOSSARY.md#g-smp) and [AMP](GLOSSARY.md#g-amp) multicore; two privilege levels (RISC-V M-/U-Mode, ARM privileged/unprivileged) — always on embedded runtime profiles (bare metal / [Ravenscar](GLOSSARY.md#g-ravenscar)-class tasking).
- **Out of scope:** [MMU](GLOSSARY.md#g-mmu)-based virtual memory and IOMMU — the line where full OSes begin (§2) — and x86 targets.

---

## Documents

The concept document is split into parts. Section numbers are those of the single document it was split from and did not change, so a reference such as "README §8.5" in the sources, in `TODO.md` or in a commit message is found through the section map below.

| Document | Contents |
|---|---|
| README.md (this file) | Summary, goals and non-goals (§1–§2) |
| [ARCHITECTURE.md](ARCHITECTURE.md) | What the design is (§4–§16) |
| [RATIONALE.md](RATIONALE.md) | Why: prior art, alternatives considered, positioning, decision record (§3, §6.7, §7.1, §10.1, §15.1, §17–§18) |
| [ROADMAP.md](ROADMAP.md) | Open questions and roadmap (§19) |
| [GLOSSARY.md](GLOSSARY.md) | Terms used by all parts |
| [RTS.md](RTS.md) | Runtimes as a hierarchy of Alire crates: where the boundaries belong |
| [RTS-GUIDE.md](RTS-GUIDE.md) | How to build such a runtime with Alire and GPR |
| [SPIKES.md](https://github.com/Ada-Machine-Org/ada-machine/blob/spikes/SPIKES.md), on branch `spikes` | The four spikes (Appendices A–D), with their code in [`ada-machine-spikes/`](https://github.com/Ada-Machine-Org/ada-machine/tree/spikes/ada-machine-spikes) |
| [TODO.md](https://github.com/Ada-Machine-Org/ada-machine/blob/spikes/TODO.md), on branch `spikes` | Action plan from the review of the spikes |

## Branches

| Branch | Holds | Changes it takes |
|---|---|---|
| `main` | The design documents, and the production implementation as it is written. No crate is here yet | Crates enter through pull requests. What a crate has to meet is being decided in [#14](https://github.com/Ada-Machine-Org/ada-machine/issues/14), [#15](https://github.com/Ada-Machine-Org/ada-machine/issues/15) and [#17](https://github.com/Ada-Machine-Org/ada-machine/issues/17) |
| [`spikes`](https://github.com/Ada-Machine-Org/ada-machine/tree/spikes) | The four spikes that tried the design, their appendices and the action plan from their review. This was `main` until 2026-12-27 | Corrections that users of those crates need. Nothing new |
| [`rts`](https://github.com/Ada-Machine-Org/ada-machine/tree/rts) | The runtime experiments (`rts-spikes/`) and the logs of bringing them up | The same |

Where a change goes and how code enters `main` is in [CONTRIBUTING.md](CONTRIBUTING.md).

The design documents are maintained on `main` only. `RTS.md` and `RTS-GUIDE.md` were taken from `rts` at 6e7e4f3; the copies that `spikes` and `rts` still hold are the state of that day.

**Section map**

| § | Section | Document |
|---|---|---|
| 1 | Summary | [README.md](#1-summary) |
| 2 | Goals and non-goals | [README.md](#2-goals-and-non-goals) |
| 3 | Lessons taken from prior art | [RATIONALE.md](RATIONALE.md#3-lessons-taken-from-prior-art) |
| 4 | Architecture overview | [ARCHITECTURE.md](ARCHITECTURE.md#4-architecture-overview) |
| 5 | The layer model, refined from thread 4364 | [ARCHITECTURE.md](ARCHITECTURE.md#5-the-layer-model-refined-from-thread-4364) |
| 6 | The contract: package-spec convention (L2) | [ARCHITECTURE.md](ARCHITECTURE.md#6-the-contract-package-spec-convention-l2) |
| 6.7 | Package-hierarchy ordering: exec-first vs. peripheral-first | [RATIONALE.md](RATIONALE.md#67-package-hierarchy-ordering-exec-first-vs-peripheral-first) |
| 7 | Error model | [ARCHITECTURE.md](ARCHITECTURE.md#7-error-model) |
| 7.1 | Chained status — fail all-or-nothing | [ARCHITECTURE.md](ARCHITECTURE.md#71-chained-status--fail-all-or-nothing) |
| 7.1 | Alternative considered: discriminated result records (Rust-style `Result`) | [RATIONALE.md](RATIONALE.md#71-alternative-considered-discriminated-result-records-rust-style-result) |
| 8 | Execution adapters (L3) | [ARCHITECTURE.md](ARCHITECTURE.md#8-execution-adapters-l3) |
| 9 | PAC crates (L1) | [ARCHITECTURE.md](ARCHITECTURE.md#9-pac-crates-l1) |
| 10 | Runtime compatibility (L0) | [ARCHITECTURE.md](ARCHITECTURE.md#10-runtime-compatibility-l0) |
| 10.1 | The L0/L1 seam: why the runtime must not depend on the PAC | [RATIONALE.md](RATIONALE.md#101-the-l0l1-seam-why-the-runtime-must-not-depend-on-the-pac) |
| 11 | Device driver crates (L4) | [ARCHITECTURE.md](ARCHITECTURE.md#11-device-driver-crates-l4) |
| 12 | The beginner layer (L5): `maker` | [ARCHITECTURE.md](ARCHITECTURE.md#12-the-beginner-layer-l5-maker) |
| 13 | Board wiring (L6): the `Board` package | [ARCHITECTURE.md](ARCHITECTURE.md#13-board-wiring-l6-the-board-package) |
| 13.1 | Alternative considered: a board description in TOML and a generator | [RATIONALE.md](RATIONALE.md#131-alternative-considered-a-board-description-in-toml-and-a-generator) |
| 14 | Cross-cutting concerns | [ARCHITECTURE.md](ARCHITECTURE.md#14-cross-cutting-concerns) |
| 15 | Typed I/O: records on the wire | [ARCHITECTURE.md](ARCHITECTURE.md#15-typed-io-records-on-the-wire) |
| 15.1 | Why `'Read`/`'Write` cannot be the core mechanism | [RATIONALE.md](RATIONALE.md#151-why-readwrite-cannot-be-the-core-mechanism) |
| 16 | Crate map and naming | [ARCHITECTURE.md](ARCHITECTURE.md#16-crate-map-and-naming) |
| 17 | Positioning: Ada Machine compared with related ecosystems | [RATIONALE.md](RATIONALE.md#17-positioning-ada-machine-compared-with-related-ecosystems) |
| 18 | Decision record | [RATIONALE.md](RATIONALE.md#18-decision-record) |
| 19 | Open questions and roadmap | [ROADMAP.md](ROADMAP.md#19-open-questions-and-roadmap) |
| Appendix A | Spike 1: BME280 on RP2040 over I²C, blocking | [SPIKES.md](https://github.com/Ada-Machine-Org/ada-machine/blob/spikes/SPIKES.md#appendix-a--spike-1-bme280-on-rp2040-over-ic-blocking) |
| Appendix B | Spike 2: BME280 on ATmega328P over SPI or I²C | [SPIKES.md](https://github.com/Ada-Machine-Org/ada-machine/blob/spikes/SPIKES.md#appendix-b--spike-2-bme280-on-atmega328p-over-spi-or-ic) |
| Appendix C | Spike 3: BME280 on ESP32-C3 over SPI, DMA-driven under tasking | [SPIKES.md](https://github.com/Ada-Machine-Org/ada-machine/blob/spikes/SPIKES.md#appendix-c--spike-3-bme280-on-esp32-c3-over-spi-dma-driven-under-tasking) |
| Appendix D | Spike 4: I²C target on STM32G474, exposing time + RNG | [SPIKES.md](https://github.com/Ada-Machine-Org/ada-machine/blob/spikes/SPIKES.md#appendix-d--spike-4-ic-target-on-stm32g474-exposing-time--rng) |

---

## 1. Summary

**On the name.** The platform claims the term **Ada Machine**; the spec crate and its root package are simply `Machine`. This is a deliberate homage to TinyGo's [`machine` package](https://tinygo.org/docs/reference/machine/) and MicroPython's [`machine` module](https://docs.micropython.org/en/latest/library/machine.html) — the two ecosystems that proved "machine" is the word embedded developers reach for when they mean *the chip, portably* — and it signals the shared philosophy: one name, same spec shape everywhere, selected at build time. Driver code reads accordingly: `with package Bus is new Machine.Blocking.Generic_I2C_Master (<>)`.

Ada Machine is a layered hardware abstraction architecture for embedded Ada, designed as a set of small [Alire](GLOSSARY.md#g-alire) [crates](GLOSSARY.md#g-crate) rather than a monolithic library. Its central commitments:

1. **The portable contract is compile-time, not runtime.** On-chip peripherals are exposed through a *package-spec convention* (same spec shape, different body per MCU — the [TinyGo](https://tinygo.org/docs/reference/machine/)/[modm](https://modm.io) model). Portable device drivers are *[generic packages](GLOSSARY.md#g-generic)* with narrow formal parameters, checked against *[signature packages](GLOSSARY.md#g-signature)*. No [tagged types](GLOSSARY.md#g-tagged), no access-to-class-wide, no dispatching in the core.
2. **The core API never blocks.** Every hardware-access operation either completes in bounded short time or returns immediately with status. Blocking, interrupt/[DMA](GLOSSARY.md#g-dma)-driven, and tasking behavior are *adapters* layered on top, each compiled only when the runtime profile supports it.
3. **Register access lives in per-MCU [PAC](GLOSSARY.md#g-pac) crates** — generated from [SVD](GLOSSARY.md#g-svd), then hand-curated — separate from both the runtime and the HAL implementation.
4. **[SPARK](GLOSSARY.md#g-spark) is mandatory, 8-bit viability is mandatory.** Every core crate carries `SPARK_Mode` specs and must pass [GNATprove](GLOSSARY.md#g-gnatprove) flow analysis; any construct GNATprove rejects, or that costs RAM on an ATtiny (512 B), is excluded from the core contract. Non-provable conveniences are quarantined in one clearly marked optional crate.
5. **Initialization stays MCU-specific.** The contract abstracts only the data phase; configuration is native. Wiring a board is a short Ada package, `Board`, which the developer writes from pieces that the HAL, the board crate and the drivers provide (§13). A tool reads it and checks what a compiler cannot see; nothing of it exists at run time, and it is the same on AVR.
6. **Beginner ergonomics are a separate layer** (`maker`), an Arduino-API clone where pins are integers — never a constraint on the HAL itself.

This resolves the tension identified in the forum threads ([4364](https://forum.ada-lang.io/t/towards-a-hal-for-multiple-runtimes/4364), [4296](https://forum.ada-lang.io/t/an-embedded-ecosystem-for-beginners/4296)): the [ADL](GLOSSARY.md#g-adl)'s tagged-interface [`hal` crate](GLOSSARY.md#g-halcrate) works well on Cortex-M with the [light runtime](GLOSSARY.md#g-light) but is not SPARK-provable, effectively unusable on AVR, and forces one synchronous API onto runtimes with different capabilities. Ada Machine instead follows the path Rust's [embedded-hal](GLOSSARY.md#g-eh) 1.0 validated — a tiny, stable, dependency-light contract with per-MCU implementations and execution-model variants in separate crates — translated into Ada's compile-time idioms.

**The stack** (dependency rules in §4, execution detail in §5):

| Layer | Role | Ships as |
|---|---|---|
| L6 | board wiring — the project's `Board` package, and the tool that checks it | `<board>_bsp`, `boardgen` |
| L5 | `maker` — Arduino-like beginner API | `maker_<board>` |
| L4 | portable device drivers | one crate per device |
| L3 | execution adapters — blocking / async / tasking | `machine_blocking` · `_async` · `_tasking` |
| L2 | **the contract** — never-blocking per-MCU HAL | `<mcu>_hal` |
| L1 | register bindings | `<mcu>_pac` |
| L0 | runtime — startup, traps, timekeeping (not peripherals) | `light_<mcu>` · `light_tasking_<mcu>` · `embedded_<mcu>` · `avrada_rts` |
| — | shared types, error kinds, [signatures](GLOSSARY.md#g-signature) | `machine` |

## 2. Goals and non-goals

**Goals**

- One contract that a driver author targets once, and that runs unmodified from ATtiny to PolarFire SoC — always on **embedded runtime profiles** ([light](GLOSSARY.md#g-light), light-tasking, embedded / [Ravenscar](GLOSSARY.md#g-ravenscar)/[Jorvik](GLOSSARY.md#g-jorvik)). This includes [MPU](GLOSSARY.md#g-mpu)-partitioned systems, two privilege levels (M-/U-Mode, privileged/unprivileged), and [SMP](GLOSSARY.md#g-smp) as well as [AMP](GLOSSARY.md#g-amp) multicore.
- **Replace vendor driver libraries with SPARK-proven Ada over time.** The `<mcu>_hal` crates are intended to grow toward full-featured, formally analyzed peripheral coverage — taking over the role vendor C libraries (and [ADL](GLOSSARY.md#g-adl)) play today. The Ada Machine *contract*, however, abstracts only the common minimum: full hardware features are native L2 surface of each `<mcu>_hal`, never contract.
- First-class [Alire](GLOSSARY.md#g-alire) integration: everything is a crate; the runtime, [PAC](GLOSSARY.md#g-pac), HAL, adapters, drivers and board support resolve through normal dependency resolution.
- [SPARK](GLOSSARY.md#g-spark) as a hard requirement: all specs in `machine`, PACs, L2 HALs, adapters and portable drivers are `SPARK_Mode`; the contract must never force a user program out of SPARK (see §6.6).
- Zero-cost on the smallest targets: a GPIO toggle through the HAL must compile to the same instructions as direct register access (`sbi`/`cbi` on AVR, single `str` on Cortex-M).
- Honest abstraction: standardize only what is actually common (data-phase operations); leave configuration MCU-specific, because "the abstraction is leaky by design" ([Grosser, thread 4364](https://forum.ada-lang.io/t/towards-a-hal-for-multiple-runtimes/4364)) — no two MCUs configure an I2C peripheral the same way.
- **Board and device wiring in Ada, resolved at compile time**, on every target: the project's `Board` package holds the instantiations and init calls, a wrong pin does not compile, and a tool checks what lies between declarations (§13). What a [devicetree](GLOSSARY.md#g-devicetree) describes in a language of its own is ordinary source here.

**Non-goals**

- **Full OS targets, and the hardware that implies them.** Linux (e.g. on PolarFire SoC) and other rich-OS environments are out of scope, and so are [MMU](GLOSSARY.md#g-mmu)-based virtual memory, the IOMMU, and x86 — an Ada Machine program runs in a single physical address space, protected at most by an [MPU](GLOSSARY.md#g-mpu). (A Linux-userspace L2 implementation remains *conceivable* — precedent: [linux_hal](https://alire.ada.dev/crates/linux_hal.html) — and would demonstrate that the contract abstracts behavior rather than silicon, but it is not designed for, tested, or maintained as a target.)
- Runtime-swappable / dynamically loaded drivers. If you need heterogeneous device lists behind one pointer, use the optional `machine_classes` adapter (§8.4) and accept its costs.
- Runtime device discovery or a runtime devicetree: all configuration is resolved at compile time.
- Binary driver distribution ([CMSIS-Driver](https://arm-software.github.io/CMSIS_5/Driver/html/index.html) style). Out of scope for the core; the beginner layer may ship prebuilt board libraries as an optimization.
- A conformance test suite and a migration guide for existing crates — both valuable, both deliberately deferred to separate documents.

---

*Prepared 2026-07-14; appendices rewritten 2026-07-20 to document the first three implemented spikes; Appendix D added 2026-07-21 for spike 4 (I²C target + RNG on STM32G474). Sources: [Towards a HAL for multiple runtimes (thread 4364)](https://forum.ada-lang.io/t/towards-a-hal-for-multiple-runtimes/4364); [An embedded ecosystem for beginners (thread 4296)](https://forum.ada-lang.io/t/an-embedded-ecosystem-for-beginners/4296); [Ada_Drivers_Library](https://github.com/AdaCore/Ada_Drivers_Library) and issues [#25](https://github.com/AdaCore/Ada_Drivers_Library/issues/25)/[#401](https://github.com/AdaCore/Ada_Drivers_Library/issues/401); [Alire crate index](https://alire.ada.dev/crates.html); [embedded-hal 1.0 announcement](https://blog.rust-embedded.org/embedded-hal-v1/) and [migration notes](https://github.com/rust-embedded/embedded-hal/blob/master/docs/migrating-from-0.2-to-1.0.md); [Zephyr device model](https://docs.zephyrproject.org/latest/kernel/drivers/index.html) and [devicetree](https://docs.zephyrproject.org/latest/build/dts/index.html); [ArduinoCore-API](https://github.com/arduino/ArduinoCore-API); [TinyGo machine package](https://tinygo.org/docs/reference/machine/); [modm](https://modm.io); [GNAT Academic Program / GHAL](https://github.com/GNAT-Academic-Program) ([ghal_examples](https://github.com/GNAT-Academic-Program/ghal_examples), [gpio_generic](https://github.com/GNAT-Academic-Program/gpio_generic), [i2c_generic](https://github.com/GNAT-Academic-Program/i2c_generic)); [A0B](https://github.com/godunko/a0b-i2c) (godunko); [rp2040_hal](https://github.com/JeremyGrosser/rp2040_hal) (JeremyGrosser); [AVRAda](https://github.com/RREE/AVRAda_Lib) (RREE); [damaki runtime crates](https://github.com/damaki/stm32g4xx-runtimes) (including [embedded_stm32g4xx](https://alire.ada.dev/crates/embedded_stm32g4xx) on Alire); [bb-runtimes](https://github.com/AdaCore/bb-runtimes) (PolarFire SoC targets); [svd2ada](https://github.com/AdaCore/svd2ada); [startup_gen](https://github.com/AdaCore/startup-gen); for Appendix D: [STM32G474RE product page](https://www.st.com/en/microcontrollers-microprocessors/stm32g474re.html) and [RM0440 reference manual](https://www.st.com/resource/en/reference_manual/rm0440-stm32g4-series-advanced-armbased-32bit-mcus-stmicroelectronics.pdf) (STMicroelectronics); the STM32G474xx CMSIS device header ([stm32duino/Arduino_Core_STM32](https://github.com/stm32duino/Arduino_Core_STM32)); [JCGobbi/Nucleo-STM32G474RE](https://github.com/JCGobbi/Nucleo-STM32G474RE).*
