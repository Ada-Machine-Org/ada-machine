--  SPDX-License-Identifier: Apache-2.0

with RP_HAL.DMA_Memory;
with RP_HAL.DMA_Registers;
with RP_HAL.Resets;

package body RP_HAL.DMA_Channel
  with SPARK_Mode
is
   use type RP_PAC.Bits_16;

   package Registers is new RP_HAL.DMA_Registers (Number);

   Off : constant Registers.Control_Register :=
     (CHAIN_TO => RP_PAC.Bits_4 (Number), others => <>);
   --  CHAIN_TO with its own number means: start no other channel. The default
   --  value of the record is 0 for each channel, so "others => <>" alone would
   --  start channel 0 at the end

   ---------------
   -- Configure --
   ---------------

   procedure Configure is
   begin
      Resets.Release (Resets.DMA);
   end Configure;

   -----------
   -- Start --
   -----------

   procedure Start
     (From, To  : RP_PAC.Bits_32;
      Length    : Transfer_Length;
      Step_From : Boolean;
      Step_To   : Boolean;
      Pace      : Request := RP_PAC.DMA.TREQ_SEL_PERMANENT) is
   begin
      DMA_Memory.Synchronize;
      Registers.Start
        (From    => From,
         To      => To,
         Count   => Registers.Count_Type (Length),
         Control =>
           (Off
            with delta
              EN         => True,
              DATA_SIZE  => RP_PAC.DMA.DATA_SIZE_SIZE_BYTE,
              INCR_READ  => Step_From,
              INCR_WRITE => Step_To,
              TREQ_SEL   => Pace,
              IRQ_QUIET  => True));
   end Start;

   ----------
   -- Stop --
   ----------

   procedure Stop is
      Mask : constant RP_PAC.Bits_16 := 2 ** Number;
   begin
      --  RP2350, erratum E5: without EN => False first, the channel can start
      --  again. This also clears the two flags for errors
      Registers.Set_Control
        ((Off with delta READ_ERROR => True, WRITE_ERROR => True));
      RP_PAC.DMA.CHAN_ABORT := (CHAN_ABORT => Mask, others => <>);

      --  The bit goes back to 0 when the last bus access is over. That needs
      --  only the clock of the processor
      for Poll in 1 .. Max_Polls loop
         declare
            Value : constant RP_PAC.DMA.CHAN_ABORT_Register :=
              RP_PAC.DMA.CHAN_ABORT;
         begin
            exit when (Value.CHAN_ABORT and Mask) = 0;
         end;
      end loop;
   end Stop;

   ----------
   -- Wait --
   ----------

   procedure Wait (Status : out Bus_Status) is
      use type Registers.Count_Type;
      Last    : Registers.Count_Type := 0;
      Count   : Registers.Count_Type;
      Control : Registers.Control_Register;
      Polls   : Natural := 0;
   begin
      loop
         pragma Loop_Invariant (Polls < Max_Polls);

         Registers.Get_Control (Control);
         if Control.AHB_ERROR then
            --  The channel stays BUSY after an error
            Status := Bus_Error;
            Stop;
            exit;
         elsif not Control.BUSY then
            Status := Ok;
            exit;
         end if;

         Registers.Get_Remaining (Count);
         if Count /= Last then
            Last := Count;
            Polls := 0;
         else
            Polls := Polls + 1;
            if Polls = Max_Polls then
               Status := Timeout;
               Stop;
               exit;
            end if;
         end if;
      end loop;
      DMA_Memory.Synchronize;
   end Wait;

   ----------
   -- Copy --
   ----------

   pragma
     Warnings
       (Off,
        "formal parameter ""To"" is read but never assigned",
        Reason => "the DMA writes it");

   procedure Copy
     (From : Storage_Array; To : out Storage_Array; Status : out Bus_Status)
   with SPARK_Mode => Off
   --  SPARK sees nobody who writes To: the chip does it
   is
      From_First, To_First : RP_PAC.Bits_32;
   begin
      DMA_Memory.Get_Address (From, From_First);
      DMA_Memory.Get_Address (To, To_First);
      Start
        (From      => From_First,
         To        => To_First,
         Length    => From'Length,
         Step_From => True,
         Step_To   => True);
      Wait (Status);
   end Copy;

   ----------
   -- Send --
   ----------

   procedure Send
     (From        : Storage_Array;
      To_Register : RP_PAC.Bits_32;
      Pace        : Request;
      Status      : out Bus_Status)
   is
      From_First : RP_PAC.Bits_32;
   begin
      DMA_Memory.Get_Address (From, From_First);
      Start
        (From      => From_First,
         To        => To_Register,
         Length    => From'Length,
         Step_From => True,
         Step_To   => False,
         Pace      => Pace);
      Wait (Status);
   end Send;

end RP_HAL.DMA_Channel;
