--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
use Machine.GPIO;

package body Conformance
  with SPARK_Mode
is

   procedure CS2_Set (To : Machine.GPIO.Level) is
   begin
      if To = High then
         ATmega328P.GPIO.Set_High (ATmega328P.PB2);
      else
         ATmega328P.GPIO.Set_Low (ATmega328P.PB2);
      end if;
   end CS2_Set;

   package CS2_Check is new Machine.GPIO.Generic_Digital_Out
     (Set => CS2_Set);

   function CS3_Get return Machine.GPIO.Level is
      High_Now : constant Boolean :=
        ATmega328P.GPIO.Is_High (ATmega328P.PB3);
   begin                       --  volatile call alone (SPARK RM 7.1.3(9))
      return (if High_Now then High else Low);
   end CS3_Get;

   package CS3_Check is new Machine.GPIO.Generic_Digital_In
     (Get => CS3_Get);

   procedure Switch_UART_To_MSPIM is
      Ready  : Boolean;
      Status : Machine.SPI.Bus_Status := Machine.SPI.Ok;
   begin
      ATmega328P.USART0.UART.Enable ((Baud_Hz => 9_600));
      Ready := ATmega328P.USART0.UART.Is_Tx_Ready;
      if Ready then
         ATmega328P.USART0.UART.Put_Frame (16#55#);
      end if;
      loop                                 --  L3's job: let the frame out
         Ready := ATmega328P.USART0.Is_Idle;
         exit when Ready;
      end loop;
      ATmega328P.USART0.Disable;
      ATmega328P.USART0.MSPIM.Enable ((Clock_Hz  => 1_000_000,
                                       Mode      => 0,
                                       MSB_First => True));
      Ready := ATmega328P.USART0.MSPIM.Can_Push;
      if Ready then
         ATmega328P.USART0.MSPIM.Push (16#A5#, Status);
      end if;
   end Switch_UART_To_MSPIM;

end Conformance;
