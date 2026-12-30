--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Mock_I2C_Port
  with SPARK_Mode => Off
is
   use Machine.I2C;

   type Command is record
      Is_Read : Boolean := False;
      Stop    : Boolean := False;
   end record;

   Depth : constant := 4;
   Fifo  : array (1 .. Depth) of Command;
   Used  : Natural range 0 .. Depth := 0;

   Kind_Now   : Fault := None;
   Fault_Byte : Positive := 1;

   Target    : Address_7_Bit := 0;
   Bus_Open  : Boolean := False;     --  after START, before STOP
   Stopping  : Boolean := False;     --  the STOP after an abort is due
   Latched   : Bus_Status := Ok;     --  the abort, until somebody takes it
   Written   : Natural := 0;
   Received  : Natural := 0;         --  bytes in the RX FIFO
   Next_Byte : Byte := 0;

   procedure Reset (Kind : Fault := None; Fault_At : Positive := 1) is
   begin
      Used := 0; Kind_Now := Kind; Fault_Byte := Fault_At; Target := 0;
      Bus_Open := False; Stopping := False; Latched := Ok;
      Written := 0; Received := 0; Next_Byte := 0;
   end Reset;

   function Is_Bus_Free return Boolean is (not Bus_Open);
   function Bytes_Written return Natural is (Written);

   procedure Abort_With (S : Bus_Status) is
   begin
      Latched  := S;
      Used     := 0;                 --  the hardware flushes the FIFO
      Stopping := True;
   end Abort_With;

   --  One step of the bus: the address, one byte, or the STOP after an abort.
   procedure Step is
      C : Command;
   begin
      if Kind_Now = Stuck then
         return;
      elsif Stopping then
         Stopping := False;
         Bus_Open := False;
      elsif Used > 0 and then not Bus_Open then
         Bus_Open := True;
         if Target /= Device_Address then
            Abort_With (Nack_Address);
         end if;
      elsif Used > 0 then
         C := Fifo (1);
         Fifo (1 .. Depth - 1) := Fifo (2 .. Depth);
         Used := Used - 1;
         if C.Is_Read then
            Received := Received + 1;
         elsif Kind_Now = Nack_On_Byte and then Written + 1 = Fault_Byte then
            Abort_With (Nack_Data);
            return;
         elsif Kind_Now = Lost_On_Byte and then Written + 1 = Fault_Byte then
            Abort_With (Arbitration_Lost);
            return;
         else
            Written := Written + 1;
         end if;
         if C.Stop then
            Bus_Open := False;
         end if;
      end if;
   end Step;

   procedure Take_Abort (Status : in out Bus_Status) is
   begin
      if Latched /= Ok then
         Status  := Latched;
         Latched := Ok;
      end if;
   end Take_Abort;

   procedure Set_Target (Address : Address_7_Bit) is
   begin
      Target  := Address;
      Latched := Ok;
   end Set_Target;

   function Can_Push return Boolean is
   begin
      Step;
      return Used < Depth;
   end Can_Push;

   procedure Push (C : Command; Status : in out Bus_Status) is
   begin
      if Status /= Ok then
         return;
      end if;
      Take_Abort (Status);
      if Status = Ok then
         Used := Used + 1;
         Fifo (Used) := C;
      end if;
   end Push;

   procedure Push_Write (Data : Byte; Stop : Boolean;
                         Status : in out Bus_Status)
   is
      pragma Unreferenced (Data);
   begin
      Push ((Is_Read => False, Stop => Stop), Status);
   end Push_Write;

   procedure Push_Read_Request (Stop : Boolean; Status : in out Bus_Status) is
   begin
      Push ((Is_Read => True, Stop => Stop), Status);
   end Push_Read_Request;

   function Can_Pop return Boolean is
   begin
      Step;
      return Received > 0 or else Latched /= Ok;
   end Can_Pop;

   procedure Pop (Data : out Byte; Status : in out Bus_Status) is
   begin
      Data := 0;
      if Status /= Ok then
         return;
      end if;
      Take_Abort (Status);
      if Status = Ok then
         Received  := Received - 1;
         Next_Byte := Next_Byte + 1;
         Data      := Next_Byte;
      end if;
   end Pop;

   function Can_Finish return Boolean is
   begin
      Step;
      return Used = 0 and then not Bus_Open;
   end Can_Finish;

   procedure Finish (Status : in out Bus_Status) is
   begin
      if Status = Ok then
         Take_Abort (Status);
      end if;
   end Finish;
end Mock_I2C_Port;
