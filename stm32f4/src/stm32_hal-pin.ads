--  SPDX-License-Identifier: Apache-2.0
--
--  One pin of a port:
--
--     package SDA is new STM32_HAL.Pin (STM32_HAL.Port_B.Port, 9);
--     SDA.Configure_Function (Number => 4, Open_Drain => True, Pull_Up =>
--  True);
--
--  Registers: RM0090, chapters 8.3 and 8.4. Which function a pin has for a
--  peripheral is in the data sheet of the chip, table "Alternate function
--  mapping". Two calls for pins of one port must not disturb each other, so
--  call Configure_* before the program has tasks.

with STM32_HAL.Ports;

generic
   with package P is new STM32_HAL.Ports.Port (<>);
   Number : Pin_Number;
package STM32_HAL.Pin
  with SPARK_Mode
is
   procedure Configure_Function
     (Number     : Function_Number;
      Open_Drain : Boolean := False;
      Pull_Up    : Boolean := False);
   --  The pin belongs to a peripheral

   procedure Configure_Output (High : Boolean);
   --  The level is set first, so there is no pulse

   procedure Set_High
   with Inline;
   procedure Set_Low
   with Inline;
   --  One write. An interrupt can use another pin of the port at the same time

end STM32_HAL.Pin;
