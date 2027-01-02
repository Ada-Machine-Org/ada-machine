--  SPDX-License-Identifier: Apache-2.0

with RP_PAC.RESETS;

package body RP_HAL.Resets
  with SPARK_Mode
is
   package Registers renames RP_PAC.RESETS;

   procedure Set
     (Value : in out Registers.RESET_Register;
      Unit  : Peripheral;
      Held  : Boolean)
   is
   begin
      case Unit is
         when DMA =>
            Value.DMA := Held;

         when I2C0 =>
            Value.I2C0 := Held;

         when I2C1 =>
            Value.I2C1 := Held;

         when IO_BANK0 =>
            Value.IO_BANK0 := Held;

         when PADS_BANK0 =>
            Value.PADS_BANK0 := Held;

         when SPI0 =>
            Value.SPI0 := Held;

         when SPI1 =>
            Value.SPI1 := Held;

         when UART0 =>
            Value.UART0 := Held;

         when UART1 =>
            Value.UART1 := Held;
      end case;
   end Set;

   --  The same bits, but another type, because the values after a reset differ
   function Is_Done
     (Value : Registers.RESET_DONE_Register; Unit : Peripheral) return Boolean
   is (case Unit is
         when DMA        => Value.DMA,
         when I2C0       => Value.I2C0,
         when I2C1       => Value.I2C1,
         when IO_BANK0   => Value.IO_BANK0,
         when PADS_BANK0 => Value.PADS_BANK0,
         when SPI0       => Value.SPI0,
         when SPI1       => Value.SPI1,
         when UART0      => Value.UART0,
         when UART1      => Value.UART1);

   -------------
   -- Release --
   -------------

   procedure Release (Unit : Peripheral) is
      Value : Registers.RESET_Register := Registers.RESET;
   begin
      Set (Value, Unit, Held => False);
      Registers.RESET := Value;

      --  The chip does this in a few cycles of the clock of the peripheral. It
      --  has no end if this clock is off, but then nothing else works either.
      loop
         declare
            Done : constant Registers.RESET_DONE_Register := Registers.RESET_DONE;
         begin
            exit when Is_Done (Done, Unit);
         end;
      end loop;
   end Release;

   -------------
   -- Restart --
   -------------

   procedure Restart (Unit : Peripheral) is
      Value : Registers.RESET_Register := Registers.RESET;
   begin
      Set (Value, Unit, Held => True);
      Registers.RESET := Value;
      Release (Unit);
   end Restart;

end RP_HAL.Resets;
