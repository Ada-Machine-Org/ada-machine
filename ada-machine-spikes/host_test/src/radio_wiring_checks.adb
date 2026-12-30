--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Machine; use Machine;
with Machine.Blocking.Bitbang_SPI, Machine.Blocking.Generic_Delays;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Machine.SPI.Generic_Chip_Select;
with CC2500;

package body Radio_Wiring_Checks
  with SPARK_Mode, Refined_State => (Pins => (Clock, Line, Chosen, Waited))
is
   use Machine.GPIO;
   use type Machine.SPI.Transaction_Status;

   Clock, Line : Level := Low;
   Chosen      : Level := High;
   Waited      : Machine.Microseconds := 0;  --  saturating

   procedure Set_SCK (To : Level) is
   begin
      Clock := To;
   end Set_SCK;

   procedure Set_MOSI (To : Level) is
   begin
      Line := To;
   end Set_MOSI;

   procedure Set_CS (To : Level) is
   begin
      Chosen := To;
   end Set_CS;

   function Get_MISO return Level is (Line);

   procedure Delay_Us (Us : Machine.Microseconds) is
   begin
      Waited := (if Us > Machine.Microseconds'Last - Waited
                 then Machine.Microseconds'Last
                 else Waited + Us);
   end Delay_Us;

   procedure Delay_Ms (Ms : Machine.Milliseconds) is
   begin
      for I in 1 .. Ms loop
         Delay_Us (1_000);
      end loop;
   end Delay_Ms;

   package SCK   is new Machine.GPIO.Generic_Digital_Out (Set_SCK);
   package MOSI  is new Machine.GPIO.Generic_Digital_Out (Set_MOSI);
   package MISO  is new Machine.GPIO.Generic_Digital_In (Get_MISO);
   package CS_O  is new Machine.GPIO.Generic_Digital_Out (Set_CS);
   package SPI   is new Machine.Blocking.Bitbang_SPI (SCK, MOSI, MISO);
   package CS    is new Machine.SPI.Generic_Chip_Select
     (CS_O, Machine.SPI.Active_Low);
   package Wait  is new Machine.Blocking.Generic_Delays (Delay_Us, Delay_Ms);
   package Radio is new CC2500 (SPI.As_Blocking, CS, Wait);
   use type Radio.Device_Status, Radio.Register_Value, Radio.dBm;

   procedure Run (All_Ok : out Boolean) is
      Sent   : constant Byte_Array (1 .. 3) := (16#00#, 16#A5#, 16#FF#);
      Echo   : Byte_Array (1 .. 3);
      Value  : Radio.Register_Value;
      Status : Machine.SPI.Transaction_Status := Machine.SPI.Ok;
      Radio_Status : Radio.Device_Status := Radio.Ok;
   begin
      SPI.Exchange (Sent, Echo, 1, Status);
      All_Ok := Status = Machine.SPI.Ok and then Echo = Sent;

      Radio.Write (Radio.ADDR, 16#5A#, Radio_Status);
      Radio.Read (Radio.ADDR, Value, Radio_Status);
      All_Ok := All_Ok and then Radio_Status = Radio.Ok and then Value = 0
        and then Chosen = High and then Clock = Low;

      --  The chip's code is two's complement, in half dB.
      All_Ok := All_Ok and then Radio.Signal_Strength (0) = -72
        and then Radio.Signal_Strength (127) = -9
        and then Radio.Signal_Strength (128) = -136
        and then Radio.Signal_Strength (255) = -72;

      --  An echo is not a CC2500; and nothing more happens after that.
      Radio.Initialize (Radio_Status);
      All_Ok := All_Ok and then Radio_Status = Radio.Not_Found
        and then Waited >= 1_000;
      Line := Low;
      Radio.Set_Power (16#FF#, Radio_Status);
      Radio.Command (Radio.SRX, Radio_Status);
      Radio.Configure ((1 => (Radio.ADDR, 16#FF#)), Radio_Status);
      Radio.Write_FIFO (Sent, Radio_Status);
      Radio.Read_FIFO (Echo, Radio_Status);
      declare
         Cal : Radio.Calibration;
      begin
         Radio.Calibrate (0, Cal, Radio_Status);
         Radio.Tune (0, Cal, Radio_Status);
      end;
      All_Ok := All_Ok and then Radio_Status = Radio.Not_Found
        and then Line = Low and then Echo = (0, 0, 0);
   end Run;
end Radio_Wiring_Checks;
