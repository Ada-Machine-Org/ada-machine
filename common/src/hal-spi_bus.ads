--  SPDX-License-Identifier: Apache-2.0
--
--  The signature of an SPI controller with one device. SPI needs a pin that
--  selects the device, and the pin belongs to the board: so the program gives
--  the two procedures for it.

pragma
  Warnings (Off, "*is not referenced", Reason => "only names for others");

generic
   with procedure Transfer
     (Data_Out : Storage_Array;
      Data_In  : out Storage_Array;
      Status   : out Bus_Status);
   --  Sends and receives at the same time. Both arrays are equally long, and
   --  that is in Transfer_Length. Ends when the last bit is on the wire, so that
   --  the device can be released.

   with procedure Select_Device;
   with procedure Release_Device;
package HAL.SPI_Bus
  with SPARK_Mode, Pure
is
end HAL.SPI_Bus;
