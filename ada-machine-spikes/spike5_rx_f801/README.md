# Spike 5: receiver firmware for the RX-F801

The RX-F801 is a small 8-channel radio-control receiver: an ATmega328P and a
2.4 GHz radio chip. This firmware makes it receive FrSky's D8 protocol (called V8 or D
in transmitter menus), output eight servo signals and send its signal strength back.
The design is described in [SPIKES.md, Appendix E](../../SPIKES.md#appendix-e--spike-5-receiver-firmware-for-the-rx-f801).

> **This firmware has run in a simulator only, never on a board.**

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

## Before you flash

1. Take propellers off, and disconnect servos and motor controllers from channels 5 to 7: they are the programming lines.
2. Use a programmer with 3.3 V. The radio chip takes 3.6 V at most and may share the MCU's supply. [Spike 7](../spike7_avr_isp/README.md) makes one out of an ESP8266 devkit, and describes the wiring.

Flashing replaces the original firmware, and we know of no way to read that out first if its lock bits are set.

## Use

- **Bind:** short channel 8 to GND, power up, start binding on the transmitter. The LED is on, and goes off when the binding is stored (1 to 4 seconds). Remove the jumper, power up again.
- **Fly:** the LED is on while the transmitter is heard.
- **Failsafe:** no servo pulses before the first packet, and none once the transmitter has been silent for a second. What a servo or motor controller does without a signal is its own affair: try it out.
- **Two flashes a second:** nothing is bound.
- **Ten flashes a second, a flicker:** the radio chip does not answer. It is dead, or a line to it is broken. Binding cannot help.

Not there yet: CPPM and S-Bus output, hub telemetry, the analogue telemetry inputs, RSSI output, the original's
boot loader on channel 2 ([TODO.md #16](../../TODO.md)).

## Build and test

```bash
make spike5_rx_f801
```

```bash
make sim-rx
```

in [`ada-machine-spikes/`](..). The second needs simavr (`nix-shell` in `sim/avr/`).

## Sources

The protocol is not published by its maker. It was written down from two open
implementations; both are GPL, and no code was taken from them:

- Receiver: Betaflight, [`cc2500_frsky_d.c`](https://github.com/betaflight/betaflight/blob/master/src/main/rx/cc2500_frsky_d.c) and [`cc2500_frsky_shared.c`](https://github.com/betaflight/betaflight/blob/master/src/main/rx/cc2500_frsky_shared.c)
- Transmitter: DIY-Multiprotocol-TX-Module, [`FrSkyD_cc2500.ino`](https://github.com/pascallanger/DIY-Multiprotocol-TX-Module/blob/master/Multiprotocol/FrSkyD_cc2500.ino); its [frequency tuning page](https://github.com/pascallanger/DIY-Multiprotocol-TX-Module/blob/master/docs/Frequency_Tuning.md) lists the RX-F801 as a FrSkyD receiver
- Radio chip: TI, [CC2500 data sheet](https://www.ti.com/lit/ds/symlink/cc2500.pdf)
- Board: flashing guides [1](https://frskytaranis.forumactif.org/t3660-flashage-rx-f801-et-f802), [2](https://sgm.siedlce.pl/index.php/warsztat/wyposazenie/rxf801)
