--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ESP32C3_PAC.GPIO; use ESP32C3_PAC.GPIO;
with Interfaces; use Interfaces;

package body ESP32C3.GPIO
  with SPARK_Mode
is

   function Mask (Pin : Pin_Id) return Unsigned_32 is
     (Shift_Left (1, Natural (Pin)));

   procedure Configure (Pin : Pin_Id; Dir : Direction) is
      use ESP32C3_PAC.IO_MUX;
      P   : constant Pad_Index := Pad_Index (Pin);
      Pad : constant Unsigned_32 := Pads (P);   --  read alone (RM 7.1.3(9))
   begin
      Pads (P) := (Pad and not Shift_Left (MCU_SEL_MASK, MCU_SEL_SHIFT))
                  or Shift_Left (FUNC_GPIO, MCU_SEL_SHIFT) or FUN_IE;
      case Dir is
         when Output => GPIO_ENABLE_W1TS := Mask (Pin);
         when Input  => GPIO_ENABLE_W1TC := Mask (Pin);
      end case;
   end Configure;

   procedure Set_High (Pin : Pin_Id) is
   begin
      GPIO_OUT_W1TS := Mask (Pin);
   end Set_High;

   procedure Set_Low (Pin : Pin_Id) is
   begin
      GPIO_OUT_W1TC := Mask (Pin);
   end Set_Low;

   function Is_High (Pin : Pin_Id) return Boolean is
      --  GPIO_IN read alone into a local first: SPARK requires a
      --  volatile (Async_Writers) object's read to be the whole
      --  right-hand side of an assignment/declaration, not combined
      --  with other operators in the same expression (SPARK RM
      --  7.1.3(9)) -- "In" is an ordinary, non-volatile local from here.
      In_Bits : constant Unsigned_32 := GPIO_IN;
   begin
      return (In_Bits and Mask (Pin)) /= 0;
   end Is_High;

end ESP32C3.GPIO;
