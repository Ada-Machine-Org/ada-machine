--  SPDX-License-Identifier: Apache-2.0
--
--  SAMD51: chapter 22.8 of the data sheet DS60001507N.
--
--  The package SAMD_PAC.DMAC has 32 variables for each of the registers, and
--  no array. They have the same type, but a variable can't be chosen with a
--  number. So this file has a case statement with 32 lines for each register
--  and direction.

with Ada.Unchecked_Conversion;
with Interfaces;
with SAMD_PAC;

package body SAMD_HAL.DMA_Channels
  with SPARK_Mode
is
   use SAMD_PAC.DMAC;

   procedure Write_CHCTRLA
     (Channel : Channel_Number; Value : CHANNEL0_CHCTRLA_Register)
   with Always_Terminates;

   procedure Read_CHCTRLA
     (Channel : Channel_Number; Value : out CHANNEL0_CHCTRLA_Register)
   with Always_Terminates;

   procedure Read_CHINTFLAG
     (Channel : Channel_Number; Value : out CHANNEL0_CHINTFLAG_Register)
   with Always_Terminates;

   procedure Write_CHCTRLA
     (Channel : Channel_Number; Value : CHANNEL0_CHCTRLA_Register) is
   begin
      case Channel is
         when 0 =>
            CHANNEL0_CHCTRLA := Value;

         when 1 =>
            CHANNEL1_CHCTRLA := Value;

         when 2 =>
            CHANNEL2_CHCTRLA := Value;

         when 3 =>
            CHANNEL3_CHCTRLA := Value;

         when 4 =>
            CHANNEL4_CHCTRLA := Value;

         when 5 =>
            CHANNEL5_CHCTRLA := Value;

         when 6 =>
            CHANNEL6_CHCTRLA := Value;

         when 7 =>
            CHANNEL7_CHCTRLA := Value;

         when 8 =>
            CHANNEL8_CHCTRLA := Value;

         when 9 =>
            CHANNEL9_CHCTRLA := Value;

         when 10 =>
            CHANNEL10_CHCTRLA := Value;

         when 11 =>
            CHANNEL11_CHCTRLA := Value;

         when 12 =>
            CHANNEL12_CHCTRLA := Value;

         when 13 =>
            CHANNEL13_CHCTRLA := Value;

         when 14 =>
            CHANNEL14_CHCTRLA := Value;

         when 15 =>
            CHANNEL15_CHCTRLA := Value;

         when 16 =>
            CHANNEL16_CHCTRLA := Value;

         when 17 =>
            CHANNEL17_CHCTRLA := Value;

         when 18 =>
            CHANNEL18_CHCTRLA := Value;

         when 19 =>
            CHANNEL19_CHCTRLA := Value;

         when 20 =>
            CHANNEL20_CHCTRLA := Value;

         when 21 =>
            CHANNEL21_CHCTRLA := Value;

         when 22 =>
            CHANNEL22_CHCTRLA := Value;

         when 23 =>
            CHANNEL23_CHCTRLA := Value;

         when 24 =>
            CHANNEL24_CHCTRLA := Value;

         when 25 =>
            CHANNEL25_CHCTRLA := Value;

         when 26 =>
            CHANNEL26_CHCTRLA := Value;

         when 27 =>
            CHANNEL27_CHCTRLA := Value;

         when 28 =>
            CHANNEL28_CHCTRLA := Value;

         when 29 =>
            CHANNEL29_CHCTRLA := Value;

         when 30 =>
            CHANNEL30_CHCTRLA := Value;

         when 31 =>
            CHANNEL31_CHCTRLA := Value;
      end case;
   end Write_CHCTRLA;

   procedure Read_CHCTRLA
     (Channel : Channel_Number; Value : out CHANNEL0_CHCTRLA_Register) is
   begin
      case Channel is
         when 0 =>
            Value := CHANNEL0_CHCTRLA;

         when 1 =>
            Value := CHANNEL1_CHCTRLA;

         when 2 =>
            Value := CHANNEL2_CHCTRLA;

         when 3 =>
            Value := CHANNEL3_CHCTRLA;

         when 4 =>
            Value := CHANNEL4_CHCTRLA;

         when 5 =>
            Value := CHANNEL5_CHCTRLA;

         when 6 =>
            Value := CHANNEL6_CHCTRLA;

         when 7 =>
            Value := CHANNEL7_CHCTRLA;

         when 8 =>
            Value := CHANNEL8_CHCTRLA;

         when 9 =>
            Value := CHANNEL9_CHCTRLA;

         when 10 =>
            Value := CHANNEL10_CHCTRLA;

         when 11 =>
            Value := CHANNEL11_CHCTRLA;

         when 12 =>
            Value := CHANNEL12_CHCTRLA;

         when 13 =>
            Value := CHANNEL13_CHCTRLA;

         when 14 =>
            Value := CHANNEL14_CHCTRLA;

         when 15 =>
            Value := CHANNEL15_CHCTRLA;

         when 16 =>
            Value := CHANNEL16_CHCTRLA;

         when 17 =>
            Value := CHANNEL17_CHCTRLA;

         when 18 =>
            Value := CHANNEL18_CHCTRLA;

         when 19 =>
            Value := CHANNEL19_CHCTRLA;

         when 20 =>
            Value := CHANNEL20_CHCTRLA;

         when 21 =>
            Value := CHANNEL21_CHCTRLA;

         when 22 =>
            Value := CHANNEL22_CHCTRLA;

         when 23 =>
            Value := CHANNEL23_CHCTRLA;

         when 24 =>
            Value := CHANNEL24_CHCTRLA;

         when 25 =>
            Value := CHANNEL25_CHCTRLA;

         when 26 =>
            Value := CHANNEL26_CHCTRLA;

         when 27 =>
            Value := CHANNEL27_CHCTRLA;

         when 28 =>
            Value := CHANNEL28_CHCTRLA;

         when 29 =>
            Value := CHANNEL29_CHCTRLA;

         when 30 =>
            Value := CHANNEL30_CHCTRLA;

         when 31 =>
            Value := CHANNEL31_CHCTRLA;
      end case;
   end Read_CHCTRLA;

   procedure Read_CHINTFLAG
     (Channel : Channel_Number; Value : out CHANNEL0_CHINTFLAG_Register) is
   begin
      case Channel is
         when 0 =>
            Value := CHANNEL0_CHINTFLAG;

         when 1 =>
            Value := CHANNEL1_CHINTFLAG;

         when 2 =>
            Value := CHANNEL2_CHINTFLAG;

         when 3 =>
            Value := CHANNEL3_CHINTFLAG;

         when 4 =>
            Value := CHANNEL4_CHINTFLAG;

         when 5 =>
            Value := CHANNEL5_CHINTFLAG;

         when 6 =>
            Value := CHANNEL6_CHINTFLAG;

         when 7 =>
            Value := CHANNEL7_CHINTFLAG;

         when 8 =>
            Value := CHANNEL8_CHINTFLAG;

         when 9 =>
            Value := CHANNEL9_CHINTFLAG;

         when 10 =>
            Value := CHANNEL10_CHINTFLAG;

         when 11 =>
            Value := CHANNEL11_CHINTFLAG;

         when 12 =>
            Value := CHANNEL12_CHINTFLAG;

         when 13 =>
            Value := CHANNEL13_CHINTFLAG;

         when 14 =>
            Value := CHANNEL14_CHINTFLAG;

         when 15 =>
            Value := CHANNEL15_CHINTFLAG;

         when 16 =>
            Value := CHANNEL16_CHINTFLAG;

         when 17 =>
            Value := CHANNEL17_CHINTFLAG;

         when 18 =>
            Value := CHANNEL18_CHINTFLAG;

         when 19 =>
            Value := CHANNEL19_CHINTFLAG;

         when 20 =>
            Value := CHANNEL20_CHINTFLAG;

         when 21 =>
            Value := CHANNEL21_CHINTFLAG;

         when 22 =>
            Value := CHANNEL22_CHINTFLAG;

         when 23 =>
            Value := CHANNEL23_CHINTFLAG;

         when 24 =>
            Value := CHANNEL24_CHINTFLAG;

         when 25 =>
            Value := CHANNEL25_CHINTFLAG;

         when 26 =>
            Value := CHANNEL26_CHINTFLAG;

         when 27 =>
            Value := CHANNEL27_CHINTFLAG;

         when 28 =>
            Value := CHANNEL28_CHINTFLAG;

         when 29 =>
            Value := CHANNEL29_CHINTFLAG;

         when 30 =>
            Value := CHANNEL30_CHINTFLAG;

         when 31 =>
            Value := CHANNEL31_CHINTFLAG;
      end case;
   end Read_CHINTFLAG;

   procedure Reset (Channel : Channel_Number) is
      Value : CHANNEL0_CHCTRLA_Register;
   begin
      --  ENABLE stays set until the burst that goes on is over, and a reset is
      --  ignored as long as it is
      Read_CHCTRLA (Channel, Value);
      if Value.ENABLE then
         --  The other bits can't be written while it is set
         Value.ENABLE := False;
         Write_CHCTRLA (Channel, Value);
      end if;
      for Poll in 1 .. Poll_Limit loop
         Read_CHCTRLA (Channel, Value);
         exit when not Value.ENABLE;
      end loop;
      Write_CHCTRLA (Channel, (SWRST => True, others => <>));
      for Poll in 1 .. Poll_Limit loop
         Read_CHCTRLA (Channel, Value);
         exit when not Value.SWRST;
      end loop;
   end Reset;

   procedure Enable
     (Channel : Channel_Number; Trigger : Trigger_Source; Each_Beat : Boolean)
   is
   begin
      --  BURSTLEN stays SINGLE, so a burst is one beat
      Write_CHCTRLA
        (Channel,
         (ENABLE  => True,
          TRIGSRC => Trigger,
          TRIGACT =>
            (if Each_Beat then TRIGACT_BURST else TRIGACT_TRANSACTION),
          others  => <>));
   end Enable;

   procedure Trigger (Channel : Channel_Number) is
      function To_Register is new
        Ada.Unchecked_Conversion (SAMD_PAC.Bits_32, SWTRIGCTRL_Register);
      --  The record has 32 components, SWTRIG0 to SWTRIG31, and none of them
      --  can be chosen with a number
   begin
      SWTRIGCTRL := To_Register (Interfaces.Shift_Left (1, Natural (Channel)));
   end Trigger;

   procedure Get_State (Channel : Channel_Number; Now : out State) is
      Flags : CHANNEL0_CHINTFLAG_Register;
   begin
      Read_CHINTFLAG (Channel, Flags);
      --  SUSP: the descriptor is not valid
      Now :=
        (if Flags.TERR or Flags.SUSP
         then Failed
         elsif Flags.TCMPL
         then Done
         else Running);
   end Get_State;

end SAMD_HAL.DMA_Channels;
