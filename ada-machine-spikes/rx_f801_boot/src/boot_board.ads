--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Boot_Board -- what the boot loader needs of the RX-F801: the serial line
--  on the pads RX and TX, a clock, the LED, the bind jumper, the flash.
--
--  No interrupts, and none of the HAL's UART and timers: they know no double
--  speed, without which 115200 baud are 3.5 % off, and they are made for
--  programs that have more room than this one.
with ATmega328P.Flash;
with ATmega328P.Watchdog;
with Boot; use Boot;
with Machine;

package Boot_Board
  with Preelaborate, SPARK_Mode
is
   --  What a start leaves untouched: MCUSR is for the program.
   procedure Get_Reset_Causes (Why : out Reset_Causes);

   --  Is channel 8 at GND? Takes a few microseconds if not, 2 ms if so.
   procedure Look_For_Jumper (Found : out Boolean);

   --  Between Open and Close, the LED flashes, four times a second, and the
   --  watchdog is on, with a second. The radio is deselected; the servo
   --  outputs stay inputs. Close leaves all as a reset does.
   procedure Open;
   procedure Close;

   procedure Listen (Value : out Byte; What : out Arrival);
   procedure Send (Value : Byte);

   procedure Read (From : Address; Value : out Byte);
   procedure Erase (Page : Program_Page);
   procedure Program (Page : Program_Page; Data : Page_Data);
   procedure Erase_Mark;
   procedure Write_Mark;

   --  Go to address 0, for good.
   procedure Start_Program
     with No_Return, Inline_Always;
end Boot_Board;
