--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  The never-blocking L2 data phase: command/data FIFO primitives,
--  chained on Bus_Status. A FIFO-less controller (AVR TWI) presents
--  itself as a depth-1 FIFO.
--
--  A push returns before its byte is on the bus, so an error can come after
--  the last push. Hence every transaction ends like this: once Can_Finish is
--  True, Finish gives its result. A transaction ends with the push that has
--  Stop, or with the first error; the bus is free when Can_Finish is True.
generic
   with procedure Set_Target (Address : Address_7_Bit);
                                          --  select the addressed device
   with function  Can_Push return Boolean;
                                          --  True when the command FIFO has room
   with procedure Push_Write (Data : Byte; Stop : Boolean;
                              Status : in out Bus_Status);
                                          --  enqueue a write byte (+ STOP flag)
   with procedure Push_Read_Request (Stop : Boolean;
                                     Status : in out Bus_Status);
                                          --  enqueue a read slot (+ STOP flag)
   with function  Can_Pop return Boolean;
                                          --  True when Pop has a result: a
                                          --  received byte, or an error
   with procedure Pop (Data : out Byte; Status : in out Bus_Status);
                                          --  dequeue one received byte
   with function  Can_Finish return Boolean;
                                          --  True when the transaction is over
                                          --  and the bus is free
   with procedure Finish (Status : in out Bus_Status);
                                          --  report an error that no push or
                                          --  pop has reported
package Machine.I2C.Generic_Master
  with Pure, SPARK_Mode
is end Machine.I2C.Generic_Master;
