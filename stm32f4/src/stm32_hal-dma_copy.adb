--  SPDX-License-Identifier: Apache-2.0
--
--  The body is not in SPARK: it does not allow the address of Target here, and
--  could not see that Target gets a value, because the DMA writes it.

with STM32_HAL.Memory;
with System.Machine_Code;
with System.Storage_Elements;

procedure STM32_HAL.DMA_Copy
  (Source : HAL.Storage_Array;
   Target : out HAL.Storage_Array;
   Status : out HAL.Bus_Status)
with SPARK_Mode => Off
is
   From : System.Storage_Elements.Integer_Address;
begin
   Stream.Enable_Clock;
   Memory.Prepare_Reading (Source, From);
   Stream.Start_Copy
     (Source => From,
      Target => System.Storage_Elements.To_Integer (Target'Address),
      Length => Source'Length);
   Stream.Wait (Status);
   --  The compiler must not use what was in Target before
   System.Machine_Code.Asm ("dsb", Clobber => "memory", Volatile => True);
   Stream.Stop;
end STM32_HAL.DMA_Copy;
