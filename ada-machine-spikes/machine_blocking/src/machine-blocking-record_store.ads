--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Machine.Blocking.Record_Store -- keeps one record of the application in a
--  memory that is written byte by byte: settings, a calibration, a binding.
--
--  It has two places and writes to them in turn. The old record stays valid
--  until the new one is complete, so a loss of power during Save, at any
--  byte, leaves the old record or the new one. Each place:
--
--      0        1        2 ..             the last two
--    +--------+--------+----------------+--------------+
--    | turn   | format | image          | checksum     |
--    +--------+--------+----------------+--------------+
--
--    turn      which Save this was: 1, 2, 3, 1, ... Save writes 0 here before
--              anything else, and the turn as the last byte. What is half
--              written is therefore no record, whatever the checksum says
--    checksum  over all before it, the high byte first: finds what aged, or
--              was written by another program
--
--  The memory has to start at address 0. The store keeps nothing in RAM. On
--  the stack Save has the image twice, Load once.
with Machine.Blocking.Record_Rules;
with Machine.NVM.Generic_Byte_Memory;
generic
   with package Memory is new Machine.NVM.Generic_Byte_Memory (<>);
   --  The two places are here and directly behind, each four bytes longer
   --  than an image. Nothing else is read or written.
   First : Memory.Address;
   --  To be changed with the layout of the image: a record of another format
   --  counts as none.
   Format : Byte;

   type Content is private;
   type Image_Index is range <>;
   type Image is array (Image_Index) of Byte;
   with function To_Image (C : Content) return Image;
   --  The inverse. Valid is False for what is not the image of any Content;
   --  C does not matter then.
   with procedure From_Image (I     : Image;
                              C     : in out Content;
                              Valid : out Boolean);

   --  Save calls this after every byte, for a watchdog. Not while it waits
   --  for one: a memory that never gets ready is for the watchdog to end.
   with procedure While_Saving is null;
package Machine.Blocking.Record_Store
  with SPARK_Mode
is
   use type Memory.Address;

   Place_Size : constant Memory.Address := Image'Length + 4;
   pragma Compile_Time_Error
     (Memory.Address'First /= 0, "the memory has to start at address 0");
   pragma Compile_Time_Error
     (Memory.Address'Last - First < 2 * Place_Size - 1,
      "the memory is too small for two records from First on");

   type Outcome is
     (Found,
      None,          --  no intact record of this format
      Refused);      --  the last one is intact, but From_Image rejects it

   --  The record that was saved last. C has a meaning only if Found.
   procedure Load (C : in out Content; Result : out Outcome);

   --  Writes nothing if C is what was saved last, and of the rest only the
   --  bytes that differ. Stored is False if the memory does not hold what was
   --  written, being worn out; the record before is still there then.
   procedure Save (C : Content; Stored : out Boolean);
end Machine.Blocking.Record_Store;
