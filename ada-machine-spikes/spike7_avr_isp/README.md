# Spike 7: an ESP8266 devkit as AVR programmer

This firmware turns a bare ESP8266 devkit (ESP-12 module with a USB socket) into an in-system programmer for the
ATmega328P that works with **3.3 V**. Its first use is the receiver of [spike 5](../spike5_rx_f801/README.md),
whose radio chip takes 3.6 V at most. The tool for the computer is [`tools/avr_isp.py`](../tools/avr_isp.py).
The design is described in [SPIKES.md, Appendix G](../../SPIKES.md#appendix-g--spike-7-an-esp8266-devkit-as-avr-programmer).

> **It has worked on hardware** (31 December 2026): on the bare devkit it answered as described below. It has identified
> an RX-F801 (signature `1E 95 0F`, fuses low `FF`, high `DA`, extended `FF`, lock bits `FF`), read its flash twice with
> the same result, erased it, and written and compared the 9492 bytes of spike 5. One chip, one erase.

## What it does not do

The firmware refuses these, whatever program is on the computer:

- **Write fuses or lock bits.** It has no such instruction. A wrong fuse can make a chip unreachable for this kind of programmer.
- **Write the EEPROM.**
- **Erase or write a chip** that does not say it is an ATmega328P or ATmega328. Reading works with any.
- **Write a page before an erase in the same session, or twice after it.** Writing by ISP does not erase, unlike the Uno's boot loader.
- **Hold the lines** longer than 5 seconds without a command from the computer, or after a crash.

Erasing takes the original firmware with it, and usually the EEPROM. If its lock bits are set, nobody can read it out first.

## Wiring

| Devkit | | ATmega328P | on the RX-F801 |
|---|---|---|---|
| D7 (GPIO13) | MOSI | PB3 | signal pin of channel 5 |
| D6 (GPIO12) | MISO | PB4 | signal pin of channel 6 |
| D5 (GPIO14) | SCK | PB5 | signal pin of channel 7 |
| D1 (GPIO5) | RESET | PC6 | solder pad beside the MCU |
| 3V3 | supply | VCC | see 3. below |
| GND | | GND | GND |

The names D1 and D5 to D7 are the usual ones on such boards; some print the GPIO numbers instead. In the code:
[`src/isp_wiring.ads`](src/isp_wiring.ads).

1. **Write the firmware to the devkit first**, with nothing connected to its pins.
2. **Disconnect everything else from the receiver:** servos, motor controllers, battery. Propellers off.
3. **One supply only, the devkit's 3V3.** Never the devkit's VIN. The receiver has a voltage regulator between its supply pins and the ATmega328P: measured on our board, 3.2 V arrive at the MCU from 3.3 V, and 3.3 V from 5 V. So the receiver as such can live on 5 V, but the programming lines go to the MCU directly, and with one supply for both sides their levels always fit.
4. Connect while the devkit is without power, GND first. Keep the wires short, 20 cm at most.
5. While the LED is on, the ATmega328P is in programming mode: do not pull a wire.

The devkit only pulls RESET low or lets go of it, and the pull-up in the ATmega328P raises it. Outside of a session all
four lines are inputs, or let go. Between power-on and the start of the firmware, the ESP8266 has weak pull-ups on D5 to D7.

## Build

In [`ada-machine-spikes/`](..):

```bash
make cross-esp8266-spike7
```

The image is `spike7_avr_isp_board/bin/spike7_avr_isp.bin`. Compiler and runtime are those of [spike 6](../spike6_az_envy/README.md#the-images).

```bash
programmer --board esp8266 --port PORT spike7_avr_isp_board/bin/spike7_avr_isp.bin
```

This replaces what is on the devkit. If it has been in use, its flash can contain the name and password of your WiFi:
keep a copy, if you make one, to yourself.

`make test` runs the firmware against a simulated ATmega328P, and the tool against that through a pseudo-terminal.
`make gnatprove-spike7_avr_isp` proves it.

## Use

```bash
python3 tools/avr_isp.py --port PORT identify
```

```bash
python3 tools/avr_isp.py --port PORT read --flash original.bin --eeprom original.eep
```

```bash
python3 tools/avr_isp.py --port PORT write IMAGE.hex --erase
```

An image with the [boot loader of the RX-F801](../rx_f801_boot/README.md):

```bash
python3 tools/avr_isp.py --port PORT write IMAGE.hex --erase --with-boot-loader
```

- **`identify`** shows signature, fuses and lock bits with their meaning, and what of them does not fit spike 5. It changes nothing in the chip's memory. It does restart the chip. If the fuses let the chip start in the boot section, as on our RX-F801, it says whether there is a loader. If there is none, spike 5 works nevertheless: the processor runs through the empty section to address 0 in less than 0.2 ms.
- **`read`** needs one of the two files or both, and does not overwrite any. If the lock bits protect the chip, it says so and writes none. The contents can include settings and identifiers of the owner, on a receiver at least the binding to a transmitter: do not pass them on without a look.
- **`write`** erases, writes, reads back and compares. Page 0 comes last, after all others have been compared. If something goes wrong, it erases the chip again: an empty page 0 alone does not stop an AVR, which runs through empty flash into whatever comes next. If that does not work either, it says so. Then do not use the device before a `write` has succeeded.
  It also erases a boot loader, and warns before. Without `--with-boot-loader` it refuses an image that reaches into the boot section; with it, it wants a start at 0x7800 and fuses that let the chip start there.
- **`check IMAGE.hex`** looks at an image only: checksums, size, and whether a jump is at address 0.

Exit status: 0 done, 1 did not work, 2 wrong call or unfit image, and nothing was touched.

Whole flash: about 20 seconds to read. Spike 5: about 10 seconds to write and compare.

The image of spike 5, after `make spike5_rx_f801`, in `spike5_rx_f801/`:

```bash
alr exec -- avr-objcopy -O ihex -R .eeprom bin/spike5_rx_f801 bin/spike5_rx_f801.hex
```

To write back a flash that `read` has saved, make a HEX file of it, also in `spike5_rx_f801/`. The EEPROM
cannot be written back.

```bash
alr exec -- avr-objcopy -I binary -O ihex ../original.bin ../original.hex
```

Other programs that speak STK500 version 1 can read with this firmware, but not write: they erase through the command
`UNIVERSAL`, which only reads here.

| LED | Meaning |
|---|---|
| short flash every two seconds | ready |
| on | the ATmega328P is in programming mode |

## First run

**1. The bare devkit**, nothing connected. `identify` has to end with this, and exit status 1:

```text
avr_isp: no answer from the chip: look at the wires, at its supply and its clock.
```

This is the right result there. It shows that the image starts, that serial port and clock are right, and that the tool
recognises the firmware. The same by hand, at 115200 baud, all numbers hexadecimal:

| Send | Answer | |
|---|---|---|
| `30 20` | `14 10` | synchronised |
| `41 A0 20` | `14 37 10` | this is the firmware of spike 7 |
| `50 20` | `14 13` after about 0.3 seconds, the LED is on for that time | nobody there |
| `41 A1 20` | `14 03 10` | the reason: no answer from the chip |
| `52 20` | `14 11` | no erasing without a chip |

After opening the port, the ESP8266 may start again and send some bytes at another baud rate first.

**2. The same with GPIO5 connected to GND.** Now `identify` says `RESET stays low: a short circuit, or no supply`. This
shows that the firmware sees its RESET line.

**3. With the receiver**, `identify` only. Look at the signature (`1E 95 0F`), the fuses and the lock bits. Then
`read`, if the lock bits allow it. `write` comes after that, and only if you can do without the original firmware.

- **No answer, although everything is connected:** supply at the MCU, GND, MISO and MOSI swapped, no contact at the RESET pad. The chip needs its clock for programming too: if its fuses ask for an external clock that is not there, it does not answer.
  Two of these happened to us. A clamp on the RESET pad slips easily; for writing, solder a wire. And the wires were on
  the wrong channels: other firmware may put out servo pulses on every channel, so a wrong pin shows life too. Count
  from channel 8, the one with the bind jumper.
- **`the chip does not answer any more`:** a loose contact, or wires that are too long.
- **`ADA-MACHINE-CRASH: ...`** at the serial port: the firmware has failed. The lines are let go before that text.

## Sources

- Protocol: Atmel, AVR061, *STK500 Communication Protocol*
- Chip: Microchip, *ATmega48A/PA/88A/PA/168A/PA/328/P* data sheet, chapter *Memory Programming*, sections on fuses, lock bits and serial downloading; Atmel, AVR910, *In-System Programming*

No code was taken from other programmers.
