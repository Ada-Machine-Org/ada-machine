--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ATmega328P.Critical_Section;
with Interfaces; use Interfaces;
with Machine.GPIO;
with Pulse_Train;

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

   procedure Drive (C : FrSky_D8.Channel; High : Boolean) is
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
   --  FrSky_D8.Pulse counts units of 2/3 us.
   Longest_Ticks : constant :=
     FrSky_D8.Pulse'Pos (FrSky_D8.Longest) * (2 * Timer1.Ticks_Per_Ms) / 3_000;

   type Product is range 0 .. 2 ** 31 - 1;
   function To_Ticks (P : FrSky_D8.Servo_Pulse) return Unsigned_16 is
     (Unsigned_16 (Product (P) * (2 * Timer1.Ticks_Per_Ms) / 3_000))
     with Post => To_Ticks'Result <= Longest_Ticks;

   package Pulses is new Pulse_Train
     (Channel => FrSky_D8.Channel,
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
   end Timer1_Overflow;

   procedure Pulse_Edge is
      Wait : Unsigned_16;
   begin
      Pulses.Step (Wait);
      Timer1.Advance_Compare (Wait);
   end Pulse_Edge;

   procedure Setup (Bind_Jumper : out Boolean) is
      use Machine.GPIO;
      Jumper : Level;
   begin
      CS_Pin.Configure_Output (High);
      SCK_Pin.Configure_Output (Low);
      MOSI_Pin.Configure_Output (Low);
      MISO_Pin.Configure_Input (Pull_Up => False);
      GDO0_Pin.Configure_Input (Pull_Up => False);
      LED.Configure_Output (Low);

      Servo_8.Configure_Input (Pull_Up => True);
      Delays.Delay_Ms (5);                  --  also the radio's power-up
      Jumper := Servo_8.Get;
      Bind_Jumper := Jumper = Low;
      if not Bind_Jumper then
         Servo_1.Configure_Output (Low);
         Servo_2.Configure_Output (Low);
         Servo_3.Configure_Output (Low);
         Servo_4.Configure_Output (Low);
         Servo_5.Configure_Output (Low);
         Servo_6.Configure_Output (Low);
         Servo_7.Configure_Output (Low);
         Servo_8.Configure_Output (Low);
      end if;

      Timer1.Enable;
      if not Bind_Jumper then
         Timer1.Start_Compare (After => Timer1.Ticks_Per_Ms);
      end if;
      Critical_Section.Enable_Interrupts;
   end Setup;

   procedure Check_Radio (Answers : out Boolean) is
      use type Radio.Device_Status;
      Status : Radio.Device_Status := Radio.Ok;
   begin
      Radio.Initialize (Status);
      Answers := Status = Radio.Ok;
   end Check_Radio;

   procedure Drive_Servos (Values : FrSky_D8.Channels) is
      W    : Pulses.Widths;
      Mask : Critical_Section.Mask_State;
   begin
      for C in W'Range loop
         W (C) := To_Ticks (Values (C));
      end loop;
      Mask := Critical_Section.Enter;
      Pulses.Set (W);
      Critical_Section.Leave (Mask);
   end Drive_Servos;

   procedure Stop_Servos is
      Mask : constant Critical_Section.Mask_State := Critical_Section.Enter;
   begin
      Pulses.Stop;
      Critical_Section.Leave (Mask);
   end Stop_Servos;

end Rx_Board;
