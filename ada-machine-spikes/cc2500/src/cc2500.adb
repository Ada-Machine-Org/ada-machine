--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body CC2500
  with SPARK_Mode
is
   use type Machine.SPI.Transaction_Status;

   Read_Flag  : constant Byte := 16#80#;
   Burst_Flag : constant Byte := 16#40#;
   PATABLE    : constant Byte := 16#3E#;
   FIFO       : constant Byte := 16#3F#;
   CC2500_Id  : constant Byte := 16#80#;       --  its value
   Timeout_Ms : constant := 2;

   --  One byte inside a transaction the caller has opened with CS.Assert.
   --  Data is replaced by the byte that came back.
   procedure Exchange (Data : in out Byte; Status : in out Device_Status) is
      T  : Machine.SPI.Transaction_Status := Machine.SPI.Ok;
      RX : Byte_Array (1 .. 1);
   begin
      if Status /= Ok then
         return;
      end if;
      Bus.Exchange ((1 => Data), RX, Timeout_Ms, T);
      Data := RX (1);
      if T = Machine.SPI.Timed_Out then
         Status := Timed_Out;
      elsif T /= Machine.SPI.Ok then
         Status := Bus_Fault;
      end if;
   end Exchange;

   --  Header and one data byte.
   procedure Access_One (Header : Byte; Value : in out Byte;
                         Status : in out Device_Status)
   is
      H : Byte := Header;
   begin
      if Status = Ok then
         CS.Assert;
         Exchange (H, Status);
         Exchange (Value, Status);
         CS.Deassert;                          --  whatever happened (§7.1)
      end if;
   end Access_One;

   procedure Write (Reg : Register; Value : Register_Value;
                    Status : in out Device_Status)
   is
      V : Byte := Byte (Value);
   begin
      Access_One (Register'Pos (Reg), V, Status);
   end Write;

   procedure Read (Reg : Register; Value : out Register_Value;
                   Status : in out Device_Status)
   is
      V : Byte := 0;
   begin
      Access_One (Register'Pos (Reg) or Read_Flag, V, Status);
      Value := Register_Value (V);
   end Read;

   --  Read with the burst bit set: without it, the address is a strobe.
   function Header_Of (Reg : Status_Register) return Byte is
     ((16#30# + Status_Register'Pos (Reg)) or Read_Flag or Burst_Flag);

   procedure Read (Reg : Status_Register; Value : out Register_Value;
                   Status : in out Device_Status)
   is
      V : Byte := 0;
   begin
      Access_One (Header_Of (Reg), V, Status);
      Value := Register_Value (V);
   end Read;

   procedure Configure (List : Settings; Status : in out Device_Status) is
   begin
      for S of List loop
         Write (S.Reg, S.Value, Status);
      end loop;
   end Configure;

   procedure Command (S : Strobe; Answer : out Status_Byte;
                      Status : in out Device_Status)
   is
      H : Byte := Strobe'Enum_Rep (S);
   begin
      if Status = Ok then
         CS.Assert;
         Exchange (H, Status);
         CS.Deassert;
      end if;
      Answer := Status_Byte (H);
   end Command;

   procedure Command (S : Strobe; Status : in out Device_Status) is
      H : Byte := Strobe'Enum_Rep (S);
   begin
      if Status = Ok then
         CS.Assert;
         Exchange (H, Status);
         CS.Deassert;
      end if;
   end Command;

   procedure Set_Address (To : Address; Status : in out Device_Status) is
   begin
      Write (ADDR, Register_Value (To), Status);
   end Set_Address;

   procedure Set_Frequency_Offset (To     : Frequency_Offset;
                                   Status : in out Device_Status) is
   begin
      Write (FSCTRL0, Register_Value'Mod (To), Status);
   end Set_Frequency_Offset;

   procedure Set_Power (Code : Power_Code; Status : in out Device_Status) is
      V : Byte := Byte (Code);
   begin
      Access_One (PATABLE, V, Status);
   end Set_Power;

   procedure Write_Power_Table (Data : Power_Table;
                                Status : in out Device_Status)
   is
      H : Byte := PATABLE or Burst_Flag;
      V : Byte;
   begin
      if Status = Ok then
         CS.Assert;
         Exchange (H, Status);
         for Code of Data loop
            V := Byte (Code);
            Exchange (V, Status);
         end loop;
         CS.Deassert;
      end if;
   end Write_Power_Table;

   procedure Read_Power_Table (Data : out Power_Table;
                               Status : in out Device_Status)
   is
      H : Byte := PATABLE or Read_Flag or Burst_Flag;
      V : Byte;
   begin
      Data := (others => 0);
      if Status = Ok then
         CS.Assert;
         Exchange (H, Status);
         for Code of Data loop
            V := 0;
            Exchange (V, Status);
            Code := Power_Code (V);
         end loop;
         CS.Deassert;
      end if;
   end Read_Power_Table;

   procedure Read_FIFO (Data : out Byte_Array;
                        Status : in out Device_Status)
   is
      H : Byte := FIFO or Read_Flag or Burst_Flag;
   begin
      Data := (others => 0);
      if Status = Ok then
         CS.Assert;
         Exchange (H, Status);
         for B of Data loop
            Exchange (B, Status);
         end loop;
         CS.Deassert;
      end if;
   end Read_FIFO;

   procedure Write_FIFO (Data : Byte_Array;
                         Status : in out Device_Status)
   is
      H : Byte := FIFO or Burst_Flag;
      V : Byte;
   begin
      if Status = Ok then
         CS.Assert;
         Exchange (H, Status);
         for B of Data loop
            V := B;
            Exchange (V, Status);
         end loop;
         CS.Deassert;
      end if;
   end Write_FIFO;

   procedure Initialize (Status : in out Device_Status) is
      Part : Byte := 0;
   begin
      if Status /= Ok then
         return;
      end if;
      --  Manual power-on reset (datasheet, "Manual Reset"): a pulse on CS,
      --  at least 40 us of quiet, then SRES. The crystal then starts anew,
      --  which SO signals; waiting its typical 150 us several times over
      --  spares the driver a formal for reading that pin.
      CS.Deassert;
      Wait.Delay_Us (10);
      CS.Assert;
      Wait.Delay_Us (10);
      CS.Deassert;
      Wait.Delay_Us (100);
      Command (SRES, Status);
      Wait.Delay_Us (1_000);

      Access_One (Header_Of (PARTNUM), Part, Status);
      if Status = Ok and then Part /= CC2500_Id then
         Status := Not_Found;
      end if;
   end Initialize;

   procedure Calibrate (Channel : Channel_Number; Result : out Calibration;
                        Status : in out Device_Status) is
   begin
      Result := No_Calibration;
      Command (SIDLE, Status);
      Write (CHANNR, Register_Value (Channel), Status);
      Command (SCAL, Status);
      if Status = Ok then
         Wait.Delay_Us (900);                  --  721 us at 26 MHz
      end if;
      Read (FSCAL3, Result.F3, Status);
      Read (FSCAL2, Result.F2, Status);
      Read (FSCAL1, Result.F1, Status);
   end Calibrate;

   procedure Tune (Channel : Channel_Number; Using : Calibration;
                   Status : in out Device_Status) is
   begin
      Command (SIDLE, Status);
      Write (CHANNR, Register_Value (Channel), Status);
      Write (FSCAL3, Using.F3, Status);
      Write (FSCAL2, Using.F2, Status);
      Write (FSCAL1, Using.F1, Status);
   end Tune;

end CC2500;
