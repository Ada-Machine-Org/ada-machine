--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Machine.Blocking.Bitbang_I2C -- an I2C master on two ordinary pins, for a
--  chip without an I2C controller (the ESP8266, spike 6) or a board whose
--  bus is not wired to it.
--
--  Both pins must be open drain with a pull-up resistor on the line: Set
--  (High) lets go of the line, Get reads it, whoever pulls it. The pins may
--  be configured in any order as long as both start with High.
--
--  Waits while a target stretches the clock. The one master on the bus:
--  another one is not noticed.
with Machine.I2C;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Machine.Blocking.Generic_Delays, Machine.Blocking.Generic_I2C_Master;
use type Machine.I2C.Transaction_Status;  --  for the Post contracts' "="/"/="
generic
   with package SDA_Out is new Machine.GPIO.Generic_Digital_Out (<>);
   with package SDA_In  is new Machine.GPIO.Generic_Digital_In (<>);
   with package SCL_Out is new Machine.GPIO.Generic_Digital_Out (<>);
   with package SCL_In  is new Machine.GPIO.Generic_Digital_In (<>);
   with package Wait    is new Machine.Blocking.Generic_Delays (<>);
   Speed : Machine.I2C.Bus_Speed := Machine.I2C.Standard_Mode;
                                    --  an upper limit; the bus is slower by
                                    --  what the calls take
package Machine.Blocking.Bitbang_I2C
  with SPARK_Mode
is
   --  Common to all three:
   --
   --  Timeout_Ms is the time a target may hold SCL low, in one transaction
   --  altogether. Everything else has a fixed length: nine clocks per byte.
   --
   --  Whatever happens, the transaction ends with a STOP and both lines let
   --  go. The one exception is a target that still holds SCL low at the end
   --  (Timed_Out): then nobody can make a STOP. The next transaction starts
   --  with a look at the lines and does what Recover does if it has to.
   --
   --  Status is the first error: Nack_Address (nobody there), Nack_Data (a
   --  byte refused), Timed_Out (SCL held low), Bus_Error (SDA held low, or no
   --  pull-up).

   --  Without Data only the address is sent, which tells whether the device
   --  answers.
   procedure Write (Address    : Machine.I2C.Address_7_Bit;
                    Data       : Byte_Array;
                    Timeout_Ms : Milliseconds;
                    Status     : in out Machine.I2C.Transaction_Status)
     with Post => (if Status'Old /= Machine.I2C.Ok
                   then Status = Status'Old);      --  §7.1 rule 1

   --  Without a Command the transaction starts with the read. After an error
   --  Response is all zeros.
   procedure Write_Read (Address    : Machine.I2C.Address_7_Bit;
                         Command    : Byte_Array;
                         Response   : out Byte_Array;
                         Timeout_Ms : Milliseconds;
                         Status     : in out Machine.I2C.Transaction_Status)
     with Post => (if Status'Old /= Machine.I2C.Ok
                   then Status = Status'Old)
                  and then
                  (if Status /= Machine.I2C.Ok
                   then (for all I in Response'Range => Response (I) = 0));

   --  Free a bus on which a target is stuck in the middle of a byte, for
   --  example because the master was reset: nine clocks with SDA let go, then
   --  a STOP. Does no harm on a free bus. Worth a call after power-up;
   --  Write and Write_Read do the same by themselves when SDA is low.
   procedure Recover (Timeout_Ms : Milliseconds;
                      Status     : in out Machine.I2C.Transaction_Status)
     with Post => (if Status'Old /= Machine.I2C.Ok
                   then Status = Status'Old);

   package As_Blocking is new Machine.Blocking.Generic_I2C_Master
     (Write => Write, Write_Read => Write_Read);
end Machine.Blocking.Bitbang_I2C;
