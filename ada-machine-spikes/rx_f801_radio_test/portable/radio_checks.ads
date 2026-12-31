--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Radio_Checks -- a test of a CC2500 on its board, without a transmitter
--  and without anybody's help. It takes about five seconds.
--
--  It never transmits. The driver could; so all commands and register writes
--  here go through types that leave out what leads to transmission: the
--  strobes STX, SFSTXON and SWOR, and the register MCSM1, which could send
--  the chip there from reception.
with Machine.Blocking.Generic_Delays;
with Machine.GPIO.Generic_Digital_In;
with Machine.SPI.Generic_Chip_Select;
with CC2500;
with Radio_Report;
generic
   with package CS    is new Machine.SPI.Generic_Chip_Select (<>);
   with package Wait  is new Machine.Blocking.Generic_Delays (<>);
   with package Radio is new CC2500 (<>);
   with package SO    is new Machine.GPIO.Generic_Digital_In (<>);
   with package GDO0  is new Machine.GPIO.Generic_Digital_In (<>);
   --  The MCU's weak pull-up at SO
   with procedure Pull_SO_Up (On : Boolean);
   --  Drive SO low for a moment, then let go. Only while the chip is not
   --  selected.
   with procedure Discharge_SO;
   --  A period of the clock at GDO0 takes 7.4 us.
   with procedure Hold_Interrupts;
   with procedure Allow_Interrupts;
   type Ticks is mod <>;             --  at least 32 bits
   Ticks_Per_Ms : Radio_Report.Count;
   with function Now return Ticks;
package Radio_Checks
  with SPARK_Mode
is
   pragma Compile_Time_Error
     (Ticks'Modulus < 2 ** 32, "Ticks must have 32 bits");

   subtype Silent_Strobe is Radio.Strobe
     with Static_Predicate =>
       Silent_Strobe not in Radio.STX | Radio.SFSTXON | Radio.SWOR;
   subtype Silent_Register is Radio.Register
     with Static_Predicate => Silent_Register not in Radio.MCSM1;

   --  The board's pins are set up, the chip is not selected.
   procedure Run (R : out Radio_Report.Report)
     with Pre => Ticks_Per_Ms in 1_000 .. 2_000;

end Radio_Checks;
