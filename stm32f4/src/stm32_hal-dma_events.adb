--  SPDX-License-Identifier: Apache-2.0
--
package body STM32_HAL.DMA_Events
  with SPARK_Mode
is

   ------------
   -- Signal --
   ------------

   protected body Signal is

      entry Wait (Status : out HAL.Bus_Status) when Finished is
      begin
         Status := Result;
         Finished := False;
      end Wait;

      procedure Handle is
         Now    : Boolean;
         Status : HAL.Bus_Status;
      begin
         Stream.Look (Now, Status);
         Stream.Clear_Flags;
         --  If the interrupt comes twice, the second one has nothing to say
         if Now then
            Result := Status;
            Finished := True;
         end if;
      end Handle;

   end Signal;

   ----------
   -- Wait --
   ----------

   procedure Wait (Status : out HAL.Bus_Status) is
   begin
      Signal.Wait (Status);
   end Wait;

end STM32_HAL.DMA_Events;
