--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ESP8266.ADC, ESP8266.UART0;
with Machine.Log;
with SHT3x;
with Spike_Halt;
with Envy_Board; use Envy_Board;

package body Test_Run
  with SPARK_Mode
is
   use type Climate.Device_Status, SHT3x.Celsius, ESP8266.ADC.Reading;

   Cycles   : constant := 3;
   Drain_Ms : constant := 20;     --  128 bytes at 115200 baud take 11 ms

   --  The volatile function is read into a local first (SPARK RM 7.1.3(9)).
   procedure Put (S : String) is
      Ready : Boolean;
   begin
      for C of S loop
         loop
            Ready := ESP8266.UART0.Is_Tx_Ready;
            exit when Ready;
         end loop;
         ESP8266.UART0.Put_Frame (ESP8266.UART0.Frame (Character'Pos (C)));
      end loop;
   end Put;

   procedure Put_Status (S : Climate.Device_Status) is
   begin
      case S is
         when Climate.Ok              => Put ("OK");
         when Climate.Not_Found       => Put ("NOT_FOUND");
         when Climate.Not_Ready       => Put ("NOT_READY");
         when Climate.Command_Refused => Put ("COMMAND_REFUSED");
         when Climate.Bad_Checksum    => Put ("BAD_CHECKSUM");
         when Climate.Bus_Fault       => Put ("BUS_FAULT");
         when Climate.Timed_Out       => Put ("TIMED_OUT");
         when Climate.Busy            => Put ("BUSY");
      end case;
   end Put_Status;

   type Outcome is (Pass, Climate_Failed, Heater_Failed, Temperature_Range,
                    ADC_Timed_Out, ADC_Zero, ADC_Full);

   procedure Try_Climate (Result : out Outcome;
                          Status : out Climate.Device_Status)
   is
      Air      : SHT3x.Measurement;
      Register : SHT3x.Status_Register;
      Heater   : array (Boolean) of Boolean := (others => False);
   begin
      Status := Climate.Ok;
      Climate.Initialize (SHT3x.At_44, Status);
      if Status = Climate.Not_Found then
         Status := Climate.Ok;
         Climate.Initialize (SHT3x.At_45, Status);
      end if;

      --  Both ways of waiting for the result.
      for Cycle in 1 .. Cycles loop
         for Stretching in Boolean loop
            Climate.Measure (Air, Status, Clock_Stretching => Stretching);
            if Status /= Climate.Ok then
               Report_Climate_Failure (Status);
               Result := Climate_Failed;
               return;
            end if;
            Report_Climate (Air);
            if Air.Temperature < -40.0 or else Air.Temperature > 125.0 then
               Result := Temperature_Range;
               return;
            end if;
         end loop;
      end loop;

      for On in reverse Boolean loop
         Climate.Set_Heater (On, Status);
         Climate.Read_Status (Register, Status);
         Heater (On) := Register.Heater_On;
      end loop;
      Result := (if Status /= Climate.Ok then Climate_Failed
                 elsif Heater (True) and then not Heater (False) then Pass
                 else Heater_Failed);
   end Try_Climate;

   procedure Try_ADC (Result : out Outcome) is
      Value : ESP8266.ADC.Reading;
      Valid : Boolean;
   begin
      Result := Pass;
      for Cycle in 1 .. Cycles loop
         Read_ADC (Value, Valid);
         if not Valid then
            Result := ADC_Timed_Out;
            return;
         end if;
         Report (Machine.Log.Info, Ev_ADC, Machine.Log.Arg (Value));
         if Value = ESP8266.ADC.Reading'First then
            Result := ADC_Zero;
         elsif Value = ESP8266.ADC.Reading'Last then
            Result := ADC_Full;
         end if;
      end loop;
   end Try_ADC;

   --  No concatenation and no function that returns a String, for the
   --  runtime's sake.
   procedure Verdict (O : Outcome; S : Climate.Device_Status) is
   begin
      Put ("ADA-MACHINE-TEST: ");
      case O is
         when Pass              => Put ("PASS");
         when Climate_Failed    =>
            Put ("FAIL SHT30-");
            Put_Status (S);
         when Heater_Failed     => Put ("FAIL SHT30-HEATER");
         when Temperature_Range => Put ("FAIL RANGE-TEMP");
         when ADC_Timed_Out     => Put ("FAIL ADC-TIMED_OUT");
         when ADC_Zero          => Put ("FAIL ADC-ZERO");
         when ADC_Full          => Put ("FAIL ADC-FULL");
      end case;
      Put ((1 => Character'Val (13), 2 => Character'Val (10)));
      Delays.Delay_Ms (Drain_Ms);
   end Verdict;

   procedure Run_And_Halt is
      Result, ADC_Result : Outcome;
      Status             : Climate.Device_Status;
   begin
      --  The second part also if the first one failed: its log helps.
      Try_Climate (Result, Status);
      Try_ADC (ADC_Result);
      Verdict ((if Result /= Pass then Result else ADC_Result), Status);
      Set_LED (Result = Pass and then ADC_Result = Pass);
      loop
         Spike_Halt.Halt;
      end loop;
   end Run_And_Halt;

end Test_Run;
