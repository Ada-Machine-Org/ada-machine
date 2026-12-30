--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Mock_I2C_Bus -- one scripted I2C bus with two devices behind it, the
--  shape of Machine.Blocking.Generic_I2C_Master, for the bus-claim
--  contention checks (TODO.md #13, README §8.5):
--    0x76  a BME280, served from Mock_Regmap's reference register file
--    0x42  a plain 256-byte register file ("Scratch")
--  Every transfer, and every claim/unclaim the test wiring reports, goes
--  into a trace, together with the bus speed active at that moment, so
--  the checks can prove after the fact that no transfer ran outside its
--  own device's claim and that each ran at its device's speed.
with Machine;      use Machine;
with Machine.I2C;
with Mock_Regmap;

package Mock_I2C_Bus
  with SPARK_Mode,
       Abstract_State => State,
       Initializes    => State
is
   BME280_Address  : constant Machine.I2C.Address_7_Bit := 16#76#;
   Scratch_Address : constant Machine.I2C.Address_7_Bit := 16#42#;

   procedure Write (Address    : Machine.I2C.Address_7_Bit;
                    Data       : Byte_Array;
                    Timeout_Ms : Machine.Milliseconds;
                    Status     : in out Machine.I2C.Transaction_Status)
     with Global => (In_Out => (State, Mock_Regmap.State));

   procedure Write_Read (Address    : Machine.I2C.Address_7_Bit;
                         Command    : Byte_Array;
                         Response   : out Byte_Array;
                         Timeout_Ms : Machine.Milliseconds;
                         Status     : in out Machine.I2C.Transaction_Status)
     with Global => (In_Out => State, Input => Mock_Regmap.State);

   --  Arbiter Apply hook: the bus speed from now on.
   procedure Set_Speed (Cfg : Machine.I2C.Config)
     with Global => (In_Out => State);

   --  Fault injection: the next transfer fails with this status.
   procedure Fail_Next (S : Machine.I2C.Transaction_Status)
     with Global => (In_Out => State);

   --  Trace ---------------------------------------------------------
   type Entry_Kind is (Claim, Transfer, Unclaim);
   type Trace_Entry is record
      Kind    : Entry_Kind;
      Address : Machine.I2C.Address_7_Bit;
      Speed   : Machine.I2C.Bus_Speed;
   end record;

   procedure Note (Kind : Entry_Kind; Address : Machine.I2C.Address_7_Bit)
     with Global => (In_Out => State);
   procedure Reset_Trace
     with Global => (In_Out => State);

   function Trace_Length return Natural with Global => (Input => State);
   function Trace_At (I : Positive) return Trace_Entry
     with Global => (Input => State), Pre => I <= Trace_Length;
   function Speed_Changes return Natural with Global => (Input => State);
end Mock_I2C_Bus;
