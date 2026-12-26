--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ATmega328P.Clock;

package body AVR_Board
  with SPARK_Mode
is

   procedure Timer0_Interrupt is
   begin
      ATmega328P.Clock.On_Tick;
   end Timer0_Interrupt;

   procedure Setup is
   begin
      ATmega328P.I2C.Enable ((Baud_Hz => 100_000));
      ATmega328P.Clock.Enable;
      ATmega328P.USART0.UART.Enable ((Baud_Hz => 9_600));
      --  Global interrupt enable (D5): the Timer0-overflow tick needs it,
      --  even though TWI itself is polled, not interrupt-driven, on this
      --  floor. The HAL's SPARK-visible wrapper keeps this unit in SPARK.
      ATmega328P.Critical_Section.Enable_Interrupts;
   end Setup;

   procedure Log_Event (E : Machine.Log.Event_Id;
                        A : Machine.Log.Arg := Machine.Log.No_Arg) is
   begin
      if Machine.Log.Enabled (Machine.Log.Warning) then
         Sink.Emit (Machine.Log.Warning, E, A);
      end if;
   end Log_Event;

end AVR_Board;
