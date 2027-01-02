--  SPDX-License-Identifier: Apache-2.0
--
--  Measures time with a timer of 16 bits, without interrupts. For the timers
--  that are in AVR_PAC.TC16: on many chips, this is only timer 1.
--
--  Registers: data sheet of the ATmega328P (DS40002061A), chapter 16

with AVR_PAC.TC16;
with Interfaces;

generic
   with package T is new AVR_PAC.TC16.Instance (<>);
package AVR_HAL.Stopwatch
  with SPARK_Mode
is
   use type Interfaces.Unsigned_16;

   subtype Ticks is Interfaces.Unsigned_16;

   subtype Tick_Source is AVR_PAC.TC16.CS_Field;
   --  The names, as RUNNING_CLK_8, are in AVR_PAC.TC16

   procedure Start (Source : Tick_Source);
   --  Begins with 0

   procedure Read (Elapsed : out Ticks; Overflow : out Boolean);
   --  Since Start. Overflow: there were more than 65_535 ticks. The two bytes
   --  of the counter are read one after the other, through a register that all
   --  timers share: an interrupt that uses such a timer can disturb this.

   procedure Wait (Duration : Ticks)
   with Pre => Duration < Ticks'Last;
   --  At least so many ticks, and one more if nothing interrupts it.
   --  Before, call Start.

end AVR_HAL.Stopwatch;
