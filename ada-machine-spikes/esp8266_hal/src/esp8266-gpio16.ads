--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266.GPIO16 -- the pin that belongs to the RTC. It has a pull-down
--  instead of a pull-up, no open drain and no interrupt. Boards often connect
--  it to RESET, to wake the chip from deep sleep; there it must not be used.
--
--  Set_High and Set_Low read, change and write back a register, so unlike
--  those of ESP8266.GPIO they must not interrupt each other.
with ESP8266_PAC.RTC_GPIO;

package ESP8266.GPIO16
  with Preelaborate, SPARK_Mode
is
   type Direction is (Input, Output);
   type Pull is (Floating, Pull_Down);

   procedure Configure (Dir : Direction; P : Pull := Floating)
     with Global => (In_Out => (ESP8266_PAC.RTC_GPIO.PAD_XPD_DCDC_CONF,
                                ESP8266_PAC.RTC_GPIO.RTC_GPIO_CONF,
                                ESP8266_PAC.RTC_GPIO.RTC_GPIO_ENABLE));

   procedure Set_High
     with Global => (In_Out => ESP8266_PAC.RTC_GPIO.RTC_GPIO_OUT);
   procedure Set_Low
     with Global => (In_Out => ESP8266_PAC.RTC_GPIO.RTC_GPIO_OUT);
   function Is_High return Boolean
     with Volatile_Function,
          Global => (Input => ESP8266_PAC.RTC_GPIO.RTC_GPIO_IN_DATA);
end ESP8266.GPIO16;
