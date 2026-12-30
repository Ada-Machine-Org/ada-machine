--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ESP8266_PAC.RTC_GPIO; use ESP8266_PAC.RTC_GPIO;
with Interfaces;           use Interfaces;

package body ESP8266.GPIO16
  with SPARK_Mode
is
   --  Every register is read alone into a constant first (SPARK RM
   --  7.1.3(9)).

   procedure Configure (Dir : Direction; P : Pull := Floating) is
      Pad    : constant Unsigned_32 := PAD_XPD_DCDC_CONF;
      Conf   : constant Unsigned_32 := RTC_GPIO_CONF;
      Enable : constant Unsigned_32 := RTC_GPIO_ENABLE;
   begin
      PAD_XPD_DCDC_CONF :=
        (Pad and not (XPD_FUNC_MASK or XPD_PULLDOWN))
        or XPD_FUNC_RTC_GPIO
        or (if P = Pull_Down then XPD_PULLDOWN else 0);
      RTC_GPIO_CONF := Conf and not PIN;
      RTC_GPIO_ENABLE :=
        (case Dir is
            when Output => Enable or PIN,
            when Input  => Enable and not PIN);
   end Configure;

   procedure Set_High is
      Out_Now : constant Unsigned_32 := RTC_GPIO_OUT;
   begin
      RTC_GPIO_OUT := Out_Now or PIN;
   end Set_High;

   procedure Set_Low is
      Out_Now : constant Unsigned_32 := RTC_GPIO_OUT;
   begin
      RTC_GPIO_OUT := Out_Now and not PIN;
   end Set_Low;

   function Is_High return Boolean is
      In_Now : constant Unsigned_32 := RTC_GPIO_IN_DATA;
   begin
      return (In_Now and PIN) /= 0;
   end Is_High;

end ESP8266.GPIO16;
