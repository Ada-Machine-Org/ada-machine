--  SPDX-License-Identifier: Apache-2.0
--
--  An I2C controller without interrupts. Chapter 4.3; the peripheral is a
--  DW_apb_i2c of Synopsys.

with HAL;             use HAL;
with RP_HAL.Pins;
with RP_PAC.I2C;
with RP_PAC.Interrupts;

generic
   with package U is new RP_PAC.I2C.Instance (<>);
package RP_HAL.I2C
  with SPARK_Mode
is
   use type Storage_Offset;

   Number : constant Unit_Number :=
     (if U.Interrupt = RP_PAC.Interrupts.I2C0_IRQ then 0 else 1);

   function Is_Possible (Clock, Speed : Positive_Hertz) return Boolean
   is (Clock <= Max_Clock
       and then Speed <= 1_000_000
       and then Clock / Speed in 48 .. 20_000);
   --  The counters for the two halves of the clock have a lowest value. And on a
   --  slower bus, a full FIFO would take longer than Max_Polls

   procedure Configure (Clock, Speed : Positive_Hertz)
   with Pre => Is_Possible (Clock, Speed);
   --  Clock is that of the processor. Connect the pins after this. The bus can
   --  be a little slower than Speed, because its edges take time

   procedure Connect_Pins (SDA, SCL : Pins.Pin_Number)
   with
     Pre =>
       Pins.Is_I2C_SDA (SDA)
       and then Pins.I2C_Of (SDA) = Number
       and then Pins.Is_I2C_SCL (SCL)
       and then Pins.I2C_Of (SCL) = Number;
   --  Also turns on the resistors in the chip. They are weak (50 to 80 kOhm): a
   --  bus needs its own

   procedure Write
     (Address : I2C_Address; Data : Storage_Array; Status : out Bus_Status)
   with Pre => Data'Length in Transfer_Length;

   procedure Read
     (Address : I2C_Address;
      Data    : out Storage_Array;
      Status  : out Bus_Status)
   with Pre => Data'Length in Transfer_Length;

   procedure Write_Read
     (Address  : I2C_Address;
      Data_Out : Storage_Array;
      Data_In  : out Storage_Array;
      Status   : out Bus_Status)
   with
     Pre =>
       Data_Out'Length in Transfer_Length
       and then Data_In'Length in Transfer_Length;
   --  If Status is not Ok, Data_In has zeros for what did not arrive

end RP_HAL.I2C;
