--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  SHT3x.Sensor -- the driver, for single measurements. Every command and
--  every read is a transaction of its own that ends with a STOP, as the data
--  sheet asks for since version 9 of it, and the driver keeps the 1 ms
--  between commands.
with Machine.I2C;
with Machine.Blocking.Generic_I2C_Master, Machine.Blocking.Generic_Delays;
generic
   with package Bus  is new Machine.Blocking.Generic_I2C_Master (<>);
                                    --  must support Write_Read without a
                                    --  Command
   with package Wait is new Machine.Blocking.Generic_Delays (<>);
package SHT3x.Sensor
  with SPARK_Mode
is
   type Device_Status is
     (Ok,
      Not_Found,          --  nobody answers at this address
      Not_Ready,          --  no result yet after the longest time allowed
      Command_Refused,    --  the sensor does not know or accept a command
      Bad_Checksum,
      Bus_Fault,          --  see Last_Bus_Status
      Timed_Out,          --  SCL held low for too long
      Busy);              --  another driver has claimed the bus
   function Last_Bus_Status return Machine.I2C.Transaction_Status;

   --  Stops what an earlier program may have started, resets the sensor and
   --  reads its status. The heater is off afterwards. Takes 7 ms. All
   --  procedures use the address given here; without a call it is At_44.
   procedure Initialize (Address : Device_Address;
                         Status  : in out Device_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old);  --  §7.1

   --  Without Clock_Stretching, waits as long as the measurement can take
   --  (table 5: 4.5, 6.5, 15.5 ms) and then fetches the result. With it, the
   --  sensor holds SCL low until it is done, which is faster on average but
   --  blocks the bus, and not every controller can wait.
   procedure Measure (Result           : out Measurement;
                      Status           : in out Device_Status;
                      Precision        : Repeatability := High;
                      Clock_Stretching : Boolean := False)
     with Post => (if Status'Old /= Ok then Status = Status'Old)
                  and then (if Status /= Ok then Result = No_Measurement);

   --  Clear_Status clears the alerts and Reset_Detected.
   procedure Read_Status (Register : out Status_Register;
                          Status   : in out Device_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old);
   procedure Clear_Status (Status : in out Device_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old);

   --  The heater warms the sensor by a few degrees, to check that it is
   --  alive. Measurements are wrong meanwhile. A reset switches it off.
   procedure Set_Heater (On : Boolean; Status : in out Device_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old);

end SHT3x.Sensor;
