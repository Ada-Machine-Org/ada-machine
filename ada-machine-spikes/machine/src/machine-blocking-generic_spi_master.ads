--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  The blocking execution model's SPI master contract (chip select
--  excluded, as in Machine.SPI).
with Machine.SPI;
generic
   with procedure Exchange (TX         : Byte_Array;
                            RX         : out Byte_Array;
                            Timeout_Ms : Milliseconds;
                            Status     : in out Machine.SPI.Transaction_Status);
                              --  full duplex; RX'Length = TX'Length
package Machine.Blocking.Generic_SPI_Master
  with Pure, SPARK_Mode
is end Machine.Blocking.Generic_SPI_Master;
