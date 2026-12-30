--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ESP8266.GPIO;
with Machine.I2C;

package body Envy_Board
  with SPARK_Mode
is
   use type Machine.GPIO.Level, Machine.Log.Arg,
            SHT3x.Celsius, SHT3x.Percent_RH;

   procedure Setup is
   begin
      ESP8266.Clock.Enable;
      ESP8266.UART0.Enable;
      LED.Configure_Output (Machine.GPIO.High);             --  off
      Button.Configure_Input (ESP8266.GPIO.Pull_Up);
      --  The chip's weak pull-ups help the resistors of the board and do no
      --  harm.
      SDA.Configure_Open_Drain (P => ESP8266.GPIO.Pull_Up);
      SCL.Configure_Open_Drain (P => ESP8266.GPIO.Pull_Up);
      Report (Machine.Log.Info, Ev_Set_Up, 1);
      ESP8266.ADC.Enable;
      Report (Machine.Log.Info, Ev_Set_Up, 2);
   end Setup;

   procedure Read_ADC (Value : out ESP8266.ADC.Reading; Valid : out Boolean)
   is
      Is_Ready : Boolean;
   begin
      Value := 0;
      Valid := False;
      ESP8266.ADC.Start_Conversion;
      for Attempt in 1 .. 20 loop
         Delays.Delay_Us (50);           --  a conversion takes about 20
         Is_Ready := ESP8266.ADC.Is_Ready;
         if Is_Ready then
            ESP8266.ADC.Get_Reading (Value);
            Valid := True;
            return;
         end if;
      end loop;
   end Read_ADC;

   procedure Set_LED (On : Boolean) is
   begin
      LED.Set (if On then Machine.GPIO.Low else Machine.GPIO.High);
   end Set_LED;

   function Is_Button_Pressed return Boolean is
      Line : constant Machine.GPIO.Level := Button.Get;
   begin
      return Line = Machine.GPIO.Low;
   end Is_Button_Pressed;

   procedure Report (Level : Machine.Log.Level;
                     Event : Machine.Log.Event_Id;
                     Arg   : Machine.Log.Arg) is
   begin
      if Machine.Log.Enabled (Level) then
         Sink.Emit (Level, Event, Arg);
      end if;
   end Report;

   procedure Report_Climate (Result : SHT3x.Measurement) is
   begin
      Report (Machine.Log.Info, Ev_Temperature,
              Machine.Log.Arg'Mod
                (Hundredths (Result.Temperature / SHT3x.Celsius'(0.01))));
      Report (Machine.Log.Info, Ev_Humidity,
              Machine.Log.Arg'Mod
                (Hundredths (Result.Humidity / SHT3x.Percent_RH'(0.01))));
   end Report_Climate;

   procedure Report_Climate_Failure (Status : Climate.Device_Status) is
   begin
      Report (Machine.Log.Warning, Ev_Climate_Fail,
              Climate.Device_Status'Pos (Status)
              + 256 * Machine.I2C.Transaction_Status'Pos
                        (Climate.Last_Bus_Status));
   end Report_Climate_Failure;

end Envy_Board;
