--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Machine.Regmap;

package body Mock_I2C_Bus
  with SPARK_Mode => Off,    --  plain test double
       Refined_State => (State => (Scratch, Speed, Changes, Pending,
                                   Trace, Length))
is
   use Machine.I2C;
   use Machine.Regmap;

   Scratch : Byte_Array (1 .. 256) := (others => 0);
   Speed   : Bus_Speed := Standard_Mode;
   Changes : Natural := 0;
   Pending : Transaction_Status := Ok;

   Max_Trace : constant := 512;
   Trace  : array (1 .. Max_Trace) of Trace_Entry;
   Length : Natural := 0;

   procedure Note (Kind : Entry_Kind; Address : Address_7_Bit) is
   begin
      if Length < Max_Trace then
         Length := Length + 1;
         Trace (Length) := (Kind, Address, Speed);
      end if;
   end Note;

   procedure Reset_Trace is
   begin
      Length  := 0;
      Changes := 0;
   end Reset_Trace;

   function Trace_Length return Natural is (Length);
   function Trace_At (I : Positive) return Trace_Entry is (Trace (I));
   function Speed_Changes return Natural is (Changes);

   procedure Set_Speed (Cfg : Config) is
   begin
      Speed   := Cfg.Speed;
      Changes := Changes + 1;
   end Set_Speed;

   procedure Fail_Next (S : Transaction_Status) is
   begin
      Pending := S;
   end Fail_Next;

   --  Shared prologue: chained skip, trace, injected failure, address.
   function Start (Address : Address_7_Bit;
                   Status  : in out Transaction_Status) return Boolean is
   begin
      if Status /= Ok then
         return False;
      end if;
      Note (Transfer, Address);
      if Pending /= Ok then
         Status  := Pending;
         Pending := Ok;
         return False;
      end if;
      if Address /= BME280_Address and then Address /= Scratch_Address then
         Status := Nack_Address;
         return False;
      end if;
      return True;
   end Start;

   procedure Write (Address    : Address_7_Bit;
                    Data       : Byte_Array;
                    Timeout_Ms : Machine.Milliseconds;
                    Status     : in out Transaction_Status)
   is
      pragma Unreferenced (Timeout_Ms);
      A   : Access_Status := Machine.Regmap.Ok;
      Reg : Natural;
   begin
      if not Start (Address, Status) or else Data'Length = 0 then
         return;
      end if;
      Reg := Natural (Data (Data'First));
      for I in Data'First + 1 .. Data'Last loop
         if Address = BME280_Address then
            Mock_Regmap.Write_Reg (Reg_Address (Reg mod 256), Data (I), A);
         else
            Scratch (Reg mod 256 + 1) := Data (I);
         end if;
         Reg := Reg + 1;
      end loop;
   end Write;

   procedure Write_Read (Address    : Address_7_Bit;
                         Command    : Byte_Array;
                         Response   : out Byte_Array;
                         Timeout_Ms : Machine.Milliseconds;
                         Status     : in out Transaction_Status)
   is
      pragma Unreferenced (Timeout_Ms);
      A   : Access_Status := Machine.Regmap.Ok;
      Reg : Natural;
   begin
      Response := (others => 0);
      if not Start (Address, Status) or else Command'Length = 0 then
         return;
      end if;
      Reg := Natural (Command (Command'First));
      if Address = BME280_Address then
         Mock_Regmap.Read_Regs (Reg_Address (Reg), Response, A);
      else
         for I in Response'Range loop
            Response (I) := Scratch ((Reg + I - Response'First) mod 256 + 1);
         end loop;
      end if;
   end Write_Read;
end Mock_I2C_Bus;
