--  SPDX-License-Identifier: Apache-2.0
--
with Interfaces;

package body STM32_HAL.Pin
  with SPARK_Mode
is
   use Interfaces;
   use all type Ports.Port_Register;

   Place : constant Natural := Natural (Number);

   procedure Change
     (Register : Ports.Changeable;
      Bits     : Positive;
      First    : Natural;
      Value    : Unsigned_32)
   with
     Pre =>
       Bits <= 4 and then First <= 32 - Bits and then Value < 2 ** Bits,
     Inline;
   --  Writes a field of this many bits that begins at bit First

   ------------
   -- Change --
   ------------

   procedure Change
     (Register : Ports.Changeable;
      Bits     : Positive;
      First    : Natural;
      Value    : Unsigned_32)
   is
      Mask : constant Unsigned_32 := Shift_Left (2 ** Bits - 1, First);
      Word : Unsigned_32;
   begin
      P.Read (Register, Word);
      P.Write (Register, (Word and not Mask) or Shift_Left (Value, First));
   end Change;

   ------------------------
   -- Configure_Function --
   ------------------------

   procedure Configure_Function
     (Number     : Function_Number;
      Open_Drain : Boolean := False;
      Pull_Up    : Boolean := False) is
   begin
      P.Enable_Clock;
      --  The mode is last, so that the pin never has a wrong function
      Change (Output_Type, 1, Place, (if Open_Drain then 1 else 0));
      Change (Pull, 2, 2 * Place, (if Pull_Up then 1 else 0));
      Change (Speed, 2, 2 * Place, 2);
      Change
        (Register => (if Place < 8 then Function_Low else Function_High),
         Bits     => 4,
         First    => 4 * (Place mod 8),
         Value    => Unsigned_32 (Number));
      Change (Mode, 2, 2 * Place, 2);
   end Configure_Function;

   ----------------------
   -- Configure_Output --
   ----------------------

   procedure Configure_Output (High : Boolean) is
   begin
      P.Enable_Clock;
      if High then
         Set_High;
      else
         Set_Low;
      end if;
      Change (Output_Type, 1, Place, 0);
      Change (Pull, 2, 2 * Place, 0);
      Change (Speed, 2, 2 * Place, 2);
      Change (Mode, 2, 2 * Place, 1);
   end Configure_Output;

   --------------
   -- Set_High --
   --------------

   procedure Set_High is
   begin
      P.Write (Set_Reset, Shift_Left (1, Place));
   end Set_High;

   -------------
   -- Set_Low --
   -------------

   procedure Set_Low is
   begin
      P.Write (Set_Reset, Shift_Left (1, Place + 16));
   end Set_Low;

end STM32_HAL.Pin;
