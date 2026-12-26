--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  board.ads -- spike 3's wiring (Appendix C), same shape as spikes 1 & 2
--  (Appendices A & B): pure
--  declarations reading like the schematic. The novel piece relative to
--  spike 1 (blocking I2C) and spike 2 (interrupt-driven SPI) is the data
--  path: Env_Sensor's SPI transfers ride real GDMA block transfers
--  (ESP32C3.SPI2's Start_Transfer/Cancel_Transfer/Read_Response) awaited
--  through a protected entry (Machine.Tasking.Generic_DMA_SPI), under a
--  tasking runtime rather than a busy-wait or byte-pumped ISR.
with Machine.GPIO.Generic_Digital_Out;
with Machine.SPI.Generic_Chip_Select;
with Machine.Regmap.Generic_SPI_Binding;
with Machine.Tasking.Delays, Machine.Tasking.Generic_DMA_SPI, BME280;
with Machine.UART.Generic_Port, Machine.Blocking.Log_Sink, Machine.Log;
with ESP32C3.SPI2, ESP32C3.GPIO, ESP32C3.UART0;
with Platform;

package Board
  with SPARK_Mode
is

   --  CS on GPIO10 (ESP32-C3's default IOMUX FSPICS0 pin) -- an ordinary
   --  GPIO owned by the wiring, never part of the SPI class (§6.1).
   procedure CS_Set (To : Machine.GPIO.Level);
   package CS_Pin is new Machine.GPIO.Generic_Digital_Out (Set => CS_Set);

   --  BME280 CS is active-low: polarity lives here, in the wiring, not in
   --  the bus-neutral Generic_SPI_Binding.
   package CS is new Machine.SPI.Generic_Chip_Select
     (Pin => CS_Pin, Polarity => Machine.SPI.Active_Low);

   package DMA_SPI is new Machine.Tasking.Generic_DMA_SPI
     (Start_Transfer  => ESP32C3.SPI2.Start_Transfer,
      Cancel_Transfer => ESP32C3.SPI2.Cancel_Transfer,
      Read_Response   => ESP32C3.SPI2.Read_Response);

   package Regs is new Machine.Regmap.Generic_SPI_Binding
     (Bus => DMA_SPI.As_Blocking, CS => CS);

   package UART0_Sig is new Machine.UART.Generic_Port  --  conformance check
     (Frame       => ESP32C3.UART0.Frame,               --  of ESP32C3.UART0
      Is_Tx_Ready => ESP32C3.UART0.Is_Tx_Ready,
      Put_Frame   => ESP32C3.UART0.Put_Frame,
      Is_Rx_Ready => ESP32C3.UART0.Is_Rx_Ready,
      Get_Frame   => ESP32C3.UART0.Get_Frame);

   --  The UART-backed log sink (§10.3/§14.2): a direct blocking drain
   --  over UART0, same choice as spike1_pico/spike2_avr (no runtime
   --  FIFO here either).
   package Sink is new Machine.Blocking.Log_Sink (UART => UART0_Sig);

   --  BME280's Log_Event formal predates the Level vocabulary (it takes
   --  only Event_Id + Arg), so board wiring assigns every driver-observed
   --  event (Wrong_Chip_Id/Bus_Fault/Timed_Out) the same severity here,
   --  same as spike1_pico/spike2_avr's board wiring.
   procedure Log_Event (E : Machine.Log.Event_Id;
                        A : Machine.Log.Arg := Machine.Log.No_Arg);

   --  A per-measurement trace line, emitted directly by main.adb (not
   --  through the driver's Log_Event, which only reports faults): Info
   --  severity, Arg = Temperature in hundredths of a degree Celsius.
   Ev_Measured : constant Machine.Log.Event_Id := 16#1000#;

   package Env_Sensor is new BME280
     (Regs      => Regs.As_Device,
      Wait      => Machine.Tasking.Delays.As_Signature,
      Log_Event => Log_Event);

   --  DMA-done interrupt: the application attaches it (D5) and bridges
   --  ESP32C3.SPI2's L2-native acknowledgement to DMA_SPI's completion
   --  signal -- the tasking-runtime, block-transfer counterpart of
   --  avr_board.ads's SPI_Interrupt (which bridges ATmega328P.SPI's ISR
   --  to Machine.Async.SPI.On_Interrupt the same way).
   --
   --  The attachment itself is platform business and lives in Platform: an
   --  Attach_Handler to the SPI2 interrupt source needs the runtime's
   --  interrupt support (full System.Interrupts), which the native
   --  stand-in's Ravenscar/Sequential configuration cannot bind. On the real
   --  target (spike3_esp_board, espidf_gnat_runtime) Platform's body
   --  declares the attached protected procedure; it calls On_Interrupt
   --  below. The host stand-in never attaches or runs anything.
   --
   --  Priorities: this object and machine_tasking's Completion behind
   --  DMA_SPI.Signal_Complete keep the default ceiling (System.Priority'Last),
   --  below the interrupt priority of the attached handler that calls them.
   --  Ada requires a ceiling >= the caller's priority, so on a runtime that
   --  enforces it against the interrupt's priority this chain is a ceiling
   --  violation; espidf_gnat_runtime compares the *task's* priority
   --  (s-taprop__freertos.adb, Write_Lock) and does not notice. Declaring
   --  Interrupt_Priority here makes GNATprove report exactly that for
   --  Completion; the fix belongs in machine_tasking (an Interrupt_Priority
   --  on Completion), recorded in README Appendix C/TODO #15, not done here.
   protected DMA_Handler is
      procedure On_Interrupt;
   end DMA_Handler;

   --  Native configuration stays native (D8): main calls
   --    Platform.Initialize;    (clocks / console ownership, per platform)
   --    ESP32C3.SPI2.Enable ((Divisor => 4, Mode => 0));
   --  before first use of Env_Sensor / Sink.
end Board;
