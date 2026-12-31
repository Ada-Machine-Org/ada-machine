--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Boot.Loader -- takes a program over the serial line and writes it: STK500
--  version 1 (Atmel, application note AVR061), as far as avrdude's
--  "arduino" and the programmer of the web IDE use it.
--
--  A command is a letter, a body, and 16#20#. The answer is 16#14#, data,
--  and 16#10#, or 16#11# if it was refused.
--
--     0  synchronise              V  four bytes for the chip: ignored
--     A  parameter: always 1      U  address, in words, low byte first
--     B, E  about the chip        d  write a page: size, high byte first,
--           and tool: ignored        kind of memory, data
--     P  begin                    t  read: size, kind of memory
--     u  signature                Q  end
--
--  What can come along the line besides a tool: noise, or the data of a
--  sensor. So it takes 0, then P, then a complete d with the right size and
--  end mark before anything is changed. Whatever does not fit makes the
--  loader deaf until the next 0, and it does not answer.
generic
   --  What came first: a byte, one with an error, or the next beat of a
   --  clock with 61 beats a second. A beat that is due goes before a byte
   --  that waits, or else an endless stream would stop the time.
   with procedure Listen (Value : out Byte; What : out Arrival);
   with procedure Send (Value : Byte);

   with procedure Read (From : Address; Value : out Byte);
   with procedure Erase (Page : Program_Page);
   with procedure Program (Page : Program_Page; Data : Page_Data);
   with procedure Erase_Mark;
   with procedure Write_Mark;                         --  after Erase_Mark
package Boot.Loader
  with Preelaborate, SPARK_Mode
is
   --  Is there a complete program?
   procedure Look (Runnable : out Boolean)
     with No_Inline;

   --  Returns when it is time to start the program. If there is one, that is
   --  after Patience at the latest unless a tool has begun, and otherwise as
   --  long after the tool's last command. If there is none, or if the tool
   --  has changed something and does not come to its end, never.
   Patience : constant := 184;                            --  beats: 3.0 s
   procedure Run (Runnable : in out Boolean)
     with Post => Runnable;
end Boot.Loader;
