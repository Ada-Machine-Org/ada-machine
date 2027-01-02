--  SPDX-License-Identifier: Apache-2.0
--
--  An I2C and an SPI controller with a BME280, without hardware: for the proof
--  of the generic units and for the test on a PC. The sensor has the registers
--  that Set gives it, and a pointer that goes on by one with each byte.

with HAL; use HAL;

package Model_Bus
  with
    SPARK_Mode,
    Abstract_State => State,
    Initializes    => State
is
   use type Storage_Offset;

   procedure Set (Register, Value : Storage_Element)
   with Global => (In_Out => State), Always_Terminates;

   function Value (Register : Storage_Element) return Storage_Element
   with Global => State;

   procedure Write
     (Address : I2C_Address; Data : Storage_Array; Status : out Bus_Status)
   with
     Global => (In_Out => State),
     Always_Terminates,
     Pre    => Data'Length in Transfer_Length;

   procedure Read
     (Address : I2C_Address;
      Data    : out Storage_Array;
      Status  : out Bus_Status)
   with
     Global => (In_Out => State),
     Always_Terminates,
     Pre    => Data'Length in Transfer_Length;

   procedure Write_Read
     (Address  : I2C_Address;
      Data_Out : Storage_Array;
      Data_In  : out Storage_Array;
      Status   : out Bus_Status)
   with
     Global => (In_Out => State),
     Always_Terminates,
     Pre    =>
       Data_Out'Length in Transfer_Length
       and then Data_In'Length in Transfer_Length;

   procedure Transfer
     (Data_Out : Storage_Array;
      Data_In  : out Storage_Array;
      Status   : out Bus_Status)
   with
     Global => (In_Out => State),
     Always_Terminates,
     Pre    =>
       Data_Out'Length in Transfer_Length
       and then Data_In'Length = Data_Out'Length;
   --  Bus_Error if the device is not selected

   procedure Select_Device
   with Global => (In_Out => State), Always_Terminates;

   procedure Release_Device
   with Global => (In_Out => State), Always_Terminates;

end Model_Bus;
