--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266.ADC -- the one analogue input, pin TOUT ("A0"): 10 bits, 0 to
--  1.0 V (data sheet 4.9). More than 1.0 V at the chip's pin is outside its
--  specification; a board needs a voltage divider for that.
--
--  UNCERTAIN until a board has run it: Espressif does not document this ADC.
--  Where the registers and their values come from, and how far that can be
--  trusted, is said in ESP8266_PAC.SAR_ADC. In particular:
--    - whether Enable is enough. In all programs we know, the closed library
--      libphy has calibrated the radio first, and the ADC is part of it.
--    - the scale. The SDK multiplies the result of its closed function by
--      12/11, "because the working voltage has been raised from 1.1 V to
--      1.2 V" (driver/adc.c). We do not know whether that applies to the
--      number computed here, so a reading may be 9 % too low.
--  Compare it with a known voltage before you believe it.
--
--  Not a Machine signature: there is none for an ADC yet (RATIONALE.md, D8).
--  The shape is the usual one of L2 (§6.2): start, ask, fetch; none waits.
with ESP8266_PAC.SAR_ADC, ESP8266_PAC.Analog_Bus;

package ESP8266.ADC
  with Preelaborate, SPARK_Mode
is
   --  1023 is 1.0 V and everything above.
   type Reading is range 0 .. 1023;
   Full_Scale_mV : constant := 1_000;

   --  Clocks, analogue part and timing. Needs the PLL, so call it after the
   --  runtime's start.
   procedure Enable
     with Global => (In_Out => (ESP8266_PAC.SAR_ADC.RTC_CLOCKS,
                                ESP8266_PAC.SAR_ADC.DPORT_18,
                                ESP8266_PAC.SAR_ADC.HDRF_E8,
                                ESP8266_PAC.SAR_ADC.SAR_CFG,
                                ESP8266_PAC.SAR_ADC.SAR_CFG1,
                                ESP8266_PAC.SAR_ADC.SAR_TIM1,
                                ESP8266_PAC.SAR_ADC.SAR_TIM2,
                                ESP8266_PAC.Analog_Bus.Host_2));

   --  One conversion takes 8 samples, about 20 us. Do not start one while
   --  another runs.
   procedure Start_Conversion
     with Global => (In_Out => ESP8266_PAC.SAR_ADC.SAR_CFG);

   --  True when no conversion is running. If the ADC does not work, this may
   --  stay False: limit the time you wait.
   function Is_Ready return Boolean
     with Volatile_Function,
          Global => (Input => ESP8266_PAC.SAR_ADC.SAR_CFG);

   --  The mean of the samples of the last conversion.
   procedure Get_Reading (Value : out Reading)
     with Global => (Input => ESP8266_PAC.SAR_ADC.SAR_DATA);

end ESP8266.ADC;
