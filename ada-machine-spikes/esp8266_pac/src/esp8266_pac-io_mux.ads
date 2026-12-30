--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266 IO_MUX, base 0x6000_0800: function and pull-up of each pad.
--  Source: SDK pin_mux_register.h (offsets, bits, function numbers) and
--  driver/gpio.c (which pin has which register).
--
--  The registers are not in the order of the pins but of the pads' names:
--  MTDI, MTCK, MTMS, MTDO, U0RXD, U0TXD, the six of the flash, then
--  GPIO0, 2, 4 and 5. The first word (offset 0) belongs to no pad.
with System;
with System.Storage_Elements; use System.Storage_Elements;
with Interfaces; use Interfaces;

package ESP8266_PAC.IO_MUX
  with Preelaborate, SPARK_Mode
is
   Base : constant System.Address := System'To_Address (16#6000_0800#);

   --  In the order of the registers. The pads SD_CLK .. SD_CMD are GPIO6 ..
   --  GPIO11; the flash with the program is on them.
   type Pad_Name is
     (MTDI, MTCK, MTMS, MTDO, U0RXD, U0TXD,
      SD_CLK, SD_DATA0, SD_DATA1, SD_DATA2, SD_DATA3, SD_CMD,
      GPIO0, GPIO2, GPIO4, GPIO5)
     with Discard_Names;
   type Pad_Array is array (Pad_Name) of Unsigned_32
     with Component_Size => 32;
   Pads : Pad_Array
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => Base + 16#04#;

   --  The function number has three bits: [1:0] in bits 5:4, [2] in bit 8.
   FUNC_MASK  : constant := 16#130#;
   FUNC_SHIFT : constant := 4;
   PULLUP     : constant := 2#1# * 2**7;

   --  The function that is the GPIO: 0 on the pads that are named after
   --  one, 3 on all others.
   FUNC_GPIO_OF_GPIO_PADS  : constant := 0;
   FUNC_GPIO_OF_OTHER_PADS : constant := 3;
   FUNC_UART0              : constant := 0;       --  of U0RXD and U0TXD

end ESP8266_PAC.IO_MUX;
