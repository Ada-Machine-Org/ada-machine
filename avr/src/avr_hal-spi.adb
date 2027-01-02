--  SPDX-License-Identifier: Apache-2.0
--
with Ada.Unchecked_Conversion;
with AVR_PAC.SPI;

package body AVR_HAL.SPI
  with SPARK_Mode
is
   use AVR_PAC;
   use type HAL.Bus_Status;
   use type Interfaces.Unsigned_8;

   type Control_Byte is new AVR_PAC.SPI.SPCR_Register with Alignment => 1;
   --  GNATprove needs the alignment for the conversion

   function To_Register is new
     Ada.Unchecked_Conversion (Bits_8, Control_Byte);
   --  The field SPR has another type on each kind of chip: a number with two
   --  bits, or an enumeration with one of three sets of names. This is the way
   --  that works for all.

   procedure Configure
     (Clock : Clock_Hertz; Speed : HAL.Positive_Hertz; Mode : HAL.SPI_Mode)
   is
      Cycles  : constant HAL.Positive_Hertz := (Clock - 1) / Speed + 1;
      --  For one bit, rounded up
      Rate    : Bits_8;
      --  Clock / 4, 16, 64, 128
      Double  : Boolean := False;
      --  Clock / 2, 8, 32, 64
      Control : AVR_PAC.SPI.SPCR_Register;
      State   : AVR_PAC.SPI.SPSR_Register;
      Ignored : Bits_8;
   begin
      if Cycles <= 2 then
         Rate := 0;
         Double := True;
      elsif Cycles <= 4 then
         Rate := 0;
      elsif Cycles <= 8 then
         Rate := 1;
         Double := True;
      elsif Cycles <= 16 then
         Rate := 1;
      elsif Cycles <= 32 then
         Rate := 2;
         Double := True;
      elsif Cycles <= 64 then
         Rate := 2;
      else
         Rate := 3;
      end if;
      Control := AVR_PAC.SPI.SPCR_Register (To_Register (Rate));
      Control.SPE := True;
      Control.MSTR := True;
      Control.CPOL := Mode in HAL.Mode_2 | HAL.Mode_3;
      Control.CPHA := Mode in HAL.Mode_1 | HAL.Mode_3;
      AVR_PAC.SPI.SPSR := (SPI2X => Double, others => <>);
      AVR_PAC.SPI.SPCR := Control;
      --  If the hardware has ended the role as controller, SPIF is still set.
      --  Reading both registers clears it
      State := AVR_PAC.SPI.SPSR;
      Ignored := AVR_PAC.SPI.SPDR;
      pragma Unreferenced (State, Ignored);
   end Configure;

   function Is_Controller return Boolean
   with Volatile_Function;
   --  The hardware clears this bit if SS is an input and low

   function Is_Controller return Boolean is
      Control : constant AVR_PAC.SPI.SPCR_Register := AVR_PAC.SPI.SPCR;
   begin
      return Control.MSTR;
   end Is_Controller;

   procedure Exchange
     (Item : in out HAL.Storage_Element; Status : out HAL.Bus_Status);

   procedure Exchange
     (Item : in out HAL.Storage_Element; Status : out HAL.Bus_Status)
   is
      Byte       : Bits_8;
      Controller : Boolean := Is_Controller;
   begin
      if not Controller then
         --  Nobody makes the clock for this byte
         Item := 0;
         Status := HAL.Bus_Error;
         return;
      end if;
      AVR_PAC.SPI.SPDR := Bits_8 (Item);
      for Poll in 1 .. Polls loop
         declare
            State : constant AVR_PAC.SPI.SPSR_Register := AVR_PAC.SPI.SPSR;
         begin
            if State.SPIF then
               --  Reading SPSR and then SPDR clears SPIF
               Byte := AVR_PAC.SPI.SPDR;
               Item := HAL.Storage_Element (Byte);
               --  SPIF is also set if the hardware has ended the role as
               --  controller in the meantime
               Controller := Is_Controller;
               Status := (if Controller then HAL.Ok else HAL.Bus_Error);
               return;
            end if;
         end;
      end loop;
      Item := 0;
      Status := HAL.Timeout;
   end Exchange;

   procedure Transfer
     (Data_Out : HAL.Storage_Array;
      Data_In  : out HAL.Storage_Array;
      Status   : out HAL.Bus_Status)
   is
      Item : HAL.Storage_Element;
   begin
      Data_In := [others => 0];
      Status := HAL.Ok;
      for I in Data_Out'Range loop
         Item := Data_Out (I);
         Exchange (Item, Status);
         exit when Status /= HAL.Ok;
         Data_In (Data_In'First + (I - Data_Out'First)) := Item;
      end loop;
   end Transfer;

end AVR_HAL.SPI;
