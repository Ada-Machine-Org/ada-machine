--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body MQ2.Sensor
  with SPARK_Mode
is
   use type Clock.Ticks;

   pragma Compile_Time_Error
     (Reading'First /= 0 or else Reading'Last > 65_535
      or else Reading'Last < 1,
      "a Reading has to go from 0 to at most 65535");

   Last_Second : Clock.Ticks := 0;       --  when Elapsed was last counted
   Elapsed     : Seconds     := 0;       --  stops at the end of its range
   R0          : Resistance  := 0;

   Second : constant Clock.Ticks := Clock.Ticks'Mod (Clock.Ticks_Per_Second);

   procedure Start is
      Now : constant Clock.Ticks := Clock.Now;
   begin
      Last_Second := Now;
      Elapsed     := 0;
   end Start;

   procedure Poll is
      Now : constant Clock.Ticks := Clock.Now;
   begin
      while Elapsed < Seconds'Last and then Now - Last_Second >= Second loop
         pragma Loop_Variant (Increases => Elapsed);
         Last_Second := Last_Second + Second;
         Elapsed     := Elapsed + 1;
      end loop;
   end Poll;

   function Warm_Up_Left return Seconds is
     (if Elapsed >= Warm_Up then 0 else Warm_Up - Elapsed);

   function Is_Calibrated return Boolean is (R0 /= 0);
   function Reference return Resistance is (R0);

   procedure Set_Reference (R0 : Known_Resistance) is
   begin
      Sensor.R0 := R0;
   end Set_Reference;

   Highest : constant Highest_Count := Count (Reading'Last);

   --  The resistance that belongs to a reading, or why there is none.
   procedure Evaluate (Value  : Count;
                       Rs     : out Resistance;
                       Status : out Sensor_Status)
     with Post => (Status = Ok) = (Rs /= 0)
   is
   begin
      Rs := 0;
      if Value = 0 then
         Status := No_Signal;
      elsif not Is_Measurable (Value, Highest, Wiring) then
         Status := Saturated;
      else
         Rs     := Sensor_Resistance (Value, Highest, Wiring);
         Status := Ok;
      end if;
   end Evaluate;

   procedure Measure_Resistance (Rs     : out Resistance;
                                 Status : in out Sensor_Status)
   is
      Value : Reading;
      Valid : Boolean;
   begin
      Rs := 0;
      if Status /= Ok then
         return;                              --  chained (§7.1)
      end if;
      Read (Value, Valid);
      if Valid then
         Evaluate (Count (Value), Rs, Status);
      else
         Status := ADC_Fault;
      end if;
   end Measure_Resistance;

   Samples : constant := 16;
   type Total is range 0 .. Samples * 65_535;

   procedure Calibrate (Status : in out Sensor_Status) is
      Value   : Reading;
      Valid   : Boolean;
      Sum     : Total := 0;
      Rs      : Resistance;
   begin
      if Status /= Ok then
         return;
      end if;
      Poll;
      if Warm_Up_Left > 0 then
         Status := Warming_Up;
         return;
      end if;
      for I in Total range 1 .. Samples loop
         pragma Loop_Invariant (Sum <= (I - 1) * 65_535);
         Read (Value, Valid);
         if not Valid then
            Status := ADC_Fault;
            return;
         end if;
         Sum := Sum + Total (Value);
      end loop;
      Evaluate (Count (Sum / Samples), Rs, Status);
      if Status = Ok then
         R0 := Reference_From_Clean_Air (Rs);
      end if;
   end Calibrate;

   procedure Measure (Value  : out Ratio;
                      Status : in out Sensor_Status)
   is
      Rs : Resistance;
   begin
      Value := Ratio'Last;
      if Status /= Ok then
         return;
      end if;
      Poll;
      if Warm_Up_Left > 0 then
         Status := Warming_Up;
      elsif R0 = 0 then
         Status := Not_Calibrated;
      else
         Measure_Resistance (Rs, Status);
         if Status = Ok then
            Value := To_Ratio (Rs, R0);
         end if;
      end if;
   end Measure;

end MQ2.Sensor;
