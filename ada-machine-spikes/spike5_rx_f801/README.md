# Spike 5: receiver firmware for the RX-F801

The RX-F801 is a small 8-channel radio-control receiver: an ATmega328P and a
2.4 GHz radio chip. The print on its circuit board is RX-F702. This firmware makes it receive FrSky's protocols D8,
D16 and LR12, output eight servo signals and, except in LR12, send its signal strength back.
The design is described in [SPIKES.md, Appendix E](../../SPIKES.md#appendix-e--spike-5-receiver-firmware-for-the-rx-f801).

> **D16 has run on an RX-F801 with a Taranis X-Lite (EU)** on 31 December 2026, and so have the detection of D16, the
> watchdog, the rule that tells 8 channels from 16, and an update over RX and TX: [Results](#results). D8 and
> LR12 have run in the simulators only; for LR12, an X-Lite's packets have been [measured](#lr12-as-an-x-lite-sends-it). Nothing has been tried at a distance, with a servo or for long: **do not fly with it.**

## Pins

| ATmega328P | Goes to | ATmega328P | Goes to |
|---|---|---|---|
| PD2 | CC2500 CSN | PD7 | channel 1 |
| PD3 | CC2500 GDO0 | PB0 | channel 2 |
| PD4 | CC2500 SCLK | PB1 | channel 3 |
| PD5 | CC2500 SI | PB2 | channel 4 (PPM) |
| PD6 | CC2500 SO | PB3 | channel 5, programming MOSI |
| PC3 | LED, on when high | PB4 | channel 6, programming MISO |
| PD0 | pad RX: updates; hub telemetry (not used yet) | PB5 | channel 7, programming SCK |
| PD1 | pad TX: updates; S-Bus (not used yet) | PC0 | channel 8, bind jumper |

The crystal has 16 MHz (`F_CPU` in [`alire.toml`](alire.toml)).

In the code: [`src/rx_wiring.ads`](src/rx_wiring.ads). The simulator has the same table in
[`sim/avr/rx_harness.c`](../sim/avr/rx_harness.c). RESET is a solder pad beside the MCU. The pads RX and TX go straight to the
MCU, without an inverter; measured on our board.

## Which transmitter

| Protocol | In transmitter menus | For example |
|---|---|---|
| D8 | D8, V8, D | Taranis X9D Plus, international firmware |
| D16, 8 channels | D16 or X, *Ch. Range* `CH1-8` | Taranis X-Lite; anything with EU firmware, which has no D8 |
| D16, 16 channels | the same, `CH1-16` | the same |
| LR12 | LR12 | Taranis X-Lite |

You need not choose. While binding, the receiver finds out whether the transmitter speaks D8, D16 or LR12, and stores it.
For another transmitter, or after a change of protocol, bind again.

### 8 or 16 channels

This is not part of binding: the transmitter does not tell, and the receiver looks at the packets in operation. Each
value in them is marked as one of channels 1 to 8 or of 9 to 16. You can change *Ch. Range* at any time without a new binding. The servo outputs carry channels 1 to 8
(or 9 to 16, if you choose that while binding). The other eight channels are received and kept for a serial output, which
does not exist yet.

**What the X-Lite sends,** from logs of 4,400 packets with `CH1-8` and 5,100 with `CH1-16`:

- With `CH1-8`, too, about half of the values are marked as channels 9 to 16. All of these are 0. With `CH1-16` none is 0;
  a channel that nothing is assigned to is 1024, the middle.
- So 0 means "there is no such channel". It should never be a real value: open transmitters limit those to 1 to 2046. The logs
  do not show the X-Lite at the end of its range; their lowest value is 266.
- Each of the eight places in a packet changes between lower and upper channel by itself, usually with every packet. But a
  lower value that has changed goes first. While a stick moves, the upper channel in its place waits; up to 0.25 s were seen.

**What the receiver makes of it.** It reports more than 8 channels if a value other than 0 has come for one of them within the last
second. One value is enough: each packet has a checksum of 16 bits, and a channel that does not exist is marked as such.
A channel that waits keeps its last value; there is no time limit for a single channel, because a moving stick would
exceed any.

**A channel without a value gets no pulse,** neither the 817 us that 0 would be, nor 1500 us. That is so

- for a channel that the transmitter says it does not have,
- after switching on, for a channel whose first value has not come yet (it usually takes two packets),
- if you have bound for channels 9 to 16 and then set the transmitter to `CH1-8`: all pulses end after a second, as in failsafe.

### LR12

FrSky made LR12 for its receiver L9R, for a long range. What you pay for that:

- **No telemetry.** The receiver never sends, so the transmitter shows neither *RSSI* nor *RxBt*, and cannot warn you when the signal gets weak.
- **Half as many values.** There is a packet every 18 ms (D16: 9 ms), with six values in it.
- 12 channels. The servo outputs carry channels 1 to 8; 9 to 12 are received and kept for a serial output, as with D16.

**How much range you gain is not known.** Nobody has tried it with this receiver, and part of the L9R's range may come from its hardware.

#### LR12, as an X-Lite sends it

From a log of 2,743 packets, received with an RX-F801 about a metre away from an X-Lite with EU firmware:

- It sends what the DIY-Multiprotocol project has published for the rest of the world, with one difference: the order of the radio channels is that
  of its own D16 for the EU. That makes no difference to the receiver, as binding transfers this order.
- Each of the six places in a packet carries channel *n* or channel *n* + 6. At rest it alternates, so each channel comes every 36 ms.
- But a value of channels 1 to 6 that has changed goes first, as with D16. While a stick moves, its channel comes every 18 ms, and the one that shares
  its place **waits for as long as the stick moves**; up to 0.52 s were seen. So channel 7 may wait for channel 1, and channel 8 for channel 2. Put
  nothing on 7 and 8 that must react at once.
- 62 packets were missed (2.2 %), and 23 more had a wrong checksum.

**What the receiver makes of it.** A channel that waits keeps its last value, without a limit. Failsafe sets in when no packet at all has come for a
second. Channels 9 to 12 count as missing after a second without a value for any of them; that takes four sticks that never rest.

### Firmware for one protocol

The Alire variable `Protocol` selects what is in the firmware:

| `Protocol` | File | Flash | Static RAM |
|---|---|---|---|
| `Auto` (default) | `bin/spike5_rx_f801` | 23.0 KB | 801 bytes |
| `D8` | `bin/d8/spike5_rx_f801` | 14.9 KB | 681 bytes |
| `D16` | `bin/d16/spike5_rx_f801` | 17.9 KB | 703 bytes |
| `LR12` | `bin/lr12/spike5_rx_f801` | 14.3 KB | 699 bytes |

There are 32 KB and 2 KB. The linker allows 30,592 bytes of flash, so that the [boot loader](#update-over-rx-and-tx) always fits. Set it in [`alire.toml`](alire.toml), under
`[configuration.values]`:

```toml
spike5_rx_f801.Protocol = "D16"
```

`make spike5_rx_f801` then builds that variant; Alire refuses any other value. To build one whatever is set there:

```bash
make spike5_rx_f801-d16
```

`-d8`, `-lr12` and `-auto` work alike. All of them store bindings in the same way, so `Auto` goes on with what one of the others
has stored. But the fuses of our board let the programmer erase the EEPROM together with the program (`EESAVE` is not
set): there, **bind again after every flashing with the programmer**. An update through the boot loader keeps the binding.

If the supply fails while a new binding is stored, the old one is still there.
A binding that an earlier firmware has stored (before the two places in the [table below](#variants-of-d16)) is still used. The next binding is
stored in the new way, and the old one stays where it was: if you go back to that firmware, it uses the old one.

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
from the receiver with the programmer; `python3 tools/avr_isp.py --port PORT read --eeprom FILE`
makes a file of the EEPROM. The file identifies your transmitter and holds its failsafe settings, so do not publish it.

There are two places for the binding, written in turn. Each begins with the number of the turn: 1, 2, 3, 1 and so on. The later
one counts; 1 comes after 3. The [failsafe settings](#failsafe) have two places of their own, from 0xC0 and from 0xE9 on.

| | Turn at | Variant at |
|---|---|---|
| first place | 0x40 | 0x75 |
| second place | 0x79 | 0xAE |
| firmware of before the two places, if both are empty (0xFF) | none | 0x33 |

| Variant byte | Meaning |
|---|---|
| 8 | EU, version 1 |
| 10 | EU, version 2 |
| 9 | FCC, version 1 |
| 11 | FCC, version 2 |

Add 4 if it is bound for channels 9 to 16, and take away 8 if without telemetry.

## Before you flash

1. Take propellers off, and disconnect servos and motor controllers from channels 5 to 7: they are the programming lines.
2. Use a programmer with 3.3 V levels, and supply the receiver with 3.3 V from it. The programming lines go to the MCU directly, past the voltage regulator, and the radio chip takes 3.6 V at most. [Spike 7](../spike7_avr_isp/README.md) makes one out of an ESP8266 devkit, and describes the wiring.

Flashing replaces the original firmware, and we know of no way to read that out first if its lock bits are set.

The best image for this one time has the [boot loader](../rx_f801_boot/README.md) too. After that you need neither the programmer nor the
RESET pad:

```bash
make rx_f801-combined
```

```bash
python3 tools/avr_isp.py --port PORT write rx_f801_boot/bin/firmware_and_boot_loader.hex --erase --with-boot-loader
```

Then bind.

## Update over RX and TX

**This has worked several times on the board**, with a CP2102N adapter: 5 to 6 seconds each, and the binding was still there. Most times it was
`programmer` alone, started again and again until the receiver was switched on.
An ESP8266 devkit as the adapter got no answer from the loader; we have not found out why.

**Wiring.** You need a serial adapter with **3.3 V levels**. The board has a voltage regulator, but only in its supply: RX and TX go to the MCU,
which runs at 3.3 V. An adapter with 5 V levels is not acceptable, also if the receiver is supplied with 5 V: it can
destroy the MCU, and through the MCU's supply the radio chip.

| Adapter | Receiver |
|---|---|
| GND | GND |
| TX | pad RX, through a resistor of about 4.7 kOhm |
| RX | pad TX |

The receiver has its own supply, one that you can switch. The resistor is there because the adapter's TX is high when idle: without the resistor the
receiver may live on that line alone, and switching its supply on is then no power-up for it. Check once: with the adapter connected and the
supply off, the LED must be dark.

**Steps.**

1. `make rx_f801-update`. This makes `rx_f801_boot/bin/firmware_update.hex`. The loader takes no other HEX file: this one has a checksum in it.
2. Take propellers off. Switch the receiver's supply off, and short channel 8 to GND, as for binding.
3. Start the tool:

   ```bash
   programmer --board uno --port PORT rx_f801_boot/bin/firmware_update.hex
   ```

4. Switch the supply on **within 6 seconds**. The tool says when it writes; that takes about 4 seconds.
5. The LED is on without flashing: the new firmware has started, and is ready to bind, because of the jumper. You need not bind.
6. Switch off, remove the jumper, switch on. The old binding is still there.

The other way round works too: switch on, then start `programmer` within 2 seconds.

With avrdude, only the other way round: switch on, then start it within 2 seconds. It is not tried; the simulator only imitates its commands.

```bash
avrdude -c arduino -p m328p -P PORT -b 115200 -D -U flash:w:rx_f801_boot/bin/firmware_update.hex:i
```

**If the LED goes on flashing evenly, four times a second,** there is no complete firmware: the upload broke off, or its checksum was wrong.
Do it again. It waits for as long as it takes, and you need no jumper for that. Believe the LED and not the tool:
`programmer` does not look at the loader's last answer, and says "Written and compared" even then.

The flashing also means: the receiver never starts half a firmware.

## Use

- **Bind:** short channel 8 to GND, power up, start binding on the transmitter. With the boot loader, the LED flashes evenly for 3 seconds first. Then it is on, and goes off when the binding is stored, after 1 to 10 seconds; LR12 is searched for last, after about 7. Then it flashes what was found, see below. Remove the jumper, power up again.
- **Fly:** the LED is on while the transmitter is heard.
- **Failsafe:** no servo pulses before the first packet. Once the transmitter has been silent for a second, what is set there: see [Failsafe](#failsafe).
- **Two flashes a second:** nothing is bound.
- **Ten flashes a second, a flicker:** the radio chip does not answer. It is dead, or a line to it is broken. Binding cannot help. The receiver tries the chip again every second.
- **On, with a short gap every second:** the transmitter is heard, but the receiver has restarted itself since it was switched on. Find out why before you fly again: see [Watchdog](#watchdog).

| LED | Meaning |
|---|---|
| four flashes a second, evenly | the boot loader waits for an update: for 3 seconds with the jumper, or because there is no complete firmware |
| on, with the jumper | binding |
| on, with two short flashes from time to time, with the jumper | the binding could not be stored: the EEPROM is worn out. Binding starts again |
| one flash every four seconds, with the jumper | bound, D8 |
| two flashes every four seconds, with the jumper | bound, D16 (8 channels, or the transmitter is still binding) |
| three flashes every four seconds, with the jumper | bound, D16, and the transmitter sends channels above 8 too |
| four flashes every four seconds, with the jumper | bound, LR12 |
| on | the transmitter is heard |
| on, with a short gap every second | the same, but the watchdog has restarted the receiver since power-up |
| off | the transmitter is not heard |
| two flashes a second | nothing is bound (or, with a firmware for one protocol, for another one) |
| ten flashes a second | the radio chip does not answer |

The flashes tell what the receiver hears, so they go from two to three when the transmitter has left its bind mode and
is set to 16 channels. With the jumper on, no servo gets pulses, but telemetry works already.

Four flashes for LR12 come as a group, with a long pause behind them. The boot loader flashes evenly, without a pause.

Not there yet: CPPM and S-Bus output, hub telemetry, the analogue telemetry inputs, RSSI output
([TODO.md #16](../../TODO.md)).

### Failsafe

What the receiver does when it has not heard the transmitter for a second is set on the transmitter, for each channel. That works with D16.
A D8 transmitter sends no such settings, so with D8 there are no pulses.
With LR12 it is not known whether the X-Lite sends them, so there are no pulses either, **whatever is set on the transmitter.**

| *Failsafe* on the transmitter | Transmitter lost in operation | Lost, and the watchdog has restarted the receiver meanwhile | Receiver switched on, transmitter not heard yet |
|---|---|---|---|
| *No pulses* | no pulses | no pulses | no pulses |
| *Hold* | the last values, for as long as it takes | no pulses: there is nothing to hold | no pulses |
| *Custom* | the values that are set | the values that are set, after a second | no pulses |
| *Receiver* | no pulses | no pulses | no pulses |
| *Not set* | no pulses; after another setting see below | no pulses | no pulses |

**To set it,** switch both on, change *Failsafe* on the transmitter, and wait. The transmitter sends the settings every 10 seconds, all of them within
0.15 s. If one of these packets is lost, the receiver keeps what it had and waits for the next time. **So wait for 20 seconds,
then switch the transmitter off and see what the servos do. Propellers off.** You need not bind again.

- ***Receiver* is the same as *No pulses*.** With both, the X-Lite sends "no pulses" for all channels. The receiver cannot tell them apart, and has
  no settings of its own.
- **Custom values can start a motor.** The receiver puts out what is set. For the channel of a motor controller, set the value at which the
  motor stands still, or *No pulses* if the controller stops by itself without a signal. Try it.
- **The settings are stored,** so they count as soon as the transmitter has been heard once, also before it has sent them again. The first change after
  switching on is stored at once, a further one up to two minutes later, so that the EEPROM does not wear out. If you switch the receiver off
  before, it starts with the older settings the next time, until the transmitter sends the new ones.
- **Going back to *Not set*:** if the transmitter then stops sending settings, the receiver forgets the old ones after 8,000 packets, 72 seconds. We have
  not measured whether the X-Lite stops. To be sure, set *No pulses*.
- **Binding clears them.** Settings also count only for the transmitter that sent them.
- **All eight channels of a bank must have a setting,** except those that the transmitter does not have. If it leaves one out, there are no pulses.
- **After a brown-out** the receiver does the same as after switching on, as it cannot tell the two apart: no pulses until the transmitter is heard.

Why it is like that: [Rationale §6.12](../../RATIONALE.md#612-failsafe-values-from-the-transmitter).

### With an X-Lite

On the X-Lite (OpenTX 2.3; the names are those of its small display):

1. Open the model's settings, page *SETUP*, and go to *Internal RF*.
2. *Mode*: `D16`.
3. *Ch. Range*: `CH1-8` or `CH1-16`.
4. *RxNum*: any number. The receiver keeps it, and later ignores the transmitter if another number is set.
5. Short channel 8 of the receiver to GND and switch its supply on. A reset is not enough. The LED is on, with the boot loader after 3 seconds.
6. Select *[Bnd]*, and in the menu that opens *Ch1-8 Telem ON*. *Ch9-16* makes the receiver put out channels 9 to 16, *Telem OFF* makes it silent. The receiver obeys both.
7. Wait until the receiver's LED gives two or three flashes every four seconds. Then leave binding on the transmitter.
8. Switch the receiver off, remove the jumper, switch it on. The LED is on once it hears the transmitter.
9. On the page *TELEMETRY*, choose *Discover new sensors*. *RSSI* and *RxBt* appear.

If the LED stays on for more than fifteen seconds in step 7, the receiver hears nothing that it
understands. Keep a metre between the two, and check *Mode* again.

### With an X-Lite in LR12

As above, with these differences. **This has not been tried yet.**

- *Mode*: `LR12`. Best make a new model for it: the receiver keeps one binding only, so a model with D16 has to be bound again afterwards.
- The LED gives four flashes every four seconds.
- There is no telemetry, so leave out step 9.

### With an X9D Plus

As above, with these differences:

- *Mode* `D8` exists with international firmware only. It has no *Ch. Range*, no receiver number and no question about channels or telemetry while binding. The LED gives one flash every four seconds.
- *Mode* `D16` works as on the X-Lite: two or three flashes.
- In D8, the transmitter shows *RSSI*. *A1* and *A2* are 0: the receiver does not measure anything there yet.

### Compared with an original receiver

- **Failsafe** can only be set on the transmitter. There is no button for it, so *Receiver* means no pulses.
- **Telemetry** is the signal strength (*RSSI*) and the receiver's supply (*RxBt*); none in LR12, as with FrSky's L9R. There are no sensors behind an S.Port. *RxBt* is the voltage at the MCU, about 3.3 V and not that of the battery, and only good to 10 %: the MCU compares it with a reference that is no better.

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

The same day, with the image of `make spike5_rx_f801-hang_test`, which speaks both protocols, and *Ch. Range* `CH1-8`:

| | Seen |
|---|---|
| Binding | at once: D16 is detected. Then three flashes, where two were expected; the [rule](#8-or-16-channels) has been changed since |
| Watchdog | a restart every 10.6 s; the pulses are away for 0.35 to 0.41 s each time, and return without a new binding; the LED shows the short gaps |

The widths come from slow sampling and are good to about 0.2 ms. The second after which failsafe should set in is too short for that measurement.

Later that day, with the [boot loader](../rx_f801_boot/README.md):

| | Seen |
|---|---|
| Image with firmware and boot loader, written with the programmer | runs, binds |
| Boot loader with the jumper | the LED flashes for 3 seconds |
| Another firmware over RX and TX | 5.3 s, "Written and compared"; it runs, and the binding is still there |

That other firmware was one that also reports each packet over the pad TX. From its logs, about a metre apart:

| | `CH1-8` | `CH1-16` |
|---|---|---|
| Values marked as channels 9 to 16 | all 0 | never 0 |
| Packets lost | 3.6 to 3.9 %, nearly all single; 12 of the 47 radio channels lose 10 % or more, about 15 none | the same |
| Replies that the transmitter did not confirm | 13 % | 17 % |

With the present rule for [8 or 16 channels](#8-or-16-channels), the LED gives two flashes with `CH1-8` and three after changing to `CH1-16`.
With the present time of the reply (below), the X-Lite's telemetry was steady while we watched it, a minute or so; before, it was lost now and then.

In the evening, the first firmware that keeps its binding in the [two places](#variants-of-d16), written over RX and TX:

| | Seen |
|---|---|
| The binding that the firmware before had stored, in the old format | found; no new binding was needed |
| Binding again | works |

Then the failsafe settings, from a log of 150 seconds with `CH1-16`, while they were changed on the X-Lite. This was the firmware that
reports packets; the one that obeys the settings has run in the simulators only:

| *Failsafe* on the X-Lite | Sent for each of the 16 channels |
|---|---|
| *No pulses* | 0 |
| *Hold* | 2047 |
| *Custom*, all in the middle | 1024, as for a stick in the middle |
| *Receiver* | 0 |
| not set (earlier logs, 180 seconds) | nothing |

They came every 9.6 to 9.9 s, in 16 packets within 0.15 s: one channel in each, first 1 to 8, then 9 to 16. The other seven values in such a packet
are those of the sticks. In 3 of 15 times, one of the 16 packets was lost.

**Replies that are not confirmed.** Each reply asks for the transmitter's next packet by number, and its own number should move on. When it does
not, the transmitter has probably not heard the reply. The next reply says the same again, so nothing is lost but one report of the signal strength.

- Our numbers are not the cause. They are what Betaflight sends, also after a lost packet and after a restart of the
  numbering, and the missing confirmations are spread evenly over all numbers and all radio channels.
- The time was. The reply left 1.52 to 1.57 ms after the packet (simulator), and that is just too early for the X-Lite. A test firmware
  that changed the time from packet to packet showed it, in one log of 90 seconds:

  | Reply due after | Not confirmed |
  |---|---|
  | 1.45 ms | 542 of 2222, 24 % |
  | 1.60 ms | 3 of 2206, 0.1 % |
  | 1.75 ms | 4 of 2211, 0.2 % |
  | 1.90 ms | 4 of 2218, 0.2 % |

  It leaves a little after it is due. Now it is due after 1.75 ms. The time made no difference to the packets lost, 5.8 % in this log.
- Once, for 9 seconds, hardly any reply was confirmed, while the packets went on arriving. This is not explained. The receiver was still
  wired to the devkit then, and somebody was handling the transmitter.

**Not tried:** the failsafe settings on the board; custom values other than the middle; what the X-Lite sends when it goes back to *Not set*; channels 3, 4 and 8, a servo, a supply of 5 V, distance, hours of operation, ACCST version 2, FCC,
D8, LR12, and avrdude.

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
| The program runs, but hears no packets, as the radio chip has lost its settings | no restart: [failsafe](#failsafe) after 1 s, and the radio is set up again every 10 s |
| The radio chip does not answer when it is set up | no restart: failsafe, or no pulses if the transmitter has not been heard before; 10 flashes a second, tried again every second |
| A servo output or its setting is damaged, or a wrong value is in memory | **not noticed** |

In the simulator, a hang ends the pulses after 0.23 to 0.27 s; the pulses are back 0.4 s after the restart. On the
board, add 65 ms that the processor waits after every reset, and the tolerance of the watchdog's oscillator: the data
sheet names typical times and no limits. The program needs 87 ms at most between two signs of life, a third of
the time-out.

After a restart nothing is output until the transmitter is heard, or until custom [failsafe](#failsafe) values set in a second later. **The receiver never binds after a restart,** even if a
servo or a wire pulls channel 8 low at that moment: binding takes a power-up. The same goes for a reset by the RESET
pad, so after flashing, switch the supply off and on to bind. If channel 8 is at GND all the time, it gets no pulses.

**Supply.** The board has a voltage regulator between the supply pins and the MCU. Measured behind it: 3.3 V with the usual 5 V at the pins,
3.2 V if the board is fed with 3.3 V. Both are within the 3.6 V that the radio chip takes. We do not know the regulator's type, nor
the highest voltage it takes, and no servo has been connected yet.

With the fuses that our board has (extended fuse `FF`), the brown-out detector is off: nothing stops the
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

in [`ada-machine-spikes/`](..). The second needs simavr (`nix-shell` in `sim/avr/`). It builds all variants, and lets
each meet every transmitter that it speaks with: D8, D16 of the four kinds with 8 and 16 channels, and LR12.
`make sim-boot` does the same for the [boot loader](../rx_f801_boot/README.md).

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

For LR12:

- Transmitter: DIY-Multiprotocol-TX-Module, [`FrSkyL_cc2500.ino`](https://github.com/pascallanger/DIY-Multiprotocol-TX-Module/blob/master/Multiprotocol/FrSkyL_cc2500.ino). We know of no open receiver
- The [log](#lr12-as-an-x-lite-sends-it) of an X-Lite's packets, which confirms the coding, the checksum and the order of the values. It identifies the transmitter, so it is not published here

For the board:

- Radio chip: TI, [CC2500 data sheet](https://www.ti.com/lit/ds/symlink/cc2500.pdf)
- Board: flashing guides [1](https://frskytaranis.forumactif.org/t3660-flashage-rx-f801-et-f802), [2](https://sgm.siedlce.pl/index.php/warsztat/wyposazenie/rxf801)
