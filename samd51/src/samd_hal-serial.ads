--  SPDX-License-Identifier: Apache-2.0
--
--  A SERCOM as UART with 8 bits, no parity and one stop bit, without
--  interrupts. The program enables the clocks (SAMD_HAL.Clocks) and connects
--  the pins (SAMD_HAL.Pins) first.
--
--  Registers: chapter 34 of the data sheet.

with HAL;
with SAMD_PAC.SERCOM;

generic
   with package U is new SAMD_PAC.SERCOM.Instance (<>);
   Transmit_Pads : SAMD_PAC.SERCOM.TXPO_Field := SAMD_PAC.SERCOM.TXPO_PAD0;
   --  TxD at pad 0
   Receive_Pad   : SAMD_PAC.SERCOM.RXPO_Field := SAMD_PAC.SERCOM.PAD1;
package SAMD_HAL.Serial
  with SPARK_Mode
is
   use type HAL.Hertz;

   function Divider (Clock, Baud : HAL.Positive_Hertz) return HAL.Hertz
   is ((Clock + Baud) / (2 * Baud))
   with
     Pre  => Clock <= 200_000_000 and then Baud <= Clock / 16,
     Post =>
       Divider'Result <= Clock / Baud
       and then 2 * Baud * Divider'Result <= Clock + Baud;
   --  Clock / (16 * Baud) in steps of 1/8, rounded: table 33-2

   function Is_Possible (Clock, Baud : HAL.Positive_Hertz) return Boolean
   is (Clock <= 200_000_000
       and then Baud <= Clock / 16
       and then Baud > Clock / 131_070
       and then abs (Clock - 2 * Baud * Divider (Clock, Baud)) <= Clock / 40);
   --  The divider has 13 bits and a fraction of 3 bits, and the baud rate is at
   --  most 2.5 % wrong. Only above Clock / 40 it can be worse

   procedure Configure
     (Clock, Baud : HAL.Positive_Hertz; Status : out HAL.Bus_Status)
   with
     Pre  => Is_Possible (Clock, Baud),
     Post => Status in HAL.Ok | HAL.Timeout;
   --  Clock: of the channel GCLK_SERCOMn_CORE. Status is Timeout if the SERCOM
   --  does not answer, as without this clock.

   procedure Write (Item : HAL.Storage_Element);
   --  Waits until there is space for it, not until it is sent

   procedure Write (Data : HAL.Storage_Array);

   procedure Flush;
   --  Waits until the last stop bit is sent. Call it only after a Write.

   procedure Read (Item : out HAL.Storage_Element; Available : out Boolean);
   --  Does not wait. A byte with a wrong stop bit is not Available.

end SAMD_HAL.Serial;
