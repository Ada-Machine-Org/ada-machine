--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Machine.Blocking.Bitbang_SPI
  with SPARK_Mode
is
   use Machine.GPIO, Machine.SPI;

   --  Not Integer: on AVR counting that in 16 bits took a fifth of the time.
   type Bit_Number is range 1 .. 8;

   procedure Exchange_Byte (Data : in out Byte) is
      In_Level : Level;
   begin
      for Bit in Bit_Number loop
         MOSI.Set (if Data >= 16#80# then High else Low);
         Half_Clock;
         SCK.Set (High);                       --  the device samples here
         Half_Clock;
         In_Level := MISO.Get;                 --  valid until SCK falls
         SCK.Set (Low);                        --  both sides shift here
         Data := Data * 2 + (if In_Level = High then 1 else 0);
      end loop;
   end Exchange_Byte;

   procedure Exchange (TX         : Byte_Array;
                       RX         : out Byte_Array;
                       Timeout_Ms : Milliseconds;
                       Status     : in out Machine.SPI.Transaction_Status)
   is
      pragma Unreferenced (Timeout_Ms);
      Data : Byte;
   begin
      RX := (others => 0);
      if Status /= Ok then
         return;                               --  chained (§7.1)
      elsif TX'Length /= RX'Length then
         Status := Other_Error;
         return;
      end if;
      for I in TX'Range loop
         Data := TX (I);
         Exchange_Byte (Data);
         RX (RX'First + (I - TX'First)) := Data;
      end loop;
   end Exchange;

end Machine.Blocking.Bitbang_SPI;
