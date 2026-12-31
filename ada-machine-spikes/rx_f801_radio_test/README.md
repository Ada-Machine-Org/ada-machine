# Test of the radio chip on an RX-F801

Does the CC2500 of an RX-F801 receiver still work, for example after somebody has flashed the board with 5 V? This
firmware for its ATmega328P finds out without a transmitter and without further wires. It stores what it finds in the
EEPROM and shows the verdict by the LED. It never transmits.

> Not run on a board yet, only on a simulated chip.

In [`ada-machine-spikes/`](..), with the [programmer of spike 7](../spike7_avr_isp/README.md) connected:

```bash
make rx_f801_radio_test
(cd rx_f801_radio_test && alr exec -- avr-objcopy -O ihex -R .eeprom bin/rx_f801_radio_test bin/rx_f801_radio_test.hex)
python3 tools/avr_isp.py --port PORT write rx_f801_radio_test/bin/rx_f801_radio_test.hex --erase
```

This replaces the firmware and erases the EEPROM with the binding. The test starts at once, and again whenever the chip
starts. Wait until the LED is no longer steadily on, about 5 seconds, then:

```bash
python3 tools/avr_isp.py --port PORT read --eeprom radio.eep
python3 tools/radio_report.py radio.eep
```

`read` does not overwrite a file: take another name each time. Reading restarts the chip, and so the test.
Save the flash with `read --flash` before the first `write`; how to write it back is in the README of spike 7.
The binding cannot be written back.

| LED | |
|---|---|
| on | the test runs; do not read yet |
| half a second on, half a second off | all checks passed |
| N short flashes, pause | check N was the first to fail |

| N | Check | It fails if |
|---|---|---|
| 1 | The chip answers | nobody drives SO, SO is stuck, the part number is not `80`, or one of 3000 answers is wrong |
| 2 | Registers and memory | a reset value differs from the data sheet, a value written is not read back, PATABLE or the fill level of the FIFO is wrong |
| 3 | Output GDO0 | the chip cannot drive it low and high |
| 4 | Crystal | it does not start, or is more than 0.1 % off 26 MHz |
| 5 | Synthesizer | one of 8 frequencies from 2400 to 2483 MHz does not lock, or the chip does not get into reception |
| 6 | Receiver | the signal strength never changes, stays below -118 dBm everywhere, or never falls below -30 dBm |

**What it cannot tell:**

- How well the chip receives. A receiver with a damaged input shows noise too. For a hint, keep a WiFi or Bluetooth device in use beside the antenna: some parts of the band should then reach clearly more than the noise, which is near -100 dBm.
- Whether it transmits.
- Whether the bytes in the FIFO are right. Without a radio link, they can only be counted.
- Whether a chip that passes will last. 5 V can also cause damage that shows later.

`make test` runs all of it against a simulated CC2500 that is sound, or broken in one of 27 ways, and the decoder with
the results. The pins are those of [spike 5](../spike5_rx_f801/README.md). Source: TI,
[CC2500 data sheet](https://www.ti.com/lit/ds/symlink/cc2500.pdf), SWRS040C.
