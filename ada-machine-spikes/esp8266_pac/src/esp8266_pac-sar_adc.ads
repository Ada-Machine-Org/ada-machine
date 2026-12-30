--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266 SAR ADC. NOT DOCUMENTED by Espressif. On two boards it converts,
--  with steady readings; none was compared with a known voltage. Espressif's
--  answer (ESP-FAQ, ADC) is that the registers are not public because the ADC
--  is part of the radio. The RTOS SDK is no help either: driver/adc.c calls
--  test_tout and phy_adc_read_fast, which are in the closed library libphy.a.
--
--  What is below are facts read in two places; no code was taken over:
--    [E]  driver/adc.c of the IoT_Demo in Espressif's esp_iot_sdk 0.9.1, an
--         open example from before the function was closed. It has the
--         addresses 0D50, 0D5C and 0D60, the order of a conversion, and
--         "sum of eight values, plus 8, divided by 16 = ten bits".
--    [P]  app/driver/adc.c and include/hw/esp8266.h of the project
--         github.com/pvvx/esp8266web, reverse engineered. It agrees with
--         [E], and adds the data registers, their correction, the two
--         registers with the timing, and a comment that lists what is to be
--         set up when no code of the SDK has run.
--  Both ran, as far as we know, after the SDK had set up the radio. The set-up
--  without it rests on that comment in [P], and on our two boards.
with System;
with System.Storage_Elements; use System.Storage_Elements;
with Interfaces; use Interfaces;

package ESP8266_PAC.SAR_ADC
  with Preelaborate, SPARK_Mode
is
   Base : constant System.Address := System'To_Address (16#6000_0D00#);

   --  0x50 [E, P]. START: a change from 0 to 1 starts a conversion. STATE
   --  is 0 when none is running. SAMPLES: values per conversion - 1 [P].
   --  CLK_DIV [P].
   SAR_CFG : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32, Address => Base + 16#50#;
   SAR_CFG_START         : constant := 2#1# * 2**1;
   SAR_CFG_SAMPLES_MASK  : constant := 2#111# * 2**2;
   SAR_CFG_SAMPLES_SHIFT : constant := 2;
   SAR_CFG_CLK_DIV_MASK  : constant := 16#FF# * 2**8;
   SAR_CFG_CLK_DIV_SHIFT : constant := 8;
   SAR_CFG_STATE_MASK    : constant := 2#111# * 2**24;

   --  0x54, 0x58 [P]: three times of 8 bits each, in bits 23:0. What the
   --  times mean is not known; the formulas of [P] are in ESP8266.ADC.
   SAR_TIM1 : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32, Address => Base + 16#54#;
   SAR_TIM2 : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32, Address => Base + 16#58#;
   SAR_TIM_MASK : constant := 16#00FF_FFFF#;

   --  0x5C [E, P]: bit 21 is set while the pin TOUT is measured.
   SAR_CFG1 : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32, Address => Base + 16#5C#;
   SAR_CFG1_TOUT : constant := 2#1# * 2**21;

   --  0x80 .. 0x9C [P]: the values of a conversion, inverted. Bits 10:8 and
   --  7:0 are two parts that are put together with a correction, see
   --  ESP8266.ADC.
   type Sample_Index is range 0 .. 7;
   type Sample_Array is array (Sample_Index) of Unsigned_32
     with Component_Size => 32;
   SAR_DATA : Sample_Array
     with Import, Volatile, Async_Writers, Effective_Writes => False,
          Address => Base + 16#80#;

   --  Registers of other blocks that [P] sets when no SDK has run. Nothing
   --  is known about them but these bits.
   RTC_CLOCKS : Unsigned_32                       --  "clock from the PLL"
     with Import, Volatile, Async_Readers, Async_Writers, Volatile_Full_Access,
          Size => 32, Address => System'To_Address (16#6000_0710#);
   RTC_CLOCKS_SAR : constant := 16#0600_0000#;
   DPORT_18 : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers, Volatile_Full_Access,
          Size => 32, Address => System'To_Address (16#3FF0_0018#);
   DPORT_18_SAR : constant := 16#038F_0000#;
   HDRF_E8 : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers, Volatile_Full_Access,
          Size => 32, Address => System'To_Address (16#6000_05E8#);
   HDRF_E8_SAR : constant := 16#0180_0000#;

end ESP8266_PAC.SAR_ADC;
