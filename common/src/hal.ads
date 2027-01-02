--  SPDX-License-Identifier: Apache-2.0
--
--  The types that the drivers of all families share. Nothing here knows a
--  register of a microcontroller.

with System.Storage_Elements;

package HAL
  with SPARK_Mode, Pure
is

   subtype Storage_Element is System.Storage_Elements.Storage_Element;
   subtype Storage_Offset is System.Storage_Elements.Storage_Offset;
   subtype Storage_Count is System.Storage_Elements.Storage_Count;
   subtype Storage_Array is System.Storage_Elements.Storage_Array;

   subtype Transfer_Length is
     Storage_Count range 1 .. 32_767;
   --  How long the array of one transfer may be: a driver has the
   --  precondition Data'Length in Transfer_Length. The limit is the same for
   --  16 and 32 bits, and GNATprove needs one: else the distance of two
   --  indexes may be too large for Storage_Offset

   type Hertz is range 0 .. 2 ** 31 - 1 with Size => 32;
   --  A frequency, or bits per second. Not Integer: on an AVR it has 16 bits
   subtype Positive_Hertz is Hertz range 1 .. Hertz'Last;

   type Bus_Status is
     (Ok,
      No_Acknowledge,
      --  I2C: nobody has this address, or the device refused a byte
      Arbitration_Lost,
      --  I2C: another controller uses the bus
      Bus_Error,
      --  The peripheral reports another error
      Timeout
      --  The peripheral did not answer before the limit of a loop
     );

   type I2C_Address is mod 2 ** 7 with Size => 7;
   --  Without the bit for read or write

   type SPI_Mode is (Mode_0, Mode_1, Mode_2, Mode_3);
   --  The usual numbers: 2 * (clock is high while idle)
   --  + (data is taken with the second edge)

end HAL;
