# Ada Machine — Rationale

Part of the [Ada Machine concept document](README.md), Draft 0.5. Section numbers are shared by all parts; the [section map](README.md#documents) says where each one is.

This part says *why*: the prior art the design draws on, the alternatives that were considered and rejected, how Ada Machine compares with related ecosystems, and the decision record. [ARCHITECTURE.md](ARCHITECTURE.md) says *what* the design is. This text and §18 seed the *Ada Machine Rationale* described in §14.6.

## 3. Lessons taken from prior art

| Source | Lesson adopted |
|---|---|
| [Rust embedded-hal 1.0](https://blog.rust-embedded.org/embedded-hal-v1/) | Separate the *contract* from implementations; keep it so small you can promise "no 2.0"; delete abstractions that don't work (their 1.0 removed ADC/timers) rather than freeze bad ones; split execution models into separate crates; standardize error *kinds*, not error types. |
| [Rust avr-hal](https://github.com/Rahix/avr-hal), [modm](https://modm.io), [TinyGo](https://tinygo.org/docs/reference/machine/) | Compile-time polymorphism is the only mechanism that scales down to 8-bit. Function-pointer designs ([Zephyr](https://docs.zephyrproject.org/latest/kernel/drivers/index.html), CMSIS-Driver) set a de-facto 32-bit floor. |
| [Zephyr device model](https://docs.zephyrproject.org/latest/kernel/drivers/index.html) | Even with runtime dispatch, configuration belongs at build time ([devicetree](GLOSSARY.md#g-devicetree) → ROM structs). Ada Machine goes further: dispatch is build-time too, and the devicetree idea returns as a pure generator (§13). Also a warning: devicetree-scale machinery is why Zephyr can't go small. |
| [Arduino / ArduinoCore-API](https://github.com/arduino/ArduinoCore-API) | A tiny, stable, teachable API surface beats architectural sophistication for adoption — but `void` returns and integer pins are a floor for beginners, not a HAL. Hence layer 5, not layer 2. |
| [PlatformIO](https://pypi.org/project/platformio/) | One CLI, one registry, per-project reproducible environments — that developer experience won huge adoption and is what [Alire](GLOSSARY.md#g-alire) must deliver for Ada Machine. But a meta-layer *wrapping* ecosystems it doesn't control [lags native toolchains and loses functionality in translation](https://peterbabic.com/blog/esp32-c6-platformio-fail/) — so Ada Machine owns its stack down to the register bindings instead of wrapping vendor frameworks. |
| [pioarduino](https://github.com/pioarduino) (PlatformIO's Espressif fork) | Governance is architecture: when a central gatekeeper's pace or licensing clashes with a vendor or its community, the community routes around it by forking. Ada Machine keeps every layer independently forkable — small decentralized crates, a spec crate with no owner-controlled services, no component whose maintainer can hold the ecosystem hostage. |
| [Mbed OS](https://os.mbed.com/blog/entry/Important-Update-on-Mbed/) (EOL July 2026) | A portable API, online IDE, registry and corporate backing are not survival traits if one owner's strategy change kills the platform ([Arm halted maintenance in 2024](https://blog.adafruit.com/2026/02/02/a-reminder-that-mbed-os-is-end-of-life-july-2026/), leaving the community to fork as [Mbed CE](https://github.com/mbed-ce/mbed-os)). Design for orphanability: no central mono-repo, no company-owned build service, a contract small enough for a community to maintain indefinitely. Its C++ virtuals-everywhere design also barred scaling down — the same lesson as [hal 1.x](GLOSSARY.md#g-halcrate), at ecosystem scale. |
| [ADL `hal` 1.x](https://alire.ada.dev/crates/hal.html) | Interfaces + `'Class` access break SPARK ([ADL #401](https://github.com/AdaCore/Ada_Drivers_Library/issues/401)), cost vtables, and were never adopted by [AVRAda](https://github.com/RREE/AVRAda_Lib). Status-code error reporting (no exceptions) was right and is kept. Ambiguous I2C addressing (7 vs 8-bit) was a real interoperability bug and is fixed by construction (§7.4). |
| [GHAL](GLOSSARY.md#g-ghal) (GNAT Academic Program) | Independent corroboration of D1: a separate Ada HAL reaches for the *same* mechanism — generic packages with formal subprograms (`Driver_Set`/`Driver_Clr`/`Driver_Read`), MCU driver supplying them, board crate wiring — rejecting [tagged](GLOSSARY.md#g-tagged) dispatch, confirming generics-over-interfaces is the right Ada idiom, not an idiosyncrasy. The contrast is instructive in three axes: GHAL is blocking-by-design (no never-block L2/adapter split, D2), exception-based (`Bus_Fault`, vs chained status D4), and proof-free (no [SPARK](GLOSSARY.md#g-spark), D10) — the exact three separations this architecture is built on. Its `ghal_examples` also shows the half this repo lacks: a complete GUI (LTDC/DMA2D/touch) running on real silicon, where the spikes here mostly compile-and-prove. |
| [ada_esp32s3](GLOSSARY.md#g-adaesp32s3) | Proof that one person can take Ada from reset vector to TLS 1.3 on a real dual-core MCU with no vendor SDK — and a map of what that costs when portability is not a goal. Taken: **[bus claims](GLOSSARY.md#g-busclaim) are real** (every exclusive peripheral sits behind a protected `Guard` + a limited `Session`, all register access funnelled through one `Owned (Session)` gateway — §8.5's shape, arrived at independently); **profile capability decides what compiles** (lock-free core in `src/`, finalization-needing drivers in subdirectories only the richer profiles see, CI building the library on all three profiles — §10); **SPARK pays off where it lands** (32 units, 1,939 obligations, five real defects found in untrusted-input parsers; pure clock/divider arithmetic split into SPARK `<Periph>.Math` children — D10); **`No_Implicit_Dynamic_Code`** turns nested-subprogram trampolines on a non-executable stack from a crash into a compile error; **observable console drops** (never block without a host, count drops, report them in-band — §10.3); **differential host tests** against reference implementations (`e2fsck`, `dosfstools`, a fault-injecting simulated ROM) plus an honest per-driver *verified-on-silicon / host-only / compiles* table; **documentation held to the code's standard** — a style-guided book whose listings compile in CI, whose API names are checked against the specs, and which carries a proof ledger and a *Limitations* chapter (§14.6). Refused: device drivers bound to one MCU's bus package (`ESP32S3.SHT41` *with*s `ESP32S3.I2C` — none of its ~20 device drivers can move to another chip, the problem L2 + generic L4 exist to solve); RAII sessions as the *only* ownership proof (needs finalization, so the light profile loses every shared-bus driver; misuse is a runtime `Not_Owned` exception where §8.5 makes it a ghost-`Held` proof obligation); a per-call error vocabulary (`Success : out Boolean`, per-device `Status` enums, exceptions — vs chained status, D4); a monorepo HAL that is not even an Alire crate (the orphanability lesson of Mbed). |
| [Forum thread 4364](https://forum.ada-lang.io/t/towards-a-hal-for-multiple-runtimes/4364) | The four-layer model (registers / hw access / async buffered / sync tasking) is the backbone here, refined into §5. Grosser: low-level ops must be 4–8 inlinable instructions and never block; timer interrupts belong in the runtime; interrupt attachment is the application's decision, not the driver author's. damaki: distribute [PACs](GLOSSARY.md#g-pac) Rust-style. godunko: one async core can serve both tasking and non-tasking runtimes via an await adapter ([A0B](GLOSSARY.md#g-a0b)). SweetAda: don't force one universal generic signature onto genuinely weird hardware. |
| [Thread 4296](https://forum.ada-lang.io/t/an-embedded-ecosystem-for-beginners/4296) (Fabien Chouteau) | The beginner layer copies the [Arduino API](https://docs.arduino.cc/learn/programming/reference/), lives in a single package spec, supports exactly one runtime, and hides Alire/gpr complexity. It complements, never constrains, the HAL. |

## 6.7 Package-hierarchy ordering: exec-first vs. peripheral-first

A peripheral-plus-execution contract straddles two orthogonal axes — the **peripheral class** (SPI, I2C, UART, …) and the **execution model** ([blocking](GLOSSARY.md#g-light)/async/tasking) — so it can be named two ways. Both appear in this design, and the choice between them is settled by Ada's child-unit visibility rules, not by taste. This subsection is the rationale behind §6.3's two-axis grid and decision D18 (§18).

**The two viable orderings** (leaf [generic](GLOSSARY.md#g-generic), parent an ordinary package):

- **Exec-first — `Machine.<exec>.<generic_peripheral>`** (adopted for L3): `Machine.Blocking.Generic_SPI_Master`, `Machine.Blocking.Generic_I2C_Master`, `Machine.Tasking.Generic_DMA_SPI`.
- **Peripheral-first — `Machine.<peripheral>.<generic_exec>`**: `Machine.SPI.Generic_Blocking_Master`, `Machine.I2C.Generic_Blocking_Master`, `Machine.SPI.Generic_Tasking_DMA`.

Both are the *cheap* Ada shape — a generic child of a **non-generic** parent, instantiated in one step (`package B is new …Generic_… (…)`). A third conceivable ordering, making the *peripheral generic itself* the parent (`Machine.Generic_SPI_Master.Blocking`), is excluded outright: RM 10.1.1(19) requires a child of a generic unit to itself be generic, and such a child is instantiable only *through an instance of the parent* (`package B is new Some_SPI_Instance.Blocking (…)`) — which breaks both the formal-package parameters (§6.3) and the `As_Signature` self-conformance pattern (Appendix A) the design leans on. It is not considered further.

So the real question is which *axis* is the parent. Ada child visibility (RM 10.1.1, 10.1.2, 8.1) flows strictly downward and asymmetrically: a child's visible part sees the parent's visible part; a child's private part and body additionally see the parent's private part; the parent never sees the child. **The parent is therefore the home of whatever its children share** — and each ordering shares a different axis's vocabulary for free:

- *Exec-first:* `Machine.Blocking` (parent) offers the execution vocabulary — deadline/timeout notions — to every blocking contract with no `with`. Peripheral types (`Machine.SPI.Transaction_Status`) arrive via an explicit `with Machine.SPI`.
- *Peripheral-first:* `Machine.SPI` (parent) offers the peripheral vocabulary — `Bus_Status`, `Transaction_Status`, `Address_7_Bit` — to every SPI contract for free (no `with`, no qualification). The execution vocabulary arrives via a `with`.

A transaction signature references both, but the **status type appears in every operation** whereas the timeout is a `Milliseconds` from the root `Machine`, visible to both orderings. Peripheral-first thus grants free visibility to the more-used vocabulary — a real but small ergonomic edge (and since naming a child in a `with` also makes its ancestors visible, RM 10.1.2, exec-first's extra `with Machine.SPI` costs one line, not more). Note this is *not* a repeat of the type-identity trap that killed the generic-parent ordering: because both parents here are **non-generic**, both yield exactly one `Transaction_Status` shared across all instantiations — on the single-shared-type requirement the two are equal.

Where they diverge decisively is **alignment with the crate and runtime-gating structure**:

- The execution model is the axis that determines *runtime-profile compatibility* (§5, §10): blocking compiles everywhere; tasking needs a tasking runtime. Exec-first makes the top-level package name answer "does this compile on a light runtime?", and mirrors the adapter crates one-to-one — `machine_blocking` contributes `Machine.Blocking.*`, `machine_tasking` contributes `Machine.Tasking.*` (cross-crate children of one root, §16). The package tree *is* the crate/runtime tree.
- Peripheral-first cross-cuts that: `machine_blocking` and `machine_tasking` would both inject children into `Machine.SPI`, so one peripheral node is co-owned by crates with different runtime requirements, and a contract's runtime tier is legible only in the leaf name (`…Generic_Tasking_DMA`). A runtime-gated, tasking-only contract like `Generic_DMA_SPI` reads naturally as `Machine.Tasking.Generic_DMA_SPI` but awkwardly as `Machine.SPI.Generic_Tasking_DMA`, mixing tiers under a runtime-neutral node.

Exec-first also keeps the **L2/L3 layer visible in the parent**. The L2 data-phase signatures are deliberately *peripheral-first* — `Machine.SPI.Generic_Master`, `Machine.I2C.Generic_Master` (§6.3) — because at L2 there is no execution model yet, only hardware vocabulary. Hanging the L3 transaction contracts off exec parents makes the *parent name the layer and role*: `Machine.SPI.*` is "class vocabulary + never-blocking data phase," `Machine.Blocking.*` is "bounded blocking transactions." Peripheral-first would collapse both layers under `Machine.SPI`, which would then accrete the data-phase signature and every blocking/tasking transaction contract together, pushing the L2/L3 distinction down into leaf names.

**Verdict — a deliberate hybrid, which is what §6.3's grid already encodes:** peripheral-first for L2 vocabulary and data-phase signatures (`Machine.SPI`, `Machine.I2C`); exec-first for the L3 execution-flavored contracts (`Machine.Blocking`, `Machine.Tasking`). Peripheral-first's advantages — free peripheral-vocabulary visibility, "all of SPI in one place" — are real but modest; exec-first's alignment with the crate/runtime-gating story, and its clean handling of runtime-gated, execution-only contracts, decide it for L3.

| Criterion (RM) | Exec-first `Machine.<exec>.<generic_peripheral>` | Peripheral-first `Machine.<peripheral>.<generic_exec>` |
|---|---|---|
| Ada shape (RM 10.1.1) | generic child of non-generic parent | same |
| Free-visible vocabulary (RM 10.1.1/10.1.2/8.1) | execution (deadlines; `Milliseconds` sits in the root `Machine`) | peripheral (`Transaction_Status`, addresses) — the more-used |
| Extra `with`/qualification | `with Machine.SPI` for status types | `with` a `Machine.Blocking`-style pkg for timeouts |
| Single shared status type | yes (non-generic parent) | yes (non-generic parent) |
| Crate / runtime-gating alignment (§10, §16) | one-to-one with adapter crates; tier in top-level name | peripheral node co-owned across runtime tiers |
| L2/L3 separation | parent encodes layer/role | L2 + L3 collapse under one peripheral node |
| Execution-only contracts (`Generic_DMA_SPI`) | natural (`Machine.Tasking.*`) | mixes tiers under the peripheral node |
| Third ordering (generic parent) | — | ruled out by RM 10.1.1(19) |

## 6.8 Pin identity: one enumeration per MCU

**Problem.** Chips whose datasheets name pins by port and bit (ATmega: `PD4`; STM32: `PA5`) invite splitting that name in two. The spikes, drafts included, did so in both ways that go wrong:

```ada
package SCK_Pin is new ATmega328P.Generic_Pin (Radio_SCK_Port, Radio_SCK_Bit);   --  a draft of spike 5: a pair
LED : constant STM32G474.GPIO.Pin_Id := 5;                                       --  spike 4: port implied
```

The pair is two constants that belong together only by their names. Combine one pin's port with another pin's bit, and the program compiles and drives the wrong line. The bare number says which pin it means only to a reader who knows that this package covers port A. Neither form is what the datasheet or the schematic says.

**Rule as adopted** (§6.1, D23). `Pin_Id` is one discrete type per MCU. Where the datasheet numbers its pins (RP2040, ESP32-C3), it is an integer type of its own, `type Pin_Id is range 0 .. 29`, not a subtype of `Natural`: a counter is not a pin. Where the datasheet names them by port and bit, it is an enumeration of those names:

```ada
type Pin_Id is
  (PB0, PB1, PB2, PB3, PB4, PB5, PB6, PB7,
   PC0, PC1, PC2, PC3, PC4, PC5,
   PD0, PD1, PD2, PD3, PD4, PD5, PD6, PD7)
  with Discard_Names;

package SCK_Pin is new ATmega328P.Generic_Pin (Pin => PD4);
```

The ESP8266 is a third case: the datasheet numbers its pins, but GPIO6 to GPIO11 hold the flash with the program, and no program can use them. A range cannot leave out its middle, so `ESP8266.Pin_Id` is an enumeration, `(GPIO0, … GPIO5, GPIO12, … GPIO15)`. GPIO16 is not in it: it belongs to another block, has no open drain, and gets a package of its own.

Port and bit are derived where registers are accessed (`Port_Of`, `Bit_Of`), and nowhere else. There is no operation that takes only some of the pins: `ATmega328P.GPIO` covered port B alone at first, and now covers all three. Where a restriction is unavoidable, because a peripheral reaches only certain pins, the pin is a generic parameter and the generic rejects the others itself:

```ada
generic                                  --  in RP2040.UART0
   TX_Pin : Pin_Id;
   RX_Pin : Pin_Id;
package Generic_Pins is
   pragma Compile_Time_Error
     (TX_Pin not in 0 | 12 | 16 | 28, "UART0 TX is not available on this pin");
   …
   procedure Enable (Cfg : Config := (others => <>));
end Generic_Pins;
```

`Enable` exists only in there, so the peripheral cannot be switched on with a pin that was not checked. A pin that is not known at compile time is rejected as well.

**Alternatives considered:**

- **One enumeration per port** (`Port_B_Pin`, `Port_C_Pin`, …). It excludes missing pins just as well. But every port is then a type of its own: a generic over a pin needs one variant per port, and moving a signal to another port changes types, not one name in the wiring table. What it has over the rule as adopted: the compiler always rejects a pin of the wrong port, which subtypes of one enumeration do not achieve (below).
- **A plain record** `(Port, Bit)`. It keeps the two halves together, but `(Port_C, 7)` is a legal value for a pin that the ATmega328P does not have. A record is also not discrete: it cannot be a `case` selector, an array index or a subtype range.
- **A discriminated record**, with the port as discriminant, to give each port its own width. Ada has no neat way to write it. A discriminant cannot constrain a scalar component (RM 3.8), and two variants cannot both have a component called `Bit`, so each width needs a component name of its own. The result is still not discrete.

| Criterion | Port and bit apart | Enumeration per port | Record | One enumeration |
|---|---|---|---|---|
| Halves cannot be mixed up | no | yes | yes | yes |
| Missing pins cannot be written | no | yes | no (discriminated: only with a component name per width) | yes |
| One type for every pin | no (two) | no | yes | yes |
| Discrete (`case`, array index, subtype) | each half | yes | no | yes |
| Reads like the datasheet | no | yes | only through constants | yes |

**What it costs.**

- *Nothing in the program, given whole-program optimization.* With GNAT-LLVM, spikes 2, 4 and 5 are the same size to the byte as before. GCC, which compiles unit by unit here, adds 184 bytes to spike 2 (SPI) and 28 bytes to spike 4.
- *`Discard_Names` is part of the rule.* Without it, GCC linked a table of the names into spike 4, about 250 bytes that nothing used. The price is that `Pin_Id'Image` no longer yields the name.
- *A subtype per port does not protect*, which is why the rule has none. A pin that does not exist is rejected. But a pin of the wrong port, passed to an operation for `Pin_Id range PB0 .. PB7`, only violates a range, and what the compiler says depends on the switches. GCC 15 and GNAT-LLVM 16 agree:

  | How the wrong pin gets there | Default | Default, `SPARK_Mode` | `-gnatp` (the AVR builds) | GNATprove |
  |---|---|---|---|---|
  | literal, or constant of type `Pin_Id`, as parameter or generic actual | warning | error | **nothing** | error |
  | constant declared with the port's subtype | warning | error | warning; error with `SPARK_Mode` | error |
  | `pragma Compile_Time_Error (Pin not in PB0 .. PB7, …)` in a generic | error | error | error | error |
  | one enumeration type per port | error | error | error | error |

  `-gnatwe` does not help with `-gnatp`: without the check there is no warning to promote. A static predicate on the subtype is no better: the compiler warns at most, with `-gnatp` usually not at all, and GNATprove leaves an unproved check, which does not fail the build.
- *The proof contracts are wider.* The pin of `ATmega328P.GPIO.Set_High` is only known at the call, so its `Global` contract names the registers of all three ports.
- *It does not detect a pin that is used twice.* On 32-bit targets the board description will check that (§13). An ATmega program is wired by hand and has only its wiring table to look at.

Beginners' integer pins (§12, D9) are not affected: `maker` numbers the pins of a board, and maps those numbers to `Pin_Id` inside.

## 6.9 Two protocols, one receiver: a signature

**Problem.** The receiver of spike 5 spoke D8. A transmitter without D8 made a second protocol necessary, D16. The two share the hard part: finding the frequency offset while binding, finding a hopping transmitter, staying in step through lost packets, giving up after a second, answering in time. They share almost no data: packets, checksum, hop order, register values, the time of the answer.

**Rule as adopted.** The state machine is generic over a signature, `FrSky.Generic_Protocol`: a generic package without code whose formals say what a protocol is. Each protocol is a child package of `FrSky`, pure functions, with one library-level instance of the signature. The program picks an instance by a renaming, and an Alire variable picks the file with the renaming.

**Changed since: both in one image.** At first the image had one protocol, chosen when building. The reason given was that a receiver never changes its protocol while running. That is true, but it missed the point: whoever builds a receiver does not know the transmitter, and whoever binds one does not want to flash it. Binding had to find out the variant of D16 anyway. So there is `FrSky.Auto`, a third instance of the same signature, and it is the default. Its `Details` say which protocol was bound, and each of its functions is a `case` with two branches, one call each. The images for one protocol remain.

**Where the choice is made, and what was rejected.**

- *Two receivers, one per protocol, and a main program that switches.* Two state machines and two tables with the calibration of 47 channels (141 bytes each) for one radio. The search while binding would have to be handed to and fro.
- *Two receivers that share one state.* The state would have to leave the generic package, and each instance would see a state that the other one may have left halfway. That is what SPARK's ownership of state is there to prevent.
- *A tagged type or a record of subprograms.* Calls through pointers. A `case` on two values does the same, the compiler sees through it, and GNATprove checks that no value is forgotten.
- *Both protocols in one package with `case` statements.* Each `case` in the middle of a computation is a place where a change to one breaks the other. In `FrSky.Auto` nothing is computed.
- *A copy of the receiver per protocol.* Every correction would have to be made twice.
- *A preprocessor or `if Config.Protocol = D8`.* The compiler would still see one text for both, and packets of 20 and of 35 bytes need different types.

**What it cost.** `Auto` takes 13.3 KB of flash and 435 bytes of static RAM; D16 alone 11.5 KB and 430, D8 alone 9.5 KB and 417. For the signature, constants such as `Own_Slots` and `Grace` had to become functions of the details. In an image for one protocol they are still constants to the compiler, but a packet is now read in two steps there too, first its length. The reply of D16 leaves as early as in the image for D16 alone. GNATprove runs for every image; the default is the one that contains everything.

**A third protocol since.** LR12 needed more from the signature: the time of a slot, how to search for the frequency offset, and packets in pieces, since one is 253 bytes long on air and the radio chip's FIFO holds 64. The pieces are handed to the protocol, which says after each one whether it needs more, has a packet, or has given up. A buffer for the whole raw packet in the receiver was rejected: it would take an eighth of the RAM, and noise could be recognised only at its end, which is too late for the packet that follows. `Auto` now takes 23.0 KB of flash and 801 bytes of static RAM; 4.1 KB and 122 bytes of that are LR12 and what the signature needed for it.

## 6.10 A boot loader that waits for a jumper, not for a time

**Problem.** The receiver of spike 5 is to take updates over a serial line. A boot loader runs before the firmware after every reset, also after one in flight. An Arduino's loader waits a second or so for a tool, and that tool causes the reset itself, through DTR. Here nobody but the user can: the tool tries, and the user switches the supply on.

**When to wait.** After a restart by the watchdog or the brown-out detector: never. After switching on it is harder, since a short loss of supply in flight looks the same.

- *A fixed time.* Our `programmer` tries at three baud rates in turn, and is silent at the right one for 2.0 seconds at most. A shorter window than that makes the upload a matter of luck, and a longer one makes a dip of the supply cost two seconds of control. There is no good value.
- *A sign on RX,* such as a break. The existing tools send none, and later a sensor may talk there.
- *The bind jumper* (adopted). Switched on with channel 8 at GND, the loader waits 3 seconds, otherwise not at all: every other start costs less than 0.1 ms. Nobody flies with the jumper on, since the firmware would bind and give no pulses. The price: binding begins 3 seconds later, and an update needs the jumper.

**Half a firmware must not run.** Common loaders write page 0 last, so that an upload that broke off leaves an empty start. On an AVR this is no protection: empty flash is executed, up to whatever comes next. Here a page of its own holds a mark. It is erased before the first change and written when the checksum of the whole firmware is right, and without it nothing is started. The other way to do it, clearing bits of a page that is written already, would save that page, but the data sheet does not allow for writing a page twice after one erase. It costs 128 bytes, and the firmware must carry its length and checksum: a tool of ours puts them in, and a HEX file straight from the linker is refused.

**2 KB in Ada.** The first version had 3.1 KB, the last has 1.7. What made the difference was one library-level instance of the generic part instead of a local one, types of 8 bits, and start code of two instructions in place of the C library's, whose interrupt vectors alone take 104 bytes. No check had to go: GNATprove proves the loader free of run-time errors, and that every address at which it changes the flash is below the loader itself.

## 6.11 Storing a record so that it survives a loss of power

**Problem.** Spike 5's receiver keeps its binding in the EEPROM, the test of its radio chip a report, and spike 6 would like to keep a calibration. Each had, or would have had, its own loop over the bytes and its own checksum. And the receiver wrote the new binding over the old one: if the supply went away in the 0.2 seconds that this took, neither was left.

**Two layers.** What the hardware can do is a signature, `Machine.NVM.Generic_Byte_Memory`: read a byte, start to write one, ask whether that is over. What an application wants is `Load` and `Save` for one record: `Machine.Blocking.Record_Store`, over that signature. The application brings the conversion from its record to bytes and back.

**How a record survives.** There are two places. `Save` writes to the one that does not hold the newest record, in this order: 0 as the first byte, then the rest, then the turn (1, 2, 3, 1, ...) as the first byte. The place is no record from the first write to the last, *whatever the checksum says*. The checksum is there for other things: a byte that has aged, one whose own write was interrupted, and the data of another program.

- *One place, checksum last.* What we had. No record is left after a loss of power, and one half-written record in 256 passes a checksum of 8 bits.
- *Two places, checksum only.* A mixture of old and new bytes is then recognised by its checksum alone. With 16 bits, that fails once in 65,536 times. The mark costs one more write, and nothing is left to chance.
- *A journal through the whole EEPROM* spreads the wear further. With two places, a byte that changes every time lasts for 200,000 saves, and the first byte, written twice, for 100,000. A binding is saved a few times in a receiver's life. If a counter needs more, that is another package.
- *A file system or a key-value store.* More code than the rest of a small firmware. Several records are several instances.

**Save says whether it worked.** An EEPROM cannot report a worn byte. `Save` therefore reads back what it has written. If that is wrong, the record before is still valid.

**Saving without waiting.** 41 bytes take up to 0.15 seconds, and a receiver in flight has a packet every 9 ms. So a save can also be done in steps, one byte each, whenever the program has time. `Save` itself is a loop over the same steps: there is one way to write a record, and one to test. The caller holds what is going on in a variable of its own; a program that never saves in steps does not pay for it.

**Why not one signature for flash too.** Flash is written in pages and erased in sectors of kilobytes, and on some chips the program stands still meanwhile, since it runs from the same flash. A byte-wise signature over it would have to erase a sector for every byte, or keep a copy of one in RAM, of which the caller would know nothing. So flash needs a signature that has the sector in it. The way to store a record will be another one too: append until the sector is full, then change to the next one. Both wait for their first user, spike 6's calibration.

**The old format.** Receivers are updated over the serial line and keep their EEPROM. The new firmware reads a binding of the old format as long as there is no record, and never writes there: the record has places of its own, and the older firmware still finds its binding. This costs 160 bytes of flash and can be dropped when no such receiver is left.

**Proved and tested.** GNATprove shows that what `Save` puts together is what `Load` accepts, with the same image; that the binding's image gives the same identity, offset and hop table back; and that with these turns the newest record stays the newest until the other one is complete. That bytes stay where they were written is the memory's business, for which the signature has only words: this part is tested, with a loss of power at every write and every value for the byte that it hits.

## 6.12 Failsafe values from the transmitter

A D16 transmitter sends what each channel is to do when it is no longer heard: no pulses, hold, or a fixed value. It does so every 10 seconds, one channel in each of 16 packets (measured with an X-Lite). `FrSky.Failsafe` decides what counts, `FrSky.Receiver` applies it, and spike 5's `Failsafe_Store` keeps it.

**Only a complete set counts.** Packets get lost, and nothing in them says which settings belong together. Filling a gap from the next time could join the old throttle with the new rudder. So a set has to arrive within half a second, for all channels that the transmitter has, without a contradiction. Until then the set before stays in use. The price is a wait of another 10 seconds in about one case of five.

**Before the first packet: no pulses,** whatever is stored. On the bench the receiver is often switched on before the transmitter, and a stored throttle value could start a motor. What FrSky's receivers do then, we have found no reliable source for. A brown-out counts as switching on, since after a short interruption by hand it looks the same.

**After a restart by the watchdog the settings apply,** because that happens in flight. They set in after the usual second without the transmitter, not at once: normally it is found again within 0.3 s, and a servo should not jump to the failsafe position in between. "Hold" has nothing to hold then and becomes no pulses. One case remains: if the main program hangs before the transmitter has been heard at all since switching on, custom values come out a second after the restart.

**Forgetting.** A transmitter whose failsafe is "not set" sends nothing, and cannot say that it once was set. So the settings are dropped when 8,000 packets (72 s) have come without one. That counts packets and not time, so that a transmitter that is out of range changes nothing. "Receiver" cannot be told from "no pulses" on air; both are no pulses. A new binding clears the settings, and the record holds the identity of the transmitter, so that they never count for another one.

**Storing.** The record is written one byte at a time, after a reply has been sent, because a whole record takes 0.14 s and the next packet comes after 9 ms. Only changes are written, and at most one in one to two minutes. If someone puts the settings on a stick, 100,000 writes still last for 70 days without a pause. The settings in use change at once; only the stored ones lag behind.

**Alternatives.** *Always no pulses* (as before): safe for most motor controllers, but a glider or a petrol engine may need a position. *Stored values right after switching on*: rejected, see above. *Hold for a limited time*: nobody could say how long is right, and the user has chosen hold.

## 7.1 Alternative considered: discriminated result records (Rust-style `Result`)

The idiomatic Ada rendering of Rust's `Result<T, E>` is a function returning a variant record whose discriminant *is* the status, making the payload structurally inaccessible on error:

```ada
type Read_Result (Status : UART.Line_Status := Ok) is record
   case Status is
      when Ok     => Data : Frame;
      when others => null;
   end case;
end record;

function Get_Frame return Read_Result;
--  caller:
R := Get_Frame;
case R.Status is
   when Ok     => Consume (R.Data);   --  R.Data when Status /= Ok:
   when others => Handle (R.Status);  --  discriminant check fails
end case;
```

**Pros of the variant-record style:**

- **Type-level safety instead of convention-level.** Touching `R.Data` on error is a discriminant violation the compiler inserts a check for — and [GNATprove](GLOSSARY.md#g-gnatprove) can *prove* absent. Chaining's rule 1 ("defined null values") is weaker: a caller that forgets to check status computes with zeros, legally.
- **Per-call explicitness.** Each outcome is inspected where it arises — no sticky state, no skipped-call debugging surprise.
- **Self-describing specs.** The result type documents exactly which payload accompanies which status.

**Cons, and why they dominate here:**

- **Ada has no `?`.** Rust's `Result` is ergonomic *because of* the `?` operator; without it, every call site pays a `case`/`if` before the next step — precisely the inter-call boilerplate this chapter exists to eliminate. A three-step transaction becomes three nested inspections or three early returns.
- **SPARK's volatile-function rules.** A fallible hardware read is *effectful* (popping a FIFO clears flags): in SPARK a function may not read a volatile object with `Effective_Reads` — the operation must be a procedure, or a function marked `Side_Effects`, which may then only be called as a standalone assignment statement. Either way the functional composability that motivates result types is lost; one is left holding the record without the idiom that makes it pleasant.
- **The safety check needs the very machinery the floor excludes.** On the light runtime with [`No_Exception_Propagation`](GLOSSARY.md#g-nep), a failed discriminant check is a trip to the Last_Chance_Handler (with checks suppressed: erroneous execution). The type-level guarantee is only real when the code is *proved* — and under proof, the chained style achieves the same guarantee via postconditions (`Post => (if Status /= Ok then Data = Null_Frame)`) at no structural cost.
- **Object size and return cost.** A mutable-discriminant record is allocated at maximum size, and returning composites by value is measurable on 8-bit targets. Worse, bulk transfers would want `Data` as an unconstrained array — and unconstrained function results ride GNAT's secondary stack, a scarce, configured resource on light runtimes (63 bytes default on [AVRAda](https://github.com/RREE/AVRAda_RTS)). In practice buffers are passed as `out` parameters anyway, at which point the "result" degenerates to status-plus-count and the record buys nothing.

| Criterion | Chained `in out` status | Variant-record result |
|---|---|---|
| Inter-call boilerplate | none | inspection at every call |
| Data-on-error protection | defined nulls + contract (proof-level) | discriminant check (type-level, but = LCH trap on floor runtime unless proved) |
| SPARK volatile/effectful rules | procedures: no friction | functions restricted (`Side_Effects` ⇒ statement-only) |
| 8-bit cost | 1 compare/branch per call | max-size record, by-value return, secondary stack for unconstrained payloads |
| Bulk transfers | natural (`out` buffer + status) | degenerates to status + count |
| Debugging | skipped-call surprise | explicit per call |
| Precedent | [Go errWriter](https://go.dev/blog/errors-are-values), C `ferror` | Rust `Result` — viable *because of* `?` and move semantics |

**Verdict:** chained status remains the convention for *operations*. Discriminated records are welcome as *data carriers* where they travel in `in` mode and no effectful function is involved — e.g. the completion payload handed to an `machine_async` completion procedure (final count + status arriving together) or small driver-level query results. The rule of thumb: variant records to *transport* an outcome, chained status to *sequence* outcomes.

## 10.1 The L0/L1 seam: why the runtime must not depend on the PAC

There is an apparent contradiction in the layer rules: L0 owns the timekeeping interrupt, tasking traps and interrupt masking — all register-level work — yet it may not depend on the [PAC](GLOSSARY.md#g-pac) crates whose whole purpose is register access. The contradiction is resolved by distinguishing *crate dependency* from *source of truth*.

**What a runtime actually touches.** Take inventory before designing the seam:

| Profile | Hardware surface of the runtime |
|---|---|
| [light](GLOSSARY.md#g-light) | Startup code, vector/trap table, memory init — **zero peripheral registers** ([`bare_runtime`](https://alire.ada.dev/crates/bare_runtime.html) + [startup_gen](https://github.com/AdaCore/startup-gen) prove this is fully target-independent already) |
| light-tasking / embedded | + alarm timer (source of `Ada.Real_Time.Clock` and `delay until`), interrupt controller (enable/priority/masking for ceiling locking), context-switch trap (PendSV on Cortex-M, software trap on RISC-V), [WFI](GLOSSARY.md#g-wfi) idle |
| AVR [ZFP](GLOSSARY.md#g-zfp) | Startup only. No tick: a tick would confiscate one of the application's few timers, so timing stays in L2/L3 (busy-wait on a calibrated clock) — [AVRAda](https://github.com/RREE/AVRAda_RTS)'s actual practice |

So the disputed surface is a handful of words: on Cortex-M, SysTick + NVIC + SCB — which are **architectural**, defined by ARM identically across all vendors; on RISC-V, CLINT (`mtime`/`mtimecmp`) + PLIC at vendor-chosen addresses; plus, occasionally, a vendor timer chosen over SysTick (e.g. a 64-bit vendor timer where SysTick's 24 bits are inconvenient).

**Why a crate dependency is still wrong**, even for those few registers:

1. **Build bootstrapping.** Every Alire crate — including a PAC — is compiled *against* a runtime. A runtime crate depending on the PAC crate creates a cycle (`runtime → pac → runtime`) that GPRbuild/Alire do not model; `Pure`/`No_Elaboration_Code` PACs would make it work only by accident of build ordering.
2. **Trusted computing base.** The runtime is the unit a safety auditor reads. Importing a 50 000-line generated PAC to reach five registers explodes the audit surface and couples certification evidence to PAC churn.
3. **Stability inversion.** PACs are *curated* — they get restructured for better codegen (§9). The runtime must be the most stable artifact in the system; a PAC record-layout improvement must be structurally unable to alter runtime behavior.
4. **Representation freedom.** A context-switch path wants raw word access with explicit barriers, not the user-friendly record views a PAC optimizes for. One shared representation would compromise both sides.
5. **Criticality of context.** Interrupt masking inside ceiling-locking critical sections must be inlined, elaboration-free code *within* the runtime; calling across a crate boundary there invites inlining and elaboration-order surprises.

**Resolution: duplicate by generation, not by hand.** The runtime keeps private, frozen copies of exactly the registers it needs (`System.BB.*`-style units, invisible to users) — but those copies are *generated from the same curated register description that produces the PAC*. One source of truth, zero build coupling, and the duplication is bounded (a handful of architecturally frozen registers) and auditable (regeneration is a diff-reviewed event, same as §9 rule 1). Divergence between what the runtime believes and what the PAC publishes becomes a CI check on the generator's data, not a linker surprise.

## 15.1 Why `'Read`/`'Write` cannot be the core mechanism

- **The stream model is built from excluded constructs.** `Ada.Streams.Root_Stream_Type` is an abstract *tagged* type and the attributes dispatch through `access Root_Stream_Type'Class` — precisely the vtable + class-wide-access combination that D1/D10 ban from the contract ([SPARK](GLOSSARY.md#g-spark)-incompatible, RAM cost, dispatching in I/O paths).
- **Runtime floor.** Stream machinery is not part of [light](GLOSSARY.md#g-light)-class runtimes, and never of the AVR floor. Anything essential must not depend on it.
- **The default attributes are not a wire format.** They serialize element-wise in compiler- and target-defined representation (native endianness, `'Base` sizes, no layout guarantee). Two different nodes on one bus — the normal embedded case — do not agree on it. Default stream attributes are a *checkpointing* format for homogeneous systems, not a protocol tool.
- **Cost model.** Per-component dispatching calls, and composite/unconstrained cases pull in the secondary stack — unbounded-time work in what may be a bounded-time path.

## 17. Positioning: Ada Machine compared with related ecosystems

Where Ada Machine sits relative to the platforms an embedded developer would actually choose between, and what was deliberately taken or refused from each.

| | Portable contract | Dispatch | Configuration | 8-bit floor | Error model | Formal proof | Packages / registry |
|---|---|---|---|---|---|---|---|
| **Ada Machine** | [signature packages](GLOSSARY.md#g-signature) + spec convention | compile-time | [Alire](GLOSSARY.md#g-alire) config vars + `boardgen` | **yes** (AVR) | [chained](GLOSSARY.md#g-chained) status kinds | **SPARK mandatory** | Alire |
| [Arduino](https://github.com/arduino/ArduinoCore-API) | informal C++ core API | runtime pin tables | IDE / boards.txt | yes | none (`void`) | no | Library Manager |
| [PlatformIO](https://pypi.org/project/platformio/) | none — meta-build over other frameworks | n/a | `platformio.ini` | via frameworks | n/a | no | own registry |
| [Mbed OS](https://os.mbed.com/blog/entry/Important-Update-on-Mbed/) † | C++ classes, virtuals | runtime | JSON + build profiles | no | error codes | no | mbed registry (†) |
| [Zephyr](https://docs.zephyrproject.org/latest/kernel/drivers/index.html) | C vtable driver classes | runtime | [devicetree](GLOSSARY.md#g-devicetree) + Kconfig | no (~32-bit floor) | `-errno` ints | no | west manifests |
| [Rust embedded-hal](GLOSSARY.md#g-eh) / [Embassy](https://embassy.dev) | traits | compile-time (monomorphized) | Cargo features | yes ([avr-hal](https://github.com/Rahix/avr-hal)) | `ErrorKind` | no (strong type safety) | crates.io |
| [TinyGo](https://tinygo.org/docs/reference/machine/) | `machine` package convention | compile-time (build tags) | build tags | yes | Go errors | no | Go modules |
| [MicroPython](https://docs.micropython.org/en/latest/library/machine.html)/CircuitPython | runtime `machine` objects | runtime (interpreted) | runtime | no (~16 KB RAM floor) | exceptions | no | mip / bundles |
| [modm](https://modm.io) | generated C++ templates | compile-time | lbuild + device data | yes | varies | no | lbuild repos |
| [GHAL](GLOSSARY.md#g-ghal) (GNAT Academic Program) | generic pkgs + formal subprograms | compile-time | native + git-pinned board crates | no (ARM M4/M7) | exceptions (`Bus_Fault`) | no | Alire / git |
| [ada_esp32s3](GLOSSARY.md#g-adaesp32s3) | none — one MCU's native API | compile-time (direct `with`) | Ada constants in a per-example `board.ads` | no (ESP32-S3 only) | mixed: `Boolean`, per-driver `Status`, exceptions | partial (parsers, protocol and arithmetic units) | monorepo; runtime as Alire crate |
| Vendor HALs ([STM32Cube](https://www.st.com/en/embedded-software/stm32cube-mcu-mpu-packages.html), ESP-IDF, CMSIS) | none portable | mixed | GUI tools / Kconfig | per vendor | error codes | no | per vendor |

† Mbed OS reaches [end of life in July 2026](https://os.mbed.com/blog/entry/Important-Update-on-Mbed/); Arm halted maintenance in 2024, and continuation rests on the community fork [Mbed CE](https://github.com/mbed-ce/mbed-os).

**Arduino** optimizes for the first ten minutes; Ada Machine confines that optimization to L5 (`maker`) instead of letting it cap the whole stack. Taken: the tiny teachable API, the registry-is-the-ecosystem lesson, the hidden-housekeeping trick (§12). Refused: runtime pin tables, `void` error handling, and the ceiling — an Arduino user who outgrows the API leaves the ecosystem; a `maker` user who outgrows it opens `maker_pico` and finds the professional stack (§12).

**PlatformIO** is not a HAL but a meta-platform: a build system and registry wrapping other ecosystems' frameworks. Its lesson is double-edged. Positively: one CLI, one registry and per-project reproducible environments won it enormous adoption — that role is played natively by [Alire](GLOSSARY.md#g-alire) in Ada Machine's stack, with the advantage that Alire resolves *the actual dependencies* (runtime, PAC, HAL) rather than shrink-wrapping foreign build systems. Negatively: an abstraction layer over ecosystems you don't control [lags the native toolchains and loses functionality in translation](https://peterbabic.com/blog/esp32-c6-platformio-fail/) — and when its governance clashed with a vendor's pace, the community had to fork ([pioarduino](https://github.com/pioarduino)). Ada Machine avoids the trap by owning its layers down to the register bindings instead of wrapping vendor frameworks.

**Mbed OS** is the cautionary tale the decentralization decisions answer. It had a real portable C++ API, an online IDE, a registry, corporate backing — and a single owner whose strategy changed. Ada Machine's counter-position: no central repo to abandon (independent crates, D1/§16), no company-owned build service (plain GNAT + Alire), and the spec crate small enough that a community can maintain it indefinitely. The runtime-virtuals-everywhere design also made Mbed unable to scale down; Ada Machine's compile-time contract is the opposite bet.

**Zephyr** is the strongest 32-bit C ecosystem and the closest thing to an industry default. Ada Machine takes its build-time configuration philosophy (devicetree → §13's `boardgen`) and its warning: the vtable device model plus devicetree machinery set a hard 32-bit floor and a heavyweight developer experience. Where Zephyr integrates dozens of subsystems (networking, filesystems, BLE), Ada Machine deliberately stays a HAL — those belong in L4-style crates on top. For Ada users, Zephyr is also a *host*: an [Ada-on-Zephyr integration](https://forum.ada-lang.io/t/add-ada-support-for-zephyr-rtos/4206) would sit beside Ada Machine (L2 over Zephyr drivers), not compete with it.

**Rust embedded-hal / Embassy** is the closest relative and the primary design source (§3): the tiny stable contract, the PAC/HAL/BSP layering, error *kinds*, the blocking/async split, compile-time dispatch down to AVR. The differences are where Ada changes the calculus. Ada Machine gets *formal proof* (SPARK) where Rust gets type safety; *language-standard tasking* ([Ravenscar](GLOSSARY.md#g-ravenscar)/[Jorvik](GLOSSARY.md#g-jorvik) in the runtime) where Embassy must ship an executor library and async machinery; *signature packages* where Rust has traits — less ergonomic (no `?`, no derive macros, explicit instantiation) but fully explicit and analyzable wiring. Rust's typestate GPIO has no zero-cost Ada equivalent; Ada Machine compensates at a different level (SPARK contracts on `Configure`/use, `boardgen` pin-conflict checks at build time).

**GHAL (GNAT Academic Program)** is the closest *same-language* relative, and independent corroboration of the foundational bet (D1). Its `gpio_generic`/`i2c_generic`/`usart_generic` crates reach for the identical mechanism Ada Machine's L2/L4 use — a generic package with formal subprograms (`Driver_Set`, `Driver_Clr`, `Driver_Read`), an MCU driver supplying them (`stm32f746_ghal`), board crates wiring them — compile-time, zero dispatch, no tagged `'Class`. Two Ada projects converging independently on generics-over-formal-subprograms is strong evidence the idiom fits the language. They part on the three axes this document is organized around: GHAL's operations are **blocking by design** (no never-block L2 + execution-adapter split, D2), **exception-based** (`Bus_Fault : exception`, where the floor runtime forces [chained](GLOSSARY.md#g-chained) status instead, D4), and carry **no SPARK** (no `SPARK_Mode`, no contracts, D10 — the one property §17's one-sentence position turns on). The trade runs both ways, and in GHAL's favour on breadth: its `ghal_examples` drives a complete LTDC + DMA2D + FT5336-touch GUI (a playable 2048) on a real STM32F746G-DISCO over OpenOCD — vertical, on-silicon completeness this repo's mostly-compile-and-prove spikes (Appendices A–D) do not yet match. Read together the two map the design space cleanly: same Ada mechanism, opposite priorities — GHAL maximizes peripheral breadth running on one board family; Ada Machine maximizes the never-block/proof/8-bit-to-64-bit contract. The synthesis neither has yet — GHAL's vertical stacks *under* Ada Machine's L2/L3 + SPARK discipline — is the interesting open direction.

**ada_esp32s3** is the other pole of the same-language field: where GHAL maximizes breadth across one board family, ada_esp32s3 maximizes *depth on one chip* — its own SMP runtime, bootloader, 25+ peripheral and ~20 device drivers, filesystems, TCP/IP and TLS 1.3 on the ESP32-S3, with no FreeRTOS and no ESP-IDF. It is the strongest existing evidence that Ada can own the whole stack down to the registers, and it independently re-derives two Ada Machine mechanisms (bus claims, profile-partitioned builds). It parts ways exactly where portability and proof enter. Because it is the most complete Ada embedded stack there is, the differences are worked through in detail in §17.1.

**TinyGo and MicroPython/CircuitPython** validate two individual Ada Machine choices — and donate the platform's name (§1): TinyGo's `machine` package *is* the package-spec convention (D1) with build-tag selection, proving the model's developer experience at scale; CircuitPython owns the education niche `maker` targets — its REPL immediacy is something a compiled stack cannot match, so `maker` competes on the graduation path and on programs that keep running when the cable is pulled, not on interactivity.

**modm** is the philosophical sibling on the C++ side: curated machine-readable device data + a generator emitting a bespoke zero-cost HAL, down to AVR. It validates both the "generate, don't ifdef" rule (§9, §13) and the viability of compile-time HALs across thousands of devices. Ada Machine differs in having a *stable portable contract* on top (modm code is portable only across modm's own generated API surface) and proof obligations.

**Vendor HALs** (STM32Cube, ESP-IDF, nRF Connect, CMSIS-Driver) are what D13 targets for replacement, not coexistence: full-featured, authoritative for their silicon, unportable by construction, and of famously uneven quality. Ada Machine's `<mcu>_hal` native surface takes their role with SPARK behind it; their configuration GUIs are answered by `boardgen`; CMSIS-Driver's binary vtable interfaces are answered by `machine_classes` — as an option, not a foundation.

**The position in one sentence:** Ada Machine is the only proposal in this field that combines a compile-time zero-cost contract (Rust's lesson), build-time declarative configuration (Zephyr's lesson), an 8-bit-to-64-bit range (modm/TinyGo's lesson), a protected beginner tier with a graduation path (Arduino's lesson), *and* mandatory formal verifiability — the one property none of the others offer at any price. The honest costs of that position: a single-vendor toolchain (GNAT), an ecosystem starting from tens of crates where competitors have thousands, and Ada's smaller talent pool — which is why the beginner layer and the forum-driven RFC process (§19 roadmap) are part of the architecture rather than afterthoughts.

### 17.1 Ada Machine and ada_esp32s3 in detail

[ada_esp32s3](GLOSSARY.md#g-adaesp32s3) deserves more than a table row. It is the most complete embedded Ada stack in existence: a dual-core SMP runtime grown from `bb-runtimes` in three profiles (ACATS 4.2 on silicon), its own 2nd-stage bootloader with a from-source octal-PSRAM bring-up, 25+ peripheral drivers, ~20 off-chip device drivers, ext4 with a JBD2 journal and FAT16, a software TCP/IP stack, and TLS 1.3 with X.509 chain validation. None of it uses FreeRTOS or ESP-IDF; only the Wi-Fi MAC/PHY blobs are linked, fetched and sha256-pinned rather than committed. Ada Machine and ada_esp32s3 answer different questions. ada_esp32s3 asks *how far can Ada go on one chip?* Ada Machine asks *what must hold so that a driver written once runs on every chip from AVR to PolarFire?* The differences below all follow from that.

| Dimension | ada_esp32s3 | Ada Machine | Consequence |
|---|---|---|---|
| Goal | depth on one MCU, an SDK replacement | a portable contract across 8- to 64-bit | ada_esp32s3 is a candidate *implementation* under Ada Machine, not a competitor |
| Layering | runtime → generated registers → `ESP32S3.*` drivers (MCU and devices mixed in one library) | L0 runtime / L1 PAC / L2 HAL / L3 adapters / L4 devices / L5 `maker` / L6 board (§4–§5) | its layers exist, but only L0 is a separately consumable crate |
| Device drivers | concrete: `ESP32S3.SHT41` takes an `ESP32S3.I2C.I2C_Host` and opens an `ESP32S3.I2C.Session` itself | generic over `Machine.*` signatures (D1), bus and claim as formals (§8.5) | its ~20 device drivers cannot move to another chip; Ada Machine's one BME280 driver is already carried across three targets (Appendices A–C) |
| Execution model | blocking driver calls under tasking; one model per driver | never-block L2 + three adapters: blocking, async, tasking (D2, §8) | ada_esp32s3 needs Jorvik or richer for any shared driver; Ada Machine's drivers run bare on AVR |
| Bus claims | protected `Guard` + `Limited_Controlled` `Session`; register access only through `Owned (Session)`; misuse raises `Not_Owned` at run time | `Machine.Generic_Bus_Claim` signature, `is null` formals, ghost `Held` proved released on every path (D20) | same idea, found independently. Its RAII needs finalization, so its light profile has no shared-bus drivers at all; Ada Machine's proof costs nothing at run time |
| Runtime profiles | `light-tasking` / `embedded` / `full`; drivers partitioned by *source directory*, CI builds the library on every profile | AVR ZFP / `light` up to `embedded`; a compatibility matrix per layer, contract floor = `light` (§10) | its directory partition is the practical enforcement mechanism §10 lacks today (adopt) |
| Error model | `Success : out Boolean`, per-driver `Status` enums, plus exceptions (`Not_Initialized`, `Not_Owned`) | chained `Transaction_Status` kinds, no exceptions required (D4, §7) | three dialects in one stack, and exceptions tie its HAL to profiles with propagation |
| SPARK | opt-in where it pays: parsers of untrusted input, protocols, filesystems, and arithmetic split into `<Periph>.Math` children; 32 units, 1,939 obligations, 5 real defects found | mandatory for L2–L4 (D10) | its defect list is the best available argument *for* D10; the `Math`-child split is a good migration path for legacy drivers |
| Callbacks | `No_Implicit_Dynamic_Code` enforced; closure-free callbacks with an explicit context, or tagged types | generic formal subprograms, no access-to-subprogram on the contract | both avoid trampolines; Ada Machine should state the restriction explicitly in §6.1 |
| Registers | svd2ada (built from source; the Alire-indexed version is too old), Espressif SVD pinned, output post-processed by script and committed | curated SVD via patch overlay, generator improved instead of output patched (§9) | its post-processing scripts are exactly the hand-patching §9 rule 1 forbids; it also confirms §9's named svd2ada maintenance risk |
| Configuration | per-example `board.ads` with Ada constants | Alire configuration variables + `boardgen` (§13) | `board.ads` is the hand-written form of what `boardgen` generates |
| Console | the HAL drives USB-Serial/JTAG directly; never blocks without a host; drops are counted and reported in-band | runtime FIFO, application-wired transport (§10.3) | adopt the drop counter and the in-band notice in `Machine.Log` / §10.3 |
| Testing | host tests against oracles (`e2fsck`, `dosfstools`, a fault-injecting simulated ROM), all 97 examples built in CI, warnings as errors, per-driver silicon/host/compile status | host tests via formals (§14.5), Wokwi simulation, spikes | adopt the oracle tests and the status table |
| Documentation | a 5-part LaTeX book with style guide, compiled listings, proof ledger and *Limitations* chapter; a separate 56-step getting-started site | AMRM + Rationale planned (§19) | adopt, adapted to decentralized crates (§14.6) |
| Packaging | monorepo; runtime is an Alire crate, the HAL is a GPR project on `GPR_PROJECT_PATH` | independent Alire crates per layer and MCU (§16) | its monorepo makes sweeping changes cheap but carries the orphanability risk §3 draws from Mbed |
| Licensing | Apache-2.0; runtime GPL-3 with the GCC runtime exception | per crate | compatible: Apache-2.0 permits reusing its driver code in Ada Machine crates with attribution (NOTICE) |

**What Ada Machine takes.** Five practices transfer directly. First, *profile partitioning by source directory*, with CI building every crate on every runtime it claims (§10). Second, `pragma Restrictions (No_Implicit_Dynamic_Code)` as a convention rule for L2–L4 (§6.1). Third, *SPARK children for pure arithmetic* (`<Periph>.Math`) as the route by which existing drivers can reach D10 step by step. Fourth, *differential host tests against oracles* and a per-driver verification-status table in every HAL crate. Fifth, *the book*: a verified, style-guided narrative manual next to the normative AMRM (§14.6).

**What Ada Machine refuses.** It refuses MCU-bound device drivers, run-time ownership checks as the only safety net, several coexisting error dialects, hand-patched generated registers, and a single repository as the unit of distribution. Each refusal is a decision already recorded (D1, D4, D20, §9 rule 1, §16). ada_esp32s3 is useful precisely because it shows, at scale, what each of those choices costs when it is made the other way.

**The synthesis.** Ada Machine's first 32-bit dual-core SMP target could be the ESP32-S3, built on ada_esp32s3's work rather than started from scratch. The runtime would become `esp32s3_rts` (L0), with only its own registers kept private (§10.1). The generated registers, re-derived from a curated SVD, would become `esp32s3_pac` (L1). The `Engine` private children are already never-block register code and would map onto L2 bodies behind the `Machine.*` signatures. The `Session`/`Guard` machinery would become `machine_tasking`'s bus-claim arbiter. The device drivers would be rewritten as generic L4 crates, which then also run on RP2040 and AVR. The PSRAM and Wi-Fi bring-up notes are required reading before the ESP32-C3 spike (Appendix C) goes beyond SPI. All of this needs the author's agreement and is best proposed on the forum (§19).

## 18. Decision record

| # | Decision | Chosen | Rejected because |
|---|---|---|---|
| D1 | Abstraction mechanism | [Generics](GLOSSARY.md#g-generic) over package-spec convention; [signatures](GLOSSARY.md#g-signature) as contract; [tagged](GLOSSARY.md#g-tagged) wrappers optional (independently corroborated by [GHAL](GLOSSARY.md#g-ghal), which reaches the same generics-over-formal-subprograms shape — §3, §17) | Interfaces: not [SPARK](GLOSSARY.md#g-spark)-provable, vtable/RAM cost, AVR-hostile. Interfaces-as-foundation inverted into wrappers-on-top. |
| D2 | Execution model | Never-blocking L2 core + blocking/async/tasking adapters | Blocking-first forbids power-efficient + tasking designs portably; async-first too heavy for 8-bit and beginners. |
| D3 | Register layer | Per-MCU [PAC](GLOSSARY.md#g-pac) crates; curation at the *data* level (vendor SVD + reviewed patch overlay, stm32-rs style), regeneration routine, representation policy invested into [svd2ada](GLOSSARY.md#g-svd2ada) annotations | In-runtime registers couple HAL to runtime maintenance; hand-written-only doesn't scale; generation-only trusts broken [SVDs](GLOSSARY.md#g-svd); hand-patching generated Ada blocks regeneration and helps neither runtime, `boardgen`, nor debugger — all of which consume the same curated SVD. |
| D4 | Errors | Status enums (kinds) per class, no exceptions, no L2 timeout; [chained](GLOSSARY.md#g-chained) `in out Status` with skip-if-pending semantics (§7.1) | Exceptions violate floor runtime; rich error types break portability; Arduino-style `void` loses information; `out`-only status forces handler boilerplate between every pair of calls; discriminated result records lose to SPARK's effectful-function rules and 8-bit return costs without `?`-style sugar (§7.1). |
| D5 | Interrupts | L2 exposes event flags; adapters export `On_Interrupt`; application attaches | Driver-installed handlers preempt the application's choice of attachment style and break composability. |
| D6 | Timekeeping | Runtime owns the tick interrupt; L2 exposes monotonic `Now` | HAL-owned timers conflict with `delay`/scheduling on tasking runtimes. |
| D7 | Multiplicity | One package per peripheral instance (`UART0`, `UART1`) | Object/handle models reintroduce indirection or generics-per-instance for no gain on fixed silicon. |
| D8 | Scope of signatures | Data phase only; config native; ADC/PWM/timers deferred | Universal configuration abstraction is leaky by design; unproven signatures freeze mistakes ([embedded-hal 0.2 lesson](https://blog.rust-embedded.org/embedded-hal-v1/)). For the ADC, spike 6 brought a first implementation and a first driver: what they say about a signature is in [TODO.md #20](TODO.md). |
| D9 | Beginner layer | Source-based `maker` over `machine_blocking`, single runtime, integer pins | Binary blob sacrifices SPARK/inlining/graduation path; solving "don't build the HAL" belongs to tooling (Alire artifacts, Hub IDE). |
| D10 | SPARK | Mandatory: SPARK specs everywhere, access-free contract, one designated non-SPARK crate (`machine_classes`), flow analysis in CI | SPARK-as-aspiration decays; [hal 1.x](GLOSSARY.md#g-halcrate) shows one access-to-class-wide type in the foundation poisons provability of the whole ecosystem. |
| D11 | Scale ceiling | Embedded runtime profiles only (light → embedded); no full OS targets | OS targets drag in dynamic memory, processes, `/dev` semantics and double the test matrix; the OS world has its own ecosystems. |
| D12 | Init & wiring | Init is native L2; optional compile-time board description (`boardgen`, L6) generates wiring for 32-bit-class targets | Runtime devicetree ([Zephyr model](https://docs.zephyrproject.org/latest/build/dts/index.html)) costs ROM/RAM structs and indirection; abstracting init in the contract is leaky by design (D8); AVR excluded — hand-wiring 3 instantiations needs no tool. |
| D13 | Vendor-lib ambition | `<mcu>_hal` native surface grows toward SPARK-proven full peripheral coverage; contract stays minimal | Putting full coverage *into* the contract reproduces ADL's unportability; abandoning full coverage cedes the safety argument that motivates Ada/SPARK adoption. |
| D14 | L0/L1 seam | No crate dependency runtime→PAC; runtime keeps private register copies generated from the PAC's source-of-truth data; generic runtime core + thin generated board layer per architecture (§10.1–10.2) | PAC dependency: build cycle, audit-surface explosion, stability inversion. App-provided link hooks: tasking must work before application elaboration, invisible to proof. Per-MCU runtime forks: unjustified once the residue is a linker script + 2 config values. |
| D15 | Runtime console | `Ada.Text_IO` = diagnostic channel only; sink is a non-blocking SPSC RAM FIFO (size an Alire config var; **0 = compiled out to zero RAM**, so AVR needs no special case; RTT-format layout optional, §10.3), probe-read or application-drained through L2 to any transport; drain ownership declared in `HAL_Info`/`boardgen`; application console goes through L2 | UART driver inside the runtime: peripheral knowledge in L0, hidden UART ownership, double-init conflicts with L2 users; blocking sinks: a runtime must not stall because nobody listens; making `Ada.Text_IO` the application console couples portable code to runtime IO presence (which may be compiled out — e.g. an AVR or production build with the FIFO size at 0). |
| D16 | Cross-cutting services | Null-object formals (`is null` defaults) + [deferred-formatting](GLOSSARY.md#g-defmt) event logging with static thresholds; one sink shared by console, LCH and logs; critical sections via signature (§14) | Global logger singleton / sink registries: global state, access types, unprovable; runtime string formatting: flash cost, unbounded time, secondary stack; per-crate bespoke logging hooks: heterogeneity is the disease, not a symptom. |
| D17 | Typed I/O | Representation-clause'd records + flat codecs with `'Valid_Scalars` receive gate (`machine_typed_io`, §15.2) as the core mechanism; real streams quarantined in `machine_streams` (embedded profile, application-only) | `'Read`/`'Write` as core: tagged + class-wide access (breaks D1/D10), absent from light runtimes, default attributes are compiler-defined — not a wire format between differing nodes; per-component dispatching in bounded-time paths. |
| D18 | Naming & namespace | Domain status names per class (`Bus_Status`, `Line_Status`, `Transaction_Status`); two-axis grid: class packages hold hardware vocabulary + data-phase signatures, spec-crate-owned `Machine.<Exec>` roots hold execution-semantics contracts (`Machine.Blocking.Generic_I2C_Master`) with adapter crates providing the implementation children (`Machine.Blocking.I2C`); `Machine.*` reserved to AMRM crates, third parties use own roots (§6.3, §6.7, §16) | Generic `Status_Kind`: a workaround name carrying no meaning; blocking signatures inside class packages: misplace the execution model and hide the master role; separate `Machine_Block`-style roots: fragment the namespace the AMRM must document; open `Machine.*`: uncoordinated children make the standard's namespace a land grab. |
| D19 | I2C target/slave role + RNG (spike 4, Appendix D) | `Machine.I2C.Generic_Target` as a peer signature to `Generic_Master` under the same `Machine.I2C` class package, chained on the same `Bus_Status`, but event-driven (address-match/direction/STOP) rather than caller-initiated (FIFO push/pop) — the role, not the class, decides the shape; `Machine.RNG` as a new class with one narrow signature (`Generic_Source`, one native word per call, no byte-run convenience); the register-file *responder* built on top (`Time_RNG_Target`) kept spike-local rather than folded into `machine`/`machine_regmap`. **Update (TODO.md #11):** both signatures promoted to v1 after second structurally different instances (AVR TWI target, ESP32-C3 bare RNG register) instantiated them unchanged; the responder stays spike-local (one application only) | A single combined "target-mode I2C" signature mixing register-file semantics into `machine`: conflates a genuinely new *bus role* (proven once) with an *application-level protocol choice* (which registers, what they mean) that has no claim to portability yet; folding `Time_RNG_Target`-style logic into `machine_regmap` now would standardize a wire protocol from a single example, the same mistake §6.3's "standardize proven classes only" rule exists to prevent. |
| D20 | Shared-bus exclusion | Bus claims (§8.5) in L3: `Machine.Generic_Bus_Claim` signature implemented per execution model; drivers take `Acquire`/`Release` as `is null` formals (§14.1); one arbiter per bus wired by application/L6; `Busy` in `Transaction_Status`; common `Config` records for the usual I²C/SPI settings; `Release` is a §7.1 teardown, non-recursive, ghost `Held` for proof | Claims in L2: stateful and execution-model-specific, breaks never-block (D2); drivers deciding sharing themselves: it is a system property, and hard-wires locking cost into single-device AVR builds; reusing the §7.1 chained status alone: error scope gives no exclusion; one global bus lock: serialises unrelated buses. |
| D21 | Multi-interface peripherals | Data phase decides (§8.6): framing/modulation → `Config` field; extra capability → companion signature (`Generic_Modem_Lines`); different data phase (Microwire, command-oriented QSPI, USART-as-SPI) → own signature + L2 child package under the instance parent (amends D7: one *parent* package per instance, interface children); no mode state in L2 (hardware bits are the state); `Disable` aborts without waiting, adapter waits on `Is_Idle`; Tier A static (SPARK preconditions) / Tier B within-class switching via the D20 claim / cross-class switching static only | One flat package per instance mixing every interface: unbounded subprogram set, no conformance story per interface; `Config` flag for everything: hides different data phases (Microwire control phase, half-duplex) behind a type that cannot express them; mode state mirrored in RAM: duplicates the hardware, can drift (violates D7's stateless L2); variant `Config` for cross-class runtime switching: unrelated status types, pins and drivers share no vocabulary. |
| D22 | Documentation | Four documents with one glossary (§14.6): the normative AMRM for implementers; an informative *Ada Machine Rationale* per AMRM release in the tradition of the Ada standard Rationales (problem, rejected alternatives, adopted rule, worked examples — seeded from this document and §18); a narrative *Ada Machine Book* for C programmers new to Ada, a short getting-started guide for `maker`; a written style guide with a named reader; every listing compiled (host + each target class) and API names quote-checked in CI; per-driver verification status and a proof ledger documented with the crates; the book in its own repository, pinning an Alire crate set per edition (adopted from [ada_esp32s3](GLOSSARY.md#g-adaesp32s3), §17.1) | AMRM only: normative text teaches nobody to use the platform; rationale inside the AMRM: bloats normative clauses and blurs what is binding; decision record alone: one table row cannot carry the argument and examples reviewers need; README-per-crate only: no narrative, no shared vocabulary, no place for cross-crate topics such as bus claims; untested listings: prose drifts from code silently; one monorepo for book and crates: contradicts D1/§16 decentralization. |
| D23 | Pin identity | `Pin_Id` is one discrete type per MCU: a range where the datasheet numbers its pins, an enumeration of the datasheet names (`PB0 … PD7`, with `Discard_Names`) where it names them by port and bit; every `GPIO` operation takes every pin; a generic limited to certain pins rejects the others with `Compile_Time_Error`; port and bit are derived only at the register access (§6.1, §6.8) | Port and bit as two values: they can be mixed up; a bit with the port implied: unreadable outside its package; a subtype per port: not reported at all when checks are suppressed; one enumeration per port: a separate type, and a generic variant, for each port; a record: admits pins that do not exist and is not discrete; a discriminated record: a discriminant cannot constrain a scalar, so each port width needs its own component name. |
| D24 | Alternatives within an application (spike 5's radio protocols) | A signature per kind of component, one library-level instance per alternative, and an Alire enumeration variable that selects the source directory with the renaming (§6.9). If the choice can only be made at run time, one more instance that asks the others; it is the default in spike 5. All variants are proved | Only build-time choice: the user has to know the transmitter and flash again for another; one state machine per alternative: twice the RAM; tagged types or pointers to subprograms: nothing that a `case` does not do; copies of the generic part: corrections twice; conditional code: one text for two sets of types |
| D25 | Boot loader (spike 5's receiver) | Waits only after a power-up with the bind jumper, or if there is no complete program; a page with a mark, written after a checksum over the whole program, decides whether there is one (§6.10) | A fixed waiting time: too short for the tools or too long in flight; a sign on the serial line: no tool sends one; page 0 last: empty flash is executed; writing a page twice after one erase: not in the data sheet |
| D26 | Non-volatile storage | A signature for memory written byte by byte, `Machine.NVM.Generic_Byte_Memory`; over it `Machine.Blocking.Record_Store`: one record, two places in turn, invalid by its first byte while it is written, then a checksum of 16 bits; flash gets a signature of its own later (§6.11) | One place: a loss of power leaves no record; two places with a checksum only: a mixture of old and new passes now and then; one signature for EEPROM and flash: hides that a sector is erased; a journal or a file system: more than a binding needs |
| D27 | Failsafe values from the transmitter (spike 5) | A set counts only if it is complete within one burst; no pulses before the first packet after power-up; after a watchdog restart the settings apply a second later; forgotten after 8,000 packets without one; stored in steps, at most once in a minute or two (§6.12) | Joining bursts: mixes old and new settings; stored values at once after power-up: may start a motor; always no pulses: ignores what the user has set |
