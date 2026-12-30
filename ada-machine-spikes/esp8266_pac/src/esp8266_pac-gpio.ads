--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266 GPIO, GPIO0 .. GPIO15, base 0x6000_0300.
--  Source: TRM appendix 1 (GPIO registers); SDK gpio_register.h and
--  gpio_struct.h agree. Bit n is pin n. GPIO16 is not here, see RTC_GPIO.
--  Full 32-bit accesses only, as on the ESP32-C3.
with System;
with System.Storage_Elements; use System.Storage_Elements;
with Interfaces; use Interfaces;

package ESP8266_PAC.GPIO
  with Preelaborate, SPARK_Mode
is
   Base : constant System.Address := System'To_Address (16#6000_0300#);

   --  Writing 1 to a bit sets or clears the level of that pin alone.
   GPIO_OUT_W1TS : Unsigned_32
     with Import, Volatile, Async_Readers, Effective_Writes => True,
          Volatile_Full_Access, Size => 32,
          Address => Base + 16#04#;
   GPIO_OUT_W1TC : Unsigned_32
     with Import, Volatile, Async_Readers, Effective_Writes => True,
          Volatile_Full_Access, Size => 32,
          Address => Base + 16#08#;

   --  The same for the output driver.
   GPIO_ENABLE_W1TS : Unsigned_32
     with Import, Volatile, Async_Readers, Effective_Writes => True,
          Volatile_Full_Access, Size => 32,
          Address => Base + 16#10#;
   GPIO_ENABLE_W1TC : Unsigned_32
     with Import, Volatile, Async_Readers, Effective_Writes => True,
          Volatile_Full_Access, Size => 32,
          Address => Base + 16#14#;

   --  The level at the pin [15:0], also of a pin that is an output: the
   --  SDK's own software I2C (driver/i2c.c) reads its open-drain outputs
   --  here. [31:16] are the strapping pins at reset.
   GPIO_IN : Unsigned_32
     with Import, Volatile, Async_Writers, Effective_Writes => False,
          Volatile_Full_Access, Size => 32,
          Address => Base + 16#18#;

   --  GPIO_PINn: one register per pin.
   type Pin_Number is range 0 .. 15;
   type Pin_Array is array (Pin_Number) of Unsigned_32
     with Component_Size => 32;
   GPIO_PIN : Pin_Array
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => Base + 16#28#;

   PIN_DRIVER   : constant := 2#1# * 2**2;        --  1: open drain
   PIN_INT_TYPE : constant := 2#111# * 2**7;      --  0: no interrupt
   PIN_SOURCE   : constant := 2#1# * 2**0;        --  1: sigma-delta

end ESP8266_PAC.GPIO;
