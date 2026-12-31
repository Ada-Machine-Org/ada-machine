--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Isp_Rig -- AVR_ISP on software SPI, wired to the simulated chip as
--  spike7_avr_isp wires it to a real one. For the checks and for
--  isp_over_pipe, on which the tests of tools/avr_isp.py run.
with Machine; use Machine;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Machine.Blocking.Bitbang_SPI, Machine.Blocking.Generic_Delays;
with Machine.Generic_Clock;
with AVR_ISP.Target;
with Mock_ATmega328P;

package Isp_Rig
  with SPARK_Mode => Off
is
   package Mock renames Mock_ATmega328P;

   Half_Period : Microseconds := 1;
   procedure Set_Half_Clock (Us : Microseconds);
   procedure Half_Clock;

   package SCK   is new Machine.GPIO.Generic_Digital_Out (Mock.Set_SCK);
   package MOSI  is new Machine.GPIO.Generic_Digital_Out (Mock.Set_MOSI);
   package MISO  is new Machine.GPIO.Generic_Digital_In (Mock.Get_MISO);
   package Reset_Out is new Machine.GPIO.Generic_Digital_Out (Mock.Set_Reset);
   package Reset_In  is new Machine.GPIO.Generic_Digital_In (Mock.Get_Reset);
   package Wait is new Machine.Blocking.Generic_Delays
     (Mock.Delay_Us, Mock.Delay_Ms);
   package Clock is new Machine.Generic_Clock
     (Mock.Ticks, Mock.Ticks_Per_Second, Mock.Now);

   package SPI is new Machine.Blocking.Bitbang_SPI
     (SCK, MOSI, MISO, Half_Clock);
   package Chip is new AVR_ISP.Target
     (SPI.As_Blocking, Wait, Set_Half_Clock, Reset_Out, Reset_In,
      Mock.Take_Lines, Mock.Release_Lines);
end Isp_Rig;
