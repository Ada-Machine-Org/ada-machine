--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Vital_Signs
  with SPARK_Mode,
       Refined_State => (Beats => (Clock_Beaten, Pulse_Beaten),
                         Watch => (Pulses_Expected, Driving, Age))
is
   Clock_Beaten : Boolean := False with Atomic, Async_Readers, Async_Writers;
   Pulse_Beaten : Boolean := False with Atomic, Async_Readers, Async_Writers;

   Pulses_Expected : Boolean := False;
   Driving         : Boolean := False;    --  values that others follow
   subtype Beat_Count is Natural range 0 .. Oldest;
   Age             : Beat_Count := 0;     --  of the values being output

   procedure Clock_Beat is
   begin
      Clock_Beaten := True;
   end Clock_Beat;

   procedure Pulse_Beat is
   begin
      Pulse_Beaten := True;
   end Pulse_Beat;

   procedure Expect_Pulse_Beats is
   begin
      Pulses_Expected := True;
   end Expect_Pulse_Beats;

   procedure Values_Set is
   begin
      Driving := True;
      Age := 0;
   end Values_Set;

   procedure Values_May_Stay is
   begin
      Driving := False;
   end Values_May_Stay;

   procedure Examine (Alive : out Boolean) is
      Clock : constant Boolean := Clock_Beaten;
      Pulse : constant Boolean := Pulse_Beaten;
   begin
      Alive := False;
      if Clock and then (Pulse or else not Pulses_Expected) then
         Clock_Beaten := False;
         Pulse_Beaten := False;
         if Age < Oldest then
            Age := Age + 1;
         end if;
         Alive := not Driving or else Age < Oldest;
      end if;
   end Examine;
end Vital_Signs;
