# What has been tested

*Built*: the runtime and the test programs compile and link. *Simulator*: they pass in the named simulator. *Board*: they pass on the hardware. Only the last makes a runtime ready for production.

| Runtime | Built | Simulator | Board |
|---|---|---|---|
| `light_stm32f4`, `light_tasking_stm32f4` | yes | QEMU `netduinoplus2` (F405, F407) | no |
| `light_nrf52`, `light_tasking_nrf52` | yes | Renode (nRF52840) | no |
| `light_samd51`, `light_tasking_samd51` | yes | Renode, processor and SysTick only | no |
