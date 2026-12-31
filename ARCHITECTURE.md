# Ada Machine — Architecture

Part of the [Ada Machine concept document](README.md), Draft 0.5. Section numbers are shared by all parts; the [section map](README.md#documents) says where each one is.

This part says *what* the design is: the layers, the contract, the error model, the execution adapters, register bindings, runtimes, drivers, the beginner layer, the board description, cross-cutting concerns, typed I/O and the crate map. It is the text the Ada Machine Reference Manual (AMRM, §19 roadmap item 7) will be written from; until then nothing here is normative. The reasons behind it are in [RATIONALE.md](RATIONALE.md).

## 4. Architecture overview

An arrow **A → B** reads *A depends on B* — solid for an [Alire](GLOSSARY.md#g-alire) crate dependency; the two dashed edges are deliberately *not* crate dependencies (the L0 seam, §10.1, and the `boardgen` tool, §13):

```mermaid
flowchart TD
    L5["L5 · maker_board"]
    L4["L4 · device drivers (bme280 …)"]
    MT["L3 · machine_tasking"]
    MA["L3 · machine_async"]
    MB["L3 · machine_blocking"]
    HAL["L2 · &lt;mcu&gt;_hal"]
    PAC["L1 · &lt;mcu&gt;_pac"]
    SPEC["machine (spec crate)"]
    RT["L0 · runtime (light_* / avrada_rts)"]
    BG["L6 · boardgen (tool)"]

    HAL --> SPEC
    HAL --> PAC
    MB --> SPEC
    MA --> SPEC
    MT --> SPEC
    MT --> MA
    MT --> MB
    L4 --> SPEC
    L5 --> MB
    L5 --> HAL

    HAL -. "Ada.* / System.* only" .-> RT
    BG -. "generates wiring over" .-> HAL
```

The rules the graph encodes, enforced by crate manifests:

- `machine` depends on nothing. All specs `Pure` or `Preelaborate`.
- L2 depends on `machine` + its own L1 [PAC](GLOSSARY.md#g-pac). It must build against the **[light](GLOSSARY.md#g-light)** runtime — that is the floor.
- L3 adapters depend on `machine`, and may **compose other adapter crates**: `machine_blocking` and `machine_async` depend on `machine` alone, but `machine_tasking` wraps `Machine.Async.SPI` (§8.3) and so also depends on `machine_async` (and `machine_blocking`). Either way an adapter stays generic over L2 [signatures](GLOSSARY.md#g-signature). `machine_tasking` additionally requires a tasking runtime — expressed in its manifest so Alire resolution fails early on a light-runtime project; where no such runtime exists yet (the spike targets), the manifest states that explicitly rather than silently omitting it.
- L4 drivers depend on `machine` **only**. Never on a PAC, an MCU HAL, or an adapter. That is the whole point.
- L5 depends on one board's L2 + `machine_blocking`.
- L6 is a *tool*, not a library: its output depends on L2–L4; nothing depends on it.
- Nothing depends downward on L0 except through `Ada.*`/`System.*` semantics; L0 never depends on L1–L6 *as crates* — the timer/IRQ registers a runtime needs are duplicated-by-generation from the same source of truth as the PAC (see §10.1).

## 5. The layer model, refined from thread 4364

§1 lists the full stack; what refines [thread 4364](https://forum.ada-lang.io/t/towards-a-hal-for-multiple-runtimes/4364)'s original four layers is the execution axis (L2–L3), where blocking and interrupt behavior actually differ:

| Layer | Blocking? | Interrupts? |
|---|---|---|
| L2 — HW access | **never** | none installed; IRQ-status readable |
| L3a — Blocking | busy-wait/[WFI](GLOSSARY.md#g-wfi) | optional |
| L3b — Async buffered | never | yes (user-attached) |
| L3c — Tasking | suspends task | yes |

Two refinements relative to that original four-layer proposal:

1. **L2 is strictly non-blocking.** The original layer 2 ("HW access") already gestured at this (`Is_Transmit_Ready`/`Transmit_Frame`); Ada Machine makes it a hard rule: every L2 subprogram completes in statically bounded time with no waiting loops. This is what makes one L2 serve *all three* execution models above it, and what keeps it callable from interrupt handlers.
2. **Layers 3 and 4 of the original proposal are execution *adapters*, not separate HAL levels.** They contain no hardware knowledge; they are generic units instantiated with L2 subprograms. Whether they compile is determined by the runtime profile, answering the original question "how to ensure higher layers compile only if the runtime supports them": `machine_tasking` references `Ada.Synchronous_Task_Control` and protected types — on a [light](GLOSSARY.md#g-light) runtime the dependency is simply not resolvable/compilable, and the Alire manifest states it up front.

## 6. The contract: package-spec convention (L2)

### 6.1 Convention rules

Every conforming `<mcu>_hal` crate provides a root package named after the crate (e.g. `RP2040`, `ATmega328P`) containing child packages with **standardized names, standardized subprogram profiles, and MCU-specific types**:

- `<Root>.GPIO` — pin configuration and digital I/O
- `<Root>.UART0`, `.UART1`, … — one package per on-chip instance
- `<Root>.SPI0`, `.I2C0`, `.ADC`, `.PWM0`, … — likewise
- `<Root>.Clock` — monotonic time
- `<Root>.HAL_Info` — static constants describing what is implemented

Fixed *names and profiles*, MCU-specific *types*: `Pin_Id` is `range 0 .. 29` on RP2040, whose datasheet numbers its pins, and the enumeration `(PB0, …, PD7)` on ATmega and STM32, whose datasheets name them by port and bit — portable code never assumes either, it instantiates generics with what the MCU offers. A pin is always *one* value: never a port and a bit side by side, and never a bit whose port is only implied. Every operation of `GPIO` accepts every `Pin_Id`. A peripheral that the chip connects to certain pins only takes them as generic parameters and rejects the others with `pragma Compile_Time_Error` (`RP2040.I2C0.Generic_Pins`, §6.2); a subtype is not enough, because a build with checks suppressed accepts any pin without a word. Why an enumeration: [RATIONALE.md §6.8](RATIONALE.md#68-pin-identity-one-enumeration-per-mcu), D23. Instance packages (`UART0`, `UART1`) rather than objects sidestep the "which abstraction for multiplicity" problem entirely: multiplicity is naming, dispatch is `with`-ing.

**Instance-numbering rule:** an instance package is named after the MCU's own datasheet designation, not after some crate-wide renumbering. Where the silicon has a single, unnumbered instance of a peripheral, the package is bare (`ATmega328P.SPI` — the datasheet just says "SPI"). Where the silicon numbers its instances, the package carries that number, gaps and all (`RP2040.I2C0`/`.I2C1`; `ESP32C3.SPI2`, because SPI0/SPI1 are reserved for the chip's internal flash controller and the datasheet's user-facing instance really is called SPI2). So `ATmega328P.SPI` next to `RP2040.I2C0` is not an inconsistency to fix — it's each MCU's own naming, carried through unchanged (the TinyGo/modm convention). Portable app code should expect the instance suffix (or its absence) to match the datasheet for whichever MCU it targets, not a normalized scheme.

**Multi-interface peripherals.** Some instances can run several *interfaces* on the same silicon — a USART as plain UART, modem-line UART, IrDA or SPI master (AVR MSPIM), an SSP as Motorola SPI, TI SSP or Microwire. The instance package then becomes a *parent* holding what is shared (`Is_Idle`, `Disable`), with one **child package per interface that has its own data phase** — `ATmega328P.USART0.UART`, `ATmega328P.USART0.MSPIM` — each with `Enable (Config)` and `Is_Active`. L2 keeps no mode state of its own: the mode-select bits in the hardware are the state, and `Is_Active` is a volatile read of them. For proof, the parent adds a *ghost* `Active` (which interface is enabled), erased from the binary. A volatile read may not appear in a SPARK contract, so the Tier A preconditions (§8.6) are stated over the ghost. Which variants deserve a child package, a companion signature or only a `Config` field is decided by the rule in §6.3; switching between them is §8.6.

Beyond the convention packages, `<mcu>_hal` exposes its **native surface**: everything the silicon can do (DMA channels, PIO, timers, clock trees), written to the same [SPARK](GLOSSARY.md#g-spark) policy. This native surface is where the "replace the vendor library" goal (§2) lives; the convention packages are its portable subset.

Conformance is checked two ways:

- **At the use site** — a driver instantiation simply fails to compile against a non-conforming HAL. This is the everyday check and it is sufficient (a compile error naming the missing subprogram is a *good* error message).
- **Mechanically, in CI of the HAL crate** — each `<mcu>_hal` includes a non-shipped `conformance.ads` that instantiates every [signature package](GLOSSARY.md#g-signature) from `machine` (§6.3) against its own packages. If it compiles, the crate conforms. This answers the "nothing machine-checks convention D" objection at zero cost to users.

### 6.2 Example L2 spec (UART, shown for RP2040)

```ada
--  rp2040_hal:  rp2040-uart0.ads
package RP2040.UART0
  with Preelaborate, SPARK_Mode
is
   type Frame is mod 2**8;                     --  9-bit MCUs use mod 2**9

   --  Configuration: deliberately MCU-specific, NOT part of the
   --  portable contract beyond the required Enable with defaults.
   type Config is record
      Baud_Hz : Machine.Hertz range 1 .. 3_000_000 := 115_200;
      Bits    : Positive range 5 .. 8 := 8;
      Parity  : Parity_Kind := None;
      --  … RP2040-specific fields (FIFO thresholds)
   end record;

   --  Enable is in a generic, because the chip can connect UART0 to some
   --  pins only. Where the pins are fixed (ATmega328P), it is not.
   generic
      TX_Pin : Pin_Id;
      RX_Pin : Pin_Id;
   package Generic_Pins is
      pragma Compile_Time_Error
        (TX_Pin not in 0 | 12 | 16 | 28, "UART0 TX is not available on this pin");
      --  … RX_Pin likewise
      procedure Enable (Cfg : Config := (others => <>));
   end Generic_Pins;
   procedure Disable;

   --  Portable data phase: never blocks, bounded time, IRQ-safe.
   function  Is_Tx_Ready return Boolean with Inline_Always;
   procedure Put_Frame (Data : Frame)
     with Inline_Always, Pre => Is_Tx_Ready;   --  proof obligation, no check
   function  Is_Rx_Ready return Boolean with Inline_Always;
   procedure Get_Frame (Data : out Frame; Status : in out Machine.UART.Line_Status)
     with Inline_Always;   --  chained (§7.1): no-op if Status /= Ok on entry
                           --  Status: Ok | Framing | Parity | Overrun

   --  Event plumbing for L3b — reads/clears flags, installs nothing:
   procedure Enable_Event  (E : Machine.UART.Event);    --  Tx_Ready | Rx_Ready | Error
   procedure Disable_Event (E : Machine.UART.Event);
   function  Pending_Event return Machine.UART.Event_Set with Inline_Always;
   procedure Clear_Event   (E : Machine.UART.Event);
end RP2040.UART0;
```

The preconditions are [SPARK](GLOSSARY.md#g-spark)/proof artifacts and documentation; with checks suppressed (the norm on light runtimes with [`No_Exception_Propagation`](GLOSSARY.md#g-nep)) they cost nothing. Misuse without proof is a hardware-defined no-op or overwrite — exactly the semantics the register itself has.

### 6.3 Signature packages (the machine-checkable contract)

The `machine` spec crate defines, per peripheral class, a generic *[signature package](GLOSSARY.md#g-signature)* — the Ada equivalent of a Rust [trait declaration](GLOSSARY.md#g-eh):

```ada
--  machine:  machine-uart-generic_port.ads — generic child of Machine.UART,
--  which declares the class types (Line_Status, Event, Event_Set)
generic
   type Frame is mod <>;                  --  UART word; mod 2**5 .. 2**9
   with function  Is_Tx_Ready return Boolean;
                                          --  True when Put_Frame may be called
   with procedure Put_Frame (Data : Frame);
                                          --  enqueue one frame; never blocks
   with function  Is_Rx_Ready return Boolean;
                                          --  True when a frame is available
   with procedure Get_Frame (Data : out Frame; Status : in out Line_Status);
                                          --  dequeue one frame; chained (§7.1)
package Machine.UART.Generic_Port is end;
```

```ada
--  machine:  machine-gpio.ads — class vocabulary (the pin-level type);
--  machine-gpio-generic_digital_out.ads — generic child of Machine.GPIO,
--  Level directly visible from the parent
package Machine.GPIO is
   type Level is (Low, High);
end Machine.GPIO;

generic
   with procedure Set (To : Level);       --  drive the pin level; never blocks
package Machine.GPIO.Generic_Digital_Out is end;
```

Portable code (L3 adapters, L4 drivers) is generic over these:

```ada
--  a portable driver crate
generic
   with package UART is new Machine.UART.Generic_Port (<>);
                                    --  the wired serial port
   with package Time is new Machine.Generic_Clock (<>);
                                    --  monotonic time for inter-frame gaps
package Modbus_RTU is …
```

Wiring on any target is mechanical and reads like a board schematic:

```ada
package My_UART is new Machine.UART.Generic_Port
  (Frame => RP2040.UART0.Frame,
   Is_Tx_Ready => RP2040.UART0.Is_Tx_Ready,
   Put_Frame   => RP2040.UART0.Put_Frame, …);
package Bus is new Modbus_RTU (UART => My_UART, Time => My_Clock);
```

Design rules for signatures, learned from [embedded-hal 1.0](GLOSSARY.md#g-eh) and SweetAda's objection in [thread 4364](https://forum.ada-lang.io/t/towards-a-hal-for-multiple-runtimes/4364):

- **Per-class child packages, RM-style.** The `machine` root holds only shared vocabulary (`Byte`, `Byte_Array`, and the durations and rates `Milliseconds`, `Microseconds`, `Hertz`); each peripheral class is a child package (`Machine.I2C`, `Machine.UART`, `Machine.GPIO`, …) holding the class types with its signatures as generic children (`Machine.I2C.Generic_Master`, `Machine.GPIO.Generic_Digital_Out`/`Generic_Digital_In` sharing `Machine.GPIO.Level`) — namespacing by structure instead of `I2C_*` name prefixes, one child per future AMRM clause (§19 roadmap). Standalone signatures without companion types (`Machine.Generic_Clock`) remain direct children. Status types carry *domain* names, not a generic suffix: `Bus_Status` for shared buses (I2C, SPI), `Line_Status` for UART (after the 16550's Line Status Register), `Transaction_Status` for the bounded transaction outcome (bus kinds + `Timed_Out`). Execution models form the second axis of the grid: `Machine.<Exec>` roots (`Machine.Blocking`, `Machine.Async`, `Machine.Tasking`) are declared by the spec crate and host the *contracts* that name an execution model (`Machine.Blocking.Generic_I2C_Master`, `Generic_Delays` — delaying is inherently blocking), while the adapter crates contribute the *implementation* children (`Machine.Blocking.I2C` implements `Machine.Blocking.Generic_I2C_Master` over `Machine.I2C.Generic_Master`). Rule of thumb: class packages hold hardware vocabulary and data-phase signatures; exec packages hold execution-semantics signatures and their default implementations (cross-crate children of one root are established practice — the GNATCOLL family).
- **Narrow formals.** A signature captures the *data phase* only. Configuration, clocks, pin muxing stay out — they are done natively via L2 before instantiation. This is what defuses the Z8530 argument: weird devices get weird L2 packages; the signature only ever demands what a portable driver can genuinely use.
- **Interface variants: data-phase shape decides.** When one peripheral supports several interfaces, the question for each is whether the *data phase* a driver sees differs (§8.6): same shape, different wire framing → a `Config` field (`CPOL`/`CPHA`, TI SSP frame format, IrDA modulation, hardware RTS/CTS flow control); same shape plus extra capability → a **companion signature** composed with the base one from the same L2 package (`Machine.UART.Generic_Modem_Lines` next to `Generic_Port`: polled `Set_RTS`/`Set_DTR`, `Get_CTS`/`Get_DSR`/`Get_DCD`/`Get_RI`; changes reported through the existing UART `Event_Set`, RI being trailing-edge only as on the 16550); different shape → its own signature and L2 child package (Microwire, command-oriented QSPI flash access, USART-as-SPI, LIN, smartcard). Raw multi-line data transfer (dual/quad) is a candidate `Config` field, as in Zephyr; command/address/dummy-phase flash access is deferred below.
- **Standardize proven classes only.** v1 signatures: `Digital_Out`, `Digital_In`, `UART`, `SPI_Master`, `I2C_Master`, `I2C_Target`, `RNG`, `Clock`, `Delays`. Explicitly *deferred*: ADC, PWM, timers-as-counters, watchdog, DAC — L2 convention names exist for them (portable *applications* can use `MCU.ADC`), but no signature/driver contract until designs are proven. [embedded-hal shipped 1.0 by deleting exactly these](https://blog.rust-embedded.org/embedded-hal-v1/). `I2C_Target` (target/slave-mode data phase — `Machine.I2C.Generic_Target`, the mirror image of `I2C_Master`: event-driven around address-match/direction/STOP rather than caller-initiated FIFO push/pop, since a target never decides when a transaction starts) and `RNG` (`Machine.RNG.Generic_Source`, one native word per call) were introduced to close spike 4's gap (Appendix D) and were held to the same bar `I2C_Master` cleared — two structurally different hardware instances instantiating the signature unchanged. `I2C_Target`: STM32G474's flag block (ADDR/DIR/RXNE/TXIS/STOPF) and AVR TWI's single-flag-plus-status-code machine (`ATmega328P.I2C_Target`, TODO.md #11). `RNG`: STM32G474's RNG (enable, data-ready and seed/clock health flags) and the ESP32-C3's bare data register with none of those (`ESP32C3.RNG`). Both promoted, with the evidence level stated plainly: the second instances are compiled, flow/proof-checked and conformance-instantiated, not run on silicon or against a hardware model, and the AVR TWI mapping needed contractual clarifications (below), not a signature change. The clarifications now in the signatures' comments: `Ack_Address` may hold the clock stretch for a read phase until the first `Push` when the hardware needs the byte loaded first (TWI; the cost is one bit of L2 state, where STM32 is stateless); `Is_Stop` also covers the master's NACK ending a read phase on hardware that reports it that way; and `RNG`'s `Ok` means "a word was delivered and no fault was reported", never "true random" — a source with no health interface can't report faults, and enabling its entropy source is native configuration (D8). The register-file responder built on `I2C_Target` (`Time_RNG_Target`) stays spike-local until a second target-mode application exists.
- **Non-volatile memory: one signature per way of writing.** `Machine.NVM.Generic_Byte_Memory` (`Address`, `Is_Ready`, `Read`, `Start_Write`) describes a memory whose bytes can be written one by one; `ATmega328P.EEPROM` conforms to it. It never waits (D2): writing a byte takes milliseconds, and `Is_Ready` tells when it is over. It says what a loss of power does, since every user of such a memory has to know: the byte being written can have any value, the others stay. Flash that is erased by sectors (RP2040, STM32G4, the SPI flash of an ESP) does not conform and will get a sibling when it has a user, see [Rationale §6.11](RATIONALE.md#611-storing-a-record-so-that-it-survives-a-loss-of-power). The bar of two different instances is not met yet: there is one.
- **Code-bloat discipline** (jere's pattern, [thread 4364](https://forum.ada-lang.io/t/towards-a-hal-for-multiple-runtimes/4364)): driver crates put shared logic in a non-generic backend package (byte-level protocol state machines, buffers) and keep the [generic](GLOSSARY.md#g-generic) layer thin. The style guide in the `machine` docs makes this normative for drivers expecting multiple instantiations per program.

### 6.4 GPIO

Two levels, both in L2:

```ada
package RP2040.GPIO with Preelaborate, SPARK_Mode is
   type Pin_Id is range 0 .. 29;
   type Direction is (Input, Output);
   type Pull is (Floating, Pull_Up, Pull_Down);
   procedure Configure (Pin : Pin_Id; Dir : Direction; P : Pull := Floating);
   procedure Set_High (Pin : Pin_Id) with Inline_Always;
   procedure Set_Low  (Pin : Pin_Id) with Inline_Always;
   procedure Toggle   (Pin : Pin_Id) with Inline_Always;
   function  Is_High  (Pin : Pin_Id) return Boolean with Inline_Always;
end RP2040.GPIO;
```

For drivers, a pin is delivered as one or two formal procedures (`Set`, or `Set`+`Get`), typically instantiation-wrapped:

```ada
procedure CS_Set (To : Machine.GPIO.Level) is
begin
   if To = Machine.GPIO.High then RP2040.GPIO.Set_High (5); else RP2040.GPIO.Set_Low (5); end if;
end CS_Set;
```

With `Inline_Always` this folds to a single store. No `GPIO_Point` objects, no port-vs-point mutation puzzle ([ADL issue #25](https://github.com/AdaCore/Ada_Drivers_Library/issues/25)) — the pin identity is bound at instantiation.

### 6.5 Time

The runtime owns the timekeeping interrupt (Grosser: ["just put it in the runtime"](https://forum.ada-lang.io/t/towards-a-hal-for-multiple-runtimes/4364) — delay statements and scheduling break otherwise). L2 exposes reading time, never owning it:

```ada
package RP2040.Clock with Preelaborate, SPARK_Mode is
   type Ticks is mod 2**64;                    --  ≥ 2**32 required; AVR uses 2**32
   Ticks_Per_Second : constant := 1_000_000;
   function Now return Ticks with Inline_Always;
end RP2040.Clock;
```

The rate goes to `Machine.Generic_Clock`'s `Ticks_Per_Second : Hertz`, and the delays take `Microseconds` and `Milliseconds`. All three are types of the root `Machine`, `range … 2**31 - 1`, so they mean the same on AVR as on a 32-bit MCU (§6.6).

On tasking runtimes the body reads the same hardware as `Ada.Real_Time.Clock` (or delegates to it). `Machine.Blocking.Generic_Delays` (`Delay_Us`, `Delay_Ms`) is implemented by `machine_blocking` (busy-wait over `Clock`) or `machine_tasking` (`delay until`), so a driver needing pauses works identically on ATtiny and PolarFire.

### 6.6 SPARK policy (mandatory)

[SPARK](GLOSSARY.md#g-spark) compatibility is a conformance requirement, not a bonus:

- **`machine` (spec crate):** 100 % SPARK. Signature packages, error kinds and types contain nothing [GNATprove](GLOSSARY.md#g-gnatprove) rejects — no access types at all.
- **`<mcu>_pac` (L1):** specs `SPARK_Mode On`, registers annotated with precise volatility aspects (`Async_Readers`/`Async_Writers`/`Effective_Reads`/`Effective_Writes`) so user code over them is provable; blanket `Volatile` is a conformance defect. Registers are `Import`: the hardware provides them, with a value, before the program starts.
- **`<mcu>_hal` (L2):** specs `SPARK_Mode On` always; bodies SPARK wherever feasible (register access is exactly what SPARK handles well). `SPARK_Mode => Off` is for the single subprogram that cannot be SPARK, such as one with inline assembler, kept as small as possible and with the reason next to it; never for a whole package body because one subprogram needs it. This applies to the native full-feature surface too — it is the substance of the "SPARK-proven vendor-lib replacement" goal (§2).
- **`machine_blocking`, `machine_async` (L3):** SPARK specs; completion plumbing in `machine_async` uses statically allocated, access-free mechanisms (generic formal completion procedures rather than access-to-subprogram) precisely so client code stays in SPARK.
- **`machine_tasking` (L3):** SPARK specs targeting the [Ravenscar](GLOSSARY.md#g-ravenscar)/[Jorvik](GLOSSARY.md#g-jorvik) SPARK subset (protected objects and suspension objects are SPARK-supported).
- **drivers (L4):** must have SPARK specs to carry the `machine-` tag; full proof of bodies is encouraged and advertised in the crate description (a provable BME280 driver is an ecosystem selling point).
- **`machine_classes`** is the single designated non-SPARK crate (`SPARK_Mode Off`), and the only place `'Class` and access types may appear. Depending on it moves that unit — and only that unit — outside the proof boundary.
- **applications:** SPARK as well, wiring and main program included. A generic is only analysed through its instances, so an application is where the drivers, the adapters and the HAL are proved *together*, for the pins and rates it really uses. A program built with checks suppressed (`-gnatp`, needed on AVR) relies on this proof: nothing else would notice a range violation.
- **CI:** conformance units (§6.1) run `gnatprove --mode=flow` in addition to compilation; proof-level checks are per-crate policy.
- **Integer widths:** portable code (`machine`, the adapters, drivers) declares **its own types** for what it computes: a range type from the quantity's own bounds, or a fixed-point type with an explicit `Small`. It does not use `Integer`, `Natural`, `Positive` or `Long_Integer` for such values, because their width depends on the target: Ada guarantees `Integer` only 16 bits, and on AVR that is all it has. Explicit-width types from `Interfaces` are fine for bit-level work. To catch what slips through, the host test crates are proved with a host description whose `Integer` has 16 bits (`tools/target/host_int16.atp`, passed only to GNATprove); a computation that needs a wider `Integer` then fails its proof on every host run, without an AVR build. Found this way: BME280's `Integer (P_Pa)` (up to 110 000 Pa) wrapped on AVR. The contract follows the same rule: timeouts are `Machine.Milliseconds`, delays `Microseconds`/`Milliseconds`, clock and bus rates `Machine.Hertz`; where `Natural` stood there, AVR could wait at most 32.7 s (or 32 ms in `Delay_Us`) and no clock could run faster than 32 767 Hz. `Machine.Tasking.Spans` turns them into `Time_Span` without `Ada.Real_Time.Milliseconds`, whose parameter is an `Integer`.

This is the direct answer to [ADL #401](https://github.com/AdaCore/Ada_Drivers_Library/issues/401): the reason the current [`hal` crate](GLOSSARY.md#g-halcrate) cannot be proved (`access all …'Class`) is structurally impossible here, because the contract layer has no access types by construction.

> **§6.7** (package-hierarchy ordering: exec-first vs. peripheral-first) is in the Rationale: [RATIONALE.md §6.7](RATIONALE.md#67-package-hierarchy-ordering-exec-first-vs-peripheral-first).
>
> **§6.8** (pin identity: one enumeration per MCU) is there too: [RATIONALE.md §6.8](RATIONALE.md#68-pin-identity-one-enumeration-per-mcu).

## 7. Error model

Adopted from [embedded-hal 1.0's `ErrorKind`](https://blog.rust-embedded.org/embedded-hal-v1/), adapted to Ada:

1. **No exceptions in L1–L4.** The floor runtime is [`No_Exception_Propagation`](GLOSSARY.md#g-nep). All fallible operations report via [*chained*](GLOSSARY.md#g-chained) `in out Status` parameters (§7.1).
2. **Per-class error enumerations in per-class child packages** (`Machine.I2C`, `Machine.UART`, … — the class child holds the class vocabulary, its signatures live beneath it as generic children, mirroring how the Ada RM organizes its library), closed but with an `Other` value:
   in `Machine.I2C`: `type Bus_Status is (Ok, Nack_Address, Nack_Data, Arbitration_Lost, Bus_Error, Other_Error);`
   in `Machine.UART`: `type Line_Status is (Ok, Framing_Error, Parity_Error, Overrun, Other_Error);`
   Implementations may expose richer native diagnostics in L2 (extra functions), but the signature carries the portable kind — HALs stay precise, drivers stay portable.
3. **No `Timeout` status in L2** — L2 never waits, so it cannot time out. Timeouts are a property of adapters: `machine_blocking` operations take a `Deadline`/`Timeout_Ms` and add `Timed_Out` to their status type. (This fixes a muddle in [hal 1.x](GLOSSARY.md#g-halcrate), where `Err_Timeout` sat in the port interface.)
4. **Infallible operations are procedures without status** (GPIO set, clock read). Arduino's lesson inverted: where failure is real (buses), it is impossible to ignore accidentally — the chained convention forces every transaction to end at a `Status` value, and [SPARK](GLOSSARY.md#g-spark) flow analysis enforces its initialization.

### 7.1 Chained status — fail all-or-nothing

Every fallible operation takes its status as the **last parameter, mode `in out`**, with sticky-error semantics: if `Status /= Ok` on entry, the operation returns immediately without touching hardware. A multi-step transfer then reads as straight-line code with a single handling point — no `if Status /= Ok then return; end if;` boilerplate between calls:

```ada
--  inside a BME280 driver (L4), over an I2C signature:
procedure Start_Conversion (Status : in out Machine.I2C.Transaction_Status) is
begin
   Write_Reg (Ctrl_Hum,  Osrs_H_X1,  Status);
   Write_Reg (Ctrl_Meas, Osrs_X2 or Mode_Forced, Status);
   Read_Reg  (Status_Reg, S, Status);
end Start_Conversion;

--  application:
Status := Ok;                       --  explicit transaction start
Sensor.Start_Conversion (Status);
Delays.Delay_Ms (10);
Sensor.Read_Measurement (M, Status);
case Status is                      --  handled exactly once
   when Ok           => Report (M);
   when Nack_Address => …           --  device missing: first failing step is
   when others       => …           --  irrelevant, the transaction failed
end case;
```

This is the moral equivalent of Rust's `?` operator without needing syntax, and a proven pattern elsewhere: Go's `errWriter` ([Rob Pike, "Errors are values"](https://go.dev/blog/errors-are-values)) and C stdio's sticky `ferror` state. The convention applies **uniformly at L2, L3 and L4** — uniformity is worth more than the one compare-and-branch it costs per call (2 instructions on AVR, predictable, and proportionally irrelevant even in an ISR pump).

Rules:

1. **Skip semantics:** on entry with `Status /= Ok`, return immediately; hardware untouched; all `out` data parameters set to defined null values (zeros / `'First`) so [SPARK](GLOSSARY.md#g-spark) initialization obligations hold and no garbage propagates.
2. **Fail clean:** on detecting an error, the implementation sets `Status` *and* terminates the hardware transaction in a defined state (e.g. generate I2C STOP after a NACK) before returning. Subsequent skipped calls therefore never see a half-open bus. A never-blocking push returns before its byte is on the bus, so an error can also come after the last push. A master signature therefore has a query for the end of the transaction and a last fallible step that reports such an error: `Can_Finish` and `Finish` of `Machine.I2C.Generic_Master`. A blocking adapter does not return before `Can_Finish` holds or the time is up.
3. **Explicit reset:** only the *owner* of the transaction assigns `Ok` — that assignment is the acknowledgment point and marks the transaction's lexical start. Drivers never reset a caller's status.
4. **Cross-class boundaries don't chain implicitly:** `Machine.I2C.Bus_Status` and `Machine.UART.Line_Status` are distinct types by design. An L4 driver exposes its *own* chained status enum and maps bus kinds into it at its boundary; the convention (last parameter, `in out`, skip-if-pending) is identical at every level.
5. **Async variant:** in `machine_async`, initiation calls (`Start_Write`, `Start_Read`) chain the same way — a pending error skips starting the transfer — and the completion procedure receives the final merged status.
6. **SPARK synergy:** `in out` requires a defined value on entry — flow analysis rejects transactions that forget `Status := Ok`; a status whose final value is never read is flagged as an ineffective computation. The pattern that is ergonomic is also the pattern that is provable.
7. **Abort/cleanup exception:** teardown operations — those invoked *to establish* the fail-clean state of rule 2 (e.g. `Cancel_Transfer` after a DMA timeout, a bus reset after a lockup) — are the single exception to skip-if-pending. They are called precisely *because* an error is already pending, so they must run regardless. They therefore do **not** take a chained `in out Status` (which would make them a no-op exactly when they are needed): they take no status, or — if they must report their own result — an `out`-only status, never `in out`. Their contract is best-effort and idempotent (safe to call whether or not a transfer is in flight), and the transaction owner keeps its own pending status unchanged across the call. Peripheral-interface teardown (`Disable`, §6.1/§8.6) is the same kind of operation.
8. **Bus claims are teardown pairs:** where a bus is shared (§8.5), `Acquire` is the *first* chained step of the transaction — a failed claim sets `Busy` (or `Timed_Out`) and everything after it is skipped — and `Release` follows rule 7: it takes no chained status and runs even with an error pending, so a failed transaction never leaves the bus claimed. Rule 3 extends naturally: the transaction owner is the claim holder.

Known cost, accepted: during debugging, skipped calls can surprise ("why did `Read_Reg` not execute?"). Mitigations: the transaction has exactly one status object to watch, statuses are plain values (breakpoint/trace-friendly, unlike unwinding), and rule 3 keeps transaction extent lexically visible.

> **§7.1** (the alternative considered, discriminated result records) is in the Rationale: [RATIONALE.md §7.1](RATIONALE.md#71-alternative-considered-discriminated-result-records-rust-style-result).

### 7.2 I2C addressing, fixed by construction

```ada
--  in package Machine.I2C:
type Address_7_Bit  is range 0 .. 16#7F#;       --  unshifted, as in datasheets
type Address_10_Bit is range 0 .. 16#3FF#;
```

Distinct types, explicitly documented as unshifted; conversion to wire format is the implementation's job. The 7-vs-8-bit ambiguity that bit rp2040_hal vs other implementations ([ADL #401](https://github.com/AdaCore/Ada_Drivers_Library/issues/401)) cannot recur.

## 8. Execution adapters (L3)

### 8.1 `machine_blocking` — blocking over polling

```ada
generic
   with package UART is new Machine.UART.Generic_Port (<>);
                                    --  the L2 port to wrap
   with package Time is new Machine.Generic_Clock (<>);
                                    --  time base for the timeouts
package Machine.Blocking.UART is
   procedure Put (Data    : Frame_Array;
                  Timeout : Milliseconds := 1000;   --  from the root Machine
                  Status  : in out Machine.UART.Transaction_Status);
end Machine.Blocking.UART;              --  chained (§7.1); line kinds + Timed_Out
```

Busy-waits (optionally [WFI](GLOSSARY.md#g-wfi)-sleeps where the MCU HAL provides a `Sleep_Hint` hook). Works on every runtime including AVR [ZFP](GLOSSARY.md#g-zfp). This is what L5 and most simple applications use.

**Records that survive a loss of power.** `Machine.Blocking.Record_Store` keeps one record of the application over `Machine.NVM.Generic_Byte_Memory`: `Load` and `Save`, with the conversion from and to bytes supplied by the application. It is an adapter like the others here: it waits, and adds what the hardware does not have, a checksum and two places written in turn. A program that must not wait for the milliseconds that each byte takes calls `Begin_Save` and then `Step`, which writes one byte and never waits.

### 8.2 `machine_async` — interrupt/DMA-driven, completion-signaled

The [A0B](GLOSSARY.md#g-a0b) insight, ported: operations *start* a transfer and signal completion; the same async core serves non-tasking targets (main loop polls or sleeps via `Await`, which does [WFI](GLOSSARY.md#g-wfi) without tasking) and tasking targets (`Await` uses a suspension object). Unlike A0B, completion is delivered through a **generic formal procedure** (bound at instantiation), not an access-to-subprogram callback record — keeping the adapter access-free and [SPARK](GLOSSARY.md#g-spark)-compatible (§6.6). Rules:

- All state is caller-provided and static — no heap, `No_Implicit_Heap_Allocations` holds; no access types.
- **The adapter never installs interrupt handlers.** It exports `procedure On_Interrupt` (data-phase pump over L2's `Pending_Event`/`Clear_Event`); *the application* attaches it — via `Attach_Handler`, a vector-table symbol, or an RTOS ISR shim. Both attachment styles have valid uses, "so this is not something a driver author should decide" ([Grosser](https://forum.ada-lang.io/t/towards-a-hal-for-multiple-runtimes/4364)). [BSPs](GLOSSARY.md#g-bsp) or the board description (§13) may pre-wire it for convenience.
- [DMA](GLOSSARY.md#g-dma) use is an implementation detail inside `<mcu>_hal`-provided async extensions; the portable async signature stays transfer-oriented (`Start_Write`, `Start_Read`, completion with count + status).
- On AVR, `machine_async` is available but expected to be used sparingly (completion state costs RAM); nothing forbids it.

### 8.3 `machine_tasking` — Ravenscar/Jorvik integration

Protected objects wrapping the event plumbing: interrupt handlers as protected procedures, entries for completion, `delay until` for timeouts. Requires light-tasking or embedded runtime; the manifest says so. Deliberately thin — applications with tasking may equally use `machine_async` + suspension objects.

### 8.5 Bus claims: exclusive tenure across several drivers

§7.1's *transaction* is an error scope — it makes a multi-step transfer fail all-or-nothing but does not stop another driver on the same bus from interleaving its own transfers. Drivers that perform a multi-transfer sequence which must not be interrupted by another driver (an I²C register-pointer write followed by a read, a burst split over several calls) need **exclusive tenure** of the bus. This section calls that a **[bus claim](GLOSSARY.md#g-busclaim)**, to keep it apart from the §7.1 transaction and from `Transaction_Status`. I²C is the common case — many devices on two wires is the standard topology — but SPI buses with several chip-selects are equally eligible.

**Placement.** A claim is an L3 concern, not L2 (§5): L2 holds no state beyond the hardware and never waits (D2), while the right reaction to contention depends on the execution model — wait with a timeout (blocking), refuse or queue with a grant completion (async), a protected entry with a ceiling priority (tasking). The contract is therefore a *signature* in `machine`, like `Generic_Critical_Section` (§14.4), implemented by the adapters:

```ada
generic
   type Config is private;                   --  e.g. Machine.I2C.Config (below)
   type Status_Kind is (<>);                 --  the class's Transaction_Status
   with procedure Acquire (Cfg    : Config;
                           Status : in out Status_Kind);
                                             --  claim the bus; Busy / Timed_Out on failure
   with procedure Try_Acquire (Cfg    : Config;
                               Status : in out Status_Kind);
                                             --  never waits: Busy at once (rule 3)
   with procedure Release;                   --  teardown (§7.1 rule 8): no status, never skipped
package Machine.Generic_Bus_Claim is end;
```

`Status_Kind` is there because I²C and SPI each have their own `Transaction_Status`; the arbiter is told which values mean `Ok`, `Busy` and `Timed_Out`.

- `machine_blocking` (`Machine.Blocking.Bus_Claim`): a flag guarded by the critical section; `Acquire` spins up to the arbiter's `Timeout_Ms`, then reports `Timed_Out` (a timeout of 0 reports `Busy` at once). Its nested `Generic_Device_Claim (Device_Config)` binds one device's `Config` and yields exactly the `Acquire (Status)`/`Release` pair a driver takes as formals; it also offers `Try_Acquire (Status)` for a driver that runs in interrupt context.
- `machine_async` (`Machine.Async.Bus_Claim`): nothing waits. `Try_Acquire` is granted now or `Busy`. `Request` is granted now or queued, and a queued request is granted later through the `On_Grant (Dev)` formal, like every other completion (§8.2); no access types. The claimants are a discrete `Device` formal with **one pending slot each**: a claim is non-recursive, so a device never has two requests outstanding. Grants go round-robin after the last holder, which bounds every wait to one tenure per other device, and `Try_Acquire` never jumps the queue. `Cancel` withdraws a request. A grant that needs an interface switch while the shifter is busy is deferred until the application calls `Service`.
- `machine_tasking` (`Machine.Tasking.Bus_Claim`): the claim state is one protected object at the generic formal `Ceiling` (default `System.Priority'Last`; raise it to an `Interrupt_Priority` when an interrupt handler uses `Try_Acquire`). `Acquire` waits up to `Timeout_Ms` without entries: neither Ravenscar nor Jorvik has timed entry calls, and Ravenscar allows one queued task per entry. So the waiter takes a pending slot per device, as in the async arbiter, and polls a protected function in a `delay until` loop; `Release` hands the bus over round-robin inside the protected object. Polling adds at most one `Poll_Period_Us` of latency, not unfairness. `Apply` and `Is_Idle` run in the claiming task, outside the protected object. There is no ghost `Held`: a ghost global written by several tasks would fail SPARK's concurrency check.
- `Busy` is added to `Transaction_Status` beside `Timed_Out`, **not** to the L2 `Bus_Status` — L2 cannot observe contention.

**Drivers never decide whether a bus is shared.** An L4 driver takes the claim as null-object formals (§14.1):

```ada
generic
   with package I2C is new Machine.Blocking.Generic_I2C_Master (<>);
   with procedure Acquire (Status : in out Machine.I2C.Transaction_Status) is null;
   with procedure Release is null;
package BME280 is …
```

**Where the claim sits for register-map drivers.** A driver written against `Machine.Regmap.Generic_Device` (§15.4), such as BME280, never sees the bus, so the formals go one level down, onto `Generic_I2C_Binding`/`Generic_SPI_Binding`. Each register access is then one claim: `Acquire`, assert CS, transfer, deassert CS, `Release`. That is enough whenever every access stands alone. For I²C the register pointer travels in the same repeated-start transaction as the data; for SPI it travels in the same CS frame. A driver whose multi-access sequence must not be split takes the formals itself, and its binding gets none. Taking them in both places would be a recursive claim (rule 2).

An application with one device per bus wires nothing and pays zero bytes — the AVR case. Whether a bus *can* safely be shared is a system question (device addresses, speed grades, voltage levels, SPI modes), so it is answered at the application or board level: the application (or the L6 description, §13) instantiates **one arbiter per bus** — D7's one-package-per-instance — and passes the same `Acquire`/`Release` to every driver on that bus. Nothing about sharing is hard-coded in a driver.

**Common configuration.** Devices on one bus often need different settings, so the class packages offer a small, shared `Config` vocabulary for the *most common* settings only — `Machine.I2C.Config` (bus speed: standard/fast/fast-plus) and `Machine.SPI.Config` (mode 0–3, clock rate, bit order). `Acquire` takes the `Config` the driver needs; the arbiter re-applies it only when it differs from the active one. Anything more exotic stays native L2 configuration (D8) — the shared record is a convenience for the usual case, not a configuration abstraction. For I²C a single speed per bus is the norm, so the board description usually fixes it and `Config` merely asserts agreement; for SPI it is genuinely per-device.

**Generalisation.** The same arbiter also serves peripherals with several interfaces (§8.6). Its `Config` may select the interface within one class, and its optional `Is_Idle` formal makes it wait for the last frame to leave the shifter before `Apply` reconfigures. A single-interface bus is simply the degenerate case.

**Rules.**
1. **Chip-select needs no claim.** A CS GPIO belongs to exactly one driver and cannot be shared; only the bus is contended. A driver acquires the bus *before* asserting its own CS and releases it after deasserting.
2. **Non-recursive.** Acquiring a bus already held by the caller is a contract violation, not a nested count (SPARK-checked through the ghost `Held` below).
3. **ISR callers cannot wait.** From interrupt context only a `Try_Acquire` form (immediate `Busy`) is offered, mirroring the never-block rule for L2.
4. **Provable release.** As with `In_Critical` in `machine_async`, each arbiter exposes a ghost `Held` (`Post => not Held` on `Release`), and each claimant keeps its own ghost twin (`Claimed` in the regmap bindings). Every access carries `Post => not Claimed`, so "released on every path" is a proof obligation rather than a convention. The claimant resets its ghost on entry instead of requiring it, because a `Pre` on `Acquire` would leak into every caller reached through a generic formal chain. As with `In_Critical`, what is proved is the ghost model; the ghost is tied to the real `Acquire`/`Release` calls only by sitting next to them in the source.

### 8.6 Peripherals with several interfaces

A USART may be a plain two-wire UART, a UART with modem lines or IrDA, or (on AVR, STM32) an SPI master; an SSP may speak Motorola SPI, TI SSP or Microwire. The interfaces are exclusive, or at least switching needs a teardown/setup sequence. Three questions follow: *what is an interface* (the signature question, §6.3), *how is it packaged* (§6.1) and *how is it switched* (this section).

**What is an interface — the data phase decides.**

| Variants differ in … | Examples | Becomes |
|---|---|---|
| wire framing or modulation only | SPI mode 0–3, TI SSP frame format, IrDA, hardware RTS/CTS | `Config` field |
| extra capability on the same data phase | UART modem lines | companion signature, composed with the base from the same L2 package |
| the data phase itself | Microwire, command-oriented QSPI, USART-as-SPI (MSPIM), LIN, smartcard | own signature + own L2 child package |

Microwire belongs in the last row. On the PL022, read in the RP2040 datasheet §4.4.3.14, its frame works like this:
- The master sends a fixed 8-bit control word, during which its receive line is tristated and nothing is received.
- The slave answers after a fixed one-clock wait state with 4–16 bits (the `DSS` data size).
- Each control word written to the TX FIFO yields exactly one RX FIFO entry. `SPO`/`SPH` apply to Motorola only.

ST's variant of the IP adds a configurable control length and wait states; the plain ARM IP has neither. So although the FIFO traffic is one-in, one-out like `Machine.SPI.Generic_Master`, the data phase is not the same:
- it is half-duplex;
- the request and the answer have different widths (8 bits out, up to 16 in, while `Generic_Master` exchanges bytes both ways);
- the master transmits nothing while it receives.

Microwire therefore gets its own signature, deferred until a driver needs it (it would look like `Push (Control : Byte)` / `Pop (Response : out Word)`). It is not a framing flag on top of full-duplex exchange. TI SSP, by contrast, is a framing choice (Zephyr models it as one flag next to Motorola) and is a `Config` field. For dual/quad, Zephyr likewise models line count as config, with command/address/dummy phases left out of its generic API; this design follows suit and defers command-oriented flash access as its own future signature, since no abstraction of it is proven.

**Packaging.** One parent package per instance (D7) with a child per interface (§6.1). The parent owns what the shifter shares — `Is_Idle` and `Disable` — and each child owns `Enable (Config)` (a single register write where the silicon allows it: the AVR datasheet lets the SPI settings go into the same write that selects MSPIM) and `Is_Active`. Because L2 never waits (§5), `Disable` returns immediately; what happens to a frame in flight is the silicon's business (the AVR USART flushes its receive buffer at once but lets the transmitter finish, and its datasheet forbids changing mode or baud settings while a frame is shifting out). Waiting for `Is_Idle` before `Disable` is the adapter's job. Pins for the extra lines (RTS/CTS, IO2/IO3) are native configuration (D8, D12).

**Switching: two tiers, one boundary.**

- **Tier A — static, the normal case.** The interface is fixed at build time; only one is instantiated and `Enable` runs once. Exclusion is *proved*, not checked, over the parent's ghost `Active`:
  - `Enable` has `Pre => Active = Off` and `Post => Active = <this interface>`.
  - `Disable` is a §7.1 rule 7 teardown with `Post => Active = Off`.
  - The application's `main` states the reset state once with `pragma Assume`: GNATprove assumes no values of package state on entry to any subprogram, `main` included.

  `atmega328p_hal`'s conformance unit proves a UART → `Is_Idle` → `Disable` → MSPIM sequence; without the `Disable`, MSPIM's `Enable` precondition fails.

  What this cannot prove is that the *data phase* is only used while its interface is active. A `Pre => Active = …` on `Put_Frame` is unprovable wherever the call comes through a generic adapter (`Machine.Blocking.Log_Sink` over `Machine.UART.Generic_Port`), since the adapter cannot see the HAL's ghost. This is the same mechanism `Machine.Async.SPI` documents for `In_Critical`; spike 2's log sink showed seven such unprovable calls. So the data phase carries no Tier A precondition, and the guarantee ends at `Enable`.

  The L6 description declares the choice (§13).
- **Tier B — dynamic, within one class.** A QSPI flash driver that needs single-line commands and quad reads, or a PL022 bus mixing Motorola-SPI and TI-SSP devices (changing the frame format needs the port disabled), switches interface per device — which is established practice: Linux's PL022 driver keeps the interface type in per-device data on a shared controller, and Embassy's `SpiDeviceWithConfig` carries per-device configuration on a shared bus. This is the §8.5 claim with an interface-selecting `Config`. `Acquire` takes the claim. If the requested interface differs, it waits for `Is_Idle`, still within its timeout, and then runs `Disable` on the old interface and `Enable (Cfg)` on the new one.
  - If the port never goes idle, nothing is changed, the claim is given back, and the result is `Timed_Out`; from `Try_Acquire` it is `Busy` at once.
  - Contention reports `Busy` as before.

  No new signature is needed. `Machine.Blocking.Bus_Claim`'s `Apply` formal is "`Disable`, then `Enable (Cfg)`", and its `Is_Idle` formal (default: always idle) is the port's. `host_test`'s `Interface_Checks` exercises this with a mock port that has Motorola and TI interfaces.
- **The boundary — cross-class switching is Tier A only.** UART ↔ SPI-master on one USART involves different drivers, status types, signatures and pins, so there is no common `Config` type an arbiter could take. An application that really needs it at runtime performs the teardown and setup itself through the native L2 calls, guarded by the preconditions above; L3 does not support it.

### 8.4 Optional: `machine_classes` — tagged adapter for runtime polymorphism

For the cases where [dynamic dispatch](GLOSSARY.md#g-tagged) is genuinely wanted (device menus, test harnesses), `machine_classes` provides tagged wrappers *generated from the same signatures*:

```ada
type UART_Port is limited interface;
procedure Put_Frame (This : in out UART_Port; Data : UInt8) is abstract;
generic
   with package S is new Machine.UART.Generic_Port (<>);
                                    --  the zero-cost contract being wrapped
package Machine.Classes.UART_Impl is
   type Port is new UART_Port with null record;  --  calls S.Put_Frame
end Machine.Classes.UART_Impl;
```

This inverts [hal 1.x](GLOSSARY.md#g-halcrate)'s layering: interfaces become a convenience *on top of* the zero-cost contract instead of the foundation everyone pays for. It is explicitly non-SPARK and non-AVR, and that is fine — it's optional.

## 9. PAC crates (L1)

One `<mcu>_pac` crate per family (`rp2040_pac`, `atmega328p_pac`, `mpfs_pac` for PolarFire SoC), following damaki's Rust-[PAC](GLOSSARY.md#g-pac) proposal with Grosser's curation rules (both from [thread 4364](https://forum.ada-lang.io/t/towards-a-hal-for-multiple-runtimes/4364)):

1. **Own the data, never the generated code.** Vendor [SVDs](GLOSSARY.md#g-svd) are wrong in well-known ways (missing dimensioned groups, interleaved registers, blanket access attributes) — but the fix belongs in the *data*, not in hand-edits to generated Ada. Each `<mcu>_pac` repo carries the pristine vendor SVD plus a reviewed **patch overlay** (svdtools-style YAML, the proven [stm32-rs](https://github.com/stm32-rs/stm32-rs)/[svdtools](https://github.com/rust-embedded/svdtools) workflow) that yields a *curated SVD*; the Ada is regenerated from it and committed for reproducibility, but **never hand-edited**. Every would-be hand edit is by definition a bug report — against the patch set or against the generator. Regeneration thereby stays a routine, diff-reviewed event instead of a merge nightmare, and every [svd2ada](GLOSSARY.md#g-svd2ada) improvement rolls out to all PACs by re-running it.
2. **Representation choices are codegen policy, steered by annotations — an explicit investment in svd2ada.** Grosser's catalogue (arrays instead of 32-field per-pin records; [`Volatile_Full_Access`](GLOSSARY.md#g-vfa) + explicit `Object_Size` on full-width-access buses; restructuring packed sub-word arrays to respect 32-bit write granularity; plain `Unsigned_32` views where a record hurts codegen; [SPARK](GLOSSARY.md#g-spark) volatility aspects `Async_Readers`/`Async_Writers`/`Effective_Reads`/`Effective_Writes` derived from SVD `access`/`readAction`/`modifiedWriteValues` instead of blanket `Volatile`) becomes generator capability plus per-register annotations in the patch overlay — upstreamed to svd2ada where general. Named risk: this bets on svd2ada's maintenance pace; mitigation: it is small, open source, and forkable under Alire if the bet fails (gap analysis: open question §19).
3. **Data ownership pays four times.** The same curated SVD feeds the PAC, the runtime's private register subset (§10.1), `boardgen`'s peripheral/pin validity data (§13), *and* the debugger — probe/IDE register views consume SVD directly, so the curation that fixes the PAC also fixes what you see in the debugger. Hand-patched Ada helps exactly one of these four consumers.
4. **Runtimes keep only their own registers** (damaki's actual practice): the SysTick/timer/interrupt-controller definitions a runtime needs internally stay internal to it — generated from the same curated SVD. No crate dependency between L0 and L1; rationale and duplication management in §10.1.
5. PACs are `Preelaborate`, no subprograms beyond trivial accessors, no elaboration code.

AVR note: AVR has no SVD culture, but Microchip publishes machine-readable ATDF device files, and Rust's [avr-device](https://github.com/Rahix/avr-device) already generates from them — so `atmega*_pac` joins the same data-owned pipeline via ATDF→SVD conversion (or hand-authored SVD seeded from [AVRAda](https://github.com/RREE/AVRAda_Lib)'s `avrada_mcu`), rather than falling back to hand-written Ada.

## 10. Runtime compatibility (L0)

| Runtime profile | Example crates | L2 | machine_blocking | machine_async | machine_tasking | machine_classes |
|---|---|---|---|---|---|---|
| AVR [ZFP](GLOSSARY.md#g-zfp) ([`avrada_rts`](https://github.com/RREE/AVRAda_RTS)) | ATtiny, ATmega | ✔ | ✔ | ✔ (RAM-aware) | ✗ | ✗ |
| [light](GLOSSARY.md#g-light) ([`light_rp2040`](https://alire.ada.dev/crates/light_rp2040.html), [`bare_runtime`](https://alire.ada.dev/crates/bare_runtime.html)) | RP2040, STM32 | ✔ | ✔ | ✔ | ✗ | ✗ (no proof/need) |
| light-tasking (`light_tasking_rp2040`) | RP2040, nRF52 | ✔ | ✔ | ✔ | ✔ | (✔) |
| embedded (`embedded_rp2350`) | RP2350, STM32G4 | ✔ | ✔ | ✔ | ✔ | ✔ |

The floor for the *contract* is the [light](GLOSSARY.md#g-light) profile with [`No_Exception_Propagation`](GLOSSARY.md#g-nep), `No_Implicit_Heap_Allocations`, `No_Finalization`. Everything in L1/L2/L4 must compile and run there.

**PolarFire SoC** (the top of the range) is served bare-metal: [bb-runtimes](https://github.com/AdaCore/bb-runtimes) carries `polarfiresoc` and `polarfiresoc-smp` targets, so light/light-tasking/embedded profiles are available; `mpfs_pac` + `mpfs_hal` follow the same rules as any MCU. The scope features above the single-core baseline are allocated as follows, none of them touching the HAL contract:

- **[SMP](GLOSSARY.md#g-smp)** is a runtime concern (Ravenscar task dispatching domains; `polarfiresoc-smp`). L2 stays per-peripheral; concurrent access control is the application's protected objects, as on one core.
- **[AMP](GLOSSARY.md#g-amp)** is a *system composition* concern: each partition (e.g. the E51 monitor core vs. the U54 application cores, or RP2040's core1) is its own Ada Machine program with its own runtime, sharing the SoC's PACs. Inter-core channels reuse the §10.3 pattern — SPSC RAM FIFOs are core-to-core links when the consumer is another core rather than a probe. Peripheral ownership across partitions is declared in the board description (§13), making cross-core double-assignment a build-time error like any other.
- **[MPU](GLOSSARY.md#g-mpu)/PMP and privilege levels** are runtime/board-layer concerns (stack guards, U-Mode task partitions): the runtime configures regions; the board description declares which peripheral regions a U-Mode partition may touch, so L2 code — being plain statically-bound register access — runs unprivileged wherever its MPU window allows. Nothing in the contract assumes M-Mode.

> **§10.1** (the L0/L1 seam: why the runtime must not depend on the PAC) is in the Rationale: [RATIONALE.md §10.1](RATIONALE.md#101-the-l0l1-seam-why-the-runtime-must-not-depend-on-the-pac).

### 10.2 Consequence: generic runtimes with a thin board layer — yes, deliberately

Does this architecture encourage generic runtimes that delegate the per-MCU residue, instead of one runtime per MCU variant? **Yes — and Ada Machine should state it as a goal**, because two of its rules shrink the runtime's per-MCU surface to almost nothing:

- D6 gives the runtime *only* timekeeping — it owns no general peripherals, so it has no reason to track vendor peripheral diversity.
- §10.1 reduces its register knowledge to the architectural core (Cortex-M) or a small vendor block (RISC-V CLINT/PLIC).

What remains per MCU *variant* is: the linker script/memory map (already delegated to [startup_gen](https://github.com/AdaCore/startup-gen)-style generation), the clock frequency and IRQ-line count (plain Alire configuration variables), and on RISC-V the CLINT/PLIC addresses. That residue does not justify forked runtime code bases per chip.

The proposed structure makes the seam that [bb-runtimes](https://github.com/AdaCore/bb-runtimes) already has *internally* (`System.BB.Board_Support`) an explicit convention:

- **One generic runtime core per architecture profile** (e.g. `rt_core_armv6m`, `rt_core_armv7m`, `rt_core_riscv`): scheduler, protected-object semantics, exception handling — hardware-free except through the board-layer spec.
- **A per-MCU board layer** implementing a small fixed spec (`Alarm_Timer`, `Interrupt_Ops`, `Startup`): generated from the same register data as the PAC (§10.1), a few hundred lines, mostly mechanical. On Cortex-M, one board layer serves an entire architecture generation; a per-SoC layer exists only where a vendor timer replaces SysTick or (RISC-V) addresses differ.
- **Per-target runtime crates remain the packaging unit** — GNAT's `Runtime ("Ada")` attribute resolves to one concrete runtime directory, so Alire still ships `light_tasking_<soc>` crates — but their *content* becomes ~95 % shared core + generated board layer. damaki's runtime family already demonstrates the maintenance economics: per-SoC deltas over a shared bb-runtimes-derived core are small; Ada Machine's contribution is making the seam and the generation source-of-truth explicit rather than copy-paste.

Two delegation styles are explicitly **rejected**:

- *Delegating to L1 as a crate dependency* — for the five reasons in §10.1.
- *Delegating upward to application-provided hooks at link time* (weak symbols the app must fill in, FreeRTOS-port style): tasking primitives must work during elaboration, before any application code has a say, and link-seam contracts are invisible to both GNATprove and the reader. The one place link-level cooperation already exists — vector-table population — stays tightly specified (runtime owns the table; applications attach through `Attach_Handler` or documented symbol names, §8.2).

The limit cases confirm the direction: the light profile is *already* a fully generic runtime today (`bare_runtime` — zero peripheral registers, everything per-MCU delegated to generated startup/linker files), and AVR needs no seam at all because its floor excludes tasking. The generic-core + generated-board-layer model is the tasking-profile generalization of what the ecosystem's best current practice already does.

### 10.3 `Ada.Text_IO` and the console channel: a runtime FIFO, application-wired transport

`Ada.Text_IO` is the awkward exception to everything above: it lives in the runtime by language definition, yet its body ultimately needs a byte sink — and the traditional choices of sink all drag something unwelcome into L0. This is the one place embedded runtimes have historically smuggled a *peripheral driver* past the L0/L1 boundary: [bb-runtimes](https://github.com/AdaCore/bb-runtimes) routes a reduced `Ada.Text_IO` through a per-board `System.Text_IO` whose body is, on most targets, a polled UART driver with a hard-coded baud rate, clock assumption and pin choice. That violates §10.1 hygiene twice over: the runtime contains vendor peripheral knowledge, and it silently *owns* a UART instance the application might also claim through L2 — double initialization and interleaved output as a debugging bonus.

The available sinks, honestly compared:

| Backend | Registers needed | Works without debugger | Speed | Notes |
|---|---|---|---|---|
| [Semihosting](GLOSSARY.md#g-semihosting) (ARM) | none | **no** — traps halt/fault | very slow | fine for CI under QEMU or probe-attached bring-up |
| [HTIF](GLOSSARY.md#g-htif) (RISC-V) | none (magic RAM words) | simulator only | fast | Spike/QEMU; does not exist on real PolarFire silicon |
| [RTT](GLOSSARY.md#g-rtt)-style RAM ring buffer | none — pure memory | yes (buffer wraps unread) | fast, non-blocking | pure Ada over `Volatile` RAM, zero peripheral knowledge; read by probe **or** drained by the application |
| Polled UART in the runtime | UART block + clocks | yes | wire speed | the historical default — and the only option that pulls peripheral + clock config into L0. **Excluded**; realized instead as a FIFO drain (below) |
| none (`No_IO`) | — | — | — | equivalent to the RAM FIFO with its size set to 0 (below) — the smallest-footprint option, and why AVR needs no special-case backend |

The comparison decides the design: only the RAM ring buffer works on real silicon, at speed, without a debugger halting the core *and* without any peripheral registers. Ada Machine therefore makes it load-bearing:

**The runtime's sink is a non-blocking RAM FIFO — who drains it is not the runtime's business.** The runtime produces bytes into a ring buffer; the consumer is either an attached debug probe reading memory directly, or *any application code* forwarding the bytes to whatever transport the product actually has — an L2 UART, USB CDC, a radio, a flash journal. A UART console still exists, but as an ordinary application loop over ordinary L2/L3 code; the console question turns from "which peripheral does the runtime own?" into "which RAM address does the consumer read?" — exactly the kind of dependency a runtime is allowed to have.

```ada
--  shipped by the runtime crate (ordinary user-visible package,
--  not under Ada.* / System.*):
package Console_FIFO
  with Preelaborate, SPARK_Mode
is
   --  Producer side is internal (Ada.Text_IO, Last_Chance_Handler, §14.2 logs).
   --  Consumer side, non-blocking, L2-rule-conformant:
   function  Available return Natural with Inline_Always;
   procedure Read (Into : out Byte_Array; Last : out Natural)
     with Inline_Always;                    --  never blocks, reads what's there
   function  Dropped return Natural;        --  bytes lost to overflow so far
end Console_FIFO;
```

**FIFO design rules:**

- **SPSC, lock-free, non-blocking on both sides.** Single producer (the runtime), single consumer; head/tail indices are atomic/`Volatile`, buffer size a power-of-two Alire configuration variable — **and size 0 is legal, folding the whole FIFO (buffer *and* bookkeeping) out to zero RAM**, so the one design also covers the AVR floor and silent production builds with no separate `none` backend. The producer never waits: on overflow it drops and counts (`Dropped`) — a runtime must not stall the application because nobody is listening. No access types; [SPARK](GLOSSARY.md#g-spark) throughout.
- **Probe compatibility is optional.** Where the debug toolchain supports it (typically Cortex-M / RISC-V with J-Link/OpenOCD/probe-rs), the control block can be laid out in SEGGER [RTT](GLOSSARY.md#g-rtt) format (magic string, buffer descriptors, dedicated linker section) so the probe reads it with no target cooperation. It is a convenience, **not** a requirement: on targets where RTT tooling is uncommon (AVR), the buffer is plain probe-readable / application-drained `Volatile` RAM. Either way one binary serves both workflows — probe attached during bring-up, application drain in the field.
- **Exactly one consumer at a time.** A probe and an application drain would race on the read index; the drain mode is declared (config variable / `HAL_Info`) rather than discovered.
- **Consumer API obeys L2 rules** (bounded time, never blocks), so it composes with every execution adapter: poll it from the main loop on a [light](GLOSSARY.md#g-light) runtime, drain on TX-ready events with `machine_async`, or dedicate a low-priority task under `machine_tasking`. `boardgen` (§13) can generate the drain wiring.
- **Crash semantics are honest.** `Last_Chance_Handler` writes are non-blocking like all others; if the drain died with the application, the message still sits in RAM for a post-mortem probe read — strictly better than a hung polled-UART loop in a crashed system. Products that need guaranteed crash delivery add it at application level (e.g. LCH-triggered flush to flash), where such policy belongs. When the FIFO is compiled out (size 0), the `Last_Chance_Handler` has nowhere to record and simply parks or resets (board policy) — the honest cost of the zero-footprint setting.
- **Input direction is symmetric and optional:** an RTT-style down-buffer gives `Get`-side data (host→target or application-fed), enabling interactive diagnostics without any runtime changes.

**Console policy:**

1. **The runtime console is a *diagnostic* channel, not the application console.** Application text output goes through L2/L3 like any other UART traffic — `maker`'s `Print` is implemented over the board's L2 UART, never over `Ada.Text_IO`, so beginner code neither depends on runtime IO presence nor fights the runtime over a peripheral. Portable L4/application code that wants logging takes a byte-sink [signature](GLOSSARY.md#g-signature) (§14.2), not `Ada.Text_IO`.
2. **The sink is board-layer content (§10.2), selected at crate level:** `console := fifo | semihosting | htif`, resolved at build time into the `System.Text_IO`-equivalent body; `fifo` with **size 0** is the zero-footprint option (it subsumes the old `none`). Defaults: `fifo` (probe-read) on 32-bit targets, `htif` for simulators; on **AVR and production** the `fifo` size defaults to **0**, so the console is present in the API but costs zero RAM until an application opts in with a nonzero size.
3. **No UART driver in the runtime — ever.** The runtime's I/O register footprint is zero on every path, completing the §10.1 argument: the only hardware the runtime touches is the clock and the interrupt plumbing.
4. **Ownership is declared, not discovered.** The chosen drain (probe vs. application, and which peripheral it uses) is stated in the board description/`HAL_Info`; `boardgen` rejects descriptions that double-assign the drain peripheral. The interleaving/double-init failure mode becomes a build-time error.
5. **The `Last_Chance_Handler` uses the same sink** — a crash message that needs a *differently configured* channel than ordinary output is a classic bring-up trap.

## 11. Device driver crates (L4)

- One crate per device or close family (`bme280`, `machine_ssd1306`), depending on `machine` only.
- Generic over [signatures](GLOSSARY.md#g-signature); narrow formals; non-generic backends for shared logic; no interrupt attachment; no delays except through `Generic_Delays`; no heap; [SPARK](GLOSSARY.md#g-spark) per §6.6.
- Blocking drivers instantiate over `machine_blocking`; async-capable drivers offer a second generic child over `machine_async` completion types. Don't force async on driver authors — most sensor drivers are naturally blocking and short.
- Naming/discovery: `machine-` topic tag in [Alire](GLOSSARY.md#g-alire); the crate index becomes the driver registry (the Arduino Library Manager lesson: the *registry* is the ecosystem).

## 12. The beginner layer (L5): `maker`

Per Fabien Chouteau's design in [thread 4296](https://forum.ada-lang.io/t/an-embedded-ecosystem-for-beginners/4296), as a separate product with a hard dependency boundary:

- **API:** a near-literal [Arduino](https://docs.arduino.cc/learn/programming/reference/) port in one package spec: `Pin_Mode`, `Digital_Write/Read`, `Analog_Read`, `Delay_Ms`, `Millis`, `Print`/`Print_Line` over the default UART (via L2, never `Ada.Text_IO` — §10.3). Pins are integers (`subtype Pin is Natural range …` per board). Ada niceties appear only where free (named parameters, ranges).
- **One runtime** ([light](GLOSSARY.md#g-light) / [`bare_runtime`](https://alire.ada.dev/crates/bare_runtime.html)), no tasking, no exception propagation, no interrupts visible. Application model: user writes a plain main procedure; no Setup/Loop hooks — a `loop` statement is not the hard part of embedded programming, and a real main teaches more.
- **But the Setup/Loop split is not only user convenience — credit where due.** Arduino's `loop()` returning to the framework once per iteration is a *scheduling hook*: the core and libraries run housekeeping invisible to the user between iterations (`serialEvent` dispatch, USB CDC keep-alive, network stack ticks). Dropping the hooks means Ada Machine must route that need elsewhere, and it does: every *blocking* `maker` primitive (`Delay_Ms`, blocking `Print`/reads) internally calls a board-defined `Housekeeping` procedure — draining the console FIFO (§10.3), pumping `machine_async` completions (§8.2), feeding a watchdog — which is exactly the trick Arduino itself plays inside `delay()`. The failure mode is also the same as Arduino's (a tight loop that never blocks starves housekeeping), so `maker` exposes `Maker.Idle` as the explicit pump for busy loops, and the docs say so. What Ada Machine refuses is only the *inversion of control*, not the housekeeping.
- **Implementation:** `maker_<board>` (e.g. `maker_pico`) implements the spec by instantiating `machine_blocking` over the board's `<mcu>_hal` — *not* a binary blob. Source-based keeps [SPARK](GLOSSARY.md#g-spark), inlining, and single-toolchain builds; the "users never build the HAL" goal is met by [Alire](GLOSSARY.md#g-alire) binary artifact caching and by the Hub IDE pre-building, which is where that complexity belongs.
- The graduation path is real and visible: a `maker` user opens `maker_pico`'s source and finds ordinary instantiations of the same HAL they'll use professionally. Arduino never offered that continuity; it is the pedagogical payoff of this architecture.

## 13. Board description (L6): a compile-time devicetree

Initialization is MCU-specific by design (§2, §6.1) — but *wiring a known board* is mechanical, and above the smallest targets it deserves tooling. L6 is an optional, declarative board/product description resolved **entirely at build time**, in the spirit of [Zephyr's devicetree](GLOSSARY.md#g-devicetree) and [modm's lbuild](https://modm.io) but with a crucial difference: the output is ordinary, inspectable, SPARK-checkable Ada source — no runtime structs, no macros, no reflection.

- **Input:** a declarative file (TOML, Alire-friendly) describing the board and attached devices:

  ```toml
  [board]            # maps to a <board>_bsp or product crate
  mcu = "rp2040"
  [uart0]
  baud = 115200
  tx = 0            # GPIO pin mux
  rx = 1
  [i2c0]
  sda = 4
  scl = 5
  [devices.env_sensor]
  driver = "bme280"
  bus = "i2c0"
  address = 0x76
  ```

- **Output:** a generated Ada package (`Board`) containing the L2 `Enable`/`Configure` calls in correct order, the [signature](GLOSSARY.md#g-signature) instantiations, and the driver instantiations (`Board.Env_Sensor` ready to use) — plus optionally pre-wired `On_Interrupt` attachments for `machine_async` users. Precedent for gpr-metadata-driven generation: [startup_gen](https://github.com/AdaCore/startup-gen).
- **A tool crate (`boardgen`), not a library:** it runs before compilation (Alire pre-build action or explicit invocation); its output is committed or generated into the build tree. Nothing at runtime knows a devicetree existed. Generation-not-ifdef is the proven approach for covering hardware diversity ([svd2rust](https://docs.rust-embedded.org/book/design-patterns/hal/gpio.html), modm-devices).
- **Interface selection is declared here:** a peripheral that supports several interfaces takes an `interface =` key (`[usart0] interface = "uart"`); the generator checks that the pins the interface needs (RTS/CTS, IO2/IO3) are mapped and instantiates the matching §6.3 signatures — only one interface per instance unless a Tier B arbiter (§8.6) is requested.
- **Bus sharing is declared here:** when a `[devices.*]` entry names a bus that already has another device, the file must say `shared = true` on the bus, and the generator then instantiates one §8.5 arbiter and wires its `Acquire`/`Release` into every driver on that bus; without it, a second device on the bus is a generation-time error rather than a silent interleaving hazard.
- **Validation at generation time:** pin-mux conflicts, wrong bus assignments, address clashes are reported by the generator with board-schematic vocabulary — errors caught before the compiler runs, in terms a hardware person understands.
- **Scope:** 32-bit-class targets and up. Not offered for AVR: an ATmega program wires two or three instantiations by hand (§6.3) and gains nothing from a generator; keeping AVR out preserves the "no machinery below the floor" rule.
- **Relation to L5:** `maker_<board>` crates are natural consumers — a `maker` board port can be largely `boardgen` output.

## 14. Cross-cutting concerns

Ada's standard library has no logging, tracing, or diagnostics framework, and the desktop-world answers — global logger singletons, access-to-subprogram sink registries, runtime string formatting — are all excluded by the floor (no heap, no exceptions, no access types in the contract, [SPARK](GLOSSARY.md#g-spark)). Rather than solving each concern ad hoc, Ada Machine standardizes **one pattern** and applies it homogeneously.

### 14.1 The uniform pattern: null-object formals

Every cross-cutting service is (a) a small set of types in `machine`, (b) formal subprograms on the generic units that want the service, (c) **defaulted to a null implementation** so that not wiring the service costs nothing:

```ada
generic
   with package I2C is new Machine.I2C.Generic_Master (<>);
                                    --  the bus the device sits on
   with procedure Log_Event (E : Machine.Log.Event_Id;
                             A : Machine.Log.Arg := Machine.Log.No_Arg) is null;
                                    --  optional trace hook; default: no-op
package BME280 is …
```

Ada's `is null` formal-procedure default (since Ada 2005) is the exact null-object idiom needed: an application that wires nothing gets calls to a null procedure, which the compiler eliminates — zero bytes on the ATtiny. An application that cares injects its sink *at instantiation*, so the wiring is visible in source, provable, and per-instance (two motor drivers can log to different channels). No global state exists anywhere.

This is the same move the rest of the architecture makes — behavior arrives through [generic](GLOSSARY.md#g-generic) formals, selection is compile-time — extended from hardware access to services.

### 14.2 Logging and tracing

The main event, and where the pattern needs the most discipline:

- **Levels and static thresholds.** `type Level is (Error, Warning, Info, Debug, Trace)` in `machine`; the enabled threshold is an Alire configuration variable rendered as a static constant. `if L <= Enabled_Level then …` against a static constant folds at compile time — disabled log statements vanish from the binary, which is the 8-bit requirement and also the release-build requirement.
- **Deferred formatting — the [defmt](GLOSSARY.md#g-defmt) lesson.** L2–L4 code never formats strings. A log statement emits a discrete `Event_Id` plus scalar arguments; rendering to text happens on the host. This keeps format strings out of flash, keeps log calls bounded-time (callable from ISR pumps), and keeps SPARK happy (no secondary stack, no `'Image` machinery). Without Rust's proc macros, event IDs are ordinary enumerations declared per crate; a `boardgen`-style helper can harvest them into a host-side rendering table (open question §19). Human-readable `Put_Line`-style convenience remains available *at application level* over the byte sink — it is an application luxury, not a library facility.
- **Transport reuse.** A log sink is just the §10.3 diagnostic channel wearing a different hat: the runtime's non-blocking FIFO by default on 32-bit targets — read by a probe, or drained to any I/O peripheral by application/`boardgen` code — and `null` in production. One sink, three producers (`Ada.Text_IO` diagnostics, `Last_Chance_Handler`, logging), any transport: that is itself the homogeneity the ecosystem lacks.
- **What libraries may log:** state transitions, error paths, recovery actions. Never per-byte data phases (bandwidth and timing poison), never in L2 (L2 primitives are 4–8 instructions; logging belongs to the layers that have decisions to report).

### 14.3 Fault reporting

Contract violations and runtime-check failures funnel to the `Last_Chance_Handler` on the floor runtime ([`No_Exception_Propagation`](GLOSSARY.md#g-nep)). Policy: the default handler writes the failure location through the same diagnostic sink and then parks or resets (board policy); applications may replace it. Because the sink is the §10.3 channel, a crash report needs no working peripheral configuration beyond what the console already established — a crash-only-visible-with-a-differently-wired-UART is a bring-up trap this rules out.

### 14.4 Critical sections

Adapters and drivers occasionally need a few instructions of atomicity against their own ISR pump (`machine_async` completion state). The portable mechanism differs per target — PRIMASK masking on Cortex-M, the I-bit in `SREG` on AVR, protected objects under [Ravenscar](GLOSSARY.md#g-ravenscar) — so it is a signature like everything else:

```ada
generic
   type Mask_State is private;               --  saved interrupt/mask state
   with function  Enter return Mask_State;   --  disable, return previous state
   with procedure Leave (Prev : Mask_State); --  restore (supports nesting)
package Machine.Generic_Critical_Section is end;
```

implemented by each `<mcu>_hal` (and by `machine_tasking` via a protected object where tasking semantics demand it). Portable code never touches interrupt-enable bits directly.

A critical section protects a few instructions against an ISR; exclusive tenure of a shared bus across many transfers is a different tool, built on top of it — see the bus claims of §8.5.

### 14.5 Configuration and test doubles

Two concerns the pattern absorbs for free:

- **Configuration:** every cross-cutting knob (log threshold, sink choice, buffer sizes) is an Alire crate configuration variable → generated static constants. No runtime configuration state exists; what the binary does is what the manifest says.
- **Testing:** because all dependencies arrive as formals, every L3/L4 unit instantiates against scripted or recording implementations on a native GNAT — host-side unit tests of embedded drivers with no hardware, no linker tricks, no mocking framework. The logging formals double as test probes (assert on emitted events). This is a deliberate payoff of D1, worth advertising as such.

### 14.6 Documentation as a verified artifact

The production platform needs more than the normative AMRM and its Rationale (roadmap §19, item 7). A normative manual tells an implementer what must hold. It does not teach a C programmer how to bring up a board, write a driver, or reason about bus claims. [ada_esp32s3](GLOSSARY.md#g-adaesp32s3)'s `book/` shows a documentation practice worth adopting nearly wholesale (§3, §17.1): a ~17,000-line LaTeX book in five parts (*Ada on bare metal*, *the runtime*, *talking to hardware*, *building real systems*, *under the hood*) plus reference appendices, built into a PDF by CI on every version tag. What makes it more than a long README is that it is held to the same standard as the code. Ada Machine adopts the following rules:

1. **Four documents, four purposes, one vocabulary.** The *AMRM* is normative: it says what a conforming `<mcu>_hal`, adapter or driver crate must do, and nothing else. The *Ada Machine Rationale* explains *why*, in the tradition of the Ada 83/95/2005/2012/2022 Rationales that accompany each Ada standard: per release, for each convention, signature and decision (§18), the problem it solves, the alternatives considered and rejected, and worked examples. It is informative, never normative, so the AMRM stays terse while no rule is left unexplained. The *Ada Machine Book* is narrative, for an experienced C/systems programmer who is new to Ada and to bare metal. The *getting-started guide* is a short step-by-step walkthrough for the `maker` (L5) audience. All four share the [glossary](GLOSSARY.md), so a term means the same thing everywhere.
   - **Why a separate Rationale.** The decision record (§18) captures each choice in one table row; the Rationale is where that row is argued in full. Ada's own experience shows the value: implementers and reviewers read the Rationale to understand intent, and disputes about what a rule *means* are settled faster when the reason for it is written down. Rationale chapters also outlive this concept document: when the AMRM goes to RFC (§19), the Rationale is what reviewers read first.
   - **How it is written.** One Rationale edition per AMRM release, structured by AMRM clause; each chapter starts from a concrete problem (usually a spike), shows the rejected alternatives with code, and ends with the rule as adopted. Its listings follow rule 3 like the book's. This concept document and §18 seed the first edition.
2. **A named reader and a measurable style bar.** Like ada_esp32s3's `STYLE.md`: one assumed reader, sentences under ~25 words, active voice, one term per concept, acronyms expanded at first use. Sentence-level discipline follows a Simplified Technical English manual (ASD-STE100); the narrator's voice stays. Recurring *From C / Zephyr / Rust* asides map each Ada idiom to what the reader already knows.
3. **Every listing compiles.** Code shown in the book and the guide lives as real compilation units in a `verify/` project. CI compiles it against the real crates (`-gnatc`: no link, no board), so prose cannot show Ada that does not build. Ada Machine extends this per target class: one listing set compiled for the host, one cross-compiled for each spike target (AVR, Cortex-M, RISC-V). A listing marked SPARK is also run through GNATprove.
4. **API names are quote-checked.** A script checks every subprogram and type name the prose mentions against the published specs. A rename then fails CI instead of confusing a reader.
5. **Evidence is documented next to the claims.** Each `<mcu>_hal` and device-driver crate states, per driver, *verified on silicon*, *verified on host only*, or *compiles only*, with the date and board. A proof ledger records each proved unit, its SPARK level (silver, gold, platinum) and the defects proof found. A *Limitations* chapter states what does not work and why, instead of leaving users to find out.
6. **Decentralized, but pinned.** Unlike ada_esp32s3's monorepo, Ada Machine's crates are independent (D1, §16), so the book lives in its own repository and pins an Alire crate set per edition. Each edition then documents a coherent, buildable snapshot. A crate author contributes a chapter or an appendix entry by pull request against the book, not by editing someone else's crate.
7. **Releases carry their warnings.** Book and crate releases take their notes from the annotated tag, so compatibility breaks are written down by a human, not reconstructed from a list of PR titles.

## 15. Typed I/O: records on the wire

Applications rarely think in `Byte_Array`: they send telemetry records, protocol frames, sensor packets. Ada appears to have a ready-made answer — the `'Read`/`'Write` stream attributes — so the question deserves an explicit place in the architecture. The answer splits in two: streams cannot be the *core* mechanism, and Ada has a better native tool for the core; streams return as an optional compatibility layer.

> **§15.1** (why `'Read`/`'Write` cannot be the core mechanism) is in the Rationale: [RATIONALE.md §15.1](RATIONALE.md#151-why-readwrite-cannot-be-the-core-mechanism).

### 15.2 The core answer (L4 utility): representation clauses + flat codecs

Ada's actual superpower for wire data is that the *type itself* can define the wire format: record representation clauses plus `Bit_Order`/[`Scalar_Storage_Order`](GLOSSARY.md#g-sso) make layout **and endianness** explicit, compiler-checked, and independent of the host's native order — something C needs `memcpy`-and-hope and Rust needs derive machinery (`zerocopy`, `serde`) to approximate:

```ada
type Telemetry is record
   Kind     : Message_Kind;              --  enum, 8 bits on the wire
   Sequence : Interfaces.Unsigned_16;
   Temp     : Celsius;                   --  16-bit fixed point (cf. the BME280 driver)
end record
  with Size => 40,
       Bit_Order            => System.Low_Order_First,
       Scalar_Storage_Order => System.Low_Order_First;   --  wire is LE, always
for Telemetry use record
   Kind     at 0 range 0 .. 7;
   Sequence at 1 range 0 .. 15;
   Temp     at 3 range 0 .. 15;
end record;
```

The bridge to the byte-oriented contract is one small generic in a `machine_typed_io` crate:

```ada
generic
   type Item is private;      --  fixed-size, representation-clause'd POD
package Machine.Typed_IO.Codec
  with SPARK_Mode
is
   subtype Wire is Machine.Byte_Array (1 .. Item'Size / 8);
   --  instantiation-time check: Item'Size mod 8 = 0

   function  To_Wire (X : Item) return Wire;
   procedure From_Wire (W : Wire; X : out Item; Valid : out Boolean);
   --  From_Wire applies 'Valid_Scalars after conversion — never trust the bus
end Machine.Typed_IO.Codec;
```

Sending is then `Sink.Put (Telemetry_Codec.To_Wire (T), Timeout_Ms, Status);` — and the implications are exactly the ones the architecture wants:

- **Validity is a first-class outcome.** Raw bytes can decode to out-of-range scalars (enums, ranges, fixed-point). `From_Wire` gates every receive through `'Valid_Scalars`; receiving layers map `Valid = False` into their [chained](GLOSSARY.md#g-chained) status (a `Corrupt_Data` kind) — bus errors and semantic corruption travel the same §7.1 path, handled once.
- **[DMA](GLOSSARY.md#g-dma) synergy.** A representation-clause'd record in a statically allocated buffer *is* a DMA target; a typed receive is a `machine_async` completion followed by the `From_Wire` validity gate. Zero copies, zero reflection.
- **Scope discipline.** Flat codecs are for fixed-size PODs. Discriminated or variable-length records are not flat-convertible and are not force-fitted: variable-length data gets explicit framing (length prefix, kind tag) at the protocol layer, with fixed codecs per frame kind — which is how robust wire protocols are designed anyway.
- **It runs everywhere.** No tagged types, no secondary stack, SPARK throughout, ATtiny-compatible: the mechanism sits at L4 as an ordinary utility crate over the byte signatures.

### 15.3 The compatibility answer (optional): `machine_streams`

Where the runtime affords it, real streams are still worth having — as a quarantined convenience beside `machine_classes`:

- `machine_streams` (non-SPARK, requires the **embedded** profile) provides `Root_Stream_Type` implementations over any blocking byte sink/source — an L3a UART adapter or the `Console_FIFO` (§10.3) — so `'Read`/`'Write`/`'Input`/`'Output` and *existing stream-consuming libraries* just work on 32-bit targets.
- Legitimate uses: structured debug dumps to the console FIFO; interop with desktop-class Ada code on PolarFire-class systems; homogeneous target-to-target links where both ends run the same compiler and target (there the default attributes *do* agree); user-defined stream attributes over a hand-specified format when a library insists on the stream interface.
- Hard rule: streams are an application convenience, never a driver interface — L4 drivers and the contract stay on [signatures](GLOSSARY.md#g-signature) and byte arrays.

| Pattern | Layer | Runtime floor | SPARK | Wire format |
|---|---|---|---|---|
| Flat codec over rep-clause'd record | L4 utility | light / AVR | yes | explicit, portable |
| DMA into record + validity gate | L3b + codec | light | yes | explicit, portable |
| `'Read`/`'Write` via `machine_streams` | application | embedded | no | compiler-defined |
| User-defined stream attributes | application | embedded | no | explicit (hand-written) |

### 15.4 Remote registers: `machine_regmap`

Many external devices — sensors, PMICs, RF chips, Ethernet PHYs over MDIO — expose a *register map* behind a bus. The concept extends to them, with one categorical shift: **remote registers are transactional data, not memory.** No address clauses, no `Volatile` semantics, every access is fallible and costs µs–ms, and shadow state is legitimate (external chips are full of write-only registers). They therefore do not live at L1; they are an L4 utility over the bus signatures, combining §15.2's typed codecs with the [chained](GLOSSARY.md#g-chained) status discipline:

```ada
generic
   with package Bus is new Machine.Blocking.Generic_I2C_Master (<>);
                                        --  transactions to the device's bus
   Device_Address : Machine.I2C.Address_7_Bit;
                                        --  the chip's address on that bus
package Machine.Regmap.I2C_Device
  with SPARK_Mode
is
   type Reg_Address is new Machine.Byte;

   generic
      type Reg is private;              --  rep-clause'd, Reg'Size mod 8 = 0
      Address : Reg_Address;            --  register index within the device
   package Register is
      procedure Read  (Value : out Reg; Status : in out Regmap_Status);
      procedure Write (Value : Reg;     Status : in out Regmap_Status);
      --  Read applies 'Valid_Scalars (§15.2): bus noise surfaces as
      --  Corrupt_Data in the chained status, not as an invalid record.
   end Register;
end Machine.Regmap.I2C_Device;
```

A device driver then becomes mostly declarative — and the spike appendices exercise the byte-level core of this design: `Machine.Regmap.Generic_Device` plus the I2C/SPI bindings carry one BME280 driver across three spikes and two buses (Appendices A–C). Precedents for the shape: Linux's [regmap](https://docs.kernel.org/driver-api/regmap.html) (one register API over MMIO/I2C/SPI) and Rust's [device-driver](https://github.com/diondokter/device-driver) toolkit (typed register interfaces over embedded-hal buses, generated from a description file). Device interrupt pins (INT/DRDY) need no new machinery — they are ordinary L2 GPIO events pumped through `machine_async`.

**Auto-increment assumption, made explicit.** `Generic_Device`'s `Read_Regs` formal is documented as an "auto-incrementing burst read": the caller gives a start address and a length, and the callee is expected to walk the device's own register pointer forward across the burst without re-issuing the address each byte. This is true of BME280 and most register-mapped chips (SPI/I²C sensors, PMICs, PHYs), which is why it's baked into this bus-neutral seam rather than left to each binding. It is nonetheless an assumption, not a law: a device that does *not* auto-increment (each byte requires its own addressed transaction, or the pointer wraps/resets unexpectedly) cannot honestly implement this `Read_Regs` profile. The plan for when such a device arrives, without weakening the existing contract: either (a) the device's I2C/SPI binding internally issues one addressed single-register read per byte and only *presents* the `Read_Regs (Start, Data, Status)` profile outward — legitimate as long as `Start .. Start + Data'Length - 1` is what actually lands in `Data`, just slower; or (b) if that framing doesn't fit (e.g. the address must be re-sent with device-specific side effects each time), introduce a non-burst `Generic_Device` variant with a `Read_Reg (Address, Value, Status)` single-register formal instead of `Read_Regs`, and let that device's L4 driver instantiate the non-burst variant. Route (a) is preferred where it applies, since it keeps the `Generic_Device` seam uniform; (b) is the fallback once a real non-auto-increment chip actually needs it — no such device is in this repo yet, so this is a documented plan, not new code.

**Generating remote register maps from SVD.** The §9 pipeline can serve external chips too, and inspection of [svd2ada](GLOSSARY.md#g-svd2ada) shows the path is shorter than expected. What exists today: svd2ada emits exactly the right *types* (register records with representation clauses, field subtypes, `enumeratedValues` as Ada enums, reset defaults) before locating them; it already has a real configuration surface (`--no-arrays`, `--no-vfa-on-types`, `--gen-uint-always`, `--base-types-package`, `--no-elaboration-code-all`); and it already honors a **helper-file hook** — a `<name>.svd2ada` file beside the SVD, parsed as generation hints — i.e. the annotation mechanism §9 rule 2 calls for half-exists. What is missing for remote maps:

1. **An `--unlocated` (or per-peripheral annotation) mode:** emit register types and `addressOffset` constants only — no peripheral instance objects, no `Import`/`Address` aspects, no `Volatile`/[`Volatile_Full_Access`](GLOSSARY.md#g-vfa) (meaningless off-chip, harmful on the RAM copies the codec works on), no `--gen-interrupts` machinery.
2. **Explicit per-register endianness:** emit [`Scalar_Storage_Order`](GLOSSARY.md#g-sso) from annotations. On-chip SVD assumes native order; remote chips define their own (often MSB-first regardless of host — BME280 mixes both), so this must come from the overlay data.
3. **Access attributes → operations, not aspects:** SVD's `access`/`readAction` map to *which subprograms exist* (read-only register ⇒ no `Write`, write-only ⇒ no `Read`, `modifiedWriteValues` ⇒ a `Modify` over a shadow) instead of to SPARK volatility aspects.
4. **A bus-binding annotation** the overlay must carry because SVD cannot express it: I2C vs. SPI, register-address encoding (e.g. BME280's SPI convention of bit 7 as the read flag), auto-increment burst rules, multi-byte register order — from which the generator can optionally emit the `Machine.Regmap` instantiations themselves.

Vendors do not ship SVD for external chips, so these descriptions will be community-authored — acceptable, because the §9 patch pipeline is already the ecosystem's curated-data machinery, and one schema then feeds PACs, runtimes, `boardgen`, debuggers *and* device drivers.

## 16. Crate map and naming

| Crate | Layer | Contents | Depends on |
|---|---|---|---|
| `machine` | spec | types, error kinds, signature packages | — |
| `machine_blocking` / `machine_async` / `machine_tasking` | L3 | execution adapters: `Machine.Blocking.*` / `Machine.Async.*` / `Machine.Tasking.*` | `machine`; `machine_tasking` also `machine_async`/`machine_blocking` (+ tasking RT) |
| `machine_classes` | opt | tagged wrappers | `machine` |
| `<mcu>_pac` | L1 | curated register bindings | — |
| `<mcu>_hal` | L2 | convention packages + native full-feature surface + CI conformance unit | `machine`, `<mcu>_pac` |
| `<board>_bsp` | L2+ | pin names, board init, pre-wired instantiations | `<mcu>_hal` |
| `machine_<device>` | L4 | portable device drivers | `machine` |
| `machine_typed_io` | L4 | flat record codecs (§15.2) | `machine` |
| `machine_regmap` | L4 | typed remote-register access over buses (§15.4) | `machine` |
| `machine_streams` | opt | `Root_Stream_Type` over byte sinks (§15.3, non-SPARK, embedded profile) | `machine` |
| `maker`, `maker_<board>` | L5 | beginner API + board impls | `machine`, `machine_blocking`, `<mcu>_hal` |
| `boardgen` | L6 | board-description → Ada generator (tool) | — (its *output* uses L2–L4) |
| `light_*` / `embedded_*` / `avrada_rts` | L0 | runtimes (existing ecosystem) | — |

**Namespace reservation.** Several platform crates contribute child units to the root package `Machine`: the spec crate owns every *contract* unit (the class packages, the `Machine.<Exec>` roots and their `Generic_*` signatures), while adapter crates own the *implementation* children (`machine_blocking` provides `Machine.Blocking.I2C`/`.UART`/`.Delays`, `machine_classes` provides `Machine.Classes`, and so on — cross-crate children of one root are established practice, cf. GNATCOLL). That privilege is *reserved*: only crates defined by the AMRM (§19 roadmap item 7) may declare children of `Machine`, exactly as `Ada.*` is reserved to the language. Third-party code — device drivers above all — uses its own root units: the crate may be *named* `bme280` for registry discoverability, but its library unit is `BME280`, never `Machine.BME280`. This keeps the `Machine` namespace a readable table of contents of the standard, and name clashes structurally impossible.

[Alire](GLOSSARY.md#g-alire) specifics:

- **Versioning:** `machine` follows [embedded-hal](GLOSSARY.md#g-eh)'s discipline — reach 1.0 with few, proven signatures; additions are minor versions; the ambition is that 2.0 never happens. The normative artifact at 1.0 is the Reference Manual (roadmap item 7, §19), of which the `machine` crate is the conforming reference implementation. Everything else versions independently (the reason [hal 1.x](GLOSSARY.md#g-halcrate) evolution is hard is that spec and implementations were born in one repo; Ada Machine is decentralized from day one).
- **Configuration:** static choices (buffer sizes, tick width, feature gates) use Alire crate configuration variables → generated config packages, keeping everything compile-time.
- **`provides`:** where useful, `<mcu>_hal` crates can declare `provides` on a virtual name so board-generic project templates depend on "some conforming HAL"; needs validation against current Alire semantics before relying on it (open question §19).
- Runtime selection stays the ecosystem norm: the project (or BSP template) depends on a runtime crate ([damaki-style](https://github.com/damaki/stm32g4xx-runtimes)) and inherits `Runtime ("Ada")` from it.
