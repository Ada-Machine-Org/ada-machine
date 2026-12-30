--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Machine.Blocking.Bitbang_SPI -- an SPI master on three ordinary pins,
--  for boards whose device is not wired to the SPI peripheral (spike 5).
--  Mode 0, MSB first; chip select stays with the caller, as everywhere.
--
--  The clock runs as fast as the pins can be set. On an 8-bit MCU that is
--  far below what devices accept; on a fast core with a slow device it may
--  not be, and this adapter has no setting for it yet.
with Machine.SPI;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Machine.Blocking.Generic_SPI_Master;
generic
   with package SCK  is new Machine.GPIO.Generic_Digital_Out (<>);
   with package MOSI is new Machine.GPIO.Generic_Digital_Out (<>);
   with package MISO is new Machine.GPIO.Generic_Digital_In (<>);
package Machine.Blocking.Bitbang_SPI
  with SPARK_Mode
is
   --  Full duplex. Nothing here can hang, so Timeout_Ms is not needed;
   --  Status becomes Other_Error if the two buffers differ in length.
   procedure Exchange (TX         : Byte_Array;
                       RX         : out Byte_Array;
                       Timeout_Ms : Milliseconds;
                       Status     : in out Machine.SPI.Transaction_Status);

   package As_Blocking is new Machine.Blocking.Generic_SPI_Master
     (Exchange => Exchange);
end Machine.Blocking.Bitbang_SPI;
