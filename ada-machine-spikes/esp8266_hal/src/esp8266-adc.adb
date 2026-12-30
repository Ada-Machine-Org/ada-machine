--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ESP8266_PAC.SAR_ADC;    use ESP8266_PAC.SAR_ADC;
with ESP8266_PAC.Analog_Bus; use ESP8266_PAC.Analog_Bus;
with Interfaces;             use Interfaces;

package body ESP8266.ADC
  with SPARK_Mode
is
   --  Divider 8: 3 million / 8 = 375_000 samples per second [P].
   Clk_Div : constant := 8;
   Samples : constant := 8;

   --  [P]. With divider 8 the SDK is said to have 16#4F_1757# in TIM2, where
   --  this formula gives 16#57_1757#; [P] uses both.
   Tim_1 : constant := (Clk_Div - 1) * 2**16 + (Clk_Div - 1) * 2**8
                       + Clk_Div * 5 - 1;
   Tim_2 : constant := (Clk_Div * 11 - 1) * 2**16 + (Clk_Div * 3 - 1) * 2**8
                       + Clk_Div * 11 - 1;

   --  The order is that of [P], for a chip on which no SDK has run.
   procedure Enable is
      Clocks : constant Unsigned_32 := RTC_CLOCKS;      --  each read alone
      Dport  : constant Unsigned_32 := DPORT_18;        --  (SPARK RM
      Hdrf   : constant Unsigned_32 := HDRF_E8;         --  7.1.3(9))
      Cfg    : constant Unsigned_32 := SAR_CFG;
      Cfg_1  : constant Unsigned_32 := SAR_CFG1;
      Time_1 : constant Unsigned_32 := SAR_TIM1;
      Time_2 : constant Unsigned_32 := SAR_TIM2;
   begin
      RTC_CLOCKS := Clocks or RTC_CLOCKS_SAR;
      Write (SAR_INIT_1);
      Write (SAR_INIT_2);
      Write (SAR_BIAS);
      DPORT_18 := Dport or DPORT_18_SAR;
      HDRF_E8  := Hdrf or HDRF_E8_SAR;

      SAR_CFG :=
        (Cfg and not (SAR_CFG_SAMPLES_MASK or SAR_CFG_CLK_DIV_MASK))
        or Shift_Left (Samples - 1, SAR_CFG_SAMPLES_SHIFT)
        or Shift_Left (Clk_Div, SAR_CFG_CLK_DIV_SHIFT);
      SAR_TIM1 := (Time_1 and not SAR_TIM_MASK) or Tim_1;
      SAR_TIM2 := (Time_2 and not SAR_TIM_MASK) or Tim_2;
      Write (SAR_TOUT);
      SAR_CFG1 := Cfg_1 or SAR_CFG1_TOUT;
   end Enable;

   procedure Start_Conversion is
      Cfg : constant Unsigned_32 := SAR_CFG;
   begin
      SAR_CFG := Cfg and not SAR_CFG_START;
      SAR_CFG := Cfg or SAR_CFG_START;
   end Start_Conversion;

   function Is_Ready return Boolean is
      Cfg : constant Unsigned_32 := SAR_CFG;
   begin
      return (Cfg and SAR_CFG_STATE_MASK) = 0;
   end Is_Ready;

   --  A sample has 11 bits. The register holds it inverted, the lower part
   --  with an offset of 21 and a step that is too small by 256/279 [P].
   type Count is range 0 .. 2 * 1024 * Samples;
   subtype Sample is Count range 0 .. 2047;
   type Product is range 0 .. 255 * 279;

   function To_Sample (Raw : Unsigned_32) return Sample is
      Bits  : constant Unsigned_32 := not Raw;
      Upper : constant Sample := Sample (Bits and 16#700#);
      Lower : constant Product range 0 .. 255 := Product (Bits and 16#FF#);
   begin
      return Upper + (if Lower > 21
                      then Sample ((Lower - 21) * 279 / 256)
                      else 0);
   end To_Sample;

   procedure Get_Reading (Value : out Reading) is
      Sum : Count := 0;
      Raw : Unsigned_32;
   begin
      for I in Sample_Index loop
         pragma Loop_Invariant (Sum <= Count (I) * Sample'Last);
         Raw := SAR_DATA (I);
         Sum := Sum + To_Sample (Raw);
      end loop;
      --  8 values of 11 bits to one of 10 bits [E]. Rounding can give 1024;
      --  the SDK limits its result to 1023 too.
      Value := Reading (Count'Min ((Sum + 8) / 16, Count (Reading'Last)));
   end Get_Reading;

end ESP8266.ADC;
