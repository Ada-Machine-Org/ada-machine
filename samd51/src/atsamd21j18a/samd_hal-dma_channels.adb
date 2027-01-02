--  SPDX-License-Identifier: Apache-2.0
--
--  SAMD21: chapter 20.8 of the data sheet DS40001882. CHID chooses the channel
--  for the other registers. So an interrupt handler must not use this package
--  while the program does.

with Ada.Unchecked_Conversion;
with Interfaces;
with SAMD_PAC;

package body SAMD_HAL.DMA_Channels
  with SPARK_Mode
is
   use SAMD_PAC.DMAC;

   procedure Select_Channel (Channel : Channel_Number);

   procedure Select_Channel (Channel : Channel_Number) is
   begin
      CHID := (ID => SAMD_PAC.Bits_4 (Channel), others => <>);
   end Select_Channel;

   procedure Reset (Channel : Channel_Number) is
   begin
      Select_Channel (Channel);
      CHCTRLA := (others => <>);
      for Poll in 1 .. Poll_Limit loop
         declare
            Value : constant CHCTRLA_Register := CHCTRLA;
         begin
            exit when not Value.ENABLE;
         end;
      end loop;
      CHCTRLA := (SWRST => True, others => <>);
      for Poll in 1 .. Poll_Limit loop
         declare
            Value : constant CHCTRLA_Register := CHCTRLA;
         begin
            exit when not Value.SWRST;
         end;
      end loop;
   end Reset;

   procedure Enable
     (Channel : Channel_Number; Trigger : Trigger_Source; Each_Beat : Boolean)
   is
   begin
      Select_Channel (Channel);
      CHCTRLB :=
        (TRIGSRC => Trigger,
         TRIGACT => (if Each_Beat then TRIGACT_BEAT else TRIGACT_TRANSACTION),
         others  => <>);
      CHCTRLA := (ENABLE => True, others => <>);
   end Enable;

   procedure Trigger (Channel : Channel_Number) is
      function To_Register is new
        Ada.Unchecked_Conversion (SAMD_PAC.Bits_32, SWTRIGCTRL_Register);
   begin
      SWTRIGCTRL := To_Register (Interfaces.Shift_Left (1, Natural (Channel)));
   end Trigger;

   procedure Get_State (Channel : Channel_Number; Now : out State) is
   begin
      Select_Channel (Channel);
      declare
         Flags : constant CHINTFLAG_Register := CHINTFLAG;
      begin
         Now :=
           (if Flags.TERR or Flags.SUSP
            then Failed
            elsif Flags.TCMPL
            then Done
            else Running);
      end;
   end Get_State;

end SAMD_HAL.DMA_Channels;
