--  SPDX-License-Identifier: Apache-2.0
--
--  The registers of one channel of the DMA controller, for a number that is
--  known only while the program runs. This package has the same specification
--  for the SAMD51, which has registers for each channel, and for the SAMD21,
--  which has one window for all of them.

with SAMD_HAL.Clocks;
with SAMD_PAC.DMAC;

package SAMD_HAL.DMA_Channels
  with SPARK_Mode
is
   type Channel_Number is range 0 .. 11;

   subtype Trigger_Source is SAMD_PAC.DMAC.TRIGSRC_Field;
   use type Trigger_Source;

   function SERCOM_Transmit
     (Number : SAMD_HAL.Clocks.SERCOM_Number) return Trigger_Source
   is (2 + 2 * Trigger_Source (Number));
   --  The SERCOM can take the next byte: CHCTRLB, chapter 20.8.19.
   --  The package has names only for TRIGSRC_DISABLE.

   type State is (Running, Done, Failed);

   procedure Reset (Channel : Channel_Number);
   --  Also stops it. After that it does not touch the memory any more.

   procedure Enable
     (Channel : Channel_Number; Trigger : Trigger_Source; Each_Beat : Boolean);
   --  Each_Beat: one trigger is for one beat, else for the whole transaction

   procedure Trigger (Channel : Channel_Number);
   --  By the program

   procedure Get_State (Channel : Channel_Number; Now : out State);

end SAMD_HAL.DMA_Channels;
