--  SPDX-License-Identifier: Apache-2.0

with RP_HAL.Chip;
with RP_HAL.Resets;
with RP_PAC.IO_BANK0;
with RP_PAC.PADS_BANK0;

package body RP_HAL.Pins
  with SPARK_Mode
is
   use RP_PAC;

   -------------
   -- Connect --
   -------------

   procedure Connect
     (Pin : Pin_Number; To : Pin_Function; Resistor : Pull := None)
   is
      --  Each GPIOn_CTRL has a type of its own, so this can only be a number
      Number : constant Bits_5 := Pin_Function'Enum_Rep (To);

      Pad : constant PADS_BANK0.GPIO0_Register := Chip.Pad (Resistor);
   begin
      Resets.Release (Resets.IO_BANK0);
      Resets.Release (Resets.PADS_BANK0);

      --  First the function, then the pad: on an RP2350 the pad is cut off until
      --  then, so that the pin does not change in between
      case Pin is
         when 0 =>
            IO_BANK0.GPIO0_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO0 := Pad;

         when 1 =>
            IO_BANK0.GPIO1_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO1_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO1 := Pad;

         when 2 =>
            IO_BANK0.GPIO2_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO2_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO2 := Pad;

         when 3 =>
            IO_BANK0.GPIO3_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO3_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO3 := Pad;

         when 4 =>
            IO_BANK0.GPIO4_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO4_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO4 := Pad;

         when 5 =>
            IO_BANK0.GPIO5_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO5_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO5 := Pad;

         when 6 =>
            IO_BANK0.GPIO6_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO6_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO6 := Pad;

         when 7 =>
            IO_BANK0.GPIO7_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO7_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO7 := Pad;

         when 8 =>
            IO_BANK0.GPIO8_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO8_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO8 := Pad;

         when 9 =>
            IO_BANK0.GPIO9_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO9_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO9 := Pad;

         when 10 =>
            IO_BANK0.GPIO10_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO10_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO10 := Pad;

         when 11 =>
            IO_BANK0.GPIO11_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO11_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO11 := Pad;

         when 12 =>
            IO_BANK0.GPIO12_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO12_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO12 := Pad;

         when 13 =>
            IO_BANK0.GPIO13_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO13_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO13 := Pad;

         when 14 =>
            IO_BANK0.GPIO14_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO14_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO14 := Pad;

         when 15 =>
            IO_BANK0.GPIO15_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO15_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO15 := Pad;

         when 16 =>
            IO_BANK0.GPIO16_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO16_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO16 := Pad;

         when 17 =>
            IO_BANK0.GPIO17_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO17_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO17 := Pad;

         when 18 =>
            IO_BANK0.GPIO18_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO18_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO18 := Pad;

         when 19 =>
            IO_BANK0.GPIO19_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO19_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO19 := Pad;

         when 20 =>
            IO_BANK0.GPIO20_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO20_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO20 := Pad;

         when 21 =>
            IO_BANK0.GPIO21_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO21_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO21 := Pad;

         when 22 =>
            IO_BANK0.GPIO22_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO22_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO22 := Pad;

         when 23 =>
            IO_BANK0.GPIO23_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO23_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO23 := Pad;

         when 24 =>
            IO_BANK0.GPIO24_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO24_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO24 := Pad;

         when 25 =>
            IO_BANK0.GPIO25_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO25_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO25 := Pad;

         when 26 =>
            IO_BANK0.GPIO26_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO26_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO26 := Pad;

         when 27 =>
            IO_BANK0.GPIO27_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO27_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO27 := Pad;

         when 28 =>
            IO_BANK0.GPIO28_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO28_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO28 := Pad;

         when 29 =>
            IO_BANK0.GPIO29_CTRL :=
              (FUNCSEL =>
                 IO_BANK0.GPIO29_CTRL_Register_FUNCSEL_Field (Number),
               others  => <>);
            PADS_BANK0.GPIO29 := Pad;
      end case;
   end Connect;

   -----------------
   -- Make_Output --
   -----------------

   procedure Make_Output (Pin : Pin_Number; High : Boolean) is
   begin
      --  The level first, so that the pin does not have the other one before
      Chip.Set_Output (Pin, High);
      Chip.Enable_Output (Pin);
      Connect (Pin, To => SIO);
   end Make_Output;

   ---------
   -- Set --
   ---------

   procedure Set (Pin : Pin_Number; High : Boolean) is
   begin
      Chip.Set_Output (Pin, High);
   end Set;

end RP_HAL.Pins;
