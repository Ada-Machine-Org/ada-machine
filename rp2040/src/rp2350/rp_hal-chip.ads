--  SPDX-License-Identifier: Apache-2.0
--
--  What is different on the two chips: this is for the RP2350

with RP_HAL.Pins;
with RP_PAC.PADS_BANK0;

package RP_HAL.Chip
  with SPARK_Mode
is
   use type Pins.Pull;

   Clock : constant := 150_000_000;
   --  In Hz, for the processor and the peripherals: what the runtime sets
   --  without SYSCLK_MHz

   function Pad (Resistor : Pins.Pull) return RP_PAC.PADS_BANK0.GPIO0_Register
   is ((PDE    => Resistor = Pins.Down,
        PUE    => Resistor = Pins.Up,
        IE     => True,
        ISO    => False,
        others => <>));
   --  After a reset the input is off and the pad is cut off: RP2350 datasheet,
   --  chapter 9.7 (isolation latches of the pads)

   procedure Set_Output (Pin : Pins.Pin_Number; High : Boolean);

   procedure Enable_Output (Pin : Pins.Pin_Number);

end RP_HAL.Chip;
