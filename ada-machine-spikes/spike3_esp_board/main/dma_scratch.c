/* SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception */
/* Reserve the DMA scratch area of esp32c3_hal's ESP32C3.SPI2 (two 32-byte
 * buffers and two GDMA descriptors, 0x58 bytes; the HAL pins them at fixed
 * addresses because SPARK only allows taking an object's address in an
 * address clause).
 *
 * The HAL's default base, the start of DRAM (0x3FC80000), is the first part
 * of the ESP32-C3's D/IRAM block, where ESP-IDF places IRAM *code*: using it
 * would corrupt the running image. Instead the HAL is configured
 * (alire.toml: esp32c3_hal.DMA_Scratch_Base) to a range in the second
 * block, 0x3FCB0000, which no static section of the image reaches, and this
 * reservation takes that range out of the heap so malloc never hands it out.
 * ADA_DMA_SCRATCH_BASE comes from main/CMakeLists.txt, which also checks it
 * against alire.toml. The macro is meant for components, not applications,
 * but plain C static allocation cannot give a *fixed* address.
 */
#include "heap_memory_layout.h"

#ifndef ADA_DMA_SCRATCH_BASE
#error "ADA_DMA_SCRATCH_BASE must be defined (main/CMakeLists.txt)"
#endif

/* 0x100 >= the HAL's 0x58 bytes, keeps the end 16-byte aligned. */
SOC_RESERVE_MEMORY_REGION(ADA_DMA_SCRATCH_BASE, ADA_DMA_SCRATCH_BASE + 0x100,
                          ada_dma_scratch);
