--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
pragma Warnings (Off, "is an internal GNAT unit");
with System.Tasking.Initialization;
pragma Elaborate_All (System.Tasking.Initialization);
pragma Warnings (On, "is an internal GNAT unit");
--  `System.Tasking.Initialization` must be with-ed to set up the task-safe
--  soft links: ESP-IDF runs the Ada code from a FreeRTOS task (the same
--  requirement godunko/esp32c3_template's main.adb states).

with Ada.Interrupts.Names;
with Board;
with System;
with ESP32C3.Clocks;
with ESP32C3.SPI2;

package body Platform
  with SPARK_Mode => Off
is

   --  The attached interrupt handler. A protected procedure with
   --  Attach_Handler is installed by the runtime through ESP-IDF's
   --  esp_intr_alloc (System.Interrupts.Install_Restricted_Handlers); it
   --  forwards to the board's DMA-done bridge, which keeps the wiring of
   --  the host crate (src/board.adb) untouched. The runtime maps the
   --  interrupt priority to an ESP-IDF interrupt level (level 1 here).
   protected DMA_IRQ
     with Interrupt_Priority => System.Interrupt_Priority'First
   is
      procedure Handler
        with Attach_Handler => Ada.Interrupts.Names.SPI2_Interrupt;
   end DMA_IRQ;

   protected body DMA_IRQ is
      procedure Handler is
      begin
         Board.DMA_Handler.On_Interrupt;
      end Handler;
   end DMA_IRQ;

   procedure Initialize is
   begin
      ESP32C3.Clocks.Enable_SPI2;
      ESP32C3.Clocks.Enable_GDMA;
      ESP32C3.SPI2.Route_Default_Pins;
      ESP32C3.SPI2.Enable_DMA;
   end Initialize;

end Platform;
