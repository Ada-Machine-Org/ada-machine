# What has been tested

*Built*: the runtime and the test programs compile and link. *Simulator*: they pass in the named simulator. *Board*: they pass on the hardware. Only the last makes a runtime ready for production; [boards/](../boards/) has the images for it. Renode and QEMU have no clock controller for these chips, so no simulator tests the clock set-up.

| Runtime | Built | Simulator | Board |
|---|---|---|---|
| `light_stm32f4`, `light_tasking_stm32f4` | yes | QEMU `netduinoplus2` (F405, F407) | no |
| `light_nrf52`, `light_tasking_nrf52` | yes | Renode (nRF52840) | no |
| `light_samd51`, `light_tasking_samd51` | yes | Renode, processor and SysTick only | no |
| `light_samd21`, `light_tasking_samd21` | yes | Renode, processor and SysTick only | no |
| `light_rp2040`, `light_tasking_rp2040` | yes | rp2040js with our clock and reset model | no |
| `light_rp2350`, `light_tasking_rp2350` | yes | rp2350js with our clock and reset model; overflow of the main stack only as `test_armv8m` in QEMU | no |

The families `test_*` are QEMU boards for our tests of a processor core. They are not runtimes for a product.
