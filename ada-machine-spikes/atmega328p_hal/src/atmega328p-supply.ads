--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P.Supply -- the MCU's own supply voltage, without a part or a
--  pin: the ADC measures the internal reference of 1.1 V against AVCC. The
--  higher the supply, the smaller the result.
--
--  The reference is only good to 10 % (datasheet: 1.0 to 1.2 V), and so is
--  the voltage. For the ADC's inputs there is no package yet.
--
--  As everywhere in L2 nothing waits: a measurement takes 13 ADC clocks (25
--  for the first one), 0.1 ms at 16 MHz.
with ATmega328P_PAC.ADC;

package ATmega328P.Supply
  with SPARK_Mode
is
   package Regs renames ATmega328P_PAC.ADC;

   --  AVCC in mV is 1100 * 1024 / Reading.
   type Reading is range 0 .. 1_023;
   Reference_mV : constant := 1_100;
   Full_Scale   : constant := 1_024;

   --  Switch the ADC on and measure. The first result comes while the
   --  reference still settles, so leave it out.
   procedure Start
     with Global => (Output => (Regs.ADMUX, Regs.ADCSRA));

   function Is_Ready return Boolean
     with Volatile_Function, Global => (Input => Regs.ADCSRA);

   --  The result, when ready, and measure again.
   procedure Take (Result : out Reading)
     with Global => (Input  => (Regs.ADCL, Regs.ADCH),
                     Output => Regs.ADCSRA);
end ATmega328P.Supply;
