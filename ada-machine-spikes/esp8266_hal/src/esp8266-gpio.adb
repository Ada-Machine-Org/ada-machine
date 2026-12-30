--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ESP8266_PAC.GPIO;   use ESP8266_PAC.GPIO;
with ESP8266_PAC.IO_MUX; use ESP8266_PAC.IO_MUX;
with Interfaces;         use Interfaces;

package body ESP8266.GPIO
  with SPARK_Mode
is

   function Mask (Pin : Pin_Id) return Unsigned_32 is
     (Shift_Left (1, Natural (Number_Of (Pin))));

   --  SDK driver/gpio.c, GPIO_PIN_REG
   function Pad_Of (Pin : Pin_Id) return Pad_Name is
     (case Pin is
         when GPIO0  => ESP8266_PAC.IO_MUX.GPIO0,
         when GPIO1  => U0TXD,
         when GPIO2  => ESP8266_PAC.IO_MUX.GPIO2,
         when GPIO3  => U0RXD,
         when GPIO4  => ESP8266_PAC.IO_MUX.GPIO4,
         when GPIO5  => ESP8266_PAC.IO_MUX.GPIO5,
         when GPIO12 => MTDI,
         when GPIO13 => MTCK,
         when GPIO14 => MTMS,
         when GPIO15 => MTDO)
     with Post => Pad_Of'Result not in SD_CLK .. SD_CMD;

   function GPIO_Function (Pin : Pin_Id) return Unsigned_32 is
     (case Pin is
         when GPIO0 | GPIO2 | GPIO4 | GPIO5 => FUNC_GPIO_OF_GPIO_PADS,
         when others                        => FUNC_GPIO_OF_OTHER_PADS);

   procedure Configure (Pin : Pin_Id; Dir : Direction; P : Pull := Floating)
   is
      Pad     : constant Pad_Name := Pad_Of (Pin);
      Number  : constant ESP8266_PAC.GPIO.Pin_Number :=
        ESP8266_PAC.GPIO.Pin_Number (Number_Of (Pin));
      Pad_Now : constant Unsigned_32 := Pads (Pad);     --  read alone
      Pin_Now : constant Unsigned_32 := GPIO_PIN (Number);
                                             --  (SPARK RM 7.1.3(9))
   begin
      --  The driver first, so that an open-drain line is never driven high.
      GPIO_PIN (Number) :=
        (Pin_Now and not (PIN_DRIVER or PIN_INT_TYPE or PIN_SOURCE))
        or (if Dir = Open_Drain then PIN_DRIVER else 0);
      Pads (Pad) :=
        (Pad_Now and not (FUNC_MASK or PULLUP))
        or Shift_Left (GPIO_Function (Pin), FUNC_SHIFT)
        or (if P = Pull_Up then PULLUP else 0);
      case Dir is
         when Input               => GPIO_ENABLE_W1TC := Mask (Pin);
         when Output | Open_Drain => GPIO_ENABLE_W1TS := Mask (Pin);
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
      In_Bits : constant Unsigned_32 := GPIO_IN;        --  read alone
   begin
      return (In_Bits and Mask (Pin)) /= 0;
   end Is_High;

end ESP8266.GPIO;
