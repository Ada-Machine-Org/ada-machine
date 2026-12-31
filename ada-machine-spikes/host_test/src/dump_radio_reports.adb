--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Dump_Radio_Reports DIRECTORY -- writes the EEPROM as the test of the
--  RX-F801's radio chip leaves it, for a sound chip and for broken ones, one
--  file each, for tools/test_radio_report.py.
with Ada.Command_Line;
with Ada.Streams.Stream_IO; use Ada.Streams;
with Machine;
with Mock_CC2500; use Mock_CC2500;
with Radio_Report;
with Radio_Rig;
procedure Dump_Radio_Reports
  with SPARK_Mode => Off
is
   procedure Dump (Name : String; Chip : Options; Runs : Positive := 1) is
      R    : Radio_Report.Report;
      File : Stream_IO.File_Type;
      Data : Stream_Element_Array (1 .. 1_024);
   begin
      Radio_Rig.EEPROM := (others => 16#FF#);
      for N in 1 .. Runs loop
         Insert (Chip);
         Radio_Rig.Checks.Run (R);
         Radio_Rig.Store.Save (R);
      end loop;
      for N in Data'Range loop
         Data (N) := Stream_Element
           (Machine.Byte'(Radio_Rig.EEPROM (Integer (N))));
      end loop;
      Stream_IO.Create
        (File, Stream_IO.Out_File, Ada.Command_Line.Argument (1) & "/" & Name);
      Stream_IO.Write (File, Data);
      Stream_IO.Close (File);
   end Dump;
begin
   Dump ("good", (others => <>), Runs => 2);
   Dump ("no_chip", (SO => Cut, others => <>));
   Dump ("so_low", (SO => Stuck_Low, others => <>));
   Dump ("so_high", (SO => Stuck_High, others => <>));
   Dump ("other_chip", (Part => 0, others => <>));
   Dump ("flips", (Flip_Every => 1_009, others => <>));
   Dump ("stuck_bit", (Stuck_Bits => 8, others => <>));
   Dump ("fifo", (Has_FIFO_Fault => True, others => <>));
   Dump ("gdo0", (GDO0 => Stuck_Low, others => <>));
   Dump ("no_crystal", (Crystal_Starts => False, others => <>));
   Dump ("slow_crystal", (Crystal_Hz => 25_948_000, others => <>));
   Dump ("off_crystal", (Crystal_Hz => 26_008_000, others => <>));
   Dump ("no_lock", (Locks_Above => 200, others => <>));
   Dump ("deaf", (Strength => Bottom, others => <>));
end Dump_Radio_Reports;
