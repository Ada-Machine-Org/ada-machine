--  SPDX-License-Identifier: Apache-2.0
--
package body Model_Bus
  with
    SPARK_Mode,
    Refined_State => (State => (Registers, Pointer, Selected, Started, Reading))
is
   use type Storage_Element;

   type Register_Array is array (Storage_Element) of Storage_Element;

   Sensor_Address : constant I2C_Address := 16#76#;

   Registers : Register_Array := [others => 0];
   Pointer   : Storage_Element := 0;

   --  Only for SPI
   Selected : Boolean := False;
   Started  : Boolean := False;
   --  The first byte of this selection is there
   Reading  : Boolean := False;

   procedure Set (Register, Value : Storage_Element) is
   begin
      Registers (Register) := Value;
   end Set;

   function Value (Register : Storage_Element) return Storage_Element
   is (Registers (Register));

   --  I2C: the first byte is a register. Then the device takes pairs of a
   --  value and the next register, but this model takes only one value

   procedure Write
     (Address : I2C_Address; Data : Storage_Array; Status : out Bus_Status) is
   begin
      if Address /= Sensor_Address then
         Status := No_Acknowledge;
         return;
      end if;
      Pointer := Data (Data'First);
      if Data'Length > 1 then
         Registers (Pointer) := Data (Data'First + 1);
      end if;
      Status := Ok;
   end Write;

   procedure Read
     (Address : I2C_Address;
      Data    : out Storage_Array;
      Status  : out Bus_Status) is
   begin
      Data := [others => 0];
      if Address /= Sensor_Address then
         Status := No_Acknowledge;
         return;
      end if;
      for Element of Data loop
         Element := Registers (Pointer);
         Pointer := Pointer + 1;
      end loop;
      Status := Ok;
   end Read;

   procedure Write_Read
     (Address  : I2C_Address;
      Data_Out : Storage_Array;
      Data_In  : out Storage_Array;
      Status   : out Bus_Status) is
   begin
      Write (Address, Data_Out, Status);
      if Status = Ok then
         Read (Address, Data_In, Status);
      else
         Data_In := [others => 0];
      end if;
   end Write_Read;

   procedure Transfer
     (Data_Out : Storage_Array;
      Data_In  : out Storage_Array;
      Status   : out Bus_Status) is
   begin
      Data_In := [others => 16#FF#];
      if not Selected then
         Status := Bus_Error;
         return;
      end if;
      for K in Data_Out'Range loop
         if not Started then
            Started := True;
            Reading := (Data_Out (K) and 16#80#) /= 0;
            Pointer := Data_Out (K) or 16#80#;
         else
            if Reading then
               Data_In (Data_In'First + (K - Data_Out'First)) :=
                 Registers (Pointer);
            else
               Registers (Pointer) := Data_Out (K);
            end if;
            Pointer := Pointer + 1;
         end if;
      end loop;
      Status := Ok;
   end Transfer;

   procedure Select_Device is
   begin
      Selected := True;
      Started := False;
   end Select_Device;

   procedure Release_Device is
   begin
      Selected := False;
   end Release_Device;

end Model_Bus;
