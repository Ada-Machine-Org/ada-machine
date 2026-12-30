# Spike 6: temperature, humidity and gas on the AZ-Envy

The AZ-Envy of AZ-Delivery is a small board with an ESP8266 (module ESP-12F), a Sensirion SHT30 for
temperature and humidity, and an MQ-2 gas sensor. This program reads both sensors about every two seconds
and reports over the serial port. No WiFi.
The design is described in [SPIKES.md, Appendix F](../../SPIKES.md#appendix-f--spike-6-two-sensors-on-the-az-envy).

> **Nothing here has run on a board, and there is no image for the board yet.** The program is compiled for
> the computer you build on, proved, and its drivers are tested against simulated sensors. See
> [What an image needs](#what-an-image-needs).

> **This is not a gas alarm.** The MQ-2 is uncalibrated, slow and sensitive to humidity. For gas, smoke and
> carbon monoxide use an approved detector.

## Pins

The manufacturer's documents could not be read. "Reported" means that independent community projects for this
board agree; "module" that it holds for every ESP-12F.

| ESP8266 | Goes to | Known from |
|---|---|---|
| GPIO4 | SHT30, SDA | reported |
| GPIO5 | SHT30, SCL | reported |
| A0 (TOUT) | MQ-2, output, through a divider | reported; the divider's values are **unknown** |
| GPIO2 | LED on the module, on when low | module |
| GPIO0 | button FLASH, low when pressed | reported |
| GPIO1 | serial output (TX), 3.3 V | module |
| GPIO3 | serial input (RX), 3.3 V | module |
| GPIO6 to GPIO11 | flash memory with the program | module; the program cannot name them |

- The SHT30's address is reported as 0x44, by one project as 0x45. The program tries both.
- No project found a pin that switches the MQ-2's heater: it runs as long as there is power.
- One project subtracts 6 degrees from the temperature, because the MQ-2 warms the SHT30. This program reports what the sensor says.

In the code: [`src/envy_wiring.ads`](src/envy_wiring.ads).

## Before you connect anything

1. **The serial pins carry 3.3 V.** Set a USB adapter to 3.3 V. 5 V can destroy the ESP8266.
2. The USB socket of the board is reported to supply power only, so the program goes in, and the text comes out, through an adapter. GND goes to GND. For the data lines, one project reports that the labels of the board are those of the adapter: **TX to TX and RX to RX**, not crossed as usual. We have not checked it. If the boot loader does not answer, swap the two. Do not connect the adapter's supply pin while the board has power from USB.
3. The MQ-2 gets hot, and its heater takes up to 0.8 W.

## What it does

| LED | Meaning |
|---|---|
| one short flash per round | both sensors answer |
| two flashes | the SHT30 does not answer or its data is wrong |
| three flashes | the MQ-2 gives no usable voltage |
| on all the time | the MQ-2's resistance is below half of what it is in clean air |

The MQ-2 is ignored for the first 60 seconds. Its data sheet asks for more than 24 hours. Then the air is
taken for clean, and the sensor calibrated on it. Holding FLASH for a round (two to three seconds) calibrates
it again. Do not hold it while you switch on: the ESP8266 then waits for a new program.

The serial port (115200 baud, 8N1) carries log records of 7 bytes, not text:

```bash
python3 ../tools/decode_log.py capture.bin
```

Before the program starts, the ESP8266's own boot loader writes a few lines at 74880 baud. They look like
garbage at 115200, and the decoder reports them as stray bytes.

## Build and test

In [`ada-machine-spikes/`](..):

```bash
make spike6_az_envy
```

```bash
make test
```

```bash
make gnatprove-spike6_az_envy
```

The first compiles for this computer; the result would crash if started, since the registers are not there.
The second tests the drivers against simulated sensors.

**Test mode** (`-XADA_MACHINE_TEST_MODE=on`): the program tries both ways of reading the SHT30 three times,
switches its heater on and off, reads the ADC three times, writes `ADA-MACHINE-TEST: PASS` or
`ADA-MACHINE-TEST: FAIL <code>`, and stops; the LED is on after a pass. The codes are in
[`test_on/test_run.ads`](test_on/test_run.ads).

## What an image needs

1. GNAT-LLVM with LLVM's (experimental) Xtensa back end. The build that [`tools/gnat_llvm.py`](../tools/gnat_llvm.py) downloads does not have it: `No available targets are compatible with triple "xtensa-unknown-none-elf"`.
2. The runtime `light_esp8266` from this repository's branch `rts` (`runtimes/leaves/`). It sets the clocks this program relies on: PLL on, bus 80 MHz. It has run in a simulator only.
3. An entry for the core in `CORES` of `tools/gnat_llvm.py`: `--target=xtensa-none-elf -mcpu=esp8266 -mforced-atomics`.
4. A crate `spike6_az_envy_board`, built like [`spike1_pico_board`](../spike1_pico_board/): this crate's sources with the runtime's project files.
5. `esp_image.py` from the same branch, which turns the ELF file into a flash image.

To flash, hold FLASH while the board gets power (GPIO0 low at reset), then:

```bash
runtimes/tools/esp_image.py --chip esp8266 spike6_az_envy.elf spike6_az_envy.bin
```

```bash
programmer --board esp8266 --port /dev/cu.usbserial-X spike6_az_envy.bin
```

`programmer` is our own tool, in `tools/programmer/` of the repository [ada-web-ide](https://github.com/Ada-Machine-Org/ada-web-ide), branch `programmers`. It has not written to an ESP8266 yet.

This replaces the program that is on the board. To keep it, read it out first. Our tool cannot do that, but Espressif's can; for 4 MB of flash:

```bash
esptool --chip esp8266 read-flash 0 0x400000 original.bin
```

If the board has been in use, that file can contain the name and password of your WiFi: do not pass it on.

## Sources

- Chip: Espressif, ESP8266EX data sheet and ESP8266 Technical Reference; headers of [ESP8266_RTOS_SDK](https://github.com/espressif/ESP8266_RTOS_SDK). The ADC is not documented by Espressif: see [`esp8266_pac-sar_adc.ads`](../esp8266_pac/src/esp8266_pac-sar_adc.ads) for where its registers come from.
- SHT30: Sensirion, Datasheet SHT3x-DIS, version 7.1
- MQ-2: Hanwei, MQ-2 technical data
