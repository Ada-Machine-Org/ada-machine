--  SPDX-License-Identifier: Apache-2.0

package body RP_HAL.DMA_Registers
  with SPARK_Mode
is
   use RP_PAC.DMA;

   procedure Start
     (From, To : RP_PAC.Bits_32;
      Count    : Count_Type;
      Control  : Control_Register) is
   begin
      case Number is
         when 0 =>
            CH0_READ_ADDR := From;
            CH0_WRITE_ADDR := To;
            CH0_TRANS_COUNT := Count;
            CH0_CTRL_TRIG := Control;

         when 1 =>
            CH1_READ_ADDR := From;
            CH1_WRITE_ADDR := To;
            CH1_TRANS_COUNT := Count;
            CH1_CTRL_TRIG := Control;

         when 2 =>
            CH2_READ_ADDR := From;
            CH2_WRITE_ADDR := To;
            CH2_TRANS_COUNT := Count;
            CH2_CTRL_TRIG := Control;

         when 3 =>
            CH3_READ_ADDR := From;
            CH3_WRITE_ADDR := To;
            CH3_TRANS_COUNT := Count;
            CH3_CTRL_TRIG := Control;

         when 4 =>
            CH4_READ_ADDR := From;
            CH4_WRITE_ADDR := To;
            CH4_TRANS_COUNT := Count;
            CH4_CTRL_TRIG := Control;

         when 5 =>
            CH5_READ_ADDR := From;
            CH5_WRITE_ADDR := To;
            CH5_TRANS_COUNT := Count;
            CH5_CTRL_TRIG := Control;

         when 6 =>
            CH6_READ_ADDR := From;
            CH6_WRITE_ADDR := To;
            CH6_TRANS_COUNT := Count;
            CH6_CTRL_TRIG := Control;

         when 7 =>
            CH7_READ_ADDR := From;
            CH7_WRITE_ADDR := To;
            CH7_TRANS_COUNT := Count;
            CH7_CTRL_TRIG := Control;

         when 8 =>
            CH8_READ_ADDR := From;
            CH8_WRITE_ADDR := To;
            CH8_TRANS_COUNT := Count;
            CH8_CTRL_TRIG := Control;

         when 9 =>
            CH9_READ_ADDR := From;
            CH9_WRITE_ADDR := To;
            CH9_TRANS_COUNT := Count;
            CH9_CTRL_TRIG := Control;

         when 10 =>
            CH10_READ_ADDR := From;
            CH10_WRITE_ADDR := To;
            CH10_TRANS_COUNT := Count;
            CH10_CTRL_TRIG := Control;

         when 11 =>
            CH11_READ_ADDR := From;
            CH11_WRITE_ADDR := To;
            CH11_TRANS_COUNT := Count;
            CH11_CTRL_TRIG := Control;

         when others =>
            null;
      end case;
   end Start;

   procedure Set_Control (Control : Control_Register) is
   begin
      case Number is
         when 0 =>
            CH0_CTRL_TRIG := Control;

         when 1 =>
            CH1_CTRL_TRIG := Control;

         when 2 =>
            CH2_CTRL_TRIG := Control;

         when 3 =>
            CH3_CTRL_TRIG := Control;

         when 4 =>
            CH4_CTRL_TRIG := Control;

         when 5 =>
            CH5_CTRL_TRIG := Control;

         when 6 =>
            CH6_CTRL_TRIG := Control;

         when 7 =>
            CH7_CTRL_TRIG := Control;

         when 8 =>
            CH8_CTRL_TRIG := Control;

         when 9 =>
            CH9_CTRL_TRIG := Control;

         when 10 =>
            CH10_CTRL_TRIG := Control;

         when 11 =>
            CH11_CTRL_TRIG := Control;

         when others =>
            null;
      end case;
   end Set_Control;

   procedure Get_Control (Control : out Control_Register) is
   begin
      case Number is
         when 0 =>
            Control := CH0_CTRL_TRIG;

         when 1 =>
            Control := CH1_CTRL_TRIG;

         when 2 =>
            Control := CH2_CTRL_TRIG;

         when 3 =>
            Control := CH3_CTRL_TRIG;

         when 4 =>
            Control := CH4_CTRL_TRIG;

         when 5 =>
            Control := CH5_CTRL_TRIG;

         when 6 =>
            Control := CH6_CTRL_TRIG;

         when 7 =>
            Control := CH7_CTRL_TRIG;

         when 8 =>
            Control := CH8_CTRL_TRIG;

         when 9 =>
            Control := CH9_CTRL_TRIG;

         when 10 =>
            Control := CH10_CTRL_TRIG;

         when 11 =>
            Control := CH11_CTRL_TRIG;

         when others =>
            Control := (others => <>);
      end case;
   end Get_Control;

   procedure Get_Remaining (Count : out Count_Type) is
   begin
      case Number is
         when 0 =>
            Count := CH0_TRANS_COUNT;

         when 1 =>
            Count := CH1_TRANS_COUNT;

         when 2 =>
            Count := CH2_TRANS_COUNT;

         when 3 =>
            Count := CH3_TRANS_COUNT;

         when 4 =>
            Count := CH4_TRANS_COUNT;

         when 5 =>
            Count := CH5_TRANS_COUNT;

         when 6 =>
            Count := CH6_TRANS_COUNT;

         when 7 =>
            Count := CH7_TRANS_COUNT;

         when 8 =>
            Count := CH8_TRANS_COUNT;

         when 9 =>
            Count := CH9_TRANS_COUNT;

         when 10 =>
            Count := CH10_TRANS_COUNT;

         when 11 =>
            Count := CH11_TRANS_COUNT;

         when others =>
            Count := 0;
      end case;
   end Get_Remaining;

end RP_HAL.DMA_Registers;
