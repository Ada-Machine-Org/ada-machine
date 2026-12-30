--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  MQ2.Sensor -- one MQ-2 at one ADC input: warm-up, calibration, ratio.
--  No safety device, see MQ2.
--
--  Read is a procedure and not a function, since most ADCs have to be
--  started, which changes registers, and since a conversion can fail.
with Machine.Generic_Clock;
generic
   type Reading is range <>;         --  from 0 (0 V) to Wiring.Full_Scale
   with procedure Read (Value : out Reading; Valid : out Boolean);
   with package Clock is new Machine.Generic_Clock (<>);
   Wiring  : Circuit;
   --  The data sheets ask for more than 24 hours (Hanwei) before a
   --  measurement. That is for a precise one after long storage; the default
   --  is what hobby projects use, after which the reading only stops moving
   --  fast.
   Warm_Up : Seconds := 60;
package MQ2.Sensor
  with SPARK_Mode
is
   type Sensor_Status is
     (Ok,
      Warming_Up,         --  no result before Warm_Up is over
      Not_Calibrated,     --  R0 is not known: Calibrate or Set_Reference
      No_Signal,          --  reading 0: no sensor, no supply, wrong pin
      Saturated,          --  more voltage than the ADC or the Circuit allows
      ADC_Fault);

   --  The heater has just been switched on. It has no switch of its own on
   --  most boards, so this belongs to the start of the program. After a reset
   --  the sensor may still be warm; the driver does not know.
   procedure Start;

   --  Counts the seconds. Call it (or Measure or Calibrate, which do it) at
   --  least once before the clock wraps around, or time gets lost and the
   --  warm-up takes longer.
   procedure Poll;
   function Warm_Up_Left return Seconds;

   --  Take the air at this moment for clean and derive R0 from it, with
   --  MQ2.Clean_Air and the mean of 16 readings. Everything after that is
   --  relative to this air: gas that is there already will not be noticed.
   procedure Calibrate (Status : in out Sensor_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old)
                  and then (if Status = Ok then Is_Calibrated);

   --  R0 of an earlier calibration of this very sensor.
   procedure Set_Reference (R0 : Known_Resistance)
     with Post => Is_Calibrated and then Reference = R0;
   function Is_Calibrated return Boolean;
   function Reference return Resistance;          --  0: not calibrated

   --  One reading. Lower means more gas; clean air is near MQ2.Clean_Air.
   --  Ratio'Last when there is no result, so that a caller that ignores the
   --  status does not see gas; and that is one more reason why this is no
   --  safety device.
   procedure Measure (Value  : out Ratio;
                      Status : in out Sensor_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old)
                  and then (if Status /= Ok then Value = Ratio'Last);

   --  Rs itself, also during the warm-up and without a calibration. 0 when
   --  there is no result.
   procedure Measure_Resistance (Rs     : out Resistance;
                                 Status : in out Sensor_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old)
                  and then (Status = Ok) = (Rs /= 0);

end MQ2.Sensor;
