--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266 GPIO16 (pad XPD_DCDC), which belongs to the RTC and not to the
--  GPIO block, base 0x6000_0700.
--  Source: SDK eagle_soc.h (addresses) and driver/gpio.c (the values).
--  Bit 0 of each register is the pin.
with System;
with System.Storage_Elements; use System.Storage_Elements;
with Interfaces; use Interfaces;

package ESP8266_PAC.RTC_GPIO
  with Preelaborate, SPARK_Mode
is
   Base : constant System.Address := System'To_Address (16#6000_0700#);

   RTC_GPIO_OUT : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32, Address => Base + 16#68#;
   RTC_GPIO_ENABLE : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32, Address => Base + 16#74#;
   RTC_GPIO_IN_DATA : Unsigned_32
     with Import, Volatile, Async_Writers, Effective_Writes => False,
          Volatile_Full_Access, Size => 32, Address => Base + 16#8C#;
   RTC_GPIO_CONF : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32, Address => Base + 16#90#;
   PAD_XPD_DCDC_CONF : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32, Address => Base + 16#A0#;

   PIN               : constant := 2#1#;
   XPD_FUNC_MASK     : constant := 2#100_0011#;   --  bits 6, 1 and 0
   XPD_FUNC_RTC_GPIO : constant := 1;
   XPD_PULLDOWN      : constant := 2#1# * 2**3;

end ESP8266_PAC.RTC_GPIO;
