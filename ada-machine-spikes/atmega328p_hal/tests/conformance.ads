--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Non-shipped conformance unit (§6.1): instantiates the Machine
--  signatures this HAL claims against its own packages.
with Machine.SPI.Generic_Master;
with Machine.I2C.Generic_Master;
with Machine.I2C.Generic_Target;
with Machine.UART.Generic_Port;
with Machine.NVM.Generic_Byte_Memory;
with Machine.Generic_Clock;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with ATmega328P.SPI, ATmega328P.GPIO, ATmega328P.I2C, ATmega328P.I2C_Target,
     ATmega328P.Clock, ATmega328P.EEPROM,
     ATmega328P.USART0, ATmega328P.USART0.UART, ATmega328P.USART0.MSPIM,
     ATmega328P.Generic_Pin;
with ATmega328P_PAC.Port_B, ATmega328P_PAC.Port_C, ATmega328P_PAC.Port_D;

package Conformance
  with SPARK_Mode
is

   package SPI_Check is new Machine.SPI.Generic_Master
     (Can_Push => ATmega328P.SPI.Can_Push,
      Push     => ATmega328P.SPI.Push,
      Can_Pop  => ATmega328P.SPI.Can_Pop,
      Pop      => ATmega328P.SPI.Pop);

   package I2C_Check is new Machine.I2C.Generic_Master
     (Set_Target        => ATmega328P.I2C.Set_Target,
      Can_Push          => ATmega328P.I2C.Can_Push,
      Push_Write        => ATmega328P.I2C.Push_Write,
      Push_Read_Request => ATmega328P.I2C.Push_Read_Request,
      Can_Pop           => ATmega328P.I2C.Can_Pop,
      Pop               => ATmega328P.I2C.Pop,
      Can_Finish        => ATmega328P.I2C.Can_Finish,
      Finish            => ATmega328P.I2C.Finish);

   --  The second target-mode controller (TODO.md #11): checks the *target*
   --  signature against a structurally different peripheral than STM32G474's.
   package I2C_Target_Check is new Machine.I2C.Generic_Target
     (Is_Address_Matched  => ATmega328P.I2C_Target.Is_Address_Matched,
      Is_Read_From_Master => ATmega328P.I2C_Target.Is_Read_From_Master,
      Ack_Address         => ATmega328P.I2C_Target.Ack_Address,
      Can_Pop             => ATmega328P.I2C_Target.Can_Pop,
      Pop                 => ATmega328P.I2C_Target.Pop,
      Can_Push            => ATmega328P.I2C_Target.Can_Push,
      Push                => ATmega328P.I2C_Target.Push,
      Is_Stop             => ATmega328P.I2C_Target.Is_Stop,
      Clear_Stop          => ATmega328P.I2C_Target.Clear_Stop);

   package Clock_Check is new Machine.Generic_Clock
     (Ticks            => ATmega328P.Clock.Ticks,
      Ticks_Per_Second => ATmega328P.Clock.Ticks_Per_Second,
      Now              => ATmega328P.Clock.Now);

   package EEPROM_Check is new Machine.NVM.Generic_Byte_Memory
     (Address     => ATmega328P.EEPROM.Address,
      Is_Ready    => ATmega328P.EEPROM.Is_Ready,
      Read        => ATmega328P.EEPROM.Read,
      Start_Write => ATmega328P.EEPROM.Start_Write);

   --  USART0, one peripheral with two interfaces (README §8.6): each
   --  interface child conforms to its own class's signature.
   package UART0_Check is new Machine.UART.Generic_Port
     (Frame       => ATmega328P.USART0.UART.Frame,
      Is_Tx_Ready => ATmega328P.USART0.UART.Is_Tx_Ready,
      Put_Frame   => ATmega328P.USART0.UART.Put_Frame,
      Is_Rx_Ready => ATmega328P.USART0.UART.Is_Rx_Ready,
      Get_Frame   => ATmega328P.USART0.UART.Get_Frame);

   package MSPIM0_Check is new Machine.SPI.Generic_Master
     (Can_Push => ATmega328P.USART0.MSPIM.Can_Push,
      Push     => ATmega328P.USART0.MSPIM.Push,
      Can_Pop  => ATmega328P.USART0.MSPIM.Can_Pop,
      Pop      => ATmega328P.USART0.MSPIM.Pop);

   --  Tier A switch, proved (README §8.6): the UART is enabled and used,
   --  torn down, and the same USART0 comes back up as an SPI master.
   --  GNATprove discharges every Enable precondition on this path;
   --  dropping the Disable makes MSPIM.Enable's "Active = Off" unprovable
   --  (checked once by hand, TODO.md #14).
   procedure Switch_UART_To_MSPIM
     with Pre    => ATmega328P.USART0."=" (ATmega328P.USART0.Active,
                                           ATmega328P.USART0.Off),
          Post   => ATmega328P.USART0."=" (ATmega328P.USART0.Active,
                                           ATmega328P.USART0.Master_SPI);

   procedure CS2_Set (To : Machine.GPIO.Level)
     with Global => (In_Out => (ATmega328P_PAC.Port_B.PORTB,
                                ATmega328P_PAC.Port_C.PORTC,
                                ATmega328P_PAC.Port_D.PORTD));

   --  Machine.GPIO.Generic_Digital_In needs one formal function bound to
   --  a fixed pin, checked against ATmega328P.GPIO.Is_High -- the gap
   --  TODO.md P0 #3 closes: Is_High conformed to nothing before this.
   function CS3_Get return Machine.GPIO.Level
     with Volatile_Function,
          Global => (Input => (ATmega328P_PAC.Port_B.PINB,
                               ATmega328P_PAC.Port_C.PINC,
                               ATmega328P_PAC.Port_D.PIND));

   --  Pins fixed at compile time, on every port (spike 5).
   package PB0 is new ATmega328P.Generic_Pin (ATmega328P.PB0);
   package PC1 is new ATmega328P.Generic_Pin (ATmega328P.PC1);
   package PD2 is new ATmega328P.Generic_Pin (ATmega328P.PD2);
   package PB0_Check is new Machine.GPIO.Generic_Digital_Out (Set => PB0.Set);
   package PC1_Check is new Machine.GPIO.Generic_Digital_Out (Set => PC1.Set);
   package PD2_Check is new Machine.GPIO.Generic_Digital_In  (Get => PD2.Get);

   --  ATmega328P.Timer1 cannot be checked against Machine.Generic_Clock:
   --  its rate per second does not fit a 16-bit Integer (TODO.md #16).
end Conformance;
