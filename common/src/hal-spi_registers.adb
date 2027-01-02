--  SPDX-License-Identifier: Apache-2.0
--
package body HAL.SPI_Registers
  with SPARK_Mode
is
   use type Storage_Element;

   Read_Bit : constant Storage_Element := 16#80#;

   procedure Read
     (First  : Storage_Element;
      Data   : out Storage_Array;
      Status : out Bus_Status)
   is
      Sent     : Storage_Array (0 .. Data'Length) := [others => 0];
      Received : Storage_Array (0 .. Data'Length);
   begin
      Sent (0) := First or Read_Bit;
      Bus.Select_Device;
      Bus.Transfer (Sent, Received, Status);
      Bus.Release_Device;

      --  The device sends nothing useful during the first byte
      Data := Received (1 .. Received'Last);
   end Read;

   procedure Write
     (Register : Storage_Element;
      Value    : Storage_Element;
      Status   : out Bus_Status)
   is
      Ignored : Storage_Array (0 .. 1);
   begin
      Bus.Select_Device;
      Bus.Transfer
        ([0 => Register and not Read_Bit, 1 => Value], Ignored, Status);
      Bus.Release_Device;
   end Write;

end HAL.SPI_Registers;
