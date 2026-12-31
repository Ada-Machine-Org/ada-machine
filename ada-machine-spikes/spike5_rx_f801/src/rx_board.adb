--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ATmega328P.Critical_Section;
with ATmega328P.Supply;
with Interfaces; use Interfaces;
with Machine.GPIO;
with Pulse_Train;
with Vital_Signs;

package body Rx_Board
  with SPARK_Mode
is
   use ATmega328P;
   use type Machine.GPIO.Level;

   package Servo_1 is new Generic_Pin (Servo_1_Pin);
   package Servo_2 is new Generic_Pin (Servo_2_Pin);
   package Servo_3 is new Generic_Pin (Servo_3_Pin);
   package Servo_4 is new Generic_Pin (Servo_4_Pin);
   package Servo_5 is new Generic_Pin (Servo_5_Pin);
   package Servo_6 is new Generic_Pin (Servo_6_Pin);
   package Servo_7 is new Generic_Pin (Servo_7_Pin);
   package Servo_8 is new Generic_Pin (Servo_8_Pin);

   procedure Drive (C : FrSky.Channel; High : Boolean) is
      To : constant Machine.GPIO.Level :=
        (if High then Machine.GPIO.High else Machine.GPIO.Low);
   begin
      case C is
         when 1 => Servo_1.Set (To);
         when 2 => Servo_2.Set (To);
         when 3 => Servo_3.Set (To);
         when 4 => Servo_4.Set (To);
         when 5 => Servo_5.Set (To);
         when 6 => Servo_6.Set (To);
         when 7 => Servo_7.Set (To);
         when 8 => Servo_8.Set (To);
      end case;
   end Drive;

   Frame_Ms      : constant := 20;
   --  FrSky.Pulse counts units of 2/3 us.
   Longest_Ticks : constant :=
     FrSky.Pulse'Pos (FrSky.Longest) * (2 * Timer1.Ticks_Per_Ms) / 3_000;

   --  In 16 bits: in 32, the eight divisions took 0.3 ms, and D16's telemetry
   --  reply waits for them.
   Ticks_Per_3_Pulse : constant := Timer1.Ticks_Per_Ms / 500;
   pragma Compile_Time_Error
     (Timer1.Ticks_Per_Ms mod 500 /= 0,
      "a servo pulse cannot be computed exactly at this F_CPU");
   --  0, no pulse, for a channel without a value.
   function To_Ticks (P : FrSky.Channel_Value) return Unsigned_16 is
     (Unsigned_16 (P) * Ticks_Per_3_Pulse / 3)
     with Post => To_Ticks'Result <= Longest_Ticks;

   package Pulses is new Pulse_Train
     (Channel => FrSky.Channel,
      Ticks   => Unsigned_16,
      Frame   => Frame_Ms * Timer1.Ticks_Per_Ms,
      Longest => Longest_Ticks,
      Drive   => Drive);
   pragma Compile_Time_Error
     (Frame_Ms * Timer1.Ticks_Per_Ms > 65_535,
      "a servo frame does not fit the 16-bit timer at this F_CPU");

   procedure Timer1_Overflow is
   begin
      Timer1.On_Overflow;
      Vital_Signs.Clock_Beat;
   end Timer1_Overflow;

   procedure Pulse_Edge is
      Wait : Unsigned_16;
   begin
      Pulses.Step (Wait);
      Timer1.Advance_Compare (Wait);
      Vital_Signs.Pulse_Beat;
   end Pulse_Edge;

   --  After a reset other than by switching on, channel 8 may read low
   --  because of a servo, a passing fault, or a bind jumper after all. It
   --  becomes an output with the first pulses, if it reads high by then.
   Channel_8_Undecided : Boolean := False;

   procedure Setup (Bind, Restarted : out Boolean) is
      use Machine.GPIO;
      Why    : Watchdog.Reset_Causes;
      Jumper : Level;
   begin
      --  First of all: if it was the watchdog, 16 ms are left.
      Watchdog.Take_Reset_Causes (Why);
      Watchdog.Enable (Time_Out);
      Restarted := Why.Watchdog;

      CS_Pin.Configure_Output (High);
      SCK_Pin.Configure_Output (Low);
      MOSI_Pin.Configure_Output (Low);
      MISO_Pin.Configure_Input (Pull_Up => False);
      GDO0_Pin.Configure_Input (Pull_Up => False);
      LED.Configure_Output (Low);

      Servo_8.Configure_Input (Pull_Up => True);
      Delays.Delay_Ms (5);                  --  also the radio's power-up
      Jumper := Servo_8.Get;
      Bind := Why.Power_On and then Jumper = Low;
      if not Bind then
         Servo_1.Configure_Output (Low);
         Servo_2.Configure_Output (Low);
         Servo_3.Configure_Output (Low);
         Servo_4.Configure_Output (Low);
         Servo_5.Configure_Output (Low);
         Servo_6.Configure_Output (Low);
         Servo_7.Configure_Output (Low);
         if Jumper = High then
            Servo_8.Configure_Output (Low);
         else
            Channel_8_Undecided := True;
         end if;
      end if;

      Supply.Start;
      Timer1.Enable;
      if not Bind then
         Timer1.Start_Compare (After => Timer1.Ticks_Per_Ms);
         Vital_Signs.Expect_Pulse_Beats;
      end if;
      Critical_Section.Enable_Interrupts;
   end Setup;

   procedure Keep_Alive is
      Alive : Boolean;
   begin
      Vital_Signs.Examine (Alive);
      if Alive then
         Watchdog.Serve;
      end if;
   end Keep_Alive;

   procedure Pause (Ms : Machine.Milliseconds) is
      use type Machine.Milliseconds;
      Step : constant := 10;
   begin
      for I in 1 .. Ms / Step loop
         Delays.Delay_Ms (Step);
         Keep_Alive;
      end loop;
   end Pause;

   procedure Check_Radio (Answers : out Boolean) is
      use type Radio.Device_Status;
      Status : Radio.Device_Status := Radio.Ok;
   begin
      Radio.Initialize (Status);
      Answers := Status = Radio.Ok;
   end Check_Radio;

   procedure Put_Out (Values : FrSky.Channels) is
      W      : Pulses.Widths;
      Level8 : Machine.GPIO.Level;
   begin
      if Channel_8_Undecided then
         Level8 := Servo_8.Get;                --  no pulses yet: the pull-up
         if Level8 = Machine.GPIO.High then
            Servo_8.Configure_Output (Machine.GPIO.Low);
         end if;
         Channel_8_Undecided := False;
      end if;
      for C in W'Range loop
         W (C) := To_Ticks (Values (C));
      end loop;
      Pulses.Set (W);
   end Put_Out;

   procedure Drive_Servos (Values : FrSky.Channels) is
   begin
      Put_Out (Values);
      Vital_Signs.Values_Set;
   end Drive_Servos;

   procedure Drive_Failsafe (Values : FrSky.Channels) is
   begin
      Put_Out (Values);
      Vital_Signs.Values_May_Stay;
   end Drive_Failsafe;

   Settled : Boolean := False;            --  the first result is no good

   procedure Measure_Supply is
      --  FrSky's receivers measure 13.2 V in 255 steps and report every
      --  second one: 0.1035 V for each count of A1.
      type Count is range 0 .. 32_767;
      One_Count_mV_x_255 : constant := 26_400;
      A1_Times_Reading   : constant :=
        Supply.Reference_mV * Supply.Full_Scale * 255 / One_Count_mV_x_255;
      --  A smaller reading would be more than 5.5 V, too much for the MCU.
      subtype Plausible is Supply.Reading range 190 .. Supply.Reading'Last;

      Ready : constant Boolean := Supply.Is_Ready;
      R     : Supply.Reading;
   begin
      if Ready then
         Supply.Take (R);
         if Settled and then R in Plausible then
            Receiver.Set_Analogue
              (A1 => FrSky.Analogue_Value
                 ((Count'(A1_Times_Reading) + Count (R) / 2) / Count (R)),
               A2 => 0);
         end if;
         Settled := True;
      end if;
   end Measure_Supply;

end Rx_Board;
