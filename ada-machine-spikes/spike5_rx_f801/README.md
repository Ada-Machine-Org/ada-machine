# Spike 5: receiver firmware for the RX-F801

The RX-F801 is a small 8-channel radio-control receiver: an ATmega328P and a
2.4 GHz radio chip. The print on its circuit board is RX-F702. This firmware makes it receive one of FrSky's protocols, D8 or D16,
output eight servo signals and send its signal strength back.
The design is described in [SPIKES.md, Appendix E](../../SPIKES.md#appendix-e--spike-5-receiver-firmware-for-the-rx-f801).

> **The D16 variant has run on an RX-F801 with a Taranis X-Lite (EU)** on 31 December 2026: [Results](#results).
> D8 has run in a simulator only. Nothing has been tried at a distance, with a servo or for long: **do not fly with it.**

## Pins

| ATmega328P | Goes to | ATmega328P | Goes to |
|---|---|---|---|
| PD2 | CC2500 CSN | PD7 | channel 1 |
| PD3 | CC2500 GDO0 | PB0 | channel 2 |
| PD4 | CC2500 SCLK | PB1 | channel 3 |
| PD5 | CC2500 SI | PB2 | channel 4 (PPM) |
| PD6 | CC2500 SO | PB3 | channel 5, programming MOSI |
| PC3 | LED, on when high | PB4 | channel 6, programming MISO |
| PD0 | hub telemetry (not used yet) | PB5 | channel 7, programming SCK |
| PD1 | S-Bus (not used yet) | PC0 | channel 8, bind jumper |

The crystal has 16 MHz (`F_CPU` in [`alire.toml`](alire.toml)).

In the code: [`src/rx_wiring.ads`](src/rx_wiring.ads). The simulator has the same table in
[`sim/avr/rx_harness.c`](../sim/avr/rx_harness.c). RESET is a solder pad beside the MCU.

## Choose the protocol

The transmitter decides. One build of the firmware speaks one protocol.

| `Protocol` | In transmitter menus | For example |
|---|---|---|
| `D8` (default) | D8, V8, D | Taranis X9D Plus, international firmware |
| `D16` | D16, X | Taranis X-Lite; anything with EU firmware, which has no D8 |

Set it in [`alire.toml`](alire.toml), under `[configuration.values]`:

```toml
spike5_rx_f801.Protocol = "D16"
```

`make spike5_rx_f801` then builds that variant. Alire refuses any other value. To build one
variant whatever is set there:

```bash
make spike5_rx_f801-d8
```

```bash
make spike5_rx_f801-d16
```

The firmware is `bin/spike5_rx_f801` for D8 and `bin/d16/spike5_rx_f801` for D16. A binding
belongs to its protocol: after a change of protocol, bind again.

### Variants of D16

D16 exists for two regions, and FrSky changed it in 2020. None of the four variants
understands another. The firmware finds out which one the transmitter speaks while binding,
and stores that.

| | EU (LBT) | Rest of the world (FCC) |
|---|---|---|
| ACCST version 1 | what an EU X-Lite sends up to firmware 1.x | supported, but nobody here has such a transmitter to try |
| ACCST version 2 | the same from firmware 2.x | as above |

You need not know the version. An X-Lite does not show it: its page *RX VERSION* says "No
information" for the built-in radio module. If you flashed that module yourself, the name of
the file tells, for example `IXJT-XLITE_ACCST_2.1.0_LBT.frk`. After binding you can read it
from the receiver with the programmer; it is byte 51 (16#33#) of the EEPROM:

| Byte 51 | Variant |
|---|---|
| 8 | EU, version 1 |
| 10 | EU, version 2 |
| 9 | FCC, version 1 |
| 11 | FCC, version 2 |

Add 4 if it is bound for channels 9 to 16, and take away 8 if without telemetry.

## Before you flash

1. Take propellers off, and disconnect servos and motor controllers from channels 5 to 7: they are the programming lines.
2. Use a programmer with 3.3 V. The radio chip takes 3.6 V at most and may share the MCU's supply. [Spike 7](../spike7_avr_isp/README.md) makes one out of an ESP8266 devkit, and describes the wiring.

Flashing replaces the original firmware, and we know of no way to read that out first if its lock bits are set.

## Use

- **Bind:** short channel 8 to GND, power up, start binding on the transmitter. The LED is on, and goes off when the binding is stored (D8: 1 to 4 seconds, D16: 1 to 8). Remove the jumper, power up again.
- **Fly:** the LED is on while the transmitter is heard.
- **Failsafe:** no servo pulses before the first packet, and none once the transmitter has been silent for a second. What a servo or motor controller does without a signal is its own affair: try it out.
- **Two flashes a second:** nothing is bound.
- **Ten flashes a second, a flicker:** the radio chip does not answer. It is dead, or a line to it is broken. Binding cannot help. The receiver tries the chip again every second.
- **On, with a short gap every second:** the transmitter is heard, but the receiver has restarted itself since it was switched on. Find out why before you fly again: see [Watchdog](#watchdog).

| LED | Meaning |
|---|---|
| on, with the jumper | binding |
| off, with the jumper | bound: remove the jumper and power up again |
| on | the transmitter is heard |
| on, with a short gap every second | the same, but the watchdog has restarted the receiver since power-up |
| off | the transmitter is not heard |
| two flashes a second | nothing is bound (or for the other protocol) |
| ten flashes a second | the radio chip does not answer |

Not there yet: CPPM and S-Bus output, hub telemetry, the analogue telemetry inputs, RSSI output, the original's
boot loader on channel 2 ([TODO.md #16](../../TODO.md)).

### With an X-Lite

Build and flash the `D16` variant. On the X-Lite (OpenTX 2.3; the names are those of its
small display):

1. Open the model's settings, page *SETUP*, and go to *Internal RF*.
2. *Mode*: `D16`.
3. *Ch. Range*: `CH1-8`. With `CH1-16` the receiver gets every channel half as often.
4. *RxNum*: any number. The receiver keeps it, and later ignores the transmitter if another number is set.
5. Short channel 8 of the receiver to GND and power it up. The LED is on.
6. Select *[Bnd]*, and in the menu that opens *Ch1-8 Telem ON*. *Ch9-16* makes the receiver put out channels 9 to 16, *Telem OFF* makes it silent. The receiver obeys both.
7. Wait until the receiver's LED goes off. Then leave binding on the transmitter.
8. Switch the receiver off, remove the jumper, switch it on. The LED is on once it hears the transmitter.
9. On the page *TELEMETRY*, choose *Discover new sensors*. *RSSI* and *RxBt* appear.

If the LED stays on for more than ten seconds in step 7, the receiver hears nothing that it
understands. Keep a metre between the two, and check *Mode* again.

What differs from an original receiver:

- **Failsafe** is always "no pulses". What is set as *Failsafe* on the transmitter has no effect.
- **Telemetry** is the signal strength (*RSSI*) and the receiver's supply (*RxBt*). There are no sensors behind an S.Port. *RxBt* is the voltage at the MCU, about 3.3 V and not that of the battery, and only good to 10 %: the MCU compares it with a reference that is no better.

### Results

31 December 2026: one RX-F801, one X-Lite with EU firmware, about a metre apart; the image of `make spike5_rx_f801-d16`, written with [spike 7](../spike7_avr_isp/README.md), which also supplied the receiver with 3.3 V. The receiver had been used with other firmware before, possibly flashed with 5 V; its CC2500 still works.

| | Seen |
|---|---|
| Binding, as described above | works; byte 51 is 8: EU, ACCST version 1 |
| After a restart | the receiver finds the transmitter again by itself |
| LED | on while the transmitter is heard |
| Channels 1 and 2, moved by a stick | channel 2 from 1.1 to 1.9 ms, channel 1 up to 1.8 ms; both 1.5 ms at rest |
| Channels 5 to 7, nothing moved | 1.5 ms |
| Transmitter's radio off | the pulses end within a few seconds, and stay away for the 24 seconds until it was on again; then they return |
| Telemetry | the X-Lite discovers the sensors and shows *RSSI* 102 and *RxBt* 3.2 V |

The widths come from slow sampling and are good to about 0.2 ms. The second after which failsafe should set in is too short for that measurement.

**Not tried:** channels 3, 4 and 8, a servo, a supply of 5 V, distance, hours of operation, ACCST version 2, FCC, and D8.

### Listen before talk

"LBT" is a duty of the transmitter's: before each packet it listens whether the channel is
free. The receiver answers for about 2 ms on the channel on which it has just received a
packet, and only then: after a lost packet it stays silent. It does not listen before it
answers, and neither do the open receivers that we know of (Betaflight, ArduPilot). Whether
that satisfies the rules at your place is not something this project can tell you.

### Watchdog

If the main program stopped, the pulse interrupt would go on repeating the last values for ever. So a timer with an
oscillator of its own restarts the processor when the main program does not show for 250 ms (nominal) that it works:

| Fault | What happens |
|---|---|
| The main program hangs: in the radio driver, in a write to the EEPROM, anywhere | restart |
| The pulse interrupt stops, or never ends | restart |
| The clock's interrupt stops, so that the receiver cannot measure time | restart |
| The program runs, but neither passes on new values nor stops the old ones | restart, after 1.3 s |
| The program runs, but hears no packets, as the radio chip has lost its settings | no restart: failsafe after 1 s, and the radio is set up again every 10 s |
| The radio chip does not answer when it is set up | no restart: no pulses, 10 flashes a second, tried again every second |
| A servo output or its setting is damaged, or a wrong value is in memory | **not noticed** |

In the simulator, a hang ends the pulses after 0.23 to 0.27 s; the pulses are back 0.4 s after the restart. On the
board, add 65 ms that the processor waits after every reset, and the tolerance of the watchdog's oscillator: the data
sheet names typical times and no limits. The program needs 61 ms at most between two signs of life, a quarter of
the time-out.

After a restart nothing is output until the transmitter is heard. **The receiver never binds after a restart,** even if a
servo or a wire pulls channel 8 low at that moment: binding takes a power-up. The same goes for a reset by the RESET
pad, so after flashing, switch the supply off and on to bind. If channel 8 is at GND all the time, it gets no pulses.

**Supply.** With the fuses that our board has (extended fuse `FF`), the brown-out detector is off: nothing stops the
processor when the supply drops too low for it. It may then do anything, until the supply has recovered or is gone, also
write to the EEPROM. The watchdog ends some of these states, not all. According to the data sheet, 16 MHz need about 3.8 V,
and this board runs at 3.3 V, so there is no reserve to begin with. A detector at 2.7 V (extended fuse `FD`) would help, but our programmer does
not write fuses. This is also why the receiver does not count its restarts in the EEPROM: it would write just when
the supply is in doubt.

**To see it work,** there is an image that hangs on purpose 10 seconds after the first packet, and again after every
restart. It is not for use in a model:

```bash
make spike5_rx_f801-hang_test
```

It is `bin/hang_test/hang_test_not_for_use`. The LED is steadily on for 10 seconds, goes out for about half a second,
and is then on with short gaps.

## Build and test

```bash
make spike5_rx_f801
```

```bash
make sim-rx
```

in [`ada-machine-spikes/`](..). The second needs simavr (`nix-shell` in `sim/avr/`). It builds both variants, and lets the D16
one meet a transmitter of each of the four kinds.

## Sources

The protocols are not published by their maker. They were written down from open
implementations; all are GPL, and no code was taken from them.

For D8:

- Receiver: Betaflight, [`cc2500_frsky_d.c`](https://github.com/betaflight/betaflight/blob/master/src/main/rx/cc2500_frsky_d.c) and [`cc2500_frsky_shared.c`](https://github.com/betaflight/betaflight/blob/master/src/main/rx/cc2500_frsky_shared.c)
- Transmitter: DIY-Multiprotocol-TX-Module, [`FrSkyD_cc2500.ino`](https://github.com/pascallanger/DIY-Multiprotocol-TX-Module/blob/master/Multiprotocol/FrSkyD_cc2500.ino); its [frequency tuning page](https://github.com/pascallanger/DIY-Multiprotocol-TX-Module/blob/master/docs/Frequency_Tuning.md) lists the RX-F801 as a FrSkyD receiver

For D16:

- Receivers: Betaflight, [`cc2500_frsky_x.c`](https://github.com/betaflight/betaflight/blob/master/src/main/rx/cc2500_frsky_x.c) and `cc2500_frsky_shared.c`; ArduPilot, [`AP_Radio_cc2500.cpp`](https://github.com/ArduPilot/ardupilot/blob/master/libraries/AP_Radio/AP_Radio_cc2500.cpp) (FCC only)
- Transmitters: DIY-Multiprotocol-TX-Module, [`FrSkyX_cc2500.ino`](https://github.com/pascallanger/DIY-Multiprotocol-TX-Module/blob/master/Multiprotocol/FrSkyX_cc2500.ino), `FrSkyDVX_common.ino`, and its receiver [`FrSky_Rx_cc2500.ino`](https://github.com/pascallanger/DIY-Multiprotocol-TX-Module/blob/master/Multiprotocol/FrSky_Rx_cc2500.ino); Deviation, [`frskyx_cc2500.c`](https://github.com/DeviationTX/deviation/blob/master/src/protocol/frskyx_cc2500.c). Both quote packets captured from FrSky's own devices, which are test cases here
- Menus and the display of telemetry: [OpenTX](https://github.com/opentx/opentx/tree/2.3)

Most of these projects learned from each other, so that they agree does not prove much. The
captured packets do: they confirm the checksum, the order of the bytes and the sequence
numbers.

For the board:

- Radio chip: TI, [CC2500 data sheet](https://www.ti.com/lit/ds/symlink/cc2500.pdf)
- Board: flashing guides [1](https://frskytaranis.forumactif.org/t3660-flashage-rx-f801-et-f802), [2](https://sgm.siedlce.pl/index.php/warsztat/wyposazenie/rxf801)
