# Ada Machine — Spike Review Action Plan

Derived from the architecture review of `ada-machine-spikes/` (2026-07-20). Items
are ordered by how much they gate a `machine` 1.0 freeze. Section numbers in
parentheses (and "README §N") reference the concept document; its section map
in `README.md` says which part holds each section.

Legend: **P0** = must resolve before freezing any contract · **P1** = doc/spec
reconciliation, cheap and clarifying · **P2** = consistency & cleanup.

Guiding principle from the review: the contract *shapes* are mostly right; what
is missing is **breadth of validation**, not restructuring. Prioritise widening
the evidence base over re-designing.

---

## P0 — Contract validation (blocks 1.0 freeze)

### 1. Validate the I²C contract against a non-FIFO controller — DONE
`Machine.I2C.Generic_Master` was modelled on RP2040's DW_apb_i2c command FIFO and
RP2040 was the *only* I²C controller in the spikes. STM32 I²C / AVR TWI are
register-event state machines, not command FIFOs — the shape's fit was unverified.
(README §6.3, B.4, C.4, open question 3)

- [x] Add an AVR TWI I²C L2 spike (`atmega328p_hal`): implemented `Set_Target`,
      `Can_Push`, `Push_Write`, `Push_Read_Request`, `Can_Pop`, `Pop` over TWCR/TWDR/TWSR
      (`atmega328p-i2c.ads/.adb`). Closes the missing **8-bit I²C** data point.
- [x] Wired the *unchanged* `bme280` driver over TWI (`spike2_avr/src/i2c/`,
      selectable via the new `BME280_BUS` Alire config switch alongside the
      existing SPI wiring) — confirms the portability claim survives a second,
      structurally different I²C controller.
- [x] TWI *does* fit, but not without contortion — documented, not hidden:
      TWI has no FIFO and no auto-start-on-write, so a full byte transfer needs
      up to three chained hardware actions (START, address+R/W, data) the first
      time in a transaction, gated one at a time by the single TWINT flag.
      `Push_Write`/`Push_Read_Request` hide the START/address sub-steps behind a
      **bounded busy-spin** (§6.2 permits "completes in bounded short time", not
      only "returns immediately") — each sub-step is one hardware action, same
      order of magnitude as the register setup `Enable` already does
      synchronously elsewhere in this HAL. Only the actual data byte — the
      repeated, hot-path operation — stays fully async, gated by `Can_Push`/
      `Can_Pop` reading `TWINT` directly, the same depth-1 shape as
      `ATmega328P.SPI`'s `Busy`. No signature revision was needed.
- [x] **Revised after the first run on a Raspberry Pi Pico (2026-12-30), without a
      sensor.** Errors that come after the last push got lost: `Write` to an absent
      device returned `Ok`, and `Write_Read` ended in `Timed_Out` instead of
      `Nack_Address`. No simulator case had an absent device. `Generic_Master` now
      has `Can_Finish` and `Finish`, `RP2040.I2C0.Can_Pop` is also true after an
      abort, `Set_Target` drops an abort nobody has seen, and `ATmega328P.I2C` sends
      a STOP after a NACK (it left the bus occupied). Checks: `I2C_Checks` in
      `host_test`, the case `i2c-absent` of `make sim-avr`, and on the Pico
      `FAIL INIT-BUS_FAULT` with `START, 0xEC NACK, STOP` on the bus.
- **Done when:** two structurally different I²C controllers instantiate the same
      signature and drive the same driver, OR the signature is revised and
      re-validated. → RP2040's command FIFO and AVR TWI's register-event state
      machine both drive `Machine.Blocking.I2C` + unmodified `bme280`; `alr build`/
      `alr gnatprove` pass clean (flow, same residual-tolerance level as the rest
      of the repo) for both `spike2_avr`'s SPI and I2C variants.

### 2. Fix the `machine_async` ISR race (critical-section signature, §14.4) — DONE
`Machine.Async.SPI` shares `Active`/`Sent`/`Got` with the ISR pump using only
`Volatile`, and `Generic_Await.Exchange` writes `Active := False` to abort on
timeout — a real race with `On_Interrupt`. §14.4's critical-section signature
exists precisely to close this and is not implemented anywhere.
Files: `machine_async/src/machine-async-spi.adb`

- [x] Add `machine/src/machine-generic_critical_section.ads` (formals:
      `Mask_State`, `Enter`, `Leave`) per §14.4.
- [x] Instantiate/thread it through `Machine.Async.SPI` around the abort and the
      shared-state updates the ISR also touches. Added a required generic formal
      package `with package Critical is new Machine.Generic_Critical_Section (<>);`
      (matching this codebase's existing "required formal package" idiom, e.g.
      `Port`/`Time` elsewhere) and bracketed the three genuinely-racy mainline
      regions in Enter/Leave: `Start_Exchange`'s kick-off (from `Active := True`
      through the first `Push`/`Sent := 1`), `Read_Response`'s `Got`+`RX_Buf`
      snapshot, and `Generic_Await.Exchange`'s timeout-abort (`Active := False`).
      `On_Interrupt` itself stays untouched by design (hardware ISR-entry masking
      already covers it; re-disabling inside it would only cost the hot path).
      Both existing instantiation sites updated: `spike2_avr/src/spi/avr_board.ads`
      now instantiates `Machine.Generic_Critical_Section` with the real ATmega
      SREG implementation (below); `machine_tasking/src/machine-tasking-generic_spi.adb`
      passes a documented no-op (`Mask_State => Boolean`, both ops trivial) --
      justified in a comment there: on that path, whatever attaches
      `Async_Core.On_Interrupt` to the real vector must, under Ravenscar/Jorvik,
      be a protected procedure (the only legal `pragma Attach_Handler` target),
      so a board routing its `Exchange` calls through that same protected
      object's operations gets real atomicity for free -- the same "defer to
      the runtime's own primitive" shape `Signal`/`Done`'s `Suspension_Object`
      already uses for the completion signal.
- [x] Provide the ATmega implementation (I-bit in SREG) so spike 2 exercises it.
      Added `atmega328p_hal/src/atmega328p-critical_section.ads/.adb`
      (`ATmega328P.Critical_Section`): `Mask_State` is the raw saved `SREG`
      byte; `Enter` reads `SREG` then `cli`s in one inline-asm block, `Leave`
      restores the saved byte with a single `out` -- nesting-safe (save/restore,
      never blind set/clear), body `SPARK_Mode => Off` for the inline asm
      (mirrors `ATmega328P.Delays.Sleep_Idle`), spec stays `SPARK_Mode`. Both
      marked `Inline_Always` (like every other HAL leaf primitive) so the
      native-host stand-in build (no AVR calls in sight) drops the never-called
      body instead of assembling AVR-only mnemonics for the host backend --
      the real AVR cross-build (spike2_avr) forces genuine inlining at its real
      call sites. `spike2_avr/src/spi/avr_board.ads` instantiates
      `Machine.Generic_Critical_Section` with it and threads it into `SPI_Async`.
- [x] Added a ghost-balance proof on top of the Enter/Leave bracketing, and
      **verified** it with GNATprove (not just built): a package-level
      `In_Critical : Boolean := False with Ghost` in `Machine.Async.SPI`'s spec,
      set True right after each `Critical.Enter` and False right before the
      matching `Critical.Leave` in the body, with `Post => ... and then not
      In_Critical` on `Start_Exchange`, `Read_Response`, and
      `Generic_Await.Exchange`, plus `pragma Loop_Invariant (not In_Critical)`
      in `Generic_Await.Exchange`'s poll loop -- turning "every Enter is
      matched by a Leave on every control-flow path" into a GNATprove
      obligation instead of a hand-checked claim. First attempt also added
      `Pre => not In_Critical` and an `In_Critical = In_Critical'Old`
      restatement to each Post; that version's *own* postconditions proved
      fine, but instantiating it through `Machine.Regmap.Generic_SPI_Binding`
      (spike2_avr's `avr_board.ads`, the `Regs` binding used by the BME280
      driver) produced two brand-new "precondition might fail" residuals there
      (confirmed absent on a baseline `gnatprove-spike2_avr` run of the
      pre-ghost-balance tree) -- a real collateral regression, since Regmap's
      `Write_Reg`/`Read_Regs` have no way to see or discharge a precondition
      about a ghost global private to one specific `Bus` actual. Fixed by
      resetting `In_Critical := False` as the first statement of each of the
      three top-level operations (rather than requiring the caller to prove
      it) and dropping the `Pre`/`'Old` restatement, keeping only the `Post =>
      not In_Critical` that actually matters -- this still catches the exact
      same bug (a future early return between an `Enter` and its `Leave`
      leaves `In_Critical` True at that return, failing the same
      postcondition), just without a caller-visible precondition to leak.
