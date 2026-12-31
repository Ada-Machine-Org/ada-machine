--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Interfaces; use Interfaces;
with ATmega328P_PAC.ADC; use ATmega328P_PAC.ADC;

package body ATmega328P.Supply
  with SPARK_Mode
is

   Measure : constant := ADCSRA_ADEN + ADCSRA_ADSC + ADCSRA_ADPS_128;

   procedure Start is
   begin
      ADMUX := ADMUX_REFS_AVCC + ADMUX_MUX_BANDGAP;
      ADCSRA := Measure;
   end Start;

   function Is_Ready return Boolean is
      Control : constant Unsigned_8 := ADCSRA;
   begin
      return (Control and ADCSRA_ADSC) = 0;
   end Is_Ready;

   procedure Take (Result : out Reading) is
      Low  : constant Unsigned_8 := ADCL;       --  first: see the PAC
      High : constant Unsigned_8 := ADCH;
   begin
      Result := Reading (High mod 4) * 256 + Reading (Low);
      ADCSRA := Measure;
   end Take;

end ATmega328P.Supply;
