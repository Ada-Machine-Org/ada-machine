# Boot loader for the RX-F801

Takes a new firmware over the serial line, on the pads RX and TX. It is made for [spike 5](../spike5_rx_f801/README.md),
where you find [how to use it](../spike5_rx_f801/README.md#update-over-rx-and-tx). This page is about how it works.

> **It has run on an RX-F801** on 31 December 2026: it waited with the jumper, took a firmware over a CP2102N adapter in 5.3 seconds,
> and started it; the binding was kept. This was done three times, twice with our `programmer` alone. avrdude has not been tried on the board. An ESP8266 devkit as the adapter got no answer; the reason is not known.

It has 1.7 of the 2 KB from 0x7800 on, where the chip starts if the fuse `BOOTRST` is programmed. On our board it is.

## When it waits for an upload

| Start | | Time that it adds |
|---|---|---|
| after a restart by the watchdog, the brown-out detector or the RESET pad | starts the firmware | less than 0.1 ms |
| after switching on | the same | less than 0.1 ms |
| after switching on, channel 8 at GND | waits 3 seconds for an upload, then starts the firmware | 3.0 s |
| whatever the cause, no complete firmware is there | waits for an upload, as long as it takes | |

Why the jumper: a short loss of supply in flight looks the same as switching on. A tool needs more than two seconds to be
heard for sure, and a receiver must not be away for that long. See [Rationale §6.10](../../RATIONALE.md#610-a-boot-loader-that-waits-for-a-jumper-not-for-a-time).

If channel 8 has a servo that holds its line low for a moment, the look takes up to 3 ms, and no more: only a line that is low all
that time counts.

## What it does not do

- It never writes at 0x7780 and above, except its own mark at 0x7780. The flash is changed in one place in the code, and GNATprove shows that the address is always below 0x7800.
- It has no code that writes fuses, lock bits or the EEPROM. **The binding survives an update.**
- It does not touch servo outputs. They stay inputs, without a pulse. While it waits, the radio chip is deselected.
- It leaves `MCUSR` as it is, so the firmware still learns why it was started.
- It does not run half a firmware, wherever an upload breaks off: see below.

## Is the firmware complete?

The page at 0x7780 has a mark, 8 bytes: `Ada ok`, CR, LF. Without it nothing is started.

1. Before the first change, the loader erases the mark.
2. It writes the pages as they come.
3. At the tool's last command it reads the whole firmware and computes its checksum (CRC-16). Only if that is right, it writes the mark.

Length and checksum are in the firmware itself, in the place of an interrupt vector that is not in use (0x64 to 0x67). `tools/avr_image.py`
puts them there. So **a plain HEX file from the linker is not accepted**; `make rx_f801-update` makes the right one.

The mark tells that an upload was complete. The checksum is not looked at again at each start.

## Protocol

STK500 version 1 as the Arduino Uno's loader speaks it, at 115200 baud, 8N1. The chip's rate is 2.1 % too high (16 MHz / 8 / 17). That is
the Uno's error too. Without double speed it would be 3.5 %.

RX and TX go to the MCU directly, and it runs at 3.3 V, whatever is at the supply pins: the board's voltage regulator makes 3.3 V of 5 V. So
the adapter needs 3.3 V levels.

A sensor or nothing at all may be at RX. So the loader changes nothing before it has seen this, without a mistake in between: `0`, `P`, and
a complete write command with size, address, kind of memory and end mark. After anything else it is deaf until the next `0`, and gives no
answer. Only commands after `P` make it wait longer than 3 seconds.

The serial line has no checksum. A byte that arrives wrong without the chip noticing is found at the end, by the checksum of the whole
firmware. Then the tool may say that all is well, but the LED goes on blinking.

## Build and test

In [`ada-machine-spikes/`](..):

```bash
make rx_f801-combined
```

| Target | File in `rx_f801_boot/bin/` | For |
|---|---|---|
| `rx_f801-combined` | `firmware_and_boot_loader.hex` | the programmer: spike 5 and the loader |
| `rx_f801-loader` | `boot_loader.hex` | the programmer: the loader alone, which then waits for a firmware |
| `rx_f801-update` | `firmware_update.hex` | the loader: spike 5 |

The linker stops if the loader has more than 2 KB, or spike 5 more than 30,592 bytes (30 KB less the page with the mark).

```bash
make sim-boot
```

runs the images in simavr ([`sim/avr/boot_harness.c`](../sim/avr/boot_harness.c)): every cause of a reset, uploads as our `programmer` and as avrdude
send them, the supply gone at each change of the flash, noise, a sensor's data, commands that it must refuse. `make test` runs the protocol
with simulated flash. `make gnatprove-rx_f801_boot` proves it.

**Assumed, not tested:**

- simavr replaces a whole page and knows no time for that, so the harness has its own model of writing the flash, after the data sheet.
- Nothing here knows how good the serial line is with the real 2.1 %. With one adapter (CP2102N) it was good enough.
- avrdude's commands are imitated. avrdude itself has not been tried; our `programmer` has, through a pseudo-terminal.

Outside SPARK: `ATmega328P.Flash.Load` and `.Store` in the HAL (the instructions `LPM` and `SPM`), `Boot_Board.Start_Program` (a jump to
0), and `src/start.S`, two instructions.

## Sources

- Atmel, AVR061, *STK500 Communication Protocol*
- Microchip, *ATmega48A/PA/88A/PA/168A/PA/328/P* data sheet, chapter *Boot Loader Support*

No code was taken from other boot loaders.
