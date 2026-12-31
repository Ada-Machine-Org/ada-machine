--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  isp_over_pipe -- spike 7's protocol and driver over standard input and
--  output, with the simulated ATmega328P at the other end. For
--  tools/test_avr_isp.py, which connects tools/avr_isp.py to it through a
--  pseudo-terminal.
--
--    isp_over_pipe DUMP [NAME=VALUE ...]
--
--  At the end of the input it writes flash and EEPROM to the file DUMP and
--  tells what happened on standard error. The names are those of
--  Mock_ATmega328P.Setting, and
--    flash=FILE        what the chip holds at first
--    restart_after=N   after N bytes, the ESP8266 starts again
--    rom_text=1        its boot loader's text comes first
--    slow=N            N ms more for each command
with Ada.Command_Line;  use Ada.Command_Line;
with Ada.Sequential_IO, Ada.Text_IO;
with Interfaces.C;      use Interfaces.C;
with System;
with Machine;           use Machine;
with Machine.UART.Generic_Port;
with AVR_ISP.STK500;
with Isp_Rig;           use Isp_Rig;

procedure Isp_Over_Pipe
  with SPARK_Mode => Off
is
   package Byte_IO is new Ada.Sequential_IO (Byte);

   type Poll_Request is record
      File     : int;
      Events   : short;
      Returned : short;
   end record with Convention => C;

   function Poll (Requests : in out Poll_Request; Count : unsigned;
                  Timeout_Ms : int) return int
     with Import, Convention => C, External_Name => "poll";
   function Read (File : int; Buffer : System.Address; Count : size_t)
     return long
     with Import, Convention => C, External_Name => "read";
   function Write (File : int; Buffer : System.Address; Count : size_t)
     return long
     with Import, Convention => C, External_Name => "write";

   Is_At_End     : Boolean := False;
   Received      : Natural := 0;
   Restart_After : Natural := Natural'Last;
   Is_Restarting : Boolean := False;

   package Pipe is
      type Frame is mod 2**8;
      function Is_Tx_Ready return Boolean is (True);
      procedure Put_Frame (Data : Frame);
      function Is_Rx_Ready return Boolean;
      procedure Get_Frame (Data   : out Frame;
                           Status : in out Machine.UART.Line_Status);
      function Is_There (Wait_Ms : int) return Boolean;
   end Pipe;

   package body Pipe is
      use type Machine.UART.Line_Status;

      function Is_There (Wait_Ms : int) return Boolean is
         Request : Poll_Request := (0, 1, 0);           --  POLLIN
      begin
         return Poll (Request, 1, Wait_Ms) > 0;
      end Is_There;

      --  While nothing comes, simulated time runs like real time.
      function Is_Rx_Ready return Boolean is
      begin
         if not Is_At_End and then not Is_Restarting and then Is_There (1)
         then
            return True;
         end if;
         Mock.Delay_Us (1_000);
         return False;
      end Is_Rx_Ready;

      procedure Put_Frame (Data : Frame) is
         Copy    : aliased Frame := Data;
         Ignored : long;
      begin
         Ignored := Write (1, Copy'Address, 1);
      end Put_Frame;

      procedure Get_Frame (Data   : out Frame;
                           Status : in out Machine.UART.Line_Status)
      is
         Copy : aliased Frame := 0;
      begin
         Data := 0;
         if Status /= Machine.UART.Ok then
            return;
         elsif Read (0, Copy'Address, 1) /= 1 then
            Is_At_End := True;
            Status := Machine.UART.Other_Error;
            return;
         end if;
         Data := Copy;
         Received := Received + 1;
         if Received = Restart_After then
            Is_Restarting := True;
         end if;
      end Get_Frame;
   end Pipe;

   package Port is new Machine.UART.Generic_Port
     (Pipe.Frame, Pipe.Is_Tx_Ready, Pipe.Put_Frame, Pipe.Is_Rx_Ready,
      Pipe.Get_Frame);
   package Server is new AVR_ISP.STK500 (Chip, Port, Clock);

   --  74880 baud read at 115200: anything. With an answer hidden in it.
   procedure Put_Rom_Text is
      Text : constant Byte_Array :=
        (16#8C#, 16#72#, 16#14#, 16#10#, 16#E2#, 0, 16#FE#, 16#15#, 16#6C#,
         16#14#, 16#14#, 16#10#, 16#82#, 16#30#, 16#20#, 16#FF#);
   begin
      for I in 1 .. 12 loop
         for B of Text loop
            Pipe.Put_Frame (Pipe.Frame (B));
         end loop;
      end loop;
   end Put_Rom_Text;

   S : Mock.Setting;

   Flash_File : Natural := 0;            --  number of the argument
   Is_Noisy   : Boolean := False;
   Pause      : Duration := 0.0;

   procedure Take_Argument (Number : Positive) is
      Text  : constant String := Argument (Number);
      Split : Natural := Text'First;
   begin
      while Text (Split) /= '=' loop
         Split := Split + 1;
      end loop;
      declare
         Name : constant String := Text (Text'First .. Split - 1);
         Rest : constant String := Text (Split + 1 .. Text'Last);
      begin
         if Name = "flash" then
            Flash_File := Number;
         elsif Name = "restart_after" then
            Restart_After := Natural'Value (Rest);
         elsif Name = "slow" then
            Pause := Duration (Natural'Value (Rest)) / 1_000;
         elsif Name = "rom_text" then
            Is_Noisy := True;
         elsif Name = "signature" then            --  the last two bytes
            S.Signature (1) := Byte (Natural'Value (Rest) / 256);
            S.Signature (2) := Byte (Natural'Value (Rest) mod 256);
         elsif Name = "low" then
            S.Low_Fuse := Byte'Value (Rest);
         elsif Name = "high" then
            S.High_Fuse := Byte'Value (Rest);
         elsif Name = "extended" then
            S.Extended_Fuse := Byte'Value (Rest);
         elsif Name = "lock" then
            S.Lock_Bits := Byte'Value (Rest);
         elsif Name = "there" then
            S.Is_There := Boolean'Value (Rest);
         elsif Name = "bad_cell" then
            S.Bad_Cell := Natural'Value (Rest);
         elsif Name = "lost_after" then
            S.Lost_After := Natural'Value (Rest);
         elsif Name = "cpu_hz" then
            S.CPU_Hz := Hertz'Value (Rest);
         else
            raise Constraint_Error with Name;
         end if;
      end;
   end Take_Argument;

   procedure Load_Flash (Name : String) is
      File  : Byte_IO.File_Type;
      Value : Byte;
      Next  : Natural := 0;
   begin
      Byte_IO.Open (File, Byte_IO.In_File, Name);
      while not Byte_IO.End_Of_File (File) loop
         Byte_IO.Read (File, Value);
         Mock.Set_Flash (Next, Value);
         Next := Next + 1;
      end loop;
      Byte_IO.Close (File);
   end Load_Flash;

   procedure Dump (Name : String) is
      File : Byte_IO.File_Type;
   begin
      Byte_IO.Create (File, Byte_IO.Out_File, Name);
      for Address in 0 .. 32 * 1024 - 1 loop
         Byte_IO.Write (File, Mock.Flash (Address));
      end loop;
      for Address in 0 .. 1023 loop
         Byte_IO.Write (File, Mock.EEPROM (Address));
      end loop;
      Byte_IO.Close (File);
   end Dump;

begin
   for Number in 2 .. Argument_Count loop
      Take_Argument (Number);
   end loop;
   Mock.Insert (S);
   if Flash_File > 0 then
      Load_Flash (Argument (Flash_File)
                    (7 .. Argument (Flash_File)'Last));
   end if;
   if Is_Noisy then
      Put_Rom_Text;
   end if;

   while not Is_At_End loop
      Server.Serve (100);
      delay Pause;
      if Is_Restarting then
         Mock.Release_Lines;         --  what a reset does to the pins
         Chip.Close;                 --  and to the program
         Put_Rom_Text;
         while Pipe.Is_There (300) loop
            declare
               Dropped : aliased Byte := 0;
            begin
               exit when Read (0, Dropped'Address, 1) /= 1;
            end;
         end loop;
         Restart_After := Natural'Last;
         Is_Restarting := False;
      end if;
   end loop;
   Chip.Close;

   Dump (Argument (1));
   Ada.Text_IO.Put_Line
     (Ada.Text_IO.Standard_Error,
      "offences" & Mock.Offences'Image
      & " erased" & Mock.Erasures'Image
      & " pages" & Mock.Page_Writes'Image
      & " free " & Mock.Are_Lines_Free'Image);
end Isp_Over_Pipe;
