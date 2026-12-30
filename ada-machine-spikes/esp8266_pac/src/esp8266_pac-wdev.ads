--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266: the one register of the radio's MAC block that is of use here.
--  Source: SDK eagle_soc.h, WDEV_RAND = WDEV_COUNT_REG (0x3FF2_0C00) +
--  0x244; esp_random in source/hw_random.c reads it. No document says where
--  the numbers come from, or whether they need the radio (see ESP8266.RNG).
with System;
with System.Storage_Elements; use System.Storage_Elements;
with Interfaces; use Interfaces;

package ESP8266_PAC.WDEV
  with Preelaborate, SPARK_Mode
is
   Base : constant System.Address := System'To_Address (16#3FF2_0C00#);

   WDEV_RAND : Unsigned_32
     with Import, Volatile, Async_Writers, Effective_Writes => False,
          Volatile_Full_Access, Size => 32, Address => Base + 16#244#;

end ESP8266_PAC.WDEV;
