--  SPDX-License-Identifier: Apache-2.0
--
with SAMD_HAL.Memory;
with SAMD_PAC.DMAC;
with System.Storage_Elements;

package body SAMD_HAL.DMA
  with SPARK_Mode
is
   use SAMD_HAL.DMA_Channels;
   use type HAL.Bus_Status;
   use type SAMD_PAC.Bits_32;
   use type SAMD_PAC.DMAC.TRIGSRC_Field;

   --  The descriptor of a transfer. It is in memory, and the SVD does not have
   --  it: chapter 22.10 of the data sheet. No cache is in the way: that of the
   --  SAMD51 is for the code buses of the processor only (chapter 11).

   subtype Block_Action is SAMD_PAC.Bits_2;
   No_Action : constant Block_Action := 0;
   Set_TCMPL : constant Block_Action := 1;

   type Beat_Size is mod 2 ** 2
   with Size => 2;
   Byte : constant Beat_Size := 0;

   type Descriptor is record
      Valid       : Boolean := False;
      Event       : SAMD_PAC.Bits_2 := 0;
      Action      : Block_Action := No_Action;
      Unused      : SAMD_PAC.Bits_3 := 0;
      Size        : Beat_Size := Byte;
      From_Counts : Boolean := False;
      To_Counts   : Boolean := False;
      Step        : SAMD_PAC.Bits_4 := 0;
      Beats       : SAMD_PAC.Bits_16 := 0;
      From_End    : SAMD_PAC.Bits_32 := 0;
      --  If it counts: the address behind the last byte, else the address
      To_End      : SAMD_PAC.Bits_32 := 0;
      Next        : SAMD_PAC.Bits_32 := 0;
      --  The next descriptor, or 0
   end record
   with Size => 128, Object_Size => 128, Alignment => 16;
   for Descriptor use
     record
       Valid       at  0 range  0 ..  0;
       Event       at  0 range  1 ..  2;
       Action      at  0 range  3 ..  4;
       Unused      at  0 range  5 ..  7;
       Size        at  0 range  8 ..  9;
       From_Counts at  0 range 10 .. 10;
       To_Counts   at  0 range 11 .. 11;
       Step        at  0 range 12 .. 15;
       Beats       at  0 range 16 .. 31;
       From_End    at  4 range  0 .. 31;
       To_End      at  8 range  0 .. 31;
       Next        at 12 range  0 .. 31;
     end record;

   Polls_For_One_Beat : constant := 20_000;
   --  One turn needs 10 cycles or more, so this is at least 1.6 ms at 120 MHz:
   --  enough for a byte at 10 kbit/s

   type Descriptors is array (Channel_Number) of Descriptor;

   First      : Descriptors
   with Volatile, Async_Readers, Effective_Writes;
   --  Where the controller finds the transfer of a channel

   Write_Back : Descriptors
   with Volatile, Async_Readers, Async_Writers;
   --  For the controller only

   procedure Set_Addresses;
   --  Tells the controller where both are

   procedure Run
     (Channel : Channel_Number;
      Work    : Descriptor;
      Trigger : Trigger_Source;
      Status  : out HAL.Bus_Status)
   with
     Post => Status in HAL.Ok | HAL.Bus_Error | HAL.Timeout;
   --  Trigger is TRIGSRC_DISABLE for a start by the program

   procedure Set_Addresses
   with SPARK_Mode => Off
   --  SPARK has no attribute Address outside of an aspect
   is
      function To_Bits (Item : System.Address) return SAMD_PAC.Bits_32
      is (SAMD_PAC.Bits_32 (System.Storage_Elements.To_Integer (Item)));
   begin
      SAMD_PAC.DMAC.BASEADDR := To_Bits (First'Address);
      SAMD_PAC.DMAC.WRBADDR := To_Bits (Write_Back'Address);
   end Set_Addresses;

   procedure Initialize is
   begin
      --  The addresses can only be written while DMAENABLE is not set
      SAMD_PAC.DMAC.CTRL := (others => <>);
      SAMD_PAC.DMAC.CTRL := (SWRST => True, others => <>);
      for Poll in 1 .. Poll_Limit loop
         declare
            Control : constant SAMD_PAC.DMAC.CTRL_Register :=
              SAMD_PAC.DMAC.CTRL;
         begin
            exit when not Control.SWRST;
         end;
      end loop;
      Set_Addresses;
      --  All channels have the priority level 0
      SAMD_PAC.DMAC.CTRL := (DMAENABLE => True, LVLEN0 => True, others => <>);
   end Initialize;

   procedure Run
     (Channel : Channel_Number;
      Work    : Descriptor;
      Trigger : Trigger_Source;
      Status  : out HAL.Bus_Status)
   is
      By_Program : constant Boolean :=
        Trigger = SAMD_PAC.DMAC.TRIGSRC_DISABLE;
      Now        : State;
   begin
      SAMD_HAL.DMA_Channels.Reset (Channel);
      First (Channel) := Work;
      SAMD_HAL.Memory.Synchronize;
      SAMD_HAL.DMA_Channels.Enable
        (Channel, Trigger, Each_Beat => not By_Program);
      if By_Program then
         SAMD_HAL.DMA_Channels.Trigger (Channel);
      end if;

      Now := Running;
      --  The limit depends on the length, because a slow UART needs long
      Wait :
      for Beat in 0 .. Work.Beats loop
         for Poll in 1 .. Polls_For_One_Beat loop
            Get_State (Channel, Now);
            exit Wait when Now /= Running;
         end loop;
      end loop Wait;

      --  After a timeout the controller could still use the array
      SAMD_HAL.DMA_Channels.Reset (Channel);
      SAMD_HAL.Memory.Synchronize;
      Status :=
        (case Now is
           when Done    => HAL.Ok,
           when Failed  => HAL.Bus_Error,
           when Running => HAL.Timeout);
   end Run;

   procedure Copy
     (Channel : Channel_Number;
      From    : HAL.Storage_Array;
      To      : out HAL.Storage_Array;
      Status  : out HAL.Bus_Status)
   with SPARK_Mode => Off
   --  The controller writes To, and no statement here does. SPARK can't know
   --  that, and a first value for To would even be wrong for the caller.
   is
      pragma Warnings (Off, To, Reason => "the controller writes it");
      From_First, To_First : SAMD_PAC.Bits_32;
      Length               : constant SAMD_PAC.Bits_32 := From'Length;
   begin
      SAMD_HAL.Memory.Get_Address (From, From_First);
      SAMD_HAL.Memory.Get_Address (To, To_First);
      Run
        (Channel,
         (Valid       => True,
          Action      => Set_TCMPL,
          From_Counts => True,
          To_Counts   => True,
          Beats       => SAMD_PAC.Bits_16 (Length),
          From_End    => From_First + Length,
          To_End      => To_First + Length,
          others      => <>),
         SAMD_PAC.DMAC.TRIGSRC_DISABLE,
         Status);
   end Copy;

   procedure Send
     (Channel  : Channel_Number;
      From     : HAL.Storage_Array;
      Register : SAMD_PAC.Bits_32;
      Trigger  : Trigger_Source;
      Status   : out HAL.Bus_Status)
   is
      From_First : SAMD_PAC.Bits_32;
      Length     : constant SAMD_PAC.Bits_32 := From'Length;
   begin
      SAMD_HAL.Memory.Get_Address (From, From_First);
      Run
        (Channel,
         (Valid       => True,
          Action      => Set_TCMPL,
          From_Counts => True,
          Beats       => SAMD_PAC.Bits_16 (Length),
          From_End    => From_First + Length,
          To_End      => Register,
          others      => <>),
         Trigger,
         Status);
   end Send;

end SAMD_HAL.DMA;
