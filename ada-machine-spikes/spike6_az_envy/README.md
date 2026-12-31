# Spike 6: temperature, humidity and gas on the AZ-Envy

The AZ-Envy of AZ-Delivery is a small board with an ESP8266 (module ESP-12F), a Sensirion SHT30 for
temperature and humidity, and an MQ-2 gas sensor. This program reads both sensors about every two seconds
and reports over the serial port. No WiFi.
The design is described in [SPIKES.md, Appendix F](../../SPIKES.md#appendix-f--spike-6-two-sensors-on-the-az-envy).

> **Both images have run on an AZ-Envy and on a bare ESP-12 devkit** (30 December 2026), as predicted:
> [Results](#results). The MQ-2 has not been exposed to gas, and no value has been compared with an instrument.

> **This is not a gas alarm.** The MQ-2 is uncalibrated, slow and sensitive to humidity. For gas, smoke and
> carbon monoxide use an approved detector.

## Pins

The manufacturer's documents could not be read. "Reported" means that independent community projects for this
board agree; "module" that it holds for every ESP-12F. "Board" means that our program has shown it on an AZ-Envy.

| ESP8266 | Goes to | Known from |
|---|---|---|
| GPIO4 | SHT30, SDA | reported, board |
| GPIO5 | SHT30, SCL | reported, board |
| A0 (TOUT) | MQ-2, output, through a divider | reported, board; the divider's values are **unknown** |
| GPIO2 | LED on the module, on when low | module, board |
| GPIO0 | button FLASH, low when pressed | reported, board |
| GPIO1 | serial output (TX), 3.3 V | module, board |
| GPIO3 | serial input (RX), 3.3 V | module, board |
| GPIO6 to GPIO11 | flash memory with the program | module; the program cannot name them |

- The SHT30's address is reported as 0x44, by one project as 0x45. The program tries both.
- No project found a pin that switches the MQ-2's heater: it runs as long as there is power.
- One project subtracts 6 degrees from the temperature, because the MQ-2 warms the SHT30. This program reports what the sensor says.

In the code: [`src/envy_wiring.ads`](src/envy_wiring.ads).

## Before you connect anything

1. **The serial pins carry 3.3 V.** Set a USB adapter to 3.3 V. 5 V can destroy the ESP8266.
2. The USB socket of the board is reported to supply power only, so the program goes in, and the text comes out, through an adapter. GND goes to GND. The labels of the data lines are those of the adapter: **TX to TX and RX to RX**, not crossed as usual. One project reports it, and it agrees with what worked for us, see 3. If the boot loader does not answer, swap the two. Do not connect the adapter's supply pin while the board has power from USB.
3. **An ESP8266 devkit can be the adapter**, and this is what we used. Connect its `RST` to its own `GND`, so that its chip keeps quiet. Its pins have the labels of its chip, not of its USB converter, so here the lines are crossed: devkit `TX` to AZ-Envy `RX`, devkit `RX` to AZ-Envy `TX`, `GND` to `GND`. Its supply pins stay free. Wire it while both boards are without power.
4. The MQ-2 gets hot, and its heater takes up to 0.8 W.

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

If the program crashes, the image writes one line of text, `ADA-MACHINE-CRASH: ...`, and stops.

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

### The images

```bash
make cross-esp8266-spike6
```

This builds the crate [`spike6_az_envy_board`](../spike6_az_envy_board/), which has the runtime's settings and a crash report, and takes the program from here:

| File in `spike6_az_envy_board/` | |
|---|---|
| `bin/spike6_az_envy.bin` | the program |
| `bin/test/spike6_az_envy.bin` | test mode |

The files with the ending `.elf` beside them are for `llvm-objdump`. `make all`, `make cross` and `make test` do not need any of this. It takes:

- **Compiler**: GNAT-LLVM 16.1.8-dev with LLVM's Xtensa back end, as the crate `gnat_llvm` in an index that Alire knows (`alr show gnat_llvm`). The community index does not have it, and the compiler that [`tools/gnat_llvm.py`](../tools/gnat_llvm.py) downloads lacks this back end. The branch `rts` says in `runtimes/families/compiler.toml` from which source it is built.
- **Runtime**: `light_esp8266`, from the branch `rts` of this repository. [`fetch-runtime.sh`](../esp8266_support/fetch-runtime.sh) takes it out of a fixed commit and puts it into the ignored directory `esp8266_support/crates/`. That commit has to be there: `git fetch REMOTE rts`. Another one: `make cross-esp8266-spike6 RTS=<commit or branch>`.

**Test mode** tries both ways of reading the SHT30 three times, switches its heater on and off, reads the ADC three times, writes `ADA-MACHINE-TEST: PASS` or `ADA-MACHINE-TEST: FAIL <code>`, and stops; the LED is on after a pass. The codes are in [`test_on/test_run.ads`](test_on/test_run.ads). All of it takes less than 0.2 seconds, and every wait has a limit, so it ends without sensors too.

## First run

First on a bare ESP8266 board with a USB socket, if there is one (ESP-12 devkit, NodeMCU): it shows whether chip, clock and serial port work, without a sensor and without wiring. Then on the AZ-Envy. On both the test-mode image first. All commands are for the directory `ada-machine-spikes/`.

1. **Connect.** Devkit: USB, nothing at the pins. AZ-Envy: an adapter **set to 3.3 V**, GND to GND, TX to TX, RX to RX ([see above](#before-you-connect-anything)), and power through the board's own USB socket.
2. **Keep the old program**, if you want it back. Our tool cannot read it, Espressif's can:

   ```bash
   esptool --chip esp8266 read-flash 0 0x400000 original.bin
   ```

   If the board has been in use, that file can contain the name and password of your WiFi: do not pass it on.
3. **Write the image.** AZ-Envy: hold FLASH while the board gets power. The devkit usually does that by itself.

   ```bash
   programmer --board esp8266 --port PORT spike6_az_envy_board/bin/test/spike6_az_envy.bin
   ```

   `programmer` is our own tool, in `tools/programmer/` of the repository [ada-web-ide](https://github.com/Ada-Machine-Org/ada-web-ide), branch `programmers`.
4. **Listen, then restart the board** (RESET, or power off and on, without FLASH). The program says everything within the first 0.2 seconds. Stop with Ctrl-C:

   ```bash
   (stty 115200 raw; cat > capture.bin) < PORT
   ```

   ```bash
   python3 tools/decode_log.py capture.bin
   ```

The output begins with stray bytes, from the chip's own boot loader, which writes at 74880 baud. Then, in **test mode**:

| Line | Shows | If it is the last one |
|---|---|---|
| `Set_Up clock, serial port and pins` | the image starts, the bus runs at 80 MHz, the serial pins are right | setting up the converter stopped the chip, the one step without documentation |
| `Set_Up converter` | that worked. Whether it converts comes later | FRC2 does not count: the first delay never ends |
| `Temperature`, `Humidity`, six times | the SHT30 answers, with and without clock stretching | the program hangs, which should be impossible: tell us |
| or `SHT30.Failure device_status=D bus_status=B` | D = 1 and B = 3: nobody answered, neither at 0x44 nor at 0x45. Others: `Device_Status` in `sht3x-sensor.ads` and `Transaction_Status` in `machine-i2c.ads`, counted from 0 | the same |
| `ADC reading=N`, three times | a conversion ends. 1023 is 1 V at the chip. Missing: it does not | the same |
| `ADA-MACHINE-TEST: PASS` or `FAIL <code>` | the end | |

- **On the bare devkit** the end has to be `FAIL SHT30-NOT_FOUND`, and the LED stays off. That is the right result there: the chip's pull-ups hold both lines high, and nobody answers. The value of the ADC means nothing, since nothing is connected.
- **On the AZ-Envy** `PASS`, and the LED (GPIO2) stays on. `FAIL ADC-ZERO` or `ADC-FULL` with good temperatures: the converter's set-up or the unknown divider.
- **Nothing but stray bytes, or nothing at all**: wrong port, TX and RX swapped, FLASH held at the start, or the image does not start. Then listen at 74880 baud, with a terminal program that can do that. The boot loader's text is readable there: `boot mode:(3,` starts the program in the flash, `(1,` waits for a new one. If the program's own lines arrive at this speed too, the bus still has 52 MHz instead of 80.
- **`ADA-MACHINE-CRASH: ...`**: the program has failed. `exception FILE:LINE` is a check in the source; `fault ... pc ADDRESS` an address, which `llvm-objdump -d` finds in the `.elf`.

Then the **normal image**, `spike6_az_envy_board/bin/spike6_az_envy.bin`. It repeats: `Temperature`, `Humidity` and `Gas.Warm_Up` with the seconds left; after a minute `Gas.Calibrated` once and `Gas.Ratio`.

| | LED | Ten rounds take about |
|---|---|---|
| AZ-Envy | one short flash per round | 22.7 s |
| bare devkit | two flashes per round, and `SHT30.Failure device_status=1 bus_status=3` | 25.1 s |

Measure the ten rounds: they show whether FRC2 has 5 MHz. FLASH held for a round on the AZ-Envy, after the first minute, gives another `Gas.Calibrated`.

## Results

30 December 2026, both images as built from commit `6af5cb3` with the runtime of `a9efa01`, written with our `programmer`. One board of each kind, one run of each image.

| | Bare devkit | AZ-Envy |
|---|---|---|
| Test image | `FAIL SHT30-NOT_FOUND`, as it has to be there | `PASS` |
| SHT30, six measurements, with and without clock stretching | nobody answers | 27.34 to 27.40 °C, 33.31 to 33.35 % |
| ADC, three readings | 13, 14, 14 with the input open | 189, 189, 189 |
| Ten rounds of the normal image | 25.04 s, predicted 25.1 s | 22.69 s, predicted 22.7 s |
| LED | two flashes per round | flashes |

On the AZ-Envy the normal image was recorded for three minutes, 80 rounds, without a failed measurement:

- Breathing on the board raised the humidity from 31.8 to 36.2 % within one round; it then fell slowly.
- After 60 seconds came `Gas.Calibrated`. After that Rs/R0 stayed between 9.49 and 10.06 in the air of the room. That it is near 9.8 follows from the calibration and proves nothing.
- FLASH, held for a few seconds, calibrated again.

**Not shown by this:** whether the temperature is right (it rose by 0.6 degrees within three minutes, with the hot MQ-2 beside the sensor); whether the ADC is proportional to the voltage; whether the MQ-2 reacts to gas; which of its two addresses the SHT30 has, since the program does not say; and how the signals look. That list is in [TODO.md #20](../../TODO.md).

## Sources

- Chip: Espressif, ESP8266EX data sheet and ESP8266 Technical Reference; headers of [ESP8266_RTOS_SDK](https://github.com/espressif/ESP8266_RTOS_SDK). The ADC is not documented by Espressif: see [`esp8266_pac-sar_adc.ads`](../esp8266_pac/src/esp8266_pac-sar_adc.ads) for where its registers come from.
- SHT30: Sensirion, Datasheet SHT3x-DIS, version 7.1
- MQ-2: Hanwei, MQ-2 technical data
