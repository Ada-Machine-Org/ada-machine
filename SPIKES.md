# Ada Machine — The six spikes

Part of the [Ada Machine concept document](README.md), Draft 0.5. Section numbers are shared by all parts; the [section map](README.md#documents) says where each one is.

## Appendices — the six spikes

These appendices previously sketched contract specs before any code existed. They are rewritten here to document the end-to-end spikes now implemented as Alire crates under [`ada-machine-spikes/`](ada-machine-spikes/). Spikes 1–3 share one driver across three targets spanning the whole scope range, three execution models, two buses; spike 4 (Appendix D) is a different exercise — the MCU as an I²C *target* instead of a master, closing the "only master peripherals so far" gap and introducing the first RNG signature. Spike 5 (Appendix E) is the first complete application, the firmware of a radio-control receiver, and spike 6 (Appendix F) brings a chip without an I²C controller and two new sensor drivers; they are not in the table, which compares the first four:

| | Spike 1 (App. A) | Spike 2 (App. B) | Spike 3 (App. C) | Spike 4 (App. D) |
|---|---|---|---|---|
| Crate | `spike1_pico` | `spike2_avr` | `spike3_esp` | `spike4_g474` |
| MCU | RP2040 (Cortex-M0+) | ATmega328P (AVR 8-bit) | ESP32-C3 (RV32IMC) | STM32G474 (Cortex-M4F) |
| Bus / role | I²C, master | SPI (default) or I²C (`BME280_BUS` switch, App. B), master | SPI, master | I²C, **target** |
| Execution model | blocking (L3a) | interrupt-driven (L3b) / blocking (L3a) for I²C | DMA + tasking (L3c) | polled, no adapter (see App. D) |
| Runtime floor | [light](GLOSSARY.md#g-light) | AVR [ZFP](GLOSSARY.md#g-zfp) (`avrada_rts`) | light-tasking | light (native stand-in) |
| Adapter crate | `machine_blocking` | `machine_async` | `machine_tasking` | — |
| Data movement | busy-wait poll | one byte per `SPI_STC` IRQ | whole-block GDMA | one bus event per `Poll` call |
| Timekeeping | busy-wait over `RP2040.Clock` | calibrated busy-wait | `delay until` / `Ada.Real_Time` | free-running `TIM2`, 1 Hz |
| Host build | ✔ | ✗ (one line: inline `sei`) | ✔ | ✔ |
| AVR cross build | — | ✔ (real linked ELF, both bus variants; see App. B) | — | — |

**Shared across spikes 1–3** — the point of that exercise is that none of this changes between spikes:

- the `machine` contract crate ([`ada-machine-spikes/machine/`](ada-machine-spikes/machine/)): the class packages, [signatures](GLOSSARY.md#g-signature), error kinds and `Machine.<Exec>` roots quoted throughout §6–§15 — now real source, not excerpts;
- the bus-neutral register-map bindings (`machine_regmap`, §15.4) — `Generic_I2C_Binding` for spike 1 (and spike 2's I²C variant), `Generic_SPI_Binding` for spike 2's SPI variant and spike 3;
- the portable BME280 driver (`bme280`, §11): one body, `SPARK_Mode`, no access types, a ~26-byte calibration block, the Bosch integer compensation formulas (datasheet 4.2.3);
- `host_test`: instantiates that same driver over recording mocks and checks it against the well-known Bosch reference vector (dig_T1 = 27504 …, adc_T = 519888 → **25.08 °C / 1006.53 hPa / 20.78 %RH**). `make test` builds and runs it; it passes. `host_test` also instantiates spike 4's `Time_RNG_Target` over its own separate set of mocks (Appendix D) — the same crate, two unrelated exercises.

**Compiler.** Since December 2026 everything that runs on a target is built with GNAT-LLVM instead of the GCC-based GNAT; `make cross` does it through [`tools/gnat_llvm.py`](ada-machine-spikes/tools/gnat_llvm.py). Where the appendices below name a `gnat_…_elf` toolchain or a program size, they describe the GCC build they were written for, which `make cross-gcc` still does.

- *What changes.* The `.gpr` files stay as they are: `gprinspect` evaluates them, and the script compiles, binds and links what they describe. Code is generated for the whole program at once, across crates, which is what this architecture of small generic layers needs. Spike 2's SPI variant shrinks from 7.1 KB to 4.1 KB of flash, both compiled for size; in spike 5 the software SPI takes 23 µs per byte instead of 45 µs.
- *Which build.* The WebAssembly build of GNAT-LLVM 16.1.5 (LLVM 21.1.4) from the [web IDE](https://github.com/Ada-Machine-Org/ada-web-ide), pinned by checksum. The native packages exist for Linux only, and the web IDE's build has corrections that AVR needs.
- *The exception.* Spikes 6 and 7 need the Xtensa back end, which that build does not have. `make cross-esp8266` takes a native GNAT-LLVM 16.1.8 through Alire and gprbuild, and compiles unit by unit.
- *What stays with GCC.* Host builds and `host_test`, GNATprove, `spike3_esp_board` (which links inside ESP-IDF's own build), and the assembler, libgcc and C library of each target.
- *Known faults* the build works around, or the code has to: [TODO.md #17](TODO.md).

**On "real code" vs. "specs only."** The draft that these appendices replace showed specs and deferred bodies to "implementation." That work is done: the HAL bodies, the three adapters and the driver are implemented and `SPARK_Mode`. `make` builds every crate; targets with no cross toolchain in a typical environment (RP2040 and ESP32-C3's [PACs](GLOSSARY.md#g-pac)/HALs/executables) are compiled against the host GNAT as a stand-in — real target code generation is out of scope for those. Spike 2 is the exception, in the other direction: `spike2_avr.gpr` targets `avr` unconditionally (no native fallback), and a real AVR cross toolchain (a local fork of `avrada_rts`, Appendix B) makes that buildable, so spike 2 actually cross-builds — a genuine linked ELF, not a stand-in. What the spikes validate is that the *shapes* of D1/D2/D4/D18 compose in compilable Ada (and, for spike 2, in real cross-compiled AVR machine code); what none of them attempt is on-silicon bring-up.

### Appendix A — Spike 1: BME280 on RP2040 over I²C, blocking

**Stack.** `spike1_pico` → `rp2040_hal` (+ `rp2040_pac`), `machine_blocking`, `machine_regmap`, `bme280`, `machine`. The [light](GLOSSARY.md#g-light)-runtime, Cortex-M0+ end of the range, and the one I²C spike.

**L2 exercised.** `RP2040.Clock` (the 64-bit TIMER, read through `Now`); `RP2040.I2C0` (the DW_apb_i2c command-FIFO data phase — `Set_Target` / `Can_Push` / `Push_Write` / `Push_Read_Request` / `Can_Pop` / `Pop` / `Can_Finish` / `Finish`; those that can fail are chained on `Bus_Status`); and `RP2040.GPIO` for a status LED. `RP2040.I2C0.Generic_Pins` performs the RP2040-specific configuration (baud, SDA/SCL pin mux) — native, never contract (D8) — and rejects pins the chip cannot connect to I2C0 at compile time (§6.8).

**Wiring** ([`ada-machine-spikes/spike1_pico/src/board.ads`](ada-machine-spikes/spike1_pico/src/board.ads)) reads like the schematic and is the canonical shape the other two spikes vary from:

```ada
package Clock_Sig is new Machine.Generic_Clock
  (Ticks => RP2040.Clock.Ticks, Ticks_Per_Second => RP2040.Clock.Ticks_Per_Second,
   Now   => RP2040.Clock.Now);
package I2C0_Sig is new Machine.I2C.Generic_Master     --  instantiating the signature
  (Set_Target => RP2040.I2C0.Set_Target, Can_Push => RP2040.I2C0.Can_Push,
   Push_Write => RP2040.I2C0.Push_Write, …);            --  *is* the conformance check (§6.1)
package Delays is new Machine.Blocking.Delays (Clock => Clock_Sig);
package I2C    is new Machine.Blocking.I2C (Port => I2C0_Sig, Clock => Clock_Sig);
package Regs   is new Machine.Regmap.Generic_I2C_Binding
  (Bus => I2C.As_Signature, Device_Address => 16#76#);
package Env_Sensor is new BME280 (Regs => Regs.As_Device, Wait => Delays.As_Signature);
```

**Application** ([`…/src/main.adb`](ada-machine-spikes/spike1_pico/src/main.adb)): configures GP25 (the onboard LED), enables I²C0 at 400 kHz on GP4/5, then runs `Initialize` / `Configure` / `Measure` in a loop with a single status inspection at the bottom (§7.1). Status is surfaced physically — one long LED pulse per good measurement, `Device_Status'Pos + 1` short pulses on failure — and the transaction owner resets `Status := Ok` to retry (§7.1 rule 3). There is no runtime console on this floor (§10.3 is a full-runtime feature this spike does not pull in).

**What it surfaces:**

1. **The `As_Signature` / `As_Device` self-conformance export works and should be normative** — adapters instantiate their own signatures, so wiring never re-lists subprogram names that already exist.
2. **Four chained status types coexist cleanly** — `I2C.Bus_Status` → `I2C.Transaction_Status` → `Regmap.Access_Status` → `BME280.Device_Status`, mapped at each boundary, with `Last_Access_Status` as the detail escape. §7.1 rule 4 survives contact with a real driver, and the regmap level is what buys bus neutrality (Appendices B and C swap the two lower levels for their SPI counterparts without the driver noticing).
3. **`Ticks_Per_Second` must be a formal object** of the clock signature, or delays cannot be computed portably — a detail §6.5's prose glossed over.
4. **Whole-stack property check:** no access, tagged or heap types anywhere; every spec `SPARK_Mode`; each layer instantiated exactly once (jere's bloat rule trivially met).
5. **The command-FIFO shape of `I2C.Generic_Master`** matches DW_apb_i2c and, since Appendix B's TWI addition, also drives AVR's register-event state machine unchanged — open question 3 (`TODO.md` P0 #1) is closed; see Appendix B for how the shape's mismatch with TWI's lack of a FIFO was actually resolved. The first run on a Pico showed what was missing: a FIFO takes a whole short write before the address is on the bus, so a write to an absent device returned `Ok`, and a read waited until its timeout. `Can_Pop` is now also true after an abort, and the signature has `Can_Finish` and `Finish` for the end of a transaction.

**Build.** Host-compiles as a stand-in; the real cross-build is the board crate [`spike1_pico_board`](ada-machine-spikes/spike1_pico_board/) (`make cross`), which reuses this crate's sources and links a Cortex-M0+ ELF (with the runtime's boot2 stage) against `light_rp2040` and `gnat_arm_elf`. The runtime's default 125 MHz clk_sys and 1 MHz tick match the HAL; it never enables `clk_peri`, so `Enable` of `RP2040.UART0` does (see TODO.md #15). On a Pico without a sensor, the test-mode ELF reports `FAIL INIT-BUS_FAULT` (2026-12-30); it has not run with a sensor on hardware. The test-mode ELF (`make cross-test`) also runs in the [Wokwi](https://docs.wokwi.com/) RP2040 simulator against a custom BME280 chip by `make sim-rp2040` (project and chip in [`sim/rp2040/`](ada-machine-spikes/sim/rp2040/), CI job `sim-rp2040`, needs a `WOKWI_CLI_TOKEN`), see `TODO.md` #15 Step 3.

### Appendix B — Spike 2: BME280 on ATmega328P over SPI or I²C

**Stack.** `spike2_avr` → `atmega328p_hal` (+ `atmega328p_pac`), `machine_async` or `machine_blocking`, `machine_regmap`, `bme280`, `machine`. The 2 KB, 8-bit, no-tasking floor.

Why SPI was the first bus here: classic AVR has no [DMA](GLOSSARY.md#g-dma), and where the family does (XMEGA's DMAC) SPI/USART are the trigger sources, so SPI was the realistic AVR async story. The AVR **TWI** data point for the I²C signature (`TODO.md` P0 #1) was therefore missing — this crate now closes it: a `BME280_BUS` [Alire](GLOSSARY.md#g-alire) config switch (`alire.toml`, default `SPI`) picks between the original SPI wiring (`src/spi/`, interrupt-driven, L3b) and a new I²C wiring (`src/i2c/`, blocking/polled, L3a — spike 1's execution model, not this crate's own SPI one). Both variants instantiate the *same* `bme280` driver, unchanged.

**L2 exercised, SPI.** `ATmega328P.SPI` presents the never-blocking data phase over a FIFO-less peripheral: `Can_Push` / `Can_Pop` reflect the SPIF/idle state — a *depth-1 FIFO*. `ATmega328P.Delays` is a calibrated busy-wait (`F_CPU` an Alire config variable) plus `Sleep_Idle` (the `SLEEP` instruction, wakes on any IRQ).

**Adapter, SPI.** `Machine.Async.SPI` (L3b) owns the buffers (access-free ⇒ no caller buffers), pumps one byte per interrupt through `On_Interrupt`, and exposes a blocking *view* via `Generic_Await` — which turns the async core into a `Machine.Blocking.Generic_SPI_Master`, so the BME280 driver instantiates unchanged. `Generic_Await` is parameterized with `Sleep_Until_Interrupt => ATmega328P.Delays.Sleep_Idle`, so the CPU sleeps between bytes.

**Wiring, SPI** ([`…/src/spi/avr_board.ads`](ada-machine-spikes/spike2_avr/src/spi/avr_board.ads), [`…/avr_board.adb`](ada-machine-spikes/spike2_avr/src/spi/avr_board.adb)): the delta from spike 1 is the interrupt attachment. ZFP-AVR has no `Attach_Handler`, so the handler is exported directly onto the vector symbol:

```ada
procedure SPI_Interrupt with Export, External_Name => "__vector_17";  --  SPI_STC_vect
pragma Machine_Attribute (SPI_Interrupt, "signal");                   --  ISR prologue/epilogue
--  body: SPI_Async.On_Interrupt;
```

Chip select is an ordinary GPIO owned by the wiring — `CS_Set` drives PB2 (the hardware /SS repurposed as a plain output in master mode), wrapped as a `Machine.GPIO.Generic_Digital_Out` and, in turn, `Machine.SPI.Generic_Chip_Select` (the polarity-aware wrapper: `Active_Low`/`Active_High` plus `Assert`/`Deassert`, a static-formal-and-`Inline_Always` fold to a single `Pin.Set` — zero-cost), handed to `Generic_SPI_Binding` (§6.1: CS is never part of the SPI class, and as of `Generic_Chip_Select`, polarity itself lives in the wiring rather than hardcoded in the bus-neutral binding). `AVR_Board.Setup` (also `avr_board.adb`) does the bus-specific bring-up — CS idle-high, SPI enabled + its interrupt, global interrupts on — so `main.adb` (below) doesn't have to.

**L2 exercised, I²C.** `ATmega328P.I2C` (`atmega328p-i2c.ads/.adb`) is the TWI data phase — the harder validation target of the two, and the actual point of `TODO.md` P0 #1: TWI has no FIFO and no auto-start-on-write, so a full byte transfer needs up to *three* chained hardware actions the first time in a transaction (START, address+R/W, data), each gated one at a time by the single `TWINT` flag, but only *one* (data) after that. `Push_Write`/`Push_Read_Request` are called once per logical byte, so the START/address sub-steps have to be hidden inside a single call rather than surfaced as extra poll cycles the L3 caller doesn't know about (a `Can_Push`-style function can't itself drive hardware forward — SPARK forbids output globals on functions). Resolution: a **bounded busy-spin** through those sub-steps only, on the first byte of a transaction or a direction change — §6.2 permits "completes in bounded short time" as an alternative to "returns immediately", and each sub-step is one hardware action, the same order of magnitude as the register writes `Enable` already does synchronously elsewhere in this HAL. The data byte itself — the repeated, hot-path operation — stays fully async, gated by `Can_Push`/`Can_Pop` reading `TWINT` directly: the same depth-1 shape as `ATmega328P.SPI`'s `Busy`, just reached differently. `ATmega328P.Clock` (`atmega328p-clock.ads/.adb`) is new too: `Machine.Blocking.I2C`, unlike SPI's `Generic_Delays`, takes a `Clock` formal for its timeouts, and this floor had no tick source (§10.1: "AVR ZFP owns no tick — a tick would confiscate one of the application's few timers", why `Delays` stays a pure busy-loop). I²C's blocking adapter has no such shortcut, so this spends Timer0: an overflow interrupt increments a 32-bit counter (README §6.5's own stated AVR requirement), read through a brief `cli`/`sei`-guarded multi-byte load (four separate byte reads on this 8-bit CPU would otherwise risk a torn read against the ISR).

**Adapter, I²C.** None specific to AVR — `Machine.Blocking.I2C` (L3a), the *same* adapter spike 1 uses over RP2040's command FIFO, unmodified. That reuse is the actual TODO #1 validation: two structurally different I²C controllers (a command FIFO, a register-event state machine) drive one signature and one adapter.

**Wiring, I²C** ([`…/src/i2c/avr_board.ads`](ada-machine-spikes/spike2_avr/src/i2c/avr_board.ads), [`…/avr_board.adb`](ada-machine-spikes/spike2_avr/src/i2c/avr_board.adb)) — the same shape as spike 1's (Appendix A), `ATmega328P.I2C`/`.Clock` in place of `RP2040.I2C0`/`.Clock`:

```ada
package Clock_Sig is new Machine.Generic_Clock
  (Ticks => ATmega328P.Clock.Ticks, Ticks_Per_Second => ATmega328P.Clock.Ticks_Per_Second,
   Now   => ATmega328P.Clock.Now);
package I2C_Sig is new Machine.I2C.Generic_Master    --  conformance check, for free
  (Set_Target => ATmega328P.I2C.Set_Target, Can_Push => ATmega328P.I2C.Can_Push, …);
procedure Timer0_Interrupt with Export, External_Name => "__vector_16";  --  TIMER0_OVF_vect
pragma Machine_Attribute (Timer0_Interrupt, "signal");   --  body: ATmega328P.Clock.On_Tick;
package Delays is new Machine.Blocking.Delays (Clock => Clock_Sig);
package I2C    is new Machine.Blocking.I2C (Port => I2C_Sig, Clock => Clock_Sig);
package Regs   is new Machine.Regmap.Generic_I2C_Binding
  (Bus => I2C.As_Signature, Device_Address => 16#76#);
package Env_Sensor is new BME280 (Regs => Regs.As_Device, Wait => Delays.As_Signature);
```

`AVR_Board.Setup` here enables I²C at 100 kHz and `ATmega328P.Clock`, then global interrupts — TWI itself is polled, not interrupt-driven, but the Timer0-overflow tick still needs them on.

**Application, shared** ([`…/src/main.adb`](ada-machine-spikes/spike2_avr/src/main.adb)) — one file, used by *both* bus variants (`spike2_avr.gpr`'s `Source_Dirs` includes it alongside whichever of `src/spi`/`src/i2c` supplies `AVR_Board`): calls `AVR_Board.Setup`, then runs the same `Initialize` / `Configure` / `Measure` retry loop every spike's main does. Moving each variant's setup into its own `Setup` is what makes one `main.adb` possible — it no longer needs to know *which* bus it's talking to, only that `AVR_Board.Env_Sensor` exists. It's also fully `SPARK_Mode` now, on both variants: `System.GCC_Builtins.Sei` (`avr_board.adb`, both variants) replaces the literal `Asm ("sei", …)` this crate used before — same global-interrupt-enable effect (confirmed in the disassembly: a real `sei` opcode, not optimized away), but a plain `pragma Import (Intrinsic, …, "__builtin_avr_sei")` procedure call, not inline asm, so SPARK accepts it (§6.6) — global interrupt enable is still the application's decision on this ZFP floor (D5), just spelled without leaving the language subset to say so. (`Status`'s local `Volatile` — a debugger-probe-visibility aid, not a correctness requirement — had to go too: SPARK forbids an effectively volatile object that isn't at library level, the same restriction that already keeps `Delays.Spin`'s local counter out of SPARK.)

**What it surfaces:**

1. **Portability holds at the extreme, across buses — twice over now.** The BME280 body is byte-for-byte the spike-1 body on *both* of this crate's bus variants; only the wiring package differs. D2 (adapters) plus the bus-neutral regmap seam are what make that sentence true.
2. **The never-blocking L2 shape degenerates gracefully to depth-1 on both AVR buses** — one `Generic_Master` shape spans RP2040's real FIFOs, AVR SPI's single in-flight byte, and AVR TWI's single in-flight hardware action, closing `TODO.md` P0 #1. TWI needed no change of the signature. `Can_Finish` and `Finish` came later, from the RP2040 (Appendix A), and are trivial here, as TWI reports each error at once.
3. **[DMA](GLOSSARY.md#g-dma) is genuinely an implementation detail:** a DMA-capable body of `Machine.Async.SPI` would pump descriptors instead of bytes, with neither the adapter spec nor the driver changing — Appendix C then shows exactly that, at block granularity, on real DMA.
4. **Access-free async forces adapter-owned buffers:** the SPI variant's ISR pump cannot retain a caller's buffer, so exchanged bytes land in a buffer sized at instantiation (32 B here; the 27-byte calibration burst fits) and are copied out. Zero-copy DMA into caller storage would need ownership machinery — a real trade-off to document in the AMRM async clause.
5. **Vector attachment needs ABI care:** `Export` to a vector symbol (`__vector_17` for SPI, `__vector_16` for the I²C variant's Timer0 tick) places the handler; `pragma Machine_Attribute (…, "signal")` gives it the ISR prologue/epilogue — D5's "the application attaches" policy meeting a real calling convention, twice over now.
6. **A FIFO-less bus's setup/data-byte split is a real, honest trade-off, not a workaround.** TWI's bounded busy-spin (above) only covers the START/address handshake, once per transaction; the hot-path data byte stays genuinely async. Documenting *why* the split falls there — not hiding it — is what actually answers `TODO.md`'s "if TWI only fits with contortion, open a design note" without needing to revise the signature.
7. **A tick source is a real, non-free architectural cost.** The SPI variant's clock-less timeouts stay an iteration-count approximation (below); the I²C variant instead spends one of AVR's few timers on `ATmega328P.Clock`, exactly the cost §10.1 flags as the reason `Delays` avoided a timer in the first place — I²C's blocking adapter has no clock-less shortcut, so here that cost was actually paid, not just described.
8. **Clock-less timeouts (SPI variant) are approximate:** with no `Generic_Clock` on this floor, `Generic_Await` can only bound waiting by an iteration count, not a deadline — honest, and stated as such (also `TODO.md` P0 #2, the ISR-race note).
9. **RAM budget:** the SPI variant's 32-byte adapter buffer + bookkeeping + the driver's ~26-byte calibration block, or the I²C variant's much smaller bookkeeping + the same calibration block, both sit comfortably inside 2 KB.
10. **A minimal RTS's completeness gaps are discoverable only by linking real code against it.** `avrada_rts` had gone unused against anything beyond trivial programs; wiring a real driver (checked 64-bit arithmetic, real ISR vectors, a real HAL) through it for the first time is what surfaced the missing `System.Arith_64` — plain compilation of the RTS in isolation could not have found it.
11. **Alire config-variable values have no command-line override — only a depending crate's `[configuration.values]`.** `BME280_BUS`'s default lives in `alire.toml` for `alr show`/discoverability, but the actual bus selection in `spike2_avr.gpr` is a plain GPR `external ("BME280_BUS", "SPI")` (same mechanism as `avrada_rts`'s own build-profile switch) specifically so `alr build -- -XBME280_BUS=I2C` keeps working for anyone building this crate directly, as this repo's own `Makefile` does.
12. **`System.GCC_Builtins` turns "the one line outside SPARK" into no lines outside SPARK.** Both variants' global-interrupt-enable used to force `SPARK_Mode => Off` onto the whole of `main.adb` for one `Asm ("sei", …)` statement; calling the GNAT-internal `System.GCC_Builtins.Sei` instead (a `pragma Import (Intrinsic, …)` procedure, not inline asm) needed no `SPARK_Mode => Off` anywhere and `alr gnatprove` confirms it (a real `sei` opcode still comes out the other end — checked in the disassembly). The trade is portability: the package is explicitly GNAT-internal and version-dependent (`-gnatwi` warns exactly that), unlike the ISA-agnostic Ada source `Asm` calls with inline asm text.
13. **One `main.adb`, once each variant owns its own bring-up.** Moving CS/SPI/interrupt setup (or I²C/Clock setup) into each variant's own `AVR_Board.Setup` is what let the two previously-duplicated `main.adb`s collapse into one bus-agnostic `src/main.adb` — the same "board owns bring-up, main just runs the loop" split every other spike's wiring already uses.

**Build.** This crate never compiles against the native host GNAT as a stand-in the way most other spikes do (both variants historically needed the literal AVR `sei` instruction, which cannot assemble on a non-AVR host ISA — replaced by `System.GCC_Builtins.Sei` above, but `spike2_avr.gpr` targets `avr` unconditionally regardless). Resolved — not with a stand-in, with a real AVR cross toolchain. [`avrada_rts`](ada-machine-spikes/avrada_rts/), a local fork of RREE's [AVRAda_RTS](https://github.com/RREE/AVRAda_RTS), is `with`ed straight into `spike2_avr.gpr` (`Target => "avr"`, `Runtime ("Ada")` pointed at the fork's own directory); `spike2_avr.gpr` restates both, since gprbuild's toolchain auto-configuration reads only the *root* project's attributes, not a `with`ed dependency's. Upstream's `gnat_avr_elf^11 | ^12.2` constraint has no Aarch64/Apple Silicon binary in the Alire index; the fork widens it to also accept `^15.1`. The `-gnatg`-mode runtime sources needed no changes for that jump except one real, pre-existing gap: `System.Arith_64` (`__gnat_mulv64`, checked 64-bit multiply) was missing outright, surfaced only once BME280's Bosch fixed-point math actually got linked against this runtime for the first time — unrelated to the GCC version, just never exercised before. Ported from FSF GCC 9's `libgnat` (the last vintage before SPARK ghost/Big_Numbers annotations, which this minimal runtime can't support). The fork also defaults its own build profile to `Production` (`-Os`, checks suppressed) rather than upstream's `Debug`, and `spike2_avr.gpr` forces the same (`Global_Compilation_Switches`) across its whole dependency closure — the ATmega328P's 32 KB flash has no room for unoptimized Ada exception/tag machinery otherwise. Result: a genuine linked AVR ELF for *each* bus variant (SPI: 6.5 KB `.text`/292 B RAM; I²C: 6.8 KB `.text`/220 B RAM), with `alr build`/`alr gnatprove` exercising the real cross-compiler end to end for both (`make spike2_avr` / `make spike2_avr-i2c`). The test-mode ELFs (`make cross-test`) are run in the [simavr](https://github.com/buserror/simavr) simulator against a software BME280 by `make sim-avr` (harness and model in [`sim/avr/`](ada-machine-spikes/sim/avr/), CI job `sim-avr`); as of its first run the SPI and I²C cases do not reach a verdict, see `TODO.md` #15 Step 3. Every other unit host-compiles.

### Appendix C — Spike 3: BME280 on ESP32-C3 over SPI, DMA-driven under tasking

New in this draft; the top-of-scope counterpart to spike 2's floor. Same sensor, same SPI bus, but every transfer rides a whole-block GDMA transfer awaited under a tasking runtime rather than a byte-pumped ISR.

**Stack.** `spike3_esp` → `esp32c3_hal` (+ `esp32c3_pac`), `machine_tasking`, `machine_regmap`, `bme280`, `machine`. Note the adapter dependency: `machine_tasking` composes `machine_async` / `machine_blocking` — the deviation from §4's "adapters depend on `machine` only" that `TODO.md` P1 #4 tracks.

**L2 exercised.** `ESP32C3.SPI2` provides both a polled data phase (conformance-checked in the HAL's own `conformance.ads`) and a block-DMA path — `Start_Transfer` (kicks one GDMA block and returns immediately, §6.2), `Cancel_Transfer` (on timeout, *synchronously* stops the engine so no late completion can be misattributed to the next transfer — §7.1 rule 2 extended to DMA hardware), `Read_Response`, and `Handle_DMA_Interrupt`. The GDMA descriptor/header records live in `esp32c3_pac` with full representation clauses.

**Adapter.** `Machine.Tasking.Generic_DMA_SPI` (L3c) awaits block completion through a body-private protected object, polled in a `delay until` loop under a real `Ada.Real_Time` deadline. It is deliberately **not** a protected entry / timed entry call: [Ravenscar](GLOSSARY.md#g-ravenscar)'s `No_Select_Statements` bans those (an earlier version that used a timed entry call failed to compile under the profile). The trade — up to one poll period of latency after the completion signal, in exchange for a genuine deadline — is the explicit distinction from the sibling `Machine.Tasking.Generic_SPI`, which uses a `Suspension_Object` (zero latency, but no deadline at all). `Machine.Tasking.Delays` uses `delay until` over `Ada.Real_Time.Clock`.

**Wiring** ([`…/src/board.ads`](ada-machine-spikes/spike3_esp/src/board.ads), [`…/src/board.adb`](ada-machine-spikes/spike3_esp/src/board.adb)): the DMA-done bridge is a protected object whose procedure calls `ESP32C3.SPI2.Handle_DMA_Interrupt` and forwards the outcome to `DMA_SPI.Signal_Complete` — the tasking, block-transfer counterpart of spike 2's `SPI_Interrupt`. CS is GPIO10 (the default IOMUX FSPICS0 pin), again an ordinary `Machine.GPIO.Generic_Digital_Out`:

```ada
package DMA_SPI is new Machine.Tasking.Generic_DMA_SPI
  (Start_Transfer => ESP32C3.SPI2.Start_Transfer, Cancel_Transfer => ESP32C3.SPI2.Cancel_Transfer,
   Read_Response  => ESP32C3.SPI2.Read_Response);
package Regs is new Machine.Regmap.Generic_SPI_Binding (Bus => DMA_SPI.As_Blocking, CS => CS);
package Env_Sensor is new BME280 (Regs => Regs.As_Device, Wait => Machine.Tasking.Delays.As_Signature);
```

**Application** ([`…/src/main.adb`](ada-machine-spikes/spike3_esp/src/main.adb)) stays fully in [SPARK](GLOSSARY.md#g-spark) — no inline asm is needed, since global interrupt enable and interrupt attachment are runtime-owned on a light-tasking profile (unlike spike 2's ZFP floor). It sets CS idle-high, enables SPI2, and runs the measure loop.

**What it surfaces:**

1. **DMA-as-detail, proven at block granularity.** Going from spike 2's byte pump to real GDMA changed neither the `bme280` driver nor the portable adapter *contract* — only the L2 body and the choice of L3 adapter. This is §8.2's central claim, demonstrated at the opposite end of the range from spike 2.
2. **Two tasking await strategies, two honest trade-offs** (`Suspension_Object` vs. `delay until` polling), forced by Ravenscar's restrictions rather than chosen freely — a genuine finding about what the profile allows.
3. **Tasking-floor code stays SPARK-clean without *any* application-level interrupt-enable call** — the runtime owns the interrupt plumbing entirely. Spike 2's ZFP floor still needs one (D5: the application's decision there, not the runtime's) but, since Appendix B's `System.GCC_Builtins.Sei` fix, no longer needs inline asm to make it.
4. **The runtime-gating mechanism is real and bites here.** The DMA-done interrupt is left *unattached*: an actual attachment needs an `Ada.Interrupts.Interrupt_ID` for ESP32-C3's SPI2/DMA source, which needs the interrupt matrix programmed by a light-tasking runtime for the ESP32-C3 that does not exist in this repo or its dependencies (§10). The `DMA_Handler` protected object is the wiring artifact marking exactly where that attachment goes — the spike compiles but cannot run for real until that runtime exists ([`…/esp32c3_hal/alire.toml`](ada-machine-spikes/esp32c3_hal/alire.toml); `TODO.md` P1 #4).

**Build.** Host-compiles as a stand-in, and links for the real target as [`spike3_esp_board`](ada-machine-spikes/spike3_esp_board/) (`make cross-esp32c3`): an ESP-IDF 6.1 project whose Ada part runs on `espidf_gnat_runtime` (Jorvik on FreeRTOS, `gnat_riscv64_elf` 16.1), with the interrupt attached through the runtime, run so far only in Espressif's QEMU (boot, runtime, tasking and verdict work; without a GPSPI model the sensor path ends in `FAIL INIT-TIMED_OUT`), and in the Wokwi ESP32-C3 simulation (`sim/esp32c3`, CI job `sim-esp32c3`), where the full SPI/DMA path runs and both the good and the wrong-chip-ID case give the expected verdict; the checks, runtime defects and architecture findings are in `TODO.md` #15 and the board crate's README. [`esp32c3_hal_check`](ada-machine-spikes/esp32c3_hal_check/) still compiles the PAC and HAL for plain RISC-V.

### Appendix D — Spike 4: I²C target on STM32G474, exposing time + RNG

New in this draft. Spikes 1–3 all put the MCU in the I²C/SPI *master* role talking to an external sensor; this spike flips it — the MCU becomes the addressable I²C *target*, and an external master reads a settable epoch and a hardware-RNG word off it. Not a BME280 exercise: there is no sensor here, and the "driver" is the register-file responder described below.

**Stack.** `spike4_g474` → `stm32g474_hal` (+ `stm32g474_pac`), `time_rng_target`, `machine`. No execution-adapter crate at all — the first spike with none (see "What it surfaces" #3).

**L2 exercised.** `STM32G474.Clock` (a free-running `TIM2` counter prescaled to 1 Hz — `Ticks_Per_Second = 1`, deliberately coarse since nothing here needs finer resolution); `STM32G474.RNG` (the hardware RNG's `CR`/`SR`/`DR`, health-checked via `SR`'s seed-/clock-error bits — `Machine.RNG`'s first real instantiation); and `STM32G474.I2C1`, the first *target*-mode L2 in this repo — `Is_Address_Matched` / `Is_Read_From_Master` / `Ack_Address` / `Can_Pop` / `Pop` / `Can_Push` / `Push` / `Is_Stop` / `Clear_Stop`, chained on the same `Bus_Status` `Generic_Master` uses, but event-driven around address match and STOP rather than caller-initiated FIFO operations — a target never decides when a transaction starts. `STM32G474.I2C1.Enable` performs the STM32-specific configuration (PB6/PB7 alternate-function muxing, own address, bus timing) — native, never contract (D8), same split as `RP2040.I2C0.Enable`.

**No execution adapter.** Spikes 1–3 each pick one of `machine_blocking` / `machine_async` / `machine_tasking`. Spike 4 uses none: `main.adb` calls `Time_RNG_Target.Poll` in a tight, non-blocking loop and reads `STM32G474.Clock.Now` directly for its heartbeat LED instead of a busy-wait delay — a target device must stay continuously responsive to the bus, so blocking between polls (as spike 1's main loop freely does between measurements) would stall it.

**Wiring** ([`…/spike4_g474/src/board.ads`](ada-machine-spikes/spike4_g474/src/board.ads)):

```ada
package I2C1_Sig is new Machine.I2C.Generic_Target      --  instantiating the
  (Is_Address_Matched => STM32G474.I2C1.Is_Address_Matched,  --  *target* signature
   Ack_Address => STM32G474.I2C1.Ack_Address, Pop => STM32G474.I2C1.Pop, …);
package RNG_Sig is new Machine.RNG.Generic_Source
  (Word => Interfaces.Unsigned_32, Is_Ready => STM32G474.RNG.Is_Ready,
   Get_Word => STM32G474.RNG.Get_Word);
package Responder is new Time_RNG_Target
  (Bus => I2C1_Sig, Rng => RNG_Sig, Clock => Clock_Sig);
```

**`Time_RNG_Target`** ([`…/time_rng_target/`](ada-machine-spikes/time_rng_target/)) is spike 4's driver-equivalent: generic over the two new signatures plus `Machine.Generic_Clock`, depending on `machine` only (the same L4 shape as `bme280`, §11), so `host_test` instantiates it over mocks with zero HAL/PAC dependency. It implements a tiny fixed register file the master reads like any I²C sensor — the *inverse* of `Machine.Regmap.Generic_Device` (regmap is "a master reads a remote device's registers"; this is "be the device"):

| Register | Contents |
|---|---|
| `0x00` | status/version byte |
| `0x01..0x04` | current epoch, seconds, big-endian |
| `0x05..0x08` | one fresh RNG word, big-endian |

Both the epoch and the RNG word are *latched* the instant a read-direction transaction is acknowledged, served from that one snapshot until the transaction ends — otherwise a multi-byte burst read could straddle a rollover or hand out two different random words mid-transfer, the same reason RTC chips latch on first read. A well-formed 4-byte write at `0x01` sets the epoch (the "settable epoch" design, §6.5): the master writes a Unix timestamp once, and the responder free-runs from `Clock.Now` offset by it afterward — real wall-clock semantics with no RTC peripheral. Before any write, reads report boot-relative seconds.

**Application** ([`…/src/main.adb`](ada-machine-spikes/spike4_g474/src/main.adb)): enables the clock, RNG and I²C1 target (own address `0x42`), then loops `Responder.Poll` flat-out with a once-per-second heartbeat blink on the Nucleo board's user LED, paced by reading `STM32G474.Clock.Now` directly rather than delaying — `Poll` reports no status to react to (see "What it surfaces" #4), so unlike spike 1's error-counting blink pattern, this one only says "the loop is alive."

**What it surfaces:**

1. **The master/target asymmetry is a real, distinct shape, not a renaming.** `Generic_Target`'s nine formals have no `Set_Target`-equivalent (a target doesn't pick who addresses it) and no direct FIFO-depth analog (`Can_Push`/`Can_Pop` gate *whether the master is ready*, not *whether our own hardware buffer has room*) — confirming the plan's prediction that master and target need peer signatures under one class, not one signature serving both roles.
2. **`Machine.RNG` needed nothing borrowed from any other class.** One formal type, one ready flag, one fetch, chained on health-check-derived status — the narrowest possible v1 candidate, and evidence that "narrow formals" (§6.3) scales down to a peripheral with no configuration surface at all.
3. **A spike can validate a shape with zero execution adapters.** L3a/b/c all assume the MCU decides when to start a transfer; a target never does, so none of the three existing adapters even apply — `Poll` is an L2-adjacent primitive called directly from application code. Whether that generalizes (a `machine_target`-style adapter class) or stays a one-off is an open question this single data point cannot answer.
4. **Chained status doesn't fit a reactive service loop, and forcing it would be worse.** `Poll` has no `Status : in out` parameter at all — a deliberate, documented departure from §7.1's usual rule, because there is no "next step" for a caller to skip after an error, only "the next bus event," which the hardware presents fresh regardless. Recorded here rather than silently: a future AMRM clause for target-mode responders needs its own convention, not a forced fit into D4.
5. **The latching property is exactly the kind of bug only a scripted test catches.** `host_test`'s mock changes the RNG word and the clock strictly *after* a transaction's first `Poll` call and confirms every byte served still reflects the pre-change snapshot — proving the responder doesn't re-sample mid-burst, the one property real hardware can't be trusted to get right by accident and a type signature alone can't enforce.
6. **Register-pointer persistence across a repeated START works for free.** The classic "write the register address, repeated-START, read" idiom every I²C sensor uses (and `Machine.Blocking.I2C.Write_Read` encapsulates for masters) falls out of `Poll`'s own state machine on the target side with no special-casing — `Reg_Ptr` is just package state a repeated `Is_Address_Matched` naturally leaves untouched.
7. **STM32G474 was picked over the more Ada-storied STM32F4 specifically for target-mode correctness.** The modern "I2C v2" IP (`ADDR`/`DIR`/`TXIS`/`RXNE`/`ICR`) that G4 shares with F0/F3/F7/G0/L0/L4/L5/H7 replaces the legacy F1/F4/L1 peripheral's well-documented slave-mode quirks — a deliberate trade of a richer existing Ada_Drivers_Library ecosystem (F4) for a cleaner register model on the exact axis this spike stresses. It also wasn't a cold start: damaki already publishes a Ravenscar runtime for this family (`embedded_stm32g4xx`), JCGobbi has an existing Ada_Drivers_Library port for this exact board, and this document already namedropped STM32G4 as its own aspirational "embedded" runtime example (§10) before this spike existed.
8. **Checking the register-level PAC data against ST's own header found a real error.** Base addresses were cross-checked from the start; the RCC enable-*bit positions* were first transcribed from memory and flagged as unverified. Reading ST's `cmsis-device-g4` `stm32g474xx.h` (TODO.md #11) corrected `AHB2ENR.RNGEN` from bit 18 — the L4 position the memory had carried over — to bit 26, which would have left the RNG unclocked on silicon while every test still passed; `APB1ENR1.I2C1EN` (bit 21) and the I²C ISR/ICR error bits were right. The same pass surfaced two things no scripted test could: the RNG's 48 MHz kernel clock comes from HSI48, which is *off* after reset (the HAL now starts it), and the runtime `embedded_stm32g4xx` defaults to a 170 MHz PLL clock, which would silently invalidate the I²C `TIMINGR` the HAL derives for the reset-default 16 MHz HSI16 — a real-runtime build must pin `SYSCLK_Src = HSI16` (see Build). `TIMINGR` itself was re-derived by hand against the I²C v2 timing constraints (`0x30420F13`, standard mode, 16 MHz) and is still not run through STM32CubeMX. The lesson is the same one as the register-volatility work (§9): *a flagged "unverified" constant is a debt with interest*, and a machine-readable source (the CMSIS header, ultimately a patched SVD) retires it cheaply.

**Build.** Host-compiles by default. A real cross-build works too (TODO.md #11): with `gnat_arm_elf` 15.3.1 and `embedded_stm32g4xx` 16.0.0 (damaki, an Alire-published Ravenscar runtime for exactly this family — unlike RP2040/ESP32-C3 no runtime had to be written) added to a scratch copy of the crate, `alr build` links a Cortex-M4 (ARMv7E-M) ELF of about 67 kB text. The recipe is two manifest edits plus the three runtime project-file lines, and one trap: set `embedded_stm32g4xx.SYSCLK_Src = "HSI16"` (and the AHB/APB dividers to `DIV1`), because the runtime's default 170 MHz PLL clock would break the HAL's I²C `TIMINGR`. It is now permanent as the board crate [`spike4_g474_board`](ada-machine-spikes/spike4_g474_board/) (`make cross`), built on the smaller `light_stm32g4xx` (5.9 kB text; spike 4 uses no tasking) with the HSI16 clock pinned; the host crate stays the default build, so `make` keeps working without the runtime download. It has not been flashed or run. No real bus was exercised: `host_test` scripts `Time_RNG_Target` through mock target/RNG/clock signatures and passes, including the latch-consistency and repeated-START scenarios above; `stm32g474_hal/tests/conformance.gpr` instantiates both new signatures against the real STM32G474 register bindings and proves clean under GNATprove (all checks proved, no residuals): `Pop`/`Push` now detect `BERR`/`ARLO` (`Bus_Error`/`Arbitration_Lost`, flags cleared at the transaction boundary so the error path stays write-free), which also retired the earlier "Status not modified" notes. On-silicon bring-up — does the peripheral actually ACK, does clock-stretch timing hold against a real master — is out of scope here, the same footing spikes 1 and 3 already stand on.

### Appendix E — Spike 5: receiver firmware for the RX-F801

The first spike that is a whole product's firmware and not a demonstration: an RX-F801, an 8-channel radio-control receiver (ATmega328P plus a 2.4 GHz chip of the CC2500 class), receiving the FrSky protocols D8 and D16; binding finds out which one the transmitter speaks. It asks what the first four could not: does the layering hold when the timing is set from outside? The transmitter changes channel every 9 ms, and with D8 the receiver has 1.8 ms between the end of one packet and the start of the next to follow it, while servo pulses have to stay accurate to microseconds.

**Status: D16 has run on an RX-F801 with an X-Lite: binding, channels, failsafe and telemetry work at a metre's distance. The watchdog restarts it, and the boot loader has taken an update over the serial line. The present rule for 8 or 16 channels comes from logged packets of that transmitter, but has not run with it. D8 has run in a simulator only.** Results, pins, crystal, and what to do before you flash it: see the [spike's README](ada-machine-spikes/spike5_rx_f801/README.md).

**Stack.** `spike5_rx_f801` → `atmega328p_hal`, `frsky` → `cc2500` → `machine`, and `machine_blocking`.

| Unit | What it is |
|---|---|
| [`cc2500`](ada-machine-spikes/cc2500/) | The component: a portable driver for TI's CC2500 over `Generic_SPI_Master`, `Generic_Chip_Select` and `Generic_Delays`. Registers, strobes, FIFOs, calibration; no radio protocol. SPARK. |
| [`frsky`](ada-machine-spikes/frsky/) | What FrSky's protocols share. `FrSky.Generic_Protocol`: the signature of a protocol. `FrSky.Receiver`: the state machine over any protocol that conforms (bind with a search for protocol and frequency, find, hop, reply, signal loss), polled, never waiting for the radio. |
| `FrSky.D8` | The D8 protocol: packets, hop table, telemetry frame, as pure SPARK functions, and their instance of the signature. |
| `FrSky.D16` | The same for ACCST D16: EU (LBT) and FCC, versions 1 and 2, told apart while binding; 8 to 16 channels, told apart by the packets. |
| `FrSky.Auto` | Both in one, for the same signature: asks the one or the other, depending on what binding has found. The default. |
| `Machine.Blocking.Bitbang_SPI` | An SPI master on three GPIO pins. The ATmega328P's SPI pins are servo outputs 5 to 7 on this board, and the radio's data lines (PD5, PD6) are not those of USART0 either. |
| `ATmega328P.Generic_Pin`, `.Timer1`, `.EEPROM`, `.Flash`, `.Supply`, `.Watchdog` | New in the HAL: a pin of any port that can be set while an interrupt changes its neighbours; a 0.5 µs clock with a compare interrupt; the EEPROM; reading and writing the flash from within; the MCU's own supply voltage, for the telemetry; the watchdog and the causes of a reset. |
| `Machine.NVM.Generic_Byte_Memory` | The signature of a memory written byte by byte. The EEPROM conforms. |
| `Machine.Blocking.Record_Store` | One record of the application in such a memory, safe against a loss of power at any time. `Binding_Store` makes a record of the binding. |
| `Pulse_Train` | Eight servo pulses, one after the other, from one compare interrupt. Portable. |
| [`rx_f801_boot`](ada-machine-spikes/rx_f801_boot/) | The boot loader: takes a firmware over the serial line, in 1.7 KB. The protocol (`Boot.Loader`) is portable. SPARK. |
| `Vital_Signs` | Whether the receiver still does its work: only then is the watchdog served. Portable. |

**What it surfaces:**

1. **The layers cost nothing where it counts, given the right compiler.** A bit passes through `CC2500`, `Generic_SPI_Master`, `Bitbang_SPI`, `Generic_Digital_Out` and `ATmega328P.Generic_Pin`, and comes out as `in`/`out` instructions in one loop. A hop takes 0.8 ms of the 1.8 ms. Compiled with GCC it takes 1.5 ms, and the telemetry reply leaves 0.9 ms late.
2. **`Machine.Generic_Clock` cannot describe a fast clock on AVR.** `Ticks_Per_Second` is a `Positive`, and `Integer` has 16 bits there, so 2 MHz does not fit. The receiver takes its clock as three separate formals instead. The contract needs a wider type or another unit before 1.0 ([TODO.md #16](TODO.md)). Since then it has one: `Machine.Hertz` (TODO.md #19).
3. **The register-map contract does not fit every register-based chip.** On the CC2500, a transaction can be a single command byte, and the meaning of an address depends on the burst bit. The driver therefore sits on the SPI contract directly.
4. **Polling was enough.** With telemetry, hopping and eight servos the main loop has time to spare; only the servo edges need an interrupt. The driver needed no asynchronous SPI.
5. **A second compiler and a simulator with a clock find different faults than a host test.** All host tests passed while the firmware could not bind at all: the AVR code for `X mod 5` was wrong (TODO.md #17).
6. **SPARK all the way found what tests did not.** The UART and I²C packages accepted baud rates whose divider does not fit the register; their types now exclude them. The data that the main program leaves for the pulse interrupt was not volatile, so the compiler was free to delay it.
7. **A signature carries a second radio protocol.** D16 differs from D8 in nearly every packet, in when it answers and in how it binds, and yet the state machine is one, `FrSky.Receiver`, without a test for "which protocol" ([Rationale §6.9](RATIONALE.md#69-two-protocols-one-receiver-a-signature)). When the user wanted the receiver to find out the protocol, that became a third protocol for the same signature, made of the first two. The state machine had to learn one thing: to ask with the details of the binding what it had taken as constants.
8. **A tighter deadline shows what a loose one hides.** D8 left time to spare. D16's reply was 0.5 ms late at first: a loop that counted eight bits in 16, and eight divisions in 32 bits that fit 16. The same runs showed servo edges up to 14 µs late, because interrupts were off for a copy; with two buffers and an atomic flag they never are.
9. **A watchdog is only as good as the question behind it.** Serving it in the main loop shows that the loop runs, not that it does its work. `Vital_Signs` asks three more things: does the clock run, does the pulse interrupt come, are the values on the servos recent. Looking for faults that it would not catch led to two in the receiver: it kept old values for ever if packets came without new ones, and a radio chip that had lost its settings was never set up again.
10. **What the caller does with an event can cost the protocol its deadline.** The main program computed servo pulses while a D16 reply was waiting to be sent, so its time varied by 0.15 ms, and with every line in the main program by more. The receiver now holds the event back until the reply is out, 0.3 ms later. The reply varies by 0.04 ms.
11. **A boot loader fits into 2 KB of Ada, proofs included.** The question that took longest was not size but when to wait for an upload, as the loader also runs after a reset in flight ([Rationale §6.10](RATIONALE.md#610-a-boot-loader-that-waits-for-a-jumper-not-for-a-time)). The HAL's UART could not be used: it has no double speed, without which 115200 baud are 3.5 % off.
12. **Four sources agreed, and the real transmitter does something else.** The open transmitters that we read send the lower and the upper eight channels in turn, and no upper ones if there are none. The X-Lite mixes both in nearly every packet and marks a missing channel with the value 0. Two rules built on the sources failed on it, while the simulated transmitters, built on the same sources, passed both. A log of real packets settled it in a minute. The simulated ones now do what the log shows.
13. **"No value" needs a representation.** The servo outputs had 1500 µs for a channel that had never been heard. With whole banks nobody could see that; with a mixed first packet it would have been a pulse that nobody sent. A channel's value now has a type that is a valid pulse or `No_Value`, and the compiler and GNATprove show every place that has to decide.
14. **The third user made the abstraction, the second had copied.** The binding and the radio test's report each had a loop over the EEPROM, a wait and a checksum. When a calibration was about to be next, this became a signature and a store for records ([Rationale §6.11](RATIONALE.md#611-storing-a-record-so-that-it-survives-a-loss-of-power)). Writing down what a loss of power does to a byte showed that the old way could lose the binding. The better way costs 0.9 KB of flash, 8 bytes of stack and 2 of static RAM.

**Tests.** `host_test` runs the receiver against a simulated chip and transmitter in simulated time: binding, hopping without a lost packet, replies in the right slot, loss and return, 8 and 16 channels and the change between them in flight. The same checks run with the firmware's protocol for D8 or D16 alone and with `FrSky.Auto`, and there are packets captured from FrSky's devices. `make sim-rx` runs the unmodified AVR firmware in simavr against a separately written model that decodes the SPI pins bit by bit, and checks the servo pulses, EEPROM and LED from outside, with a transmitter of every kind; it also makes the program hang in several places, and resets it for every reason. Pulses are within 6 µs of what was sent. Faults planted by hand: 7 in D8, 18 in D16, 8 around the watchdog, 16 around the detection, and 13 around channels that are absent. All were found by one or both, some of them only after a check had been added or tightened.

The record store meets a simulated memory whose power fails at every single write, with each of the 256 values for the byte that was being written; whose bytes are damaged one by one in every way; and whose bytes wear out. `make sim-rx` cuts the supply while the firmware stores a binding, and gives it bindings of the old format. Of 23 faults planted there, all were found, five of them only after a check had been added.

`make sim-boot` runs the image with the boot loader: every cause of a reset, uploads by our `programmer` and in avrdude's manner, the supply gone at each of the 153 changes of the flash, noise, and forbidden commands. simavr's own model of writing the flash does not follow the data sheet, so the test brings its own. Of 42 faults planted in the loader, `host_test` and this found 40; the other two make no difference.

The whole firmware is in SPARK, from the main program to the registers, and GNATprove proves it free of run-time errors: 705 checks for the default image, none open, and none for the other two. The boot loader has 160, none open. Outside are a few small subprograms of the HAL that contain, or directly surround, inline assembler. That the receiver follows the protocol is tested, not proved. The models know no noise and no radio waves, and both were written from the same reading of the protocol: a mistake in that reading would pass. For D16, version 1 in the EU variant, a real transmitter has since confirmed the reading: it binds, its channels arrive, and it hears the replies.

### Appendix F — Spike 6: two sensors on the AZ-Envy

The AZ-Envy of AZ-Delivery has an ESP8266, an SHT30 (temperature, humidity; I²C) and an MQ-2 (gas; analogue). It asks two things the other spikes do not. The ESP8266 has no I²C controller: can a driver for an I²C sensor tell? And the MQ-2 needs an ADC, the first class of peripheral here without a signature (D8).

**Status: proved, tested against simulated sensors, and run on an AZ-Envy and on a bare ESP-12 devkit.** Both images did there what was predicted. Pins, how to build and flash, and the results: the [spike's README](ada-machine-spikes/spike6_az_envy/README.md). The pin table comes from community projects, not from the manufacturer; the pins that the program uses are confirmed.

**Stack.** `spike6_az_envy` → `sht3x`, `mq2`, `esp8266_hal` → `machine`, and `machine_blocking`. The images come from `spike6_az_envy_board` (`make cross-esp8266`) on `light_esp8266`, the runtime from the branch `rts`.

| Unit | What it is |
|---|---|
| [`esp8266_pac`](ada-machine-spikes/esp8266_pac/) | GPIO, IO_MUX, GPIO16, UART0, timer FRC2, random number register, ADC. Written by hand; each package names its source. |
| [`esp8266_hal`](ada-machine-spikes/esp8266_hal/) | `GPIO` with open drain, `Generic_Pin`, `GPIO16`, `UART0`, `Clock` (FRC2, 0.2 µs), `ADC`, `RNG`. |
| `Machine.Blocking.Bitbang_I2C` | An I²C master on two open-drain pins: waits for clock stretching up to the timeout, frees a bus that a device holds, always ends with a STOP. |
| [`sht3x`](ada-machine-spikes/sht3x/) | Driver for SHT30, SHT31 and SHT35 over `Generic_I2C_Master`: single measurements with and without clock stretching, checksums, status register, heater. |
| [`mq2`](ada-machine-spikes/mq2/) | Driver for the MQ-2 over any ADC: resistance ratio Rs/R0, calibration in clean air, warm-up time. No ppm, on purpose. No safety device. |

**What it surfaces:**

1. **The I²C contract does not care who makes the clock.** `SHT3x.Sensor` takes `Generic_I2C_Master`, which `Machine.Blocking.I2C` and `Bitbang_I2C` both offer. It did need one thing nobody had written down: `Write_Read` without a command, that is, only the read. Both existing I²C paths could do it already; it is now part of the contract's comment and tested.
2. **"Nobody there" and "not ready yet" look the same on the bus.** An SHT30 without a result refuses its address. Only the driver can tell the two apart, because it knows that the same sensor has just accepted a command.
3. **An ADC is a procedure, not a function.** A conversion has to be started, which writes registers, and it can fail. In SPARK, a function with such effects does not match an ordinary formal function. More on a possible `Machine.ADC` in [TODO.md #20](TODO.md).
4. **Pins that are numbered, but not all of them usable**, are the third case for §6.8, and take the enumeration.
5. **The one undocumented peripheral takes more explanation than code.** Espressif does not publish the ADC's registers. What is used here comes from an old example of theirs and from reverse engineering by others, and is marked as such.
6. **The proof ends where the compiler begins.** The first image would have crashed in `ADC.Enable`: GNAT-LLVM calls a wrong address when a subprogram with an address clause, here a function in the chip's ROM, is called from another unit. Host build, tests and proof were all clean. The declaration now stands in the body of the package that uses it ([TODO.md #17](TODO.md)).

**The image.** 19 KB of code; 5 KB of data memory out of 80, of which 4 KB are the stack, and the program can use at most 0.6 KB of that. In the disassembly, every access to a register is one of 32 bits, as the chip demands, and no register is set by both the runtime and the HAL. Both assume the same clocks: processor 160 MHz, bus 80 MHz, so the serial port divides by 694 and FRC2 counts at 5 MHz. The code runs from flash, where a miss in the cache takes a few microseconds. Nothing here has an upper limit that this could break: all delays are minimum times taken from FRC2, the SHT30 accepts a clock of any slowness, and it makes no difference to the serial port's FIFO when a byte arrives. An interpreter for the processor, written for this check and not part of the repository, ran both images with models of the serial port, timer, pins and SHT30: with the sensor at either address, without one, with each bus line held low, and with a converter that never finishes. The test image always came to its verdict. On the chip it did too, with the sensor and without one; the other cases have not been tried there.

**Tests.** `host_test` contains an SHT30 that sees nothing but the edges of two wires, with twelve ways to misbehave: refused bytes, wrong checksums, a clock held for too long or for ever, a line held low at the start. After each, the check is also whether the bus is free. The MQ-2 is simulated as a circuit, in floating point, and warms up for 24 simulated hours, which is a hundred turns of the clock. Eighteen faults planted by hand (no STOP after an error, no pause between commands, a forgotten divider and so on) all make a check fail; two of them passed at first, and led to two more checks. Two signals on one pin, and a pin of the flash, are rejected by the compiler. From the main program to the registers everything is in SPARK, without an open check (339; 351 in test mode). The crash report of the board crate is not proved. What this cannot show, whether the registers and the sensors are what we think they are, the board has answered as far as the program uses them: the SHT30 delivers with and without clock stretching, its humidity follows a breath, the undocumented ADC converts, and ten rounds take 22.69 s where 22.7 s were predicted. **Still open:** whether the ADC is proportional, whether the MQ-2 reacts to gas, how far it warms the SHT30, and how the signals on the bus look.

### Appendix G — Spike 7: an ESP8266 devkit as AVR programmer

The receiver of spike 5 needs a programmer that works with 3.3 V. An ESP8266 devkit has that voltage, a USB socket and enough pins. This spike makes it one: it speaks STK500 version 1 to the computer and the serial programming interface of the ATmega328P on the other side. What it asks: can a program that can do damage be written so that the compiler and the prover exclude the damage?

**Status: proved, and tested against simulated chips. On hardware, it has identified, read, erased and written an RX-F801.** Wiring, use and first run: the [spike's README](ada-machine-spikes/spike7_avr_isp/README.md).

**Stack.** `spike7_avr_isp` → `avr_isp`, `esp8266_hal` → `machine`, and `machine_blocking`. The image comes from `spike7_avr_isp_board` (`make cross-esp8266-spike7`).

| Unit | What it is |
|---|---|
| [`avr_isp`](ada-machine-spikes/avr_isp/) | Portable. `AVR_ISP`: the instructions as a type, and their four bytes. `AVR_ISP.Target`: a chip in programming mode, over `Generic_SPI_Master` and `Generic_Delays`. `AVR_ISP.STK500`: the protocol, over `UART.Generic_Port` and `Generic_Clock`. |
| `Machine.Blocking.Bitbang_SPI` | Can now wait for half a clock period (`Half_Clock`). Without it, spike 5's program stays the same, byte for byte. |
| [`esp8266_support`](ada-machine-spikes/esp8266_support/) | What both board crates for the ESP8266 share: the runtime's fetch script and the crash report, which now calls the board's `Crash_Hook` first. |
| [`tools/avr_isp.py`](ada-machine-spikes/tools/avr_isp.py) | The computer's side: `identify`, `read`, `write`, `check`. |

**The rules, and who keeps them:**

| Rule | Kept by |
|---|---|
| Fuses, lock bits and EEPROM are never written | Proved. `AVR_ISP.Instruction` has no such operation, and the postcondition of `To_Wire` says that none of its results is one. That property is written down separately from the table, and wider: every instruction that starts with `AC` and is not one of the two harmless ones. |
| `UNIVERSAL` only reads | Proved. `Parse` returns a `Read_Instruction`, a subtype with only the reading operations, and only if all 32 bits agree. |
| Erase and write only an ATmega328P or ATmega328, write only after an erase in the same session | Proved. The state is a record with a predicate: `Blank` with another chip is not a value of the type. One procedure sends all instructions, and its precondition asks for the state that each of them needs. |
| No page twice | Tested. |
| RESET is never driven high | By construction: the pin is open drain from the start and is never configured otherwise. Checked in the image too, see below. |
| All lines let go after an error, a time-out, a crash | Tested; for `Close` after an error, `Now = Closed` is proved. That a session does not outlast 5 seconds of silence is tested. |

The proof is about the bytes that the program hands to the SPI master. Whether the chip receives the same bytes is a matter of wires. If it loses count of the bits, data can look like instructions. So the driver compares: an AVR sends back the first byte of each instruction. The data sheet promises that only for the first instruction. The driver therefore finds out whether the chip does it always, and if so, stops at the first difference. In the simulation, no extra clock edge at any point of a session led to a wrong write.

**What it surfaces:**

1. **A state machine as a type with a predicate** is shorter than its contracts would be, and the prover uses it at every call without further help. Preconditions remain for the one procedure where all paths meet.
2. **"Input" can be a dangerous word.** `ESP8266.GPIO.Configure` turns an open-drain pin into an input by switching off open drain first and the output afterwards. For a moment the pin is an ordinary output, and high. Here that would be RESET. The board package avoids it by leaving the pin open drain; the HAL should do it the other way round ([TODO.md #21](TODO.md)).
3. **An empty page 0 does not stop an AVR.** Empty flash reads as `FFFF`, an instruction that does nothing of consequence, so the processor runs into the next page that has been written. The Uno's boot loader can be used with a jump to itself in page 0, replaced at the end. By ISP that is impossible, since writing can only clear bits. The tool erases the chip again if a transfer fails.
4. **An erase needs a restart.** Lock bits keep their effect until RESET. The driver restarts the chip and looks at them before it allows a write.

**The image.** 16 KB of code; 6.6 KB of data memory out of 80, of which 4 KB are the stack, and at most 0.8 KB of that can be in use. Every access to a register has 32 bits. The interpreter from spike 6, extended by a second model of an ATmega328P that was written separately, ran the image: enter, read, refuse, erase, write a page, read it back, leave; the lines free afterwards, also after a planted exception and a planted fault. RESET was never driven high. A level of SCK lasts at least 8.8 µs (5 are asked for). Entering takes 31 ms, or 0.27 s if nobody answers; a page takes 93 ms to write and 80 to read, so the whole flash is read in 20 seconds. The interpreter counts one cycle per instruction, so the board will be a little slower.

**Tests.** `host_test` contains an ATmega328P that sees only the edges of its four wires, with its own table of instructions and times: it loses edges that are too fast for its clock, ignores what comes too early or while it is busy, and counts whatever a programmer must not do. It has been taken away, and given an extra clock edge, after every single instruction of a session. Every possible first half of a `UNIVERSAL` command (65 536) and 20 000 random commands led to no forbidden instruction. `tools/test_avr_isp.py` runs the tool against the same firmware through a pseudo-terminal, with the boot loader's garbage at the start, a restart of the programmer in the middle, Ctrl-C, a lost chip, a bad memory cell, and another programmer in place of ours. Of 51 faults planted by hand in driver, protocol, SPI and tool, each now makes a check fail; seven passed at first, and led to more checks. Eleven more, against the rules in the table, were given to GNATprove alone, which reported every one. simavr cannot be a second opinion: it runs programs for the AVR, but has no serial programming interface. From the main program to the registers everything is in SPARK, without an open check (about 335; the number varies a little from run to run).
