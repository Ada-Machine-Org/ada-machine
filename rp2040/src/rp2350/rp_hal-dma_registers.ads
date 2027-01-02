--  SPDX-License-Identifier: Apache-2.0
--
--  The registers of one DMA channel: this is for the RP2350.
--
--  rp_pac has them as CH0_READ_ADDR, CH1_READ_ADDR and so on, each an object of
--  its own. So "channel Number" can only be a case with a branch for each. In a
--  generic package, Number is known when the program is compiled, and only one
--  branch is left.

with RP_PAC.DMA;

generic
   Number : Natural;
package RP_HAL.DMA_Registers
  with SPARK_Mode
is
   Last : constant := 15;
   --  The highest number of a channel

   pragma
     Compile_Time_Error (Number > Last, "this chip has no such DMA channel");

   subtype Control_Register is RP_PAC.DMA.CH0_CTRL_TRIG_Register;
   --  The registers of all channels have this type

   subtype Count_Type is RP_PAC.Bits_28;
   --  The upper 4 bits of this register are a mode on the RP2350

   procedure Start
     (From, To : RP_PAC.Bits_32;
      Count    : Count_Type;
      Control  : Control_Register);
   --  Writes the four registers. The last one starts the channel

   procedure Set_Control (Control : Control_Register);

   procedure Get_Control (Control : out Control_Register);

   procedure Get_Remaining (Count : out Count_Type);
   --  How many elements are still to come

end RP_HAL.DMA_Registers;
