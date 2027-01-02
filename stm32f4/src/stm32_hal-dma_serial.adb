--  SPDX-License-Identifier: Apache-2.0
--
with STM32_HAL.Memory;
with System.Storage_Elements;

package body STM32_HAL.DMA_Serial
  with SPARK_Mode
is
   use STM32_PAC.USART;
   use System.Storage_Elements;
   use type HAL.Bus_Status;

   Failed : Boolean := False;
   --  The last transfer ended with an error. Then TC perhaps never comes,
   --  because Write has cleared it and nothing was sent

   procedure Locate_Register (Address : out Integer_Address)
   with Global => null, Always_Terminates;
   --  Where DR is

   ---------------------
   -- Locate_Register --
   ---------------------

   procedure Locate_Register (Address : out Integer_Address)
   with SPARK_Mode => Off
   is
      --  Not in SPARK: it does not allow the attribute Address here, and the
      --  register packages have no number for the address of a register
   begin
      Address := To_Integer (U.DR'Address);
   end Locate_Register;

   ---------------
   -- Configure --
   ---------------

   procedure Configure is
      Control : CR3_Register := U.CR3;
   begin
      Stream.Enable_Clock;
      Control.DMAT := Enabled;
      U.CR3 := Control;
   end Configure;

   -----------
   -- Write --
   -----------

   procedure Write (Data : HAL.Storage_Array; Status : out HAL.Bus_Status) is
      From, To : Integer_Address;
      Flags    : SR_Register;
   begin
      --  A byte that is still on its way sets TC when it ends. If this happened
      --  after the next statement, the loop at the end would be too early
      if not Failed then
         loop
            Flags := U.SR;
            exit when Flags.TC;
         end loop;
      end if;
      --  Clears only TC: writing 0 clears a flag, so the others need a 1. The
      --  values after a reset, which others => <> gives, would clear them
      U.SR :=
        (TC     => False,
         RXNE   => True,
         LBD    => True,
         CTS    => True,
         others => <>);
      Memory.Prepare_Reading (Data, From);
      Locate_Register (To);
      Stream.Start_Sending
        (Channel, From, To, Data'Length, With_Events => With_Events);
      Wait (Status);
      Failed := Status /= HAL.Ok;
      if Failed then
         return;
      end if;
      --  The DMA has written the last byte to DR, but it is not yet on the
      --  wire
      loop
         Flags := U.SR;
         exit when Flags.TC;
      end loop;
   end Write;

end STM32_HAL.DMA_Serial;
