--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Mock_I2C_Port -- an L2 I2C master (the shape of
--  Machine.I2C.Generic_Master) with a command FIFO, for the checks of
--  Machine.Blocking.I2C. As on the RP2040, a push returns before its byte
--  is on the bus: each poll moves the bus on by one step, so an error comes
--  later than the push that causes it.
with Machine;     use Machine;
with Machine.I2C;

package Mock_I2C_Port
  with SPARK_Mode => Off     --  the functions have side effects on purpose
is
   Device_Address : constant Machine.I2C.Address_7_Bit := 16#76#;

   type Fault is
     (None,
      Nack_On_Byte,       --  the device refuses the byte number Fault_At
      Lost_On_Byte,       --  another master wins during that byte
      Stuck);             --  a device holds SCL low: nothing moves any more

   --  A new bus: idle, with the device present.
   procedure Reset (Kind : Fault := None; Fault_At : Positive := 1);

   function Is_Bus_Free return Boolean;       --  START and STOP are balanced
   function Bytes_Written return Natural;     --  acknowledged by the device

   --  Machine.I2C.Generic_Master
   procedure Set_Target (Address : Machine.I2C.Address_7_Bit);
   function  Can_Push return Boolean;
   procedure Push_Write (Data : Byte; Stop : Boolean;
                         Status : in out Machine.I2C.Bus_Status);
   procedure Push_Read_Request (Stop : Boolean;
                                Status : in out Machine.I2C.Bus_Status);
   function  Can_Pop return Boolean;
   procedure Pop (Data : out Byte; Status : in out Machine.I2C.Bus_Status);
   function  Can_Finish return Boolean;
   procedure Finish (Status : in out Machine.I2C.Bus_Status);
end Mock_I2C_Port;