- **Done when:** the timeout-abort path can no longer interleave with `On_Interrupt`
      on the shared state, and spike 2 wires a real critical section, AND the
      ghost-balance postconditions added on top are proved with no new
      residual. **Met**: `make machine`, `make machine_async`,
      `make atmega328p_hal`, `make machine_tasking`, `make test` (host_test,
      all checks passed), and a real AVR cross-build (`make spike2_avr`,
      `make spike2_avr-i2c`) all pass; `make spike3_esp` (the tasking/DMA
      path) still builds too. `make gnatprove-machine_async`/
      `gnatprove-atmega328p_hal`/`gnatprove-spike2_avr` all exit clean (0),
      with only pre-existing "medium" residuals unrelated to this change
      (bme280's Bosch arithmetic, PAC address-specification warnings,
      `ATmega328P.SPI`'s own long-standing residuals) -- no new proof
      failures. The ghost-balance postconditions/loop invariant are only
      exercised through a *full* instantiation of `Machine.Async.SPI`, and
      spike2_avr's `avr_board.ads` is the only place in the tree that provides
      one (spike3_esp's SPI path uses the unrelated `Generic_DMA_SPI`, never
      `Machine.Async.SPI`; `machine_tasking`'s own instantiation is itself
      inside another, never-concretely-instantiated generic, so GNATprove can
      only do weaker contextual analysis on it, reported no failures either)
      -- `gnatprove-spike2_avr` is therefore the load-bearing evidence for
      this proof, and it now discharges clean, verified against a baseline
      run of the pre-ghost-balance tree to confirm no residual is new.

### 3. Close the "v1 signature list" gap or re-scope the claim — DONE
README §6.3 advertises v1 = `Digital_Out, Digital_In, UART, SPI_Master,
I2C_Master, Clock, Delays`. Shipped: `Digital_Out, Clock, Delays, I2C, SPI, UART`.
GPIO `Is_High` in every HAL still conforms to nothing because there is no `Digital_In`.

- [x] **Refine the GPIO shape first (review feedback, 2026-07-21), then add `Digital_In`
      under it — one unit of work.** Introduced `machine/src/machine-gpio.ads`
      (`Machine.GPIO`, `type Level is (Low, High)`); moved
      `machine-generic_digital_out.ads` → `machine/src/machine-gpio-generic_digital_out.ads`
      (now `Machine.GPIO.Generic_Digital_Out`, formal `Set (To : Level)`); added
      `machine/src/machine-gpio-generic_digital_in.ads` (`Machine.GPIO.Generic_Digital_In`,
      formal `Get return Level`) and instantiated it against each of `rp2040_hal`'s,
      `atmega328p_hal`'s and `esp32c3_hal`'s own `Is_High` via a thin `Get` wrapper in
      each HAL's `tests/conformance.ads/.adb`.
      *Honest feedback on the two suggestions that prompted this:*
      (1) the `(Low, High)` type is worth adopting — for **explicitness/type-safety** and to
      match embedded-hal's `PinState {Low, High}` (§3), **not** "more states in future": a
      digital *output* is two-state by definition, and Hi-Z / open-drain are
      *configuration/direction* concerns the contract deliberately keeps out of the data
      phase (D8, §6.1), so the enum stays binary.
      (2) moving it under `Machine.GPIO` is exactly what §6.3/D18's two-axis grid prescribes
      **once a companion type exists** — it removes the "standalone because no companion
      type" exception §6.3 currently grants `Generic_Digital_Out`, and lets
      `Digital_In`/`Digital_Out` share one `Level` (mirroring `Machine.I2C`/`Machine.UART`).
- [x] Rippled the rename/type change through every consumer found by
      `grep -rn "Generic_Digital_Out"`: `machine_regmap`'s `Generic_SPI_Binding` (the `CS`
      formal package and its `CS.Set (False/True)` calls → `CS.Set (Low/High)`); every
      `CS_Set` wrapper (`spike2_avr/src/spi/avr_board.{ads,adb}`,
      `spike3_esp/src/board.{ads,adb}`, and each HAL's `tests/conformance.{ads,adb}`
      including `stm32g474_hal`'s, a fourth consumer the grep also turned up) —
      `(High : Boolean)` → `(To : Machine.GPIO.Level)`, body compares `To = High`; plus
      the two `esp32c3_pac` header comments that named the old unit. Confirmed via
      `make all`/`make test` (every crate builds, host_test passes) and
      `make gnatprove-rp2040_hal`/`-atmega328p_hal`/`-esp32c3_hal`/`-spike2_avr`/
      `-spike3_esp` (all exit 0, checked byte-for-byte against a clean-`HEAD` baseline
      via `git stash`: identical residual sets on four crates, one *fewer* medium residual
      on `spike3_esp` — an unrelated bme280 Bosch-arithmetic check that proved this time,
      most likely prover-timing noise, not a regression). README updated too (§6.3's code
      block and "standalone direct children" sentence, §6.4's `CS_Set` example, D18).
- [x] Decide UART: either add a minimal `Machine.UART` + `Generic_Port` spike
      (README's showcase example), or explicitly mark UART out-of-scope for the
      spikes in the README so the v1 claim isn't overstated. Done via
      `Machine.UART`/`Machine.UART.Generic_Port`/`Machine.Blocking.Generic_UART`,
      instantiated against a real L2 UART in all three HALs (`RP2040.UART0`,
      `ATmega328P.USART0`, `ESP32C3.UART0`) and each HAL's own conformance unit —
      driven end-to-end by TODO #10's UART-backed logging facility, not just a
      standalone conformance check.
- **Done when:** every convention subprogram a HAL exposes has a signature it is
      checked against, or the README scopes the exception. **Met**: UART, SPI, I2C,
      Clock, Delays and now `Digital_Out`/`Digital_In` (via `Machine.GPIO`) all have a
      signature every claiming HAL is instantiated/conformance-checked against;
      `Is_High` no longer conforms to nothing.

---

## P1 — Spec ↔ implementation reconciliation (cheap, do alongside P0)

### 4. Amend the adapter dependency rule for `machine_tasking` — DONE
README §4 says "L3 adapters depend on `machine` only," but `machine_tasking`
legitimately wraps `machine_async` + `machine_blocking` (§8.3). The rule is what's
wrong, not the code.
Files: `README.md` §4/§16, `machine_tasking/alire.toml`, `spike3_esp/alire.toml`

- [x] Reworded §4 (adapters depend on `machine` and may compose other adapter crates
      — `machine_tasking → machine_async`, §8.3) and the §16 crate-map "Depends on" row.
- [x] Added a "tasking runtime is a genuine dependency, intentionally not pinned — none
      exists for the spike targets" note to `machine_tasking/alire.toml`, documenting the
      §5 gating mechanism (rather than leaving it silently absent).
- [x] Fixed `spike3_esp/alire.toml`'s stale "awaited through a protected entry" wording →
      "polling a plain protected function under an Ada.Real_Time deadline (not a protected
      entry — Ravenscar's No_Select_Statements bans timed entry calls)".
- **Done when:** the rule as written matches the shipped dependency graph and no
      manifest describes a mechanism the code doesn't use. **Met.**

### 5. Give abort/cleanup operations a defined status convention (§7.1) — DONE
`ESP32C3.SPI2.Cancel_Transfer` takes `Status : in out` but `pragma Unreferenced`s
it and always runs — a silent break of skip-if-pending. This is arguably correct
for teardown (it's called *because* an error is pending) but currently masquerades
as an ordinary chained op.
Files: `README.md` §7.1, `esp32c3_hal/src/esp32c3-spi2.adb`

- [x] Added §7.1 **rule 7 (abort/cleanup exception)**: teardown ops run regardless of a
      pending error and do NOT take a chained `in out Status` (they take no status, or an
      `out`-only status; the owner keeps its pending status across the call).
- [x] Re-typed `Cancel_Transfer` statusless across the board: `Machine.Tasking.
      Generic_DMA_SPI`'s formal, `ESP32C3.SPI2.Cancel_Transfer` (dropped the inert
      `in out Status` + its `pragma Unreferenced`), and the adapter's call site. No change
      needed at `spike3_esp/src/board.ads` (name-based association, both parameterless).
      Only teardown op in the tree; the STM32 `Pop`/`Push` `Status`-IN warnings are a
      *different* gap (data-phase bus-fault detection), tracked in #11.
- **Done when:** the spec names the exception explicitly and no op declares a `Status`
      parameter it ignores. **Met**: `make machine_tasking`/`esp32c3_hal`/`spike3_esp` +
      `make test` pass; `gnatprove-esp32c3_hal`/`-spike3_esp` exit 0 with only pre-existing
      residuals — the change *removed* `Cancel_Transfer`'s old "Status could be IN" smell
      rather than adding one.

---

## P2 — Conformance, config, and consistency

### 6. Fill the conformance-unit holes — DONE
- [x] DMA-SPI profiles: documented as **intentionally board-level**, not instantiated in
      `esp32c3_hal/tests/conformance.ads`. Instantiating `Machine.Tasking.Generic_DMA_SPI`
      (an L3c *adapter*) there would force this L2 HAL to depend on machine_tasking (L3),
      inverting the layering; the conformance is checked where both are visible —
      `spike3_esp/src/board.ads` instantiates it with exactly ESP32C3.SPI2's three
      procedures. Added a comment explaining this (a documented, architecturally-forced
      deferral, not a hole).
- [x] Defined `machine/src/machine-hal_info.ads` (`Machine.HAL_Info.Descriptor`): one
      presence flag per v1 class (GPIO/UART/SPI/I2C/Clock/Delays), fields defaulted so the
      console/boardgen descriptor (§10.3/§13) grows additively. Replaces the per-HAL ad-hoc
      `Has_X` constants — which were also **stale** (RP2040 said no UART though it has one;
      ATmega said no I2C though #1 added TWI).
- [x] Rewrote `RP2040.HAL_Info`/`ATmega328P.HAL_Info` to the standard shape and added the
      previously-missing `ESP32C3.HAL_Info`. Each mirrors its own `tests/conformance.ads`
      (every `True` has a matching conformance instantiation).
- **Done when:** each HAL has a `HAL_Info` of the standard shape and every signature it
      implements is instantiated in its own conformance unit. **Met**: `make machine`/
      `rp2040_hal`/`atmega328p_hal`/`esp32c3_hal` + `make test` pass, and the esp32c3_hal
      conformance unit compiles; DMA-SPI conformance is documented board-level.

### 7. Plumb the compile-time configuration mechanism end-to-end
"Everything the binary does is what the manifest says" (§14.5) is unproven: the
PAC/HAL `.gpr` files never include `config/` or `with` the generated
`*_config.gpr`, so `No_Elaboration_Code`, `Pure`, and `-O3 -gnatn` are dead.

- [x] Adopted the standard Alire gpr layout on `machine` as the reference (done under
      #10: `with "config/machine_config.gpr";`, `config` added to `Source_Dirs`).
      Rolled out to `atmega328p_hal` and all three PACs (`rp2040_pac`, `atmega328p_pac`,
      `esp32c3_pac`) -- each `.gpr` now `with`s its generated `config/<crate>_config.gpr`
      and lists `config` in `Source_Dirs`, mirroring `machine`'s pattern exactly (no
      layout invented). Verified the restrictions are actually live, not just present:
      every migrated crate's `<crate>_config.ali` records `RR NO_ELABORATION_CODE`, and
      the AVR cross-build's own compile log shows `atmega328p_hal_config.ads` (the
      generated one) being compiled for the real ATmega328P target, not just the host
      stand-in. **Were left for a follow-on, now completed** (2026-07-22, see the bullet below): `rp2040_hal`, `esp32c3_hal`, `stm32g474_pac`,
      `stm32g474_hal`, `bme280`, `machine_async`, `machine_blocking`, `machine_regmap`,
      `machine_tasking`, `time_rng_target`, `host_test`, `avrada_rts`, and all four
      spikes -- each already has a generated `config/` dir waiting to be wired the same
      way.
- [x] Deleted the hand-authored duplicate `atmega328p_hal/src/atmega328p_hal_config.ads`.
      Confirmed *why* deleting it is load-bearing, not just hygiene: with both it and the
      newly-wired-in `config/atmega328p_hal_config.ads` (Alire-generated) present in
      `Source_Dirs` at once, `alr build` silently compiled the **stale hand-authored
      copy** and ignored the generated one -- no duplicate-source error or warning from
      gprbuild -- confirmed by comparing the compiled unit's recorded source timestamp
      (via the `.ali`) against both candidate files' mtimes. So wiring `config/` into
      `Source_Dirs` without removing the duplicate would have left `No_Elaboration_Code`
      still dead for this crate while *looking* wired. F_CPU unaffected: the deleted
      file's hardcoded `16_000_000` matches `alire.toml`'s `[configuration.variables]`
      default (`F_CPU = 16_000_000`) and the generated `config/atmega328p_hal_config.ads`
      carries the same value; `ATmega328P.Delays`/`.Clock`/`.I2C`/`.USART0`'s
      `ATmega328P_HAL_Config.F_CPU` references still resolve post-deletion (Ada's
      case-insensitivity makes this the same unit as the generated
      `Atmega328p_Hal_Config`).
- [x] **Follow-up rollout (2026-07-22): remaining crates migrated + Alire compiler
      switches now actually applied.** Wired `config/<crate>_config.gpr` into `rp2040_hal`,
      `esp32c3_hal`, `stm32g474_pac`, `stm32g474_hal`, `bme280`, `machine_async`,
      `machine_blocking`, `machine_regmap`, `machine_tasking`, `time_rng_target`,
      `host_test`, and the four spikes -- each `.gpr` now `with`s its config project, lists
      `config` in `Source_Dirs`, AND applies `<Crate>_Config.Ada_Compiler_Switches` in
      `package Compiler`. That last part fixes **Alire's compiler switches previously being
      ignored** (the hand-simplified gprs bypassed them); every crate now builds under its
      Alire build-profile switches. Also disabled Alire's C-header generation repo-wide
      (`[configuration] generate_c = false` in all 21 `alire.toml`s; no `*_config.h` was
      tracked, nothing to `git rm`).
- **Done when:** the generated config restrictions actually take effect and no crate
      carries a duplicate config unit. **Met**: the config layout + Alire compiler switches
      are live across every crate, and C-header generation is off repo-wide. `make all`
      (21 crates incl. the AVR cross-build) + `make test` pass clean, and a
      `gnatprove-rp2040_hal` spot-check shows only pre-existing read-to-clear flow warnings
      -- no restriction loosened, no proof regression.

### 8. Canonicalize PAC volatility encoding — DONE
Representation is meant to be svd2ada *policy* (§9), so decide once and apply
uniformly. Converge on the ESP32-C3 encoding (the review's model). Coupled with
the proof pass the "Not in scope here" section deferred (two of three HALs
using volatile-function/expression patterns flow analysis rejects) — both
closed together since the PAC encoding and the HAL flow contracts over it are
one seam.

- [x] Replaced the blanket `Volatile` on `rp2040_pac` `IO_Bank0.Pin_Regs`/
      `Pin_Regs_Array` and `Pads_Bank0.Pad_Array` with explicit
      `Async_Readers, Async_Writers` (ordinary MMIO read/write, matching
      ESP32C3_PAC.GPIO's plain registers) — §6.6/§9's conformance defect.
      No `Volatile_Full_Access` on these: every field/element is a whole
      32-bit word at its own offset (no sub-word bit-field decomposition),
      so a component store already compiles to one full-width write; said
      so explicitly in a comment rather than leaving it implicit.
- [x] `rp2040_pac-sio.ads`'s SET/CLR/XOR/OE_SET/OE_CLR: `Effective_Reads =>
      False` (a narrower claim — only that reading these back has no side
      effect) → ESP's `Async_Readers, Effective_Writes => True` (each write
      is individually significant, matching what the hardware actually
      does with these write-1/pulse aliases).
- [x] Added `Volatile_Full_Access` + explicit `Size => 32` to every register
      in `rp2040_pac-sio.ads` (RP2040's single-cycle IO block: the
      datasheet defines only full 32-bit access on this bus) and, for
      uniformity across all three PACs per this item's own "Done when,"
      to `esp32c3_pac-gpio.ads`'s GPIO matrix registers (RISC-V-bus
      analogue of the same requirement). `atmega328p_pac` gets a header
      comment instead of any VFA: AVR's 8-bit I/O bus has only one access
      width to begin with, so VFA has nothing to rule out there — a
      genuine "does not apply," not an oversight, and said so explicitly
      rather than silently adding nothing. No register anywhere needed the
      "leave and note why" carve-out for bit-manipulated fields: every
      register in all three PACs is either an opaque scalar (masks/shifts
      combined in software) or, for `ESP32C3_PAC.GDMA.Descriptor`, only
      ever assigned as a whole aggregate — so VFA was never at risk of
      breaking anything, it was simply absent everywhere until now.
- [x] Proof-coupling (the deferred item from "Not in scope here"): audited
      `rp2040_hal`'s `rp2040-{gpio,i2c0,clock}.ads/.adb` and
      `atmega328p_hal`'s `atmega328p-{spi,gpio}.ads/.adb` against
      `esp32c3_hal`'s clean model. Found `Volatile_Function` on every
      hardware-reading function, the read-alone-into-a-local pattern (RM
      7.1.3(9)), and the no-`Pre`-on-a-volatile-function-call pattern
      already in place on both HALs (evidently from earlier sessions'
      work, not newly added here) — the one real gap left was `Global`
      classifying `RP2040_PAC.IO_Bank0.Pins`/`Pads_Bank0.Pads` as `Output`
      in `RP2040.GPIO.Configure`, `RP2040.I2C0.Enable` and
      `RP2040.UART0.Enable` when each call only ever writes the one
      array element at its target pin — a real "partial update claimed as
      Output" defect (this item's own point 3), reclassified to `In_Out`
      in all three. `atmega328p_hal`'s `spi.ads`/`gpio.ads` needed no
      change at all — already conformant.
- **Done when:** one documented volatility encoding per register-kind,
      applied across all three PACs, **and** `rp2040_hal`/`atmega328p_hal`
      are flow-clean like `esp32c3_hal`. **Met**: `make all` (21 crates) and
      `make test` (host_test, all checks passed) pass; `make
      gnatprove-rp2040_hal`/`-atmega328p_hal`/`-esp32c3_hal`/
      `-spike1_pico`/`-spike2_avr`/`-spike2_avr-i2c`/`-spike3_esp` all exit
      0. Checked byte-for-byte against a clean-`HEAD` baseline via `git
      stash`: `rp2040_hal`/`spike1_pico` each lost exactly the 6 "might not
      be set" low-severity flow findings the `Output`→`In_Out` fix
      addresses and gained nothing new (two PAC address-spec warnings
      picked up a "correct volatile properties" clause, same warning
      class, not a new one); `atmega328p_hal`/`esp32c3_hal`/`spike2_avr`
      identical; `spike2_avr-i2c`/`spike3_esp` each showed one bme280
      Bosch-arithmetic residual swap for a different one in the same
      accepted category (confirmed prover-timing noise by rerunning
      `gnatprove-spike3_esp` a second time, not a regression) — no new
      residual class anywhere, and the two array-Global fixes actually
      *removed* real (if low-severity) flow findings rather than adding
      any.

### 9. Smaller cleanups
- [x] **Naming rule:** decide whether a single-instance peripheral is `SPI` or `SPI0`
      and state it in §6.1. `ATmega328P.SPI` currently diverges from `RP2040.I2C0` /
      `ESP32C3.SPI2`; copy-paste-portable app code depends on the answer.
      (Documented, not renamed: §6.1 now states the rule — name after the MCU's own
      datasheet designation, bare where the silicon has one unnumbered instance
      [`ATmega328P.SPI`], numbered where the silicon numbers them [`RP2040.I2C0`,
      `ESP32C3.SPI2` — SPI0/1 are flash-reserved]. `ATmega328P.SPI` was already
      correct; no code changed.)
- [x] **Regmap auto-increment assumption:** `Regmap.Generic_Device.Read_Regs` bakes
      "auto-incrementing burst read" into the *bus-neutral* seam. Document the
      assumption and plan how a non-auto-increment device is expressed before the
      next non-BME280 driver lands.
      (README §15.4 now states the assumption plus the plan for a non-auto-increment
      device: prefer a binding that issues one addressed single-register read per
      byte behind the same `Read_Regs` profile; fall back to a non-burst
      `Generic_Device` variant with a `Read_Reg` single-register formal only if that
      framing doesn't fit. One-line caveat comment added at the `Read_Regs` formal in
      `machine/src/machine-regmap-generic_device.ads`. Plan only, no new code.)
- [x] **esp32c3_pac GDMA over-curation:** a whole interrupt/config/peri-sel block is
      0-referenced and self-labelled "for completeness" — tensions with §9 rule 1.
      Trim, or confirm the DMA path isn't silently relying on reset defaults.
      (Trimmed the genuinely dead registers/constants: `GDMA_INT_RAW/ENA/CLR_CH0` +
      their done/EOF bit constants [driver polls SPI2's own `SPI_DMA_INT_RAW`
      instead], and the unused AUTO_RET/RESTART/AUTO_WRBACK/EOF_MODE bit-position
      constants on registers that are otherwise kept. Kept, with an explicit
      reset-default-dependency comment: `GDMA_IN/OUT_CONF0_CH0` and
      `GDMA_IN/OUT_PERI_SEL_CH0` — these route/configure the DMA channel and are
      left unwritten by this spike, so correctness genuinely depends on their POR
      default; real hardware bring-up must audit them [same "compiles, doesn't run
      yet" caveat as README Appendix C finding 4]. `esp32c3_pac`/`esp32c3_hal`/
      `spike3_esp` still build; gnatprove shows no new residuals, GDMA's own proved-
      check count dropped 9→6 from the trim.)
- [x] **Alire tag hygiene:** dropped the `"hal"` tag from the four PACs (`rp2040_pac`,
      `atmega328p_pac`, `esp32c3_pac`, `stm32g474_pac`) and the `machine` spec crate; the
      four `*_hal` crates keep it. (Done in the 2026-07-22 config sweep.)
- [x] **Demo main:** `spike3_esp/src/main.adb` is a tight unpaced retry loop that
      re-measures a never-initialized device on Initialize failure. Add pacing/guard —
      it's the example people copy.
      (Added a 500 ms `Machine.Tasking.Delays.Delay_Ms` pace at the end of the loop,
      and a guard: on any non-`Ok` `Status` the loop now re-attempts
      `Initialize`/`Configure` before the next `Measure`, instead of resetting
      `Status` straight to `Ok` and re-measuring a possibly-never-initialized
      device.)

### 10. Wire a UART-backed logging facility into every spike
Originally: every spike instantiated `bme280` with the default **null** `Log_Event`,
so the logging design was entirely unexercised. All three spikes should demonstrate
the architecture's logging facility, backed by a UART, end-to-end. (README §14.1
null-object formals, §14.2 deferred formatting + static thresholds, §10.3 the
diagnostic channel a log sink reuses.) Spike 1 now does; spikes 2 and 3 still use
the null default.

**Depends on the UART work in P0 #3** — a log sink backed by a UART presupposes a
`Machine.UART` signature and a `<MCU>.UARTx` L2 package in each HAL. Sequence this
after #3.

- [x] Extend `machine/src/machine-log.ads`: add `type Level is (Error, Warning,
      Info, Debug, Trace)` and the enabled threshold as an Alire config variable
      rendered to a static constant (so disabled `if L <= Enabled_Level` folds away —
      §14.2). Ties into the config plumbing in #7. Done via `machine/alire.toml`'s
      `Log_Level` `[configuration.variables]` entry, bridged into `Machine.Log.
      Enabled_Level` through `Machine_Config.Log_Level_Kind'Pos`/`Level'Val` (a static
      expression, so the fold still holds) — `machine` is the first crate wired
      end-to-end per #7's config plumbing; a dependent crate overrides it from its
      own `alire.toml` (`spike1_pico/alire.toml` does, as a working example).
- [x] Define the log-sink shape as a generic formal (deferred formatting: the sink
      receives `Level` + `Event_Id` + scalar `Arg`, never a formatted string — §14.2),
      defaulted `is null` so not wiring it still costs nothing (§14.1). Done via
      `Machine.UART`/`Machine.UART.Generic_Port`/`Machine.Blocking.Generic_UART` in
      `machine`, plus BME280's pre-existing `Log_Event ... is null` formal.
- [x] Provide a `machine_blocking`-based sink implementation that drains log events
      over an L2/L3 UART ("a log sink is just the §10.3 diagnostic channel wearing a
      different hat"). The spikes have no runtime FIFO (§10.3), so the pragmatic
      transport is a direct blocking UART drain — document that choice. Done via
      `machine_blocking`'s `Machine.Blocking.UART` (chained `Put`, §8.1) and
      `Machine.Blocking.Log_Sink` (the direct drain, generic over any
      `Machine.UART.Generic_Port` instance; documents the no-runtime-FIFO choice
      in its own header comment).
- [x] In each board wiring (`spike1_pico`, `spike2_avr`, `spike3_esp`), instantiate
      `bme280` with a real `Log_Event` bound to that UART sink instead of the null
      default; emit at least the existing driver events (`Wrong_Chip_Id`, `Bus_Fault`,
      `Timed_Out`) and a per-measurement Info/Trace line. Done for all three: RP2040
      UART0, ATmega328P USART0 (both the SPI and I2C bus variants share one
      `main.adb`), and ESP32-C3 UART0 each got a real PAC + L2 HAL package and a
      `Log_Event` wired at Warning severity, plus an Info-level per-measurement line
      emitted directly by each `main.adb`.
- [x] Keep the discipline from §14.2: log only decisions/state transitions/error
      paths — never per-byte data phases, never inside L2 primitives. Held
      throughout: the per-measurement trace is emitted once per `Measure` call
      from `main.adb`, never inside a UART L2 body.
- [x] Extend `host_test` to instantiate the driver with a recording log sink and
      assert on emitted events (the logging formals double as test probes — §14.5).
      Done via `host_test`'s `Recording_Log_Sink` + a bad-chip-id mock regmap,
      asserting the `Wrong_Chip_Id` path emits exactly the expected event/arg.
- **Done when:** all three spikes route their driver's log events through a
      UART-backed sink using the deferred-formatting + static-threshold facility, and
      `host_test` verifies emitted events via a recording sink. **Met.**

### 11. Close spike 4's open items (I²C target + RNG, Appendix D) — DONE
Spike 4 (`spike4_g474`, STM32G474) introduced two new `machine` signatures --
`Machine.I2C.Generic_Target` and `Machine.RNG.Generic_Source` -- plus a
spike-local responder (`time_rng_target`), proven against one real HAL
(`stm32g474_hal`, GNATprove-clean) and a scripted `host_test` mock (latch
consistency, repeated-START register-pointer persistence, settable-epoch
write, all passing). Several things were deliberately deferred rather than
silently glossed over (README §18 D19, Appendix D). All closed:

- [x] **Verify `stm32g474_pac`'s RCC enable-bit positions against a primary
      source -- and it found a real bug.** Checked against ST's `cmsis-device-g4`
      `stm32g474xx.h` (read in the browser pane and grepped for the `*_Pos`
      macros, not from search-result summaries, several of which were
      contradictory or invented): `AHB2ENR.RNGEN` was **bit 18 (the L4
      position) but is bit 26 on the G4** -- the RNG would have been unclocked
      on silicon while every test passed. Fixed in `stm32g474_pac-rcc.ads`;
      `GPIOAEN`/`GPIOBEN` (0/1), `TIM2EN` (0), `I2C1EN` (21), the RCC register
      offsets and `RNG_BASE` were right. Not RM0440 itself (the PDF was not
      read) -- the CMSIS header is ST's own machine-readable source for the
      same facts. Also surfaced and fixed: the RNG's 48 MHz clock comes from
      HSI48, which is **off after reset** (`CRRCR`, offset 0x98, `HSI48ON`
      bit 0 -- added to the PAC; `STM32G474.RNG.Enable` now starts it with a
      plain write, no wait: L2 never waits and `Is_Ready` already gates on
      DRDY). `CCIPR.CLK48SEL` reset-to-HSI48 is relied on, not rewritten --
      that default is from search results, not the CMSIS header.
- [x] **Recompute `STM32G474.I2C1`'s `TIMINGR`.** Replaced the placeholder
      `0x2000_090E` (SCLDEL = 0, which violates the setup-time constraint)
      with `0x30420F13` (standard mode, I2CCLK = 16 MHz = HSI16 = PCLK1, the
      reset-default clock this HAL runs on), with the arithmetic in
      `stm32g474-i2c1.adb`: tPRESC 250 ns, SCLDEL 1250 ns, SDADEL 500 ns,
      SCLL 5.0 us, SCLH 4.0 us against the I2C v2 timing constraints.
      **Derived by hand, not run through STM32CubeMX and not copied from
      RM0440's example table** (the survey could not retrieve it) -- the
      value matches my recollection of ST's 16 MHz standard-mode example but
      that is not a verification. **Trap found:** the Alire runtime
      `embedded_stm32g4xx` defaults to a 170 MHz PLL clock, which would make
      this value wrong; a real-runtime build must pin `SYSCLK_Src = HSI16`
      (below).
- [x] **Bus-fault detection in `STM32G474.I2C1.Pop`/`.Push`.** `BERR` (ISR
      bit 8) -> `Bus_Error`, `ARLO` (bit 9) -> `Arbitration_Lost`, bit
      positions from the CMSIS header; `OVR` deliberately not mapped
      (cannot occur with clock stretching on, `NOSTRETCH = 0`). Skip-if-pending
      and `Data := 0` preserved. First attempt cleared the flag in `Pop`/`Push`
      and GNATprove rightly objected (`"ICR" might not be written` on the
      skip path); the flags are now cleared at the transaction boundary
      (`Ack_Address`/`Clear_Stop` write `ICR` with the error-clear bits too),
      keeping `Pop`/`Push` write-free on the error path (fail clean, §7.1
      rule 2). The "Status not modified, could be IN" notes are gone.
- [x] **Second structurally different target-mode controller, and the
      promotion decision.** Added `ATmega328P.I2C_Target`
      (`atmega328p_hal/src/atmega328p-i2c_target.ads/.adb`, TWI slave mode:
      one `TWINT` flag plus a `TWSR` status code, versus STM32's separate
      flags) -- instantiates `Machine.I2C.Generic_Target` unchanged
      (`tests/conformance.ads`), flow/proof clean, `spike2_avr` (both bus
      variants) still cross-builds. It needed three documented
      contortions, none a signature change: `Ack_Address` cannot always
      release the stretch (a read phase needs `TWDR` loaded first, costing
      one bit of L2 state, `Acked`); a read phase ends with the master's NACK
      status, not a STOP event; clock stretching is intrinsic, so there is no
      overrun to report. The signature's comments now say so. **Decision:
      `Generic_Target` promoted to the v1 list.** Likewise a second RNG:
      `ESP32C3.RNG` (a bare `SYSCON` data register, `0x6002_6000 + 0xB0`,
      checked against esp-idf `reg_base.h`/`syscon_reg.h`) has no ready or
      health flags at all and instantiates `Machine.RNG.Generic_Source`
      unchanged; the signature's comment now says `Ok` never means "true
      random" (entropy-source enabling is native config -- esp-idf documents
      RF/ADC noise sources). **Decision: `Generic_Source` promoted.** Also
      added `Has_I2C_Target`/`Has_RNG` to `Machine.HAL_Info.Descriptor`
      (HALs close aggregates with `others => False`) and moved
      `STM32G474.HAL_Info` onto the Descriptor. **Evidence level, plainly:**
      the second instances are compiled, flow/proof-checked and
      conformance-instantiated, not run on silicon or against a TWI model; the
      decision is reversible. README §6.3, D19 and Appendix D updated.
- [x] **`Machine.I2C.Generic_Target_Regfile`: decided not to generalise.**
      `Time_RNG_Target` is still the only target-mode application; the
      mirror of `Regmap.Generic_Device` waits for a second one (§6.3, same
      one-data-point rule). It stays spike-local.
- [x] **Real cross-build attempted -- and it works.** In a scratch copy
      (repo manifests untouched), adding `gnat_arm_elf` 15.3.1 (already
      installed) and `embedded_stm32g4xx` 16.0.0 (fetched by Alire) plus the
      runtime project-file lines links a Cortex-M4 (`7E-M`) ELF, ~67 kB text.
      Recipe and the `SYSCLK_Src = HSI16` requirement are recorded in
      `spike4_g474/alire.toml`; not made the default build so `make` needs no
      runtime download. Not flashed or run.
- **Done when:** the RCC/TIMINGR facts are checked against RM0440, `Pop`/
      `Push` either detect bus faults or the deferral is reflected in a
      signature-level comment (not just a HAL-body one), and the
      v1-promotion/generalization questions have an explicit answer either way.
      **Met**, with the qualifications above (CMSIS header rather than RM0440;
      `TIMINGR` hand-derived). `make all` (21 crates + spike2_avr's I2C
      variant) and `make test` pass; `gnatprove` on `stm32g474_hal` (+ its
      conformance project) proves all checks, `spike4_g474` is residual-for-
      residual identical to the pre-change baseline, `atmega328p_hal`'s new
      package and `esp32c3_hal`'s new `ESP32C3.RNG` add no residual beyond
      the expected "Status not modified" on the health-less RNG. The two
      pre-existing `tests/conformance.adb` SPARK errors (a volatile call in
      `GPIO*_Get`) in the ATmega/ESP32 conformance projects are unrelated and
      untouched. (Fixed since, in RP2040's too; `make gnatprove` now covers the
      conformance projects of all four HALs.)

### 12. Chip-select semantics over Digital_Out (`Machine.SPI.Generic_Chip_Select`)
Proposal (review feedback, 2026-07-22): a zero-cost wrapper over
`Machine.GPIO.Generic_Digital_Out` that captures CS polarity
(`Active_Low`/`Active_High`) and exposes `Assert`/`Deassert`, living in SPI space
(SPI is the only CS user today). **Valid — and it corrects a real misplacement, not
just ergonomics.** `Machine.Regmap.Generic_SPI_Binding` currently **hardcodes
active-low** CS (`CS.Set (Low)` to assert, `CS.Set (High)` to deassert), baking
device/board polarity into the *bus-neutral* binding — the wrong layer (§6.1: CS
belongs to whoever owns the topology). The wrapper moves polarity to the wiring and
lets the binding speak in semantics, so an active-high-CS device stops being a silent
latent break.

- [x] Add `Machine.SPI.Generic_Chip_Select` (child of the `Machine.SPI` class package
      — SPI *space*, but deliberately NOT part of the `Generic_Master` data-phase
      signature, per §6.1): generic over `with package Pin is new
      Machine.GPIO.Generic_Digital_Out (<>)` plus a **static** polarity formal, exposing
      `procedure Assert` / `procedure Deassert`, both `Inline_Always`. Static formal +
      inline ⇒ each folds to a single `Pin.Set` (one GPIO store) — zero-cost. Landed as
      `machine/src/machine-spi-generic_chip_select.ads/.adb`. Confirmed structurally:
      `Assert`/`Deassert` carry `Inline_Always`; `Polarity : CS_Polarity` is a plain
      (non-generic-package) static formal object, so the `if Polarity = Active_Low`
      folds at instantiation. GNATprove on spike2_avr/spike3_esp even flags the
      untaken branch ("statement has no effect, in instantiation at board.ads:...")
      -- direct evidence the fold happens.
- [x] Polarity: added `type CS_Polarity is (Active_Low, Active_High)` to `Machine.SPI`
      (`machine/src/machine-spi.ads`) -- reads best, matches the proposal, keeps the
      binary D8 discipline (no tri-state/open-drain CS).
- [x] Retyped `Machine.Regmap.Generic_SPI_Binding`'s `CS` formal from
      `Machine.GPIO.Generic_Digital_Out` to `Machine.SPI.Generic_Chip_Select`, and
      replaced the hardcoded `CS.Set (Low)`/`(High)` with `CS.Assert`/`CS.Deassert`
      (`machine_regmap/src/machine-regmap-generic_spi_binding.ads/.adb`). Fail-clean
      preserved unchanged: CS is still deasserted right after `Bus.Exchange` on both
      the write and read paths, error or not.
- [x] Rippled the wiring: `spike2_avr/src/spi/avr_board.ads` and `spike3_esp/src/
      board.ads` each instantiate the digital-out pin as `CS_Pin`, then wrap it as
      `CS is new Machine.SPI.Generic_Chip_Select (Pin => CS_Pin, Polarity =>
      Machine.SPI.Active_Low)` (BME280 CS is active-low on both spikes) and pass that
      `CS` to `Generic_SPI_Binding`. These two instantiations are themselves the
      conformance proof (§6.1's own pattern for this kind of wrapper); no separate
      conformance unit added. Updated README §6.1's CS paragraph (the spike2_avr SPI
      walkthrough) to describe the wrapper and the zero-cost fold.
- Naming note: `Assert`/`Deassert` are the right verbs anyway — `Select`/`Deselect` is
      out because `select` is an Ada reserved word.
- Scope note (YAGNI): keep it CS-specific in SPI space for now. A *general*
      `Machine.GPIO`-level active-polarity output (reusable for enable/reset/active-low-LED
      lines) is the tempting generalization, but there is no second consumer in the spikes
      — generalize only when one appears (§3/§6.3, "standardize proven classes only").
- **Done when:** SPI CS polarity lives in the wiring via `Machine.SPI.Generic_Chip_Select`,
      `Generic_SPI_Binding` no longer hardcodes active-low, and it still compiles to the
      same single GPIO store as today (confirm `Inline_Always` + static fold). **Done**:
      `make all` (21 crates + spike2_avr's I2C variant) and `make test` both pass;
      `gnatprove-spike2_avr`/`-spike3_esp` exit 0 with no new residual class versus a
      `git stash` baseline (the one bme280 Bosch-arithmetic overflow check that seemed
      to differ between runs was confirmed, by rerunning the unmodified baseline
      itself, to be ordinary prover-timing flakiness inherent to that already-accepted
      residual bucket, not something this change introduced).

### 13. Bus claims for shared buses (README §8.5, D20) — blocking, async and tasking DONE
README §8.5 adds exclusive bus tenure ("bus claim") as an L3 concern: a
`Machine.Generic_Bus_Claim` signature, per-execution-model arbiters, `Acquire`/`Release`
as `is null` driver formals, and common `Config` records. Every spike has exactly one
device per bus, so contention is exercised in `host_test` only. Ties into #2 (the arbiter
uses `Machine.Generic_Critical_Section`) and #12 (`Generic_SPI_Binding`/the I²C
binding are where a driver's transfers get bracketed).

- [x] `Busy` added to `Machine.I2C.Transaction_Status` / `Machine.SPI.Transaction_Status`
      (right after `Timed_Out`; **not** to the L2 `Bus_Status`), and also to
      `Machine.Regmap.Access_Status` and `BME280.Device_Status` (both appended last,
      so existing `'Pos` verdict/blink codes are unchanged; BME280 log event
      `0x0004`, known to `tools/decode_log.py`). Config records settled (README §19
      Q12): `Machine.I2C.Config` = `Speed` (standard/fast/fast-plus);
      `Machine.SPI.Config` = `Mode` 0–3, `Clock_Hz` (an upper bound) and `Order`
      (MSB/LSB first).
- [x] `machine/src/machine-generic_bus_claim.ads`: formals `Config`, `Status_Kind`
      (the class's `Transaction_Status`, since I²C and SPI each have their own),
      `Acquire (Cfg, Status : in out)`, `Try_Acquire` (same profile, `Busy` at once:
      the ISR form) and `Release`.
- [x] `Machine.Blocking.Bus_Claim` (crate `machine_blocking`):
      - The claim is a volatile flag, test-and-set under the critical section.
      - `Acquire` spins up to the generic `Timeout_Ms`, then reports `Timed_Out`;
        a timeout of 0 reports `Busy` at once.
      - The arbiter remembers the active `Config` (starting at `Initial_Config`) and
        calls the `Apply` formal only when it changes.
      - Ghost `Held`, with `Post => not Held` on `Release`.
      - Nested `Generic_Device_Claim (Device_Config)` gives the per-device
        `Acquire (Status)`/`Try_Acquire (Status)`/`Release` that drivers take as
        formals.
      - Self-check `As_Signature` instantiates `Generic_Bus_Claim`.
      - No `Pre => not Held` on `Acquire`: it would leak into every caller reached
        through a generic formal chain, the same trap `Machine.Async.SPI` documents
        for `In_Critical`. Non-recursion is proved on the claimant's side instead
        (next item).
- [x] `Machine.Async.Bus_Claim` (crate `machine_async`), the async arbiter. Nothing
      in it waits:
      - `Try_Acquire (Dev, Cfg, Status)`: granted now or `Busy` at once; the ISR form
        and what the per-device `Acquire (Status)` is, since the async model never
        waits.
      - `Request (Dev, Cfg, Granted, Status)`: granted now, or queued. A queued
        request is granted later through the `On_Grant (Dev)` formal, exactly once,
        from whichever context frees the bus (`Release`, `Cancel`, `Service`).
      - `Cancel (Dev, Was_Granted)` withdraws a request (driver-side timeout); if the
        grant already happened it says so and releases.
      - Queue depth (README §19 Q12), answered: **one slot per device**. Claims are
        non-recursive, so a device has at most one outstanding request, and the
        claimants are the discrete `Device` formal. The queue is a pending flag per
        device: no depth parameter, no overflow. Grants go round-robin after the last
        holder, so a waiter is passed over at most once by every other device, and
        `Try_Acquire` gets `Busy` while anything is pending.
      - Interface switches (§8.6 Tier B): `Apply` only when the `Config` changes, and
        only once `Is_Idle` holds. The arbiter cannot wait for that, so such a grant
        is deferred, and the application calls `Service` when the shifter is idle
        (its transmit-complete interrupt or main loop).
      - Ghost `Held` per device; `Post => not Held (Dev)` on `Release`/`Cancel` is
        proved. Per-device `Generic_Device_Claim (Dev, Device_Config)` gives the
        driver formals and instantiates `Generic_Bus_Claim` (`As_Signature`).
- [x] `host_test` async case (`mock_async_port`, `async_bus`, `async_claim_checks`):
      three devices on one port, two of them Motorola and one TI SSP.
      - Free bus: `Request` granted at once, without `On_Grant`.
      - Contention queues: a second `Request` from a waiting device or from the holder
        is `Busy` (rule 2).
      - `Release` grants the next waiter round-robin (not FIFO), switching the
        interface.
      - Not idle: the switching grant is deferred, the bus stays free, nobody jumps
        the queue (not even on the active interface), `Service` grants once idle.
      - `Cancel` before and after the grant; a `Release` by a non-holder does
        nothing; a pending error skips the request.
      - Mutation checks: granting without the idle check makes the mock report
        "Apply while a frame is still shifting out"; letting `Try_Acquire` ignore
        waiters is caught by the queue-jump case; dropping the skip of the releasing
        device in the grant makes `Grant_Next`'s ghost postcondition unprovable.
      - Limits: single-threaded, so ISR interleaving is not exercised. No async
        driver uses it yet: the regmap bindings are blocking, and
        `Machine.Async.SPI` takes no claim formals.
- [x] `Machine.Tasking.Bus_Claim` (`machine_tasking`), Ravenscar-legal and so Jorvik too:
      - One protected object holds the claim state (claimed, holder, a pending flag per
        device, last holder, active `Config`). Its priority is the generic formal
        `Ceiling`, default `System.Priority'Last` (every task, no interrupt masked); a
        board whose ISR calls `Try_Acquire`/`Release` sets that ISR's
        `Interrupt_Priority`. That answers the Jorvik ceiling question (ROADMAP Q12).
      - `Acquire` waits up to `Timeout_Ms` without entries (no timed entry calls under
        either profile, one queued task per entry under Ravenscar): the waiter takes
        its pending slot, then polls a protected function every `Poll_Period_Us` in a
        `delay until` loop. `Release` hands the bus over round-robin inside the
        protected object, so polling costs latency, not fairness. At the deadline the
        waiter withdraws; a hand-over that raced it is kept. `Timeout_Ms = 0` is `Busy`
        at once.
      - `Apply`/`Is_Idle` run in the claiming task, outside the protected object; the
        switch waits for idle within the same deadline, else the bus is handed on and
        the caller gets `Timed_Out`.
      - No ghost `Held`: written by several tasks it would be an unsynchronized object
        and fail SPARK's concurrency check in every tasking program. The caller-side
        ghost (the regmap bindings' `Claimed`) still applies.
      - Per-device `Generic_Device_Claim (Dev, Device_Config)` with `As_Signature`.
- [x] `tasking_test`, a new host crate under `pragma Profile (Ravenscar)` (its own
      crate because the profile applies to the whole partition): three real tasks
      (OS threads), one mock SPI port with two interfaces.
      - Stress: 300 rounds per task, 600 interface switches; no two holders at once,
        never held in the wrong interface, no `Apply` under a shifting frame (the mock
        keeps the last frame shifting for 30 us after `Release`), every round granted.
      - Hand-over order with the main task holding: "SENSOR,DISPLAY" after RADIO, and
        "RADIO,SENSOR" after DISPLAY with SENSOR queued first (neither FIFO nor a fixed
        device order gives that).
      - Rule 2 (`Busy` for the holder and for a waiter, its slot kept), foreign
        `Release`, timeout with the slot withdrawn, switch timing out while the shifter
        is busy (bus handed back, no `Apply`), `Timeout_Ms = 0`, chained status.
      - Ceiling: a task above `System.Default_Priority` uses the default ceiling. A call
        to an arbiter with `Ceiling => System.Default_Priority` from that task does
        **not** raise `Program_Error` on the native macOS runtime (reported as INFO);
        GNATprove does find it statically ("ceiling priority protocol might not be
        respected", checked with a temporary SPARK prober task).
      - Mutation checks, all caught: no idle wait before `Apply`; no mutual exclusion;
        hand-over in device order instead of after the last holder; a duplicate
        request not refused; a timed-out waiter keeping its slot.
      - 10 consecutive runs green. Proof: the instance flow-analyzes cleanly, the only
        residuals are `Time + Time_Span` range checks (deadline, next wake-up), the
        same accepted bucket as `Machine.Tasking.Delays`.
      - Limits: host threads, not a real-time kernel, so priorities order nothing
        here; no spike uses the arbiter yet.
- [x] Claims threaded through the `machine_regmap` bindings, **not** through `bme280`
      (deviation from the original plan, recorded in README §8.5):
      - Every register access stands alone: for I²C the register pointer travels in
        the same repeated-start transaction; for SPI in the same CS frame. So one
        claim per access in the binding is enough, and BME280 never sees the bus.
      - Claiming in both the driver and the binding would be a recursive claim
        (rule 2). A future driver whose multi-access sequence must not be split takes
        the formals itself, and its binding gets none.
      - Order: `Acquire` → CS assert → transfer → CS deassert → `Release`. `Release`
        runs on the error path too.
      - Ghost `Claimed` in each binding, reset on entry. `Post => not Claimed` is
        proved for every instance, `host_test`'s real arbiter included.
- [x] Single-device AVR build: no instruction for the claim remains in the callers
      (checked in the disassembly: no call to the `null` actuals; `write_reg`'s and
      `read_regs`' only code differences are the new `Busy` arm of `To_Access`).
      **Not byte-identical**, for two reasons that are not the claim itself:
      - The `Busy` mapping costs +6/+8 B in the binding, +12 B in `BME280.Fail` and
        a 2 B `Ev_Busy` constant.
      - The two `null` actuals remain as never-called 2 B `ret` bodies; there is no
        section GC in this build.

      Totals: SPI +30 B `.text`/+2 B `.data` (6938 → 6968), I²C +34 B/+2 B
      (7576 → 7610).
- [x] `host_test` contention case (`shared_bus.ads`, `claim_checks.adb`, mocks
      `mock_i2c_bus`, `mock_critical`, `ticking_clock`):
      - Setup: BME280 (400 kHz) and a second register-file device (100 kHz) on one
        mock I²C bus behind one arbiter.
      - The trace shows claims never overlap, every transfer runs inside its own
        device's claim at that device's speed, and `Apply` runs exactly on a speed
        change.
      - A bus held by an "ISR" gives `Timed_Out` (blocking path; BME280 too) and
        `Busy` (`Try_Acquire`-wired binding, second `Try_Acquire`).
      - An injected NACK still releases the bus, and the other driver carries on
        (§7.1 rule 8).
      - A pending error skips the claim altogether.
      - A deliberately broken binding that skips `Release` on failure is caught.
      - Honest limit: single-threaded, so "no interleaving" is shown by the trace,
        not by real concurrency. No spike has a second device on a real bus yet.
- [ ] `boardgen` (§13) is not spiked, so the `shared = true` bus declaration is design
      only; record it there when `boardgen` is prototyped.
- **Done when:** two drivers share one bus through one arbiter in `host_test` with
      the exclusion and fail-clean-release properties asserted, the arbiter's ghost
      postconditions are proved with no new residual, and the single-device AVR
      build is unchanged. **Blocking model done**:
      - `make test` passes.
      - `make gnatprove` exits 0 for all 22 crates. Compared with CI run 51992312805,
        the only additional residuals are the already-accepted BME280 Bosch-arithmetic
        bucket repeated for the new BME280 instance in `shared_bus.ads`.
      - The AVR build is "claim-free" rather than byte-identical, see above.

      Async and tasking arbiters done as well (see above).

### 14. Peripherals with several interfaces (README §6.1, §6.3, §8.6, D21) — DONE (with two documented limits)
README §8.6 specifies how a peripheral that supports several interfaces (USART as UART,
modem-line UART, IrDA or SPI master; SSP as Motorola/TI/Microwire) is packaged and
switched: parent package per instance, child package per interface with its own data
phase, `Config` for framing, a companion signature for modem lines, Tier A static
exclusion via SPARK preconditions, Tier B within-class switching through the #13 claim,
cross-class switching static only.

- [x] Microwire question (README §19 Q13), from the RP2040 datasheet §4.4.3.14 (the
      PL022). The PL022 TRM itself and the ATmega datasheet were not reachable online.
      - The master sends a fixed 8-bit control word and receives nothing meanwhile
        (RX tristated).
      - After a fixed one-clock wait state, the slave returns 4–16 bits (`DSS`).
      - One TX FIFO entry gives one RX FIFO entry. `SPO`/`SPH` are Motorola-only.
      - **Answer: own signature, not a `Generic_Master` variant.** It is
        half-duplex, the request and the answer differ in width (8 out, ≤ 16 in),
        and nothing is exchanged during the control phase. Deferred until a driver
        needs it.
      - README §8.6 corrected: it said "4–32-bit control", which is ST's variant only.
- [x] `Machine.UART.Generic_Modem_Lines`:
      - polled `Set_RTS`/`Set_DTR`, `Get_CTS`/`Get_DSR`/`Get_DCD`/`Get_RI`;
      - `Modem_Change` added to `Machine.UART.Event`, RI trailing edge only;
      - `Has_UART_Modem_Lines` added to `Machine.HAL_Info`.

      No spike MCU has these lines, so its only conformance instantiation is over a
      mock in `host_test` (`interface_checks.adb`). Also `Frame_Format` (Motorola,
      TI_SSP) added to `Machine.SPI.Config`.
- [x] `atmega328p_hal` restructured:
      - `ATmega328P.USART0` is now the parent: ghost `Active`, `Is_Idle` and
        `Disable`.
      - `ATmega328P.USART0.UART` holds the former body plus `Enable (Config)` and
        `Is_Active`. `Is_Active` is a volatile read of the mode-select and enable
        bits; no RAM mirror.
      - New `ATmega328P.USART0.MSPIM` is a `Machine.SPI.Generic_Master`. MSPIM, the
        mode bits and the bit order go in one UCSR0C write. XCK0 = PD4, with a new
        `ATmega328P_PAC.Port_D`.
      - Updated: `HAL_Info`, the conformance unit (`MSPIM0_Check` added), and the
        spike2_avr wiring and log sink.
      - The data phases clear TXC0 when they start a frame, so `Is_Idle` means
        "since the last frame". Cost: +6 B in both spike2_avr variants (SPI 6974 B,
        I²C 7616 B).
      - `make sim-avr`: all 4 cases pass.
      - Checked against the datasheet (Atmel 7810D–AVR–01/15, chapter 20) and
        avr-libc's `iom328p.h`, after the fact:
        - Register addresses, all MSPIM bit positions and XCK0 = PD4 match.
        - The init order (UBRR0 = 0 → XCK output → UCSR0C → RX/TX enable → real
          UBRR0) is the datasheet's example; clock = F_CPU/(2(UBRR0+1)),
          UBRR0 0–4095.
        - Changing UMSEL does not need TX/RX off, only no frame in flight.
          Clearing TXEN0 lets pending frames finish (§19.6.5), so `Is_Idle` must
          come *before* `Disable`. `Disable`'s comment and ARCHITECTURE §8.6 said
          "aborts the frame in flight"; corrected.
        - Clearing TXC0 before each UDR0 write is what the datasheet asks for
          when TXC0 is used to detect completion.

        Still no MSPIM hardware or simulator run.
- [x] Tier A, over the ghost `Active` (a volatile `Is_Active` may not appear in a
      contract):
      - `Enable`: `Pre => Active = Off`, `Post => Active = <this interface>`.
      - `Disable`: `Post => Active = Off`.
      - spike2_avr's `main` assumes the reset state (`pragma Assume`): GNATprove knows
        no package-state values on entry to `main`.
      - The conformance unit's `Switch_UART_To_MSPIM` (UART enable and send →
        `Is_Idle` → `Disable` → MSPIM enable and push) is proved. With the `Disable`
        removed, MSPIM's `Enable` precondition fails (checked by hand).
      - The conformance unit is now part of `make gnatprove`. It had never been
        proved before and had one SPARK error (`CS3_Get`), now fixed.
      - **Limit:** data-phase preconditions (`Pre => Active = Async_UART` on
        `Put_Frame`) were tried and dropped. They are unprovable wherever a generic
        adapter calls the data phase, because the adapter cannot see the HAL's ghost:
        7 new unprovable calls in spike2_avr's log sink. This is the same mechanism
        as `In_Critical`. "Using an interface that is not enabled" is therefore not
        rejected by proof; exclusion ends at `Enable`. Recorded in README §8.6.
- [x] Tier B in `host_test` (`mock_ssp`, `shared_ssp`, `interface_checks`):
      - Setup: a port with Motorola and TI interfaces and two devices that need one
        each, behind the #13 arbiter. `Apply` = `Disable` + `Enable (Cfg)`.
        `Machine.Blocking.Bus_Claim` gained an `Is_Idle` formal (default
        `Machine.Blocking.Always_Idle`); it waits for it, within the timeout, before
        `Apply`.
      - Interleaved accesses switch exactly on each interface change, `Disable`
        first, and each device reads back its own registers.
      - A held claim gives `Busy` (ISR form) or `Timed_Out` (blocking), with no
        switch.
      - A port that never goes idle: `Try_Acquire` refuses at once, and a blocking
        switch times out without touching the port and gives the claim back.
        Same-interface access still works.
      - A failed transfer releases the claim, and the next switch still disables
        first.
      - Mutation check: with the arbiter's idle wait removed, the mock reports 3
        "Disable while a frame is still shifting out".
- [ ] `boardgen` (§13) is not spiked: the `interface =` key and its pin check are design
      only until it is prototyped.
- **Done when:** AVR USART0 runs the unchanged UART driver path and an MSPIM-based SPI
      path as two interface children, the exclusion is proved, the Microwire question
      has an explicit answer, and Tier B switching is exercised in `host_test`.
      **Done**, with these caveats:
      - MSPIM is compiled and proved but never run.
      - Exclusion is proved at `Enable` only, not on the data phase.

      Checks: `make all`, `make test` and `make sim-avr` (4/4) pass. `make gnatprove`
      exits 0 for all crates plus the conformance unit; the only new residuals are
      the SPI binding's known classes for the new `Shared_SSP` instance.

### 15. Cross-compile every spike and run it in a simulator in CI
Today only `spike2_avr` really cross-builds; spikes 1, 3 and 4 are compiled for the
*native host* as stand-ins, and nothing ever runs outside `host_test`'s mocks. There is
no GitHub workflow at all (`.github/` does not exist). Goal: every push builds each
spike for its real target, and where a usable simulator exists, runs it against a
simulated BME280 (or, for spike 4, an I²C master) and asserts on its UART log. This is
the "breadth of validation" the guiding principle above asks for, one level closer to
silicon than `host_test`. State of the art as surveyed 2026-10-07 (details per step):

| Spike | Target | Runtime for a real build | Simulator candidate | Gap |
|---|---|---|---|---|
| 1 `spike1_pico` | RP2040 | `light_rp2040` / `embedded_rp2040` (Alire) | Wokwi (Pico; custom chips for BME280) | Wokwi is a hosted service needing a token; Renode/QEMU have no mainline RP2040 |
| 2 `spike2_avr` | ATmega328P | `avrada_rts` (local fork, builds today) | simavr (open source, TWI/SPI/USART models) | BME280 model to write in C |
| 3 `spike3_esp` | ESP32-C3 | `espidf_gnat_runtime` (Jorvik on ESP-IDF/FreeRTOS, `gnat_riscv64_elf` 16.1): built as `spike3_esp_board`, an ESP-IDF 6.1 project | Wokwi ESP32-C3 (SPI, DMA, UART, IOMUX simulated); Espressif QEMU (UART, no GPSPI) | SPI/GDMA path unverified until the Wokwi run; QEMU cannot model the SPI sensor |
| 4 `spike4_g474` | STM32G474 | `embedded_stm32g4xx` (verified under #11) | none out of the box (Renode, Wokwi, QEMU list no G4) | custom Renode platform, or build-only |

**Step 0 -- CI skeleton (host only), no new risk.**
- [x] Add `.github/workflows/ada-machine-spikes.yml` on `ubuntu-latest`:
      `alire-project/setup-alire@v6` plus `alr install gnatprove=16.1.0` (setup-alire
      brings only `gnat_native`/`gprbuild`), then `make all`, `make test`,
      `make gnatprove` from `ada-machine-spikes/`. One
      `actions/cache` step over `~/.local/share/alire`, `~/.cache/alire` and `~/.alire`, keyed on
      `hashFiles('**/alire.toml')`; the action's own cache is switched off
      (`cache: false`) because its key only changes with the Alire version, so
      toolchains fetched during the build (`gnat_avr_elf`, ...) would never be saved.
      The Makefile gained `ALR ?= alr` (all `alr` calls go through it); CI passes
      `ALR="alr -n"` for non-interactive runs, local behaviour is unchanged.
- [x] Proof gate: **GNATprove's exit code only** (user decision, 2026-10-07): the
      build fails on GNATprove errors, not on unproved medium checks. No residual
      baseline.
- **Done when:** a PR shows green/red for build, `host_test` and proof on Linux.
      **Met** (2026-10-07: build, `host_test` and GNATprove green on GitHub). The
      runner is pinned to `ubuntu-24.04` (`ubuntu-latest` moves to Ubuntu 26 from
      2026-10-19) and the actions are on their Node 24 majors (`checkout@v7`,
      `cache@v6`, `upload-artifact@v7`).

**Step 1 -- real cross-builds as first-class targets.** Alire cannot make a
dependency conditional on a user switch (only on OS/distribution), so a runtime
dependency cannot hide behind a GPR scenario the way `BME280_BUS` does. Proposal:
one thin *board crate* per spike next to the host one (e.g. `spike4_g474_board/`),
whose `.gpr` reuses `../spike4_g474/src` via `Source_Dirs`, `with`s the runtime
projects, and pins the runtime config; the host crate stays the stand-in.
- [x] `spike4_g474_board`: the #11 recipe made permanent, but on `light_stm32g4xx`
      16.0.0 (spike 4 uses no tasking, so the light runtime fits; no fallback to
      `embedded_stm32g4xx` was needed) with `SYSCLK_Src = HSI16` and `DIV1`
      prescalers pinned. Links a Cortex-M4 ELF (`readelf -A`: v7E-M, VFPv4-D16),
      5852 B text / 204 B data / 4388 B bss (`arm-eabi-size`). Not flashed or run.
- [x] `spike1_pico_board`: `light_rp2040` 16.0.0 + `gnat_arm_elf` 15.3.1, `Board =
      rpi_pico`. Links a Cortex-M0+ ELF (v6S-M), 17248 B text / 272 B data / 2224 B
      bss. **boot2:** supplied by the runtime (`.boot2` section, 256 B at
      0x10000000, from `boot2-w25qxx.S` for the Pico's W25Q flash). **Clocks:** the
      runtime's defaults (12 MHz XOSC, pll_sys 12 * 125 / 6 / 2 = 125 MHz, 1 MHz
      watchdog tick from XOSC) match `rp2040_hal`'s hard-coded 125 MHz
      (`I2C0`, `UART0`) and 1 MHz `Clock.Ticks_Per_Second`; they are pinned
      explicitly in the board crate's `[configuration.values]`. **`clk_peri`:** the
      runtime's `Setup_Clocks` never enables it (reset `CLK_PERI_CTRL.ENABLE = 0`),
      so `RP2040.UART0` had no baud clock on silicon; `RP2040.UART0.Enable` now
      enables it from clk_sys (`RP2040_PAC.Clocks`, offsets/bits checked against
      pico-sdk's `clocks.h`). I2C0 runs from clk_sys and was unaffected. Run
      on a Pico without a sensor (2026-12-30): the UART is clean at 115200 baud and
      the missing sensor is reported (see #1); not yet run with a sensor. No UF2 (no
      Alire tool, none installed).
- [x] `spike2_avr`: already a real build; both bus variants are in `make cross`
      (SPI 6956 B text / 148 B data, I2C 7270 B / 144 B data; `readelf`: Atmel AVR,
      `avr:5`). Compiled and linked with `-mmcu=atmega328p` from avrada_rts's
      `AVR_Tool_Options` (`Linker_Switches`): the ATmega328P startup file with its
      vector table and the 32 KB linker script.
- [x] `spike3_esp`: **linked on `espidf_gnat_runtime`, run in QEMU.** The Ada part
      is the Alire crate `spike3_esp_board/` inside an ESP-IDF project (modelled on
      `godunko/esp32c3_template`, reusing `../spike3_esp/src`); the host crate stays
      the stand-in. Built with ESP-IDF **v6.1.0** and `gnat_riscv64_elf` 16.1.0
      (Alire), runtime sources at the commits the template pins
      (`espidf_gnat_runtime` bcdb6da, `a0b-tools` e6716d6, `bb-runtimes` d7ab8df,
      fetched by `spike3_esp_board/fetch-crates.sh`). `make cross-esp32c3` /
      `make cross-test-esp32c3` (IDF environment needed) produce the ELF, the app
      image and `build/merged-binary.bin`, normal and test mode: app image 0x34750 B
      (about 202 KB text / 12 KB data / 187 KB bss with IDF), test mode +1.8 KB text.
      IDF came from Nix locally (source of `nixpkgs-esp-dev`'s derivation, tools and
      Python env from IDF's own `install.sh` into the session scratchpad: its Nix
      Python set has esptool 4.9, IDF 6 needs 5.x); in CI from `espressif/idf:v6.1`.
      **Run, QEMU only** (Espressif's fork built with `riscv32-softmmu`, ESP32-C3
      machine): boot, runtime, tasking, `delay until`, UART0 records and the verdict
      work, and without a GPSPI model the sensor path ends in `ADA-MACHINE-TEST: FAIL
      INIT-TIMED_OUT` after a `BME280.Timed_Out` record, as expected. The SPI/GDMA
      data path and the interrupt attachment are **not verified** (Wokwi, Step 3).
      The five checks (details in `spike3_esp_board/README.md`):
      (1) **UART0**: stays the IDF console and the log/verdict channel; the
          application only writes its TX FIFO and does not call
          `ESP32C3.UART0.Enable` (ROM/IDF configured it; UART1 would add pin routing
          and a second capture path); IDF text and records interleave, the decoder
          skips the text.
      (2) **Clocks**: documented registers in the HAL (`ESP32C3.Clocks`, SYSTEM gates
          + reset pulse + `SPI_CLK_GATE`), not IDF calls (the IDF clock macros are
          inline functions over private headers). Needed besides: IOMUX routing,
          GDMA channel 0 reset and peripheral select, DMA-done interrupt enable,
          `SPI_CMD.UPDATE` for the shadowed configuration (all added to the HAL, no
          existing contract changed, residuals equal to clean HEAD), and a DMA scratch
          area elsewhere: the HAL pinned it at 0x3FC80000, which under IDF is IRAM
          *code*; it is now a crate configuration value, set to 0x3FCB0000 and
          reserved from the heap in `main/dma_scratch.c`.
      (3) **`Ada.Real_Time`**: clock and `delay until` ride on FreeRTOS ticks
          (`xTaskGetTickCount`, `xSemaphoreTake` timeouts rounded up to whole
          ticks), so the resolution is the tick: IDF's default 100 Hz would give
          `Delay_Us` 10 ms granularity; `sdkconfig.defaults` sets 1000 Hz (1 ms).
          `Time_Unit` is nominally 1 us. Two defects of the pinned runtime were
          worked around in the board crate: `Ada.Real_Time.Delays` is missing
          (local body in `runtime-src/`), and `Ada.Real_Time.Clock` counted whole
          seconds in microsecond units (bb-runtimes' `a-reatim.adb` converts a
          `Duration` straight to `Time`; found in QEMU, every deadline was 1000x too
          far; patched by `fetch-crates.sh`). Both want reporting upstream.
      (4) **Architecture, findings for the decision (not recorded as a decision):**
          `Attach_Handler` works through `esp_intr_alloc`, but the interrupt matrix,
          lines, console, clocks, tick and heap are IDF's; Ada interrupt and task
          priorities map onto IDF levels and FreeRTOS priorities. The host crate's
          `Partition_Elaboration_Policy (Sequential)` makes this runtime *never*
          install attached handlers (the board uses its own `ravenscar.adc`). The
          runtime's ceiling check looks at the interrupted task, not the interrupt:
          `machine_tasking`'s `Completion` (default ceiling) called from an
          interrupt-priority handler is formally a ceiling violation, which GNATprove
          reports once `Board.DMA_Handler` has an interrupt priority; an
          `Interrupt_Priority` on `Completion` is the fix, not made (library crate).
          Test-mode halt is a task suspend (`test_support/halt_idf`): interrupts off
          + `wfi` would trip the interrupt watchdog into a reset loop.
      (5) **Layout**: `spike3_esp_board/` is the IDF project (`CMakeLists.txt`,
          `main/` with an `ExternalProject` running `alr build`, `sdkconfig.defaults`)
          and the Alire crate (`alire.toml`, `.gpr`, `platform_idf/`, runtime
          description); the two crates' `Platform` units (host/IDF variants) hold what
          differs, `main.adb`/`board.ads` call `Platform.Initialize`.
      Side findings: `Divisor => 4` is 20 MHz, above the BME280's 10 MHz limit; the
      main loop's retry never retries (`Initialize` is chained and returns at once
      while `Status` is failed). `gnat_xtensa_esp32_elf` stays irrelevant for the C3.
- [x] `make cross` target building all board crates, the spike2_avr variants and
      the ESP32-C3 compile check; the CI `cross` job (own cache key) runs it and
      uploads the ELFs as artifacts (one per board). Passes locally on macOS; the
      Linux CI run itself has not happened yet. The ESP-IDF build is separate
      (`make cross-esp32c3` / `cross-test-esp32c3`, needs the IDF environment): CI job
      `cross-esp32c3` in `espressif/idf:v6.1` (pinned by digest) with its own Alire
      cache, uploading the merged image and ELF, normal and test mode; not run in CI
      yet.
- **Done when:** CI produces real-target ELFs for spikes 1, 2 and 4, and spike 3's
      status is either "linked" or "compile-checked, runtime pending" -- stated, not
      implied. Spike 3: **linked** (locally; the CI job exists, not yet run).

**Step 2 -- a test mode that terminates.** Simulators need a pass/fail signal, not an
endless main loop.
- [x] Test-mode switch + verdict + halt for the BME280 spikes (`spike1_pico`,
      `spike2_avr` SPI and I2C, `spike3_esp`); `spike4_g474` deliberately without.
      **Mechanism:** the GPR external `ADA_MACHINE_TEST_MODE` (`off` default / `on`),
      declared once in `test_support/test_mode.gpr` and imported by every spike and
      board project (`alr build -- -XADA_MACHINE_TEST_MODE=on`, or `make cross-test`).
      Not an Alire config variable: the board crates compile the host crates' sources
      under other crate names (a `Spike1_Pico_Config.Test_Mode` would not exist
      there), and Alire has no command-line override of `[configuration.values]`. The
      switch picks source dirs: `test_off/` has a null `Test_Run` whose `Enabled`
      constant is `False` (the `if Test_Run.Enabled` in `main.adb` folds away, nothing
      is compiled); `test_on/` instantiates the shared generic
      `test_support/common/spike_test_runner` over the crate's own wiring. Test
      builds use separate `obj/test` and `bin/test` dirs (`bin/{spi,i2c}/test` for
      spike 2), so the normal build and its GNATprove session are untouched. **Normal
      build unchanged:** `arm-eabi-size`/`avr-size` are identical to before the change
      (spike1 17272 B text / 280 data; spike2 SPI 7254 / 294, I2C 7382 / 276); test mode
      adds 836 B text (RP2040), 346 / 510 B text and 192 / 198 B data (AVR SPI / I2C).
      **Run:** `Initialize` + `Configure`, then 3 `Measure` cycles
      (`Spike_Test_Runner.Cycles`); each must be `Ok` and temperature, pressure and
      humidity inside the BME280 datasheet operating ranges (-40..85 degC,
      300..1100 hPa, 0..100 %RH; the driver's fixed-point types carry the same
      bounds, so this guards against them diverging). Each good cycle still emits the
      deferred-format `Ev_Measured` event.
      **Verdict:** `ADA-MACHINE-TEST: PASS` or `ADA-MACHINE-TEST: FAIL <code>` + `\r\n`,
      written by the application straight through the UART L2 port (14.2 allows it at
      application level); codes `INIT-<S>`, `MEASURE-<S>` (`<S>` = `OK`,
      `WRONG_CHIP_ID`, `BUS_FAULT`, `TIMED_OUT`, `NOT_INITIALIZED`),
      `RANGE-TEMP|PRESS|HUM`. **Drain:** no L2 "TX empty" query exists, so a bounded
      20 ms delay follows the last byte (deepest TX FIFO is the ESP32-C3's 128 B =
      ~11 ms at 115200); gap noted, no HAL touched. **Halt** (`test_support/halt_*`,
      shared `Spike_Halt` spec): AVR `cli` + `sleep` loop built from the existing
      `ATmega328P.Critical_Section.Enter` and `Delays.Sleep_Idle` (no new asm);
      Cortex-M `cpsid i` + `wfi` loop (no `bkpt`); RISC-V `csrci mstatus, 8` + `wfi`
      loop (`halt_riscv`, assembled with `gnat_riscv64_elf` but not linked: `spike3_esp`
      is a host stand-in and uses `halt_host`, a plain loop, until it is linked).
      **Not run anywhere yet:** only built (RP2040, AVR) and exercised on the host
      (`host_test`'s `dump_log_stream` drives the same runner over mocks); the
      simulators are Step 3. **Side findings, both fixed in their own commits:** (a) `spike2_avr` was
      compiled and linked without `-mmcu` (generic avr2, ELF `avr:2`): no vector
      table, so `machine_async`'s SPI interrupt could never have been dispatched,
      and an 8 KB text limit; it now uses avrada_rts's `-mmcu=atmega328p` switches.
      (b) `main.adb`'s `Integer (M.Temperature * 100)` overflowed `Celsius` above
      0.85 degC; it now divides by the type's Small and converts with `Arg'Mod`.
      **`spike4_g474`:** no test mode: `stm32g474_hal` has no UART at all (the log
      sink cannot be wired) and the spike has no sensor to judge; a `READY` line would
      need a new HAL unit, and no simulator can drive the target yet (Step 3).
- [x] Host-side decoder `tools/decode_log.py` (Python 3 stdlib): reads a file or stdin,
      renders the 7-byte `Machine.Blocking.Log_Sink` records (Level, Event_Id BE,
      Arg BE) with event names (table `EVENTS`: the `bme280.adb` ids and `Ev_Measured`;
      unknown ids numeric), recognises the ASCII verdict line and resynchronises on
      it, exit 0 = PASS, 1 = FAIL, 2 = no (complete) verdict. Its `EVENTS` table is the
      seed of README 19 open question 9's rendering table. Self-test
      `tools/test_decode_log.py` (part of `make test`, so the CI host job): the Ada
      program `host_test/bin/dump_log_stream` instantiates `Log_Sink` and the test
      runner over a mock UART and writes real PASS and FAIL byte streams, which the
      script decodes and checks (events, negative temperature, exit codes, truncation,
      garbage prefix).

**Step 3 -- simulators, cheapest and most open first.**
- [x] **AVR / simavr (first).** Open source, runs headless on Linux, models the
      ATmega328P's TWI, SPI and USART. Write a BME280 model in C on simavr's IRQ API
      (one model, both buses: chip-ID register, calibration block, one fixed raw
      sample so the compensated result is known), plus a harness that loads the ELF,
      attaches the model, captures USART0 and checks the `PASS` record. Run both
      `spike2_avr` bus variants. Also test the error path: a model answering the
      wrong chip ID must produce `Wrong_Chip_Id` -- the on-target twin of
      `host_test`'s bad-ID case. `yasimavr` (Python) is the fallback if the C API is
      too awkward.
      **Done.** `sim/avr/`: `avr_harness.c` loads the ELF as atmega328p at 16 MHz,
      attaches `bme280_model.c` (SPI: CS = PB2 active low, mode 0; TWI: address 0x76),
      captures USART0 TX, stops on the `cli` + `sleep` halt (simavr's `cpu_Done`,
      verified) or after 10 simulated s, and exits 0 PASS / 1 FAIL / 2 no verdict /
      3 PASS without the expected bus traffic; `tools/decode_log.py` renders each
      capture. The model covers chip id 0xD0 (0x60, or 0x58 = a BMP280 for the bad
      case), reset, ctrl/status/config, both calibration blocks and the data block,
      with SPI (7-bit address, auto-increment) and I2C (pointer write, repeated
      start) framing, and serves `host_test`'s `Mock_Regmap` bytes: expected
      **25.08 degC (`Ev_Measured` arg 2508), 1006.53 hPa, 20.78 %RH**, as the
      driver computes on the host. `make sim-avr` (simavr 1.7 via
      `sim/avr/shell.nix` locally; the same v1.7 built from source in CI, since Ubuntu only packages 1.6, whose TWI model breaks the I2C cases): SPI and I2C with the
      good sensor -> `PASS` with three 25.08 degC events; with chip id 0x58 ->
      `FAIL INIT-WRONG_CHIP_ID`; I2C without a sensor -> `FAIL INIT-BUS_FAULT`, and the
      bus must be free. `make sim-avr-diag` relaxes the model on purpose
      and is diagnostic only. The simulation found two HAL bugs that would hang on
      silicon too, both fixed: the SPI vector clears SPIF, so `Can_Pop` never held
      inside the ISR (`ATmega328P.SPI.Mark_Transfer_Complete`, called by the ISR
      stub); and `ATmega328P.I2C.Enable` awaited TWINT after a STOP, which never
      sets it (priming removed, `Can_Push` ready when no transaction is open).
- [x] **RP2040 / Wokwi.** The practical option: Wokwi simulates the Pico and has a
      custom-chip API (C compiled to WASM) with I²C and SPI, so the BME280 becomes a
      custom chip; Wokwi's built-in sensors include a BMP180, not a BME280.
      `wokwi-cli` runs in GitHub Actions with a `WOKWI_CLI_TOKEN` secret. Decision
      (user, 2026-10-07): use Wokwi, accepting that it is a hosted, non-open-source
      service with usage limits (free plan: 50 simulated minutes per rolling 30 days)
      and that secrets are not available to PRs from forks, so the job skips cleanly
      without the token. Open alternative: the community Renode RP2040 work (not in
      mainline Renode).
      **Done.** `sim/rp2040/` holds the Wokwi project (`wokwi.toml` loading the
      test-mode ELF as firmware, `diagram.json` and `diagram-bad-id.json`: Pico,
      BME280 chip on GP4 SDA / GP5 SCL, serial monitor on GP0/GP1), the custom chip
      `bme280-chip.c` (register file byte-identical to `sim/avr/bme280_model.c`,
      chip id from the `chipId` attribute, a bus trace with `"debug": "1"`,
      compiled by `wokwi-cli chip compile`, host unit test `make -C sim/rp2040
      test-chip`), and `check_capture.py` (renders the capture with
      `tools/decode_log.py`, expects three 25.08 degC events for PASS and the
      `Wrong_Chip_Id` warning for the bad id). `make sim-rp2040` (needs
      `WOKWI_CLI_TOKEN`) passes both cases: chip id 0x60 -> `PASS` with three
      25.08 degC events, 0x58 -> `FAIL INIT-WRONG_CHIP_ID`. Wokwi boots the ELF as
      built (boot2, `light_rp2040` clocks) and `--serial-log-file` is byte-exact.
      CI job `sim-rp2040` (wokwi-cli v0.28.1 pinned by SHA-256) skips the
      simulation with a notice when the secret is absent. Two `RP2040.I2C0` fixes
      came out of bringing it up: a write-then-read relied on DW_apb_i2c's
      automatic restart, which Wokwi's model lacks (the simulation read chip id
      0xFF; RESTART is now set explicitly, as in pico-sdk); and, found while
      investigating, `IC_TAR` was written while the controller was enabled, which
      the RP2040 ignores (silicon-only: Wokwi accepts it any time).
- [x] **ESP32-C3 / Wokwi.** With `espidf_gnat_runtime` the firmware is a normal
      ESP-IDF image. Wokwi's ESP32 documentation
      (https://docs.wokwi.com/guides/esp32) lists the ESP32-C3 with GPIO, IOMUX,
      UART, SPI, DMA, timers and I2C (master) simulated, and a custom-chip SPI API
      (https://docs.wokwi.com/chips-api/spi): the full path (BME280 over SPI with
      GDMA) is in reach, so it is the runner, under the same token decision as the
      Pico. Espressif's QEMU fork (UART, timers, flash; no GPSPI) is the fallback and
      was used locally: it runs the image and ends in `FAIL INIT-TIMED_OUT` (see
      Step 1). **Implemented, not yet run in Wokwi:** `sim/esp32c3/` mirrors
      `sim/rp2040/`: `wokwi.toml` loading the merged flash image (`idf.py merge-bin`,
      what the ESP32 guide recommends for custom firmware; the ELF alongside),
      `diagram.json` / `diagram-bad-id.json` (`board-esp32-c3-devkitm-1`; BME280 chip
      on SCLK GPIO6, MOSI GPIO7, MISO GPIO2, CS GPIO10, the pins the HAL and board
      assume; serial monitor on TX/RX = GPIO21/20 = UART0), the custom chip
      `bme280-chip.c` (same register file and expected 25.08 degC / 1006.53 hPa /
      20.78 %RH as the AVR and RP2040 models, chip id from `chipId`, `"debug": "1"`
      bus trace; SPI mode 0, one-byte buffer because the MISO byte of byte n+1 depends
      on byte n, CS watched with `pin_watch` since the API has no CS), and
      `check_capture.py` (as the RP2040's; the ESP ROM/bootloader text before the
      application is summarised as stray bytes). `make sim-esp32c3` (needs
      `WOKWI_CLI_TOKEN` and the IDF environment) expects `PASS` for chip id 0x60 and
      `FAIL INIT-WRONG_CHIP_ID` for 0x58. CI job `sim-esp32c3` (needs
      `cross-esp32c3`; wokwi-cli v0.28.1 pinned by SHA-256) skips the simulation
      with a notice without the secret; chip compile and unit test (147 checks) run
      regardless. Verified locally: the chip compiles to WASM, its unit test passes,
      `wokwi-cli lint` accepts both diagrams (it reports the part type
      `board-esp32-c3-devkitm-1` as undocumented, and validates the pin names).
      **Verified in CI with the token** (run 52327582273, commit `c03a276`, job
      `sim-esp32c3`): the good case ends in `ADA-MACHINE-TEST: PASS`, the bad-ID case
      in `FAIL INIT-WRONG_CHIP_ID`, each within a few seconds of wall time. So Wokwi
      boots the merged image, the simulated GP-SPI2/GDMA accept this HAL's
      programming, the DMA-done interrupt reaches the attached handler, and the
      custom chip keeps up with the master's DMA burst. The UART capture starts with
      a few stray bytes before the verdict (ROM/bootloader output, which
      `check_capture.py` tolerates). Still not run on real hardware.
- [ ] **STM32G474 (stretch).** No ready simulator: Renode's board list has no G4
      (nor RP2040, AVR or ESP32-C3), Wokwi's STM32 list is C031/L031/F103, QEMU has
      no G4. Options: (a) a custom Renode platform description built from existing
      STM32 models (Cortex-M4, GPIO, timer, the "I2C v2" peripheral model used for
      other families) plus a small RNG model -- whether Renode's I2C v2 model supports
      *target* mode is unverified and decides feasibility; spike 4 also needs a
      simulated *external master* driving the bus (a Renode script or C# peripheral);
      (b) stay build-only and leave behaviour to `host_test`. Recommend (b) in CI
      until (a) is shown to work locally.
- **Done when:** `spike2_avr` (both variants) runs in simavr in CI with good-ID and
      bad-ID BME280 models asserted; RP2040 runs under Wokwi, or the decision
      against a hosted simulator is recorded; ESP32-C3 and STM32G474 have an explicit
      status (simulated / build-only / blocked) in README Appendices C and D.

**Workflow shape (target).** Jobs: `host` (build, `host_test`, proof) ·
`cross` (matrix over board crates, ELF artifacts) · `sim-avr` (simavr) ·
`sim-rp2040` (Wokwi, only when the token is present) · `cross-esp32c3` (ESP-IDF
container) · `sim-esp32c3` (Wokwi, same token rule, needs `cross-esp32c3`).
Simulator jobs depend on `cross` and download its artifacts instead of rebuilding.

**Order and rough size.** Step 0 (small) → Step 1 for G4, AVR, RP2040 (small to
medium, recipes mostly known) → Step 2 (small) → simavr (medium: the BME280 model is
the work) → Wokwi decision → ESP32-C3 on `espidf_gnat_runtime` (medium: IDF-project
restructure plus checks 1–5; large only if it falls back to a bare-metal port) → Renode G4
(stretch).

### 16. RX-F801 receiver firmware (spike 5, Appendix E)
Builds, and passes in simavr (`make sim-rx`). D16 has run on the board with an X-Lite
([results](ada-machine-spikes/spike5_rx_f801/README.md#results)). Open, in this order:
- [x] Crystal (16 MHz), and the pins to the radio, LED and channels:
      `spike5_rx_f801/src/rx_wiring.ads`, and the same table in `sim/avr/rx_harness.c`.
- [x] Detect D8, D16 and LR12 while binding (`FrSky.Auto`, the default).
- [x] Detect 8 or 16 channels. The packets of the X-Lite have been logged: it mixes both banks
      place by place, and with `CH1-8` sends 0 for the channels that there are not
      ([rule](ada-machine-spikes/spike5_rx_f801/README.md#8-or-16-channels)).
- [x] See that rule on the board: two flashes with `CH1-8`, three with `CH1-16`.
- [x] 13 to 17 % of our replies to the X-Lite were not confirmed: they left just too early. Measured with
      a reply time that changed from packet to packet, 0.1 to 0.2 % from 1.6 ms on, against
      24 % at 1.45 ms. Now 1.75 ms.
- [ ] 4 to 6 % of the X-Lite's packets are lost at a metre's distance, more on some radio channels than on
      others. Other users of the band, or our receiver? Log it in another place, and at 5 m.
- [ ] First run on hardware, against a real D8 transmitter. Check in particular what the
      simulation had to assume: how late the transmitter still hears a reply (500 us
      after the slot's start), and that a packet is heard if listening begins within its
      preamble.
- [x] The same for D16 with the X-Lite (EU). It speaks version 1, and hears most replies that start
      1.5 ms after its packet's end.
- [ ] D16, what the first run did not show: channels 3, 4 and 8, a servo on a supply of its own,
      5 V at the receiver, the time until failsafe sets in, distance, and whether the
      transmitter accepts our sequence numbers for hours. FCC and version 2 have no
      transmitter here.
- [x] D8 telemetry reported the signal strength as dBm in two's complement (-88 was 16#A8#).
      Transmitters expect FrSky's own number (44), as with D16: Betaflight's receiver
      sends it, and OpenTX and DIY-Multiprotocol show the byte as it comes.
- [ ] The simulators take 7.2 ms for a D8 packet, which assumes a sync word of 4 bytes.
      `MDMCFG2 = 16#11#` means 2, and thus about 6.7 ms. It makes the simulated deadline
      tighter than the real one.
- [x] `Machine.Generic_Clock.Ticks_Per_Second : Positive` cannot express a rate above
      32 767 Hz where `Integer` has 16 bits. Gates 1.0: change the type, or the unit.
      Now `Machine.Hertz` (#19).
- [ ] `FrSky.Receiver` could take a `Machine.Generic_Clock` now instead of its three
      formals (`Ticks`, `Ticks_Per_Ms`, `Now`).
- [x] A signature for non-volatile storage: `Machine.NVM.Generic_Byte_Memory`, and
      `Machine.Blocking.Record_Store` over it. The binding is kept that way.
- [x] The new way to store the binding, seen on the board: after an update over the serial line
      the old binding still works, and so does binding again.
- [ ] A signature for flash that is erased by sectors, and a record store for it. First user:
      the calibration of spike 6 (#20). Second instance: STM32G4 or RP2040.
- [ ] A second memory for `Generic_Byte_Memory`, to see whether the signature fits.
- [ ] Outputs of the original firmware: CPPM on channel 4 (PB2), S-Bus (PD1), RSSI; hub
      telemetry (PD0, the pad RX, a serial input to pass on in the telemetry frame); A1/A2 telemetry
      from the analogue inputs (D16 reports the MCU's supply as A1, D8 zeros). The ADC has
      a package for the supply only, `ATmega328P.Supply`.
- [ ] S-Bus on PD1, the pad TX. `Receiver.Current_Reception` has what a frame needs: 16 channels, frame
      lost, failsafe. S-Bus has 0.625 us a step and 992 for 1500 us, so a pulse P in units of
      2/3 us becomes (P - 2250) * 16 / 15 + 992, clipped to 0 .. 2047. A frame has 25 bytes at 100 kbaud, 3 ms. The main
      loop is idle for 7 of 9 ms, but is away for up to 1.6 ms at a time, so send by
      interrupt. Its handler delays a servo edge by as long as it runs, a few us: keep it
      short. The line is inverted, which the USART cannot do.
- [ ] D16: S.Port data in both directions.
- [x] D16: the failsafe as set in the transmitter, kept in the EEPROM (Rationale §6.12).
- [ ] The same on the board: each setting, with the transmitter switched off afterwards; custom values
      other than the middle; what the X-Lite sends when it goes back to "not set"; `CH1-8`.
- [ ] D16 FCC, version 1: the reply leaves 1.34 to 1.41 ms after the packet, and after 1.45 ms the
      simulated transmitter no longer hears all of it. The time is that of the program, not of a timer:
      make `Prepare_Reply` faster, or prepare most of the frame before the packet comes.
- [x] LR12, FrSky's long-range mode for 12 channels: `FrSky.LR12`. The X-Lite's packets have been
      logged: they are those that DIY-Multiprotocol has published
      ([what we saw](ada-machine-spikes/spike5_rx_f801/README.md#lr12-as-an-x-lite-sends-it)).
      Passes in `host_test` and simavr.
- [ ] LR12 on the board: bind the X-Lite, look at channels 1 to 8 and at the time until failsafe.
      New there is that the radio chip tells by GDO0 when 16 bytes are in its FIFO; the
      firmware that made the log polled the chip instead.
- [ ] LR12: is the range better than that of D16, on the same receiver? How much of it comes from the
      protocol, and how much from the L9R's hardware, is not known. If it is not better, LR12 is
      not worth the loss of telemetry.
- [ ] LR12: 23 of 2,743 logged packets had a wrong checksum, each with some 20 bits displaced by one or
      a few chips, always at the same place in the packet. The transmitter, or our receiver? They
      are dropped, so this costs less than 1 % of the packets.
- [ ] LR12: whether the transmitter sends its failsafe setting, and how, is not known. The receiver stops all
      pulses after a second.
- [ ] Binding: if the transmitter starts to bind while the receiver is in the middle of trying that
      protocol's frequency offsets, it finds only a part of the audible range, and the stored
      offset is up to 16 steps (25 kHz) off. It works all the same, with less reserve at a
      distance. Go through the offsets once more after the first find.
- [x] A watchdog, served by the main loop only while `Vital_Signs` finds that it does its
      work ([what it catches](ada-machine-spikes/spike5_rx_f801/README.md#watchdog)).
- [x] Seen on the board with `make spike5_rx_f801-hang_test`: pulses away for 0.35 to 0.41 s,
      as in the simulator (0.4 s with the processor's 65 ms after a reset).
- [ ] The brown-out detector is off (extended fuse `FF`), and 16 MHz at 3.3 V are outside
      the data sheet's range (3.8 V). More is not to be had: the board's regulator makes 3.3 V
      of 5 V. `FD` would switch it on at 2.7 V. Decide who sets
      fuses, and how: `avr_isp.py` refuses on principle.
- [x] A UART boot loader at 0x7800: [`rx_f801_boot`](ada-machine-spikes/rx_f801_boot/README.md),
      `make rx_f801-combined`, `make sim-boot`.
- [x] The boot loader on a board: an update in 5.3 s through a CP2102N, the binding kept.
- [ ] The boot loader, still to be seen: `programmer` without a script that holds the loader first;
      avrdude; why the ESP8266 devkit got no answer as the adapter; whether the adapter's
      TX keeps a receiver alive whose supply is off, and 4.7 kOhm cure that.
- [ ] Our `programmer` (ada-web-ide) ignores the answer to its last command, `Q`. The boot
      loader refuses there a firmware that is not complete, and the tool still reports
      success. Worth a change there.
- [ ] `ATmega328P.USART0.UART` has no double speed (`U2X0`). At 16 MHz, 115200 baud are 3.5 % off
      without it, and 2.1 % with it. The boot loader sets the registers itself for this.
- [ ] Prove more than the absence of run-time errors, for example that no pulse is output
      after `Signal_Lost`. That `Load` returns what `Save` stored is proved for the bytes that
      are put together and taken apart, and tested for the way through the memory.

### 17. GNAT-LLVM as the compiler for all targets
Done: `tools/gnat_llvm.py`, `make cross`, `make cross-test`, CI. Faults found on the way:
- [ ] **A product is lost on AVR.** LLVM leaves the result of `MUL` in r0 and then uses r0
      to save SREG while it accesses a variable more than 63 bytes up the stack. Seen as
      `X mod 5` giving garbage in spike 5. Avoided by `-mllvm -join-liveintervals=false`
      for AVR (4 % more flash). Report upstream; drop the switch when it is fixed.
- [ ] **Alias tags** are numbered per unit and clash when units are linked. Avoided by
      `-mllvm -enable-tbaa=false`. Report upstream.
- [ ] **A subprogram with an address clause is called at a wrong address** from any unit but
      its own: the caller takes the symbol for the code, but it is a variable with the address
      (`procedure P with Import, Address => ...` in a package, called from another one; seen
      with the native 16.1.8 for the ESP8266, spike 6). Avoided by declaring it in a body.
      Report upstream.
- [ ] Interface types stop the compiler on AVR. No spike uses them.
- [ ] `spike3_esp_board` is still built with GCC, inside ESP-IDF's CMake build.
- [ ] `spike4_g474` is built but has never run, with either compiler.
- [ ] The compiler is a build we maintain ourselves, with corrections that upstream does not
      have. Getting them accepted would allow the native packages on Linux.

### 18. Close the open proof checks in spike 2's closure
The AVR programs are built with run-time checks suppressed (`-gnatp`), so an unproved
check is a check nobody makes. Spike 5 has none left. In spike 2's closure these remain:
- [ ] `machine-async-spi.adb`: index and overflow checks on the caller's buffers
      (lines 128 to 234).
- [ ] `machine-regmap-generic_spi_binding.adb`: index arithmetic on `Data` (lines 51, 70).
- [ ] `bme280.adb`: overflow in the compensation formulas, which needs bounds on the
      calibration data.
- [ ] `spike2_avr/src/main.adb` has a `pragma Assume` that USART0 is off at start.

### 19. Integer widths: own types instead of the target's `Integer` (ARCHITECTURE §6.6)
On AVR `Integer` has 16 bits. BME280 turned its pressure count into `Hectopascal` with
`One_Pa * Integer (P_Pa)`, and `P_Pa` reaches 110 000: wrong pressures on AVR, unnoticed
because `-gnatp` suppresses the check. GNATprove did report it in spike 2's closure, as one
range check among ~40 accepted Bosch-arithmetic residuals.
- [x] Rule in ARCHITECTURE §6.6: portable code declares its own range or fixed-point
      types for what it computes; no `Integer`/`Natural`/`Positive`/`Long_Integer` for
      such values.
- [x] Detection without an AVR build: `host_test` and `tasking_test` are proved with
      `tools/target/host_int16.atp` (the host, but `Integer` 16 bits, `Long_Integer`
      32), passed to GNATprove only (`-gnateT=`, `GPR_TOOL = gnatprove`). Compared with
      the host's own sizes, that run found exactly the `Integer (P_Pa)` check, nothing
      else in host_test's closure; tasking_test has no new residual.
- [x] `bme280.adb`: the counts become results through an own type `Count_Value`
      (`delta 0.01`, ±200 000, Small 0.01) and an exact `/ 100`, in three small
      functions with preconditions (`To_Celsius`, `To_Hectopascal`, `To_Percent_RH`), so
      each proof sees only its own bounds. `Poll` has its own type `Poll_Count`.
      Checked: host_test passes (25.08 degC / 1006.53 hPa / 20.78 %RH); the range check
      is gone from spike 2's proof (SPI and I2C), no new residual; `make sim-avr` passes
      its 5 cases, which judge the verdict only, not the pressure value.
- [x] The contract in `machine` used the target's types for quantities: `Timeout_Ms
      : Natural` (32.7 s on AVR), `Delay_Us (Us : Natural)` (32 ms on AVR),
      `Generic_Clock.Ticks_Per_Second : Positive` (no rate above 32 767 Hz, see #16),
      `Machine.Blocking.Milliseconds is Natural`. Now own types in the root `Machine`:
      `Milliseconds`, `Microseconds` (both `0 .. 2**31 - 1`) and `Hertz`
      (`1 .. 2**31 - 1`, moved up from `Machine.SPI`), so on 32-bit targets nothing
      changes. Every timeout, delay and clock rate of the adapters, HALs, mocks and
      spikes uses them; the HALs' `Baud_Hz` too. `Machine.Tasking.Spans` converts to
      `Time_Span` through `Duration`, as `Ada.Real_Time.Milliseconds` takes an `Integer`.
      `ATmega328P.Delays.Delay_Us` counted whole milliseconds in a `Natural`, which a
      wider `Us` would have overflowed. Checked: `make all`,
      `make test` (224 PASS, no FAIL), `make cross` and `make cross-test` (spike 2 SPI
      +96 B flash, I2C +16 B), `make sim-avr` (5 cases) and `make sim-rx` pass. `make
      gnatprove` compared with 9d3009b: no new kind of open check; the differences are
      shifted line numbers and Bosch-arithmetic checks that time out in one run and not
      in the other.
- [ ] Remaining uses in portable crates: buffer lengths and indices (`Byte_Array`'s
      `Positive` index, `Last : Natural`) are bounded by memory and harmless, but still
      platform types; `cc2500`/`frsky` convert through `Integer`; the spikes' mains log
      `Integer (M.Temperature / Celsius'(0.01))`.

### 20. AZ-Envy: ESP8266, SHT30, MQ-2 (spike 6, Appendix F)
Proved, tested against simulated sensors; both images have run on an AZ-Envy and on a bare devkit
(2026-12-30, [results](ada-machine-spikes/spike6_az_envy/README.md#results)).
- [x] **An image**: `spike6_az_envy_board` on `light_esp8266`, `make cross-esp8266`.
- [ ] **CI does not build it.** It would need the native GNAT-LLVM with the Xtensa back end, which
      the workflow of the branch `rts` builds and caches. Once `rts` is merged or its crates are
      in an index, `fetch-runtime.sh` can go. The same holds for spike 7.
- [x] **First run**, step by step in the
      [spike's README](ada-machine-spikes/spike6_az_envy/README.md#first-run): serial port, bus at
      80 MHz, FRC2 at 5 MHz, LED, button, SHT30 with and without clock stretching. The ADC
      converts without Espressif's `libphy`.
- [ ] **What needs an instrument**, or a program made for it:
  1. SHT30: at 0x44 or 0x45? The program tries both and does not say. With a logic analyser:
     at most 100 kHz, the rise times, `Break` while idle, and whether `Measure` with clock
     stretching takes about 13 ms.
  2. ADC: the reading at 0 V and at a known voltage below 1 V: is it proportional, or 9 % low
     (the factor 12/11 in Espressif's SDK)? An open input gave 13 to 14, the MQ-2 189.
     `ESP8266_PAC.SAR_ADC` says what is only inferred; for `SAR_TIM2` there are two candidate
     values, see the body of `ESP8266.ADC`.
  3. Load resistor and divider of the MQ-2: measure them on the board without power, and enter
     them in `envy_wiring.ads`. Voltage at A0 in clean air and with, say, gas from an unlit lighter.
  4. How far the MQ-2 warms the SHT30 (one project subtracts 6 degrees), against a thermometer.
  5. Whether the random number register changes with the radio off. Until that is known,
     `ESP8266.RNG` should not be used.
- [ ] **A signature for ADCs** (D8 defers it). There are now two uses, and a third is planned
      (battery voltage in spike 5, #16). What they say so far:
      - A *driver* needs little: `MQ2.Sensor` takes a discrete `Reading` that starts at 0, one
        procedure that returns a reading or its failure, and the full-scale voltage. No channel,
        no configuration.
      - It must be a procedure: starting a conversion has effects, and it can fail.
      - *L2* would be start, `Is_Ready`, get, as in `ESP8266.ADC`. That should fit the ATmega328P
        too, but there the channel and the reference have to be chosen before each start, and
        sharing one converter between channels is a claim like that of a bus (§8.5).
      - Full scale is not a constant of the chip: on the ATmega328P it is the chosen reference,
        often the supply. So it belongs to the board, not to the HAL.
      - Averaging differs: the ESP8266 averages eight samples in hardware, others do not.
      Not to be added before a second ADC is written and this one has run.
- [ ] `Bitbang_I2C` does not notice a second master, and has only the three standard speeds as
      upper limits.
- [ ] `SHT3x.Sensor` has no periodic mode and no alert limits; `MQ2` does not correct for
      temperature and humidity, although the SHT30 beside it would supply both.
- [ ] A calibration of the MQ-2 is lost at power-off. Storing it needs the signature for
      flash (#16).

### 21. AVR programmer on an ESP8266 devkit (spike 7, Appendix G)
Proved, and tested against simulated chips. Has identified, read, erased and written an RX-F801.
- [x] **First run** on the bare devkit; `identify` and `read` on a receiver.
- [x] **First erase and write**: spike 5 with D16.
- [ ] Run `rx_f801_radio_test`, which tests the receiver's CC2500 and stores the findings in the
      EEPROM ([README](ada-machine-spikes/rx_f801_radio_test/README.md)). Not urgent: the CC2500
      receives and transmits. Worth it if the range is poor.
- [ ] **What only a real chip can answer:**
  1. Does it send back the first byte of every instruction, and not only of the first? If not, a
     lost chip is still noticed, but a disturbed clock only after a page and not at once.
  2. ~~What voltage arrives at the MCU from the devkit's 3V3?~~ 3.2 V, measured behind the
     board's regulator, and spike 5 reports the same. The pull-up at RESET is strong enough.
- [ ] **`ESP8266.GPIO.Configure` drives an open-drain pin high for a moment** when it turns it into an
      input: it switches off open drain first, then the output. For `Input` the order has to be the
      other way round. Spike 7 avoids it. Not corrected yet, because it changes spike 6's images,
      which have run on boards.
- [ ] Writing the EEPROM, if somebody needs it. The firmware has no instruction for it.
- [ ] The `programmer` of [ada-web-ide](https://github.com/Ada-Machine-Org/ada-web-ide) cannot use
      this firmware through its entry `uno`: it asks for the signature before it enters programming
      mode, never erases, and writes page 0 twice.

---

## Not in scope here
- Formal-verification / GNATprove residuals (tracked separately; a GNATprove run
  was in progress at review time). Note the *architectural* observation that the
  SPARK-mandatory pillar (§6.6/D10) is unevenly realized — two of three HALs use
  volatile-function/expression patterns that flow analysis rejects while ESP32-C3
  is clean — but the specifics belong to the proof pass, not this plan.
  **Closed under #8:** by the time the proof pass actually ran this, `rp2040_hal`/
  `atmega328p_hal` already carried `Volatile_Function`, the read-alone-into-a-local
  pattern, and no illegal `Pre` on a volatile-function call (apparently landed
  incidentally in earlier sessions' work, e.g. #1's AVR TWI spike and #2's critical-
  section proof) — the one real remaining gap was a `Global` `Output`/`In_Out`
  misclassification on `RP2040_PAC.IO_Bank0.Pins`/`Pads_Bank0.Pads` in three
  `rp2040_hal` units, fixed under #8. Both HALs are flow-clean like `esp32c3_hal`
  now (`gnatprove-rp2040_hal`/`-atmega328p_hal`/`-esp32c3_hal` all exit 0, no new
  residuals versus a `git stash` baseline).
- `machine_classes`, `machine_streams`, `machine_typed_io`, `boardgen`, `maker` —
  not yet spiked; out of scope until the P0/P1 contract questions settle.
