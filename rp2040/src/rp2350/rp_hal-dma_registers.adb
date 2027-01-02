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
            CH0_TRANS_COUNT := (COUNT => Count, others => <>);
            CH0_CTRL_TRIG := Control;

         when 1 =>
            CH1_READ_ADDR := From;
            CH1_WRITE_ADDR := To;
            CH1_TRANS_COUNT := (COUNT => Count, others => <>);
            CH1_CTRL_TRIG := Control;

         when 2 =>
            CH2_READ_ADDR := From;
            CH2_WRITE_ADDR := To;
            CH2_TRANS_COUNT := (COUNT => Count, others => <>);
            CH2_CTRL_TRIG := Control;

         when 3 =>
            CH3_READ_ADDR := From;
            CH3_WRITE_ADDR := To;
            CH3_TRANS_COUNT := (COUNT => Count, others => <>);
            CH3_CTRL_TRIG := Control;

         when 4 =>
            CH4_READ_ADDR := From;
            CH4_WRITE_ADDR := To;
            CH4_TRANS_COUNT := (COUNT => Count, others => <>);
            CH4_CTRL_TRIG := Control;

         when 5 =>
            CH5_READ_ADDR := From;
            CH5_WRITE_ADDR := To;
            CH5_TRANS_COUNT := (COUNT => Count, others => <>);
            CH5_CTRL_TRIG := Control;

         when 6 =>
            CH6_READ_ADDR := From;
            CH6_WRITE_ADDR := To;
            CH6_TRANS_COUNT := (COUNT => Count, others => <>);
            CH6_CTRL_TRIG := Control;

         when 7 =>
            CH7_READ_ADDR := From;
            CH7_WRITE_ADDR := To;
            CH7_TRANS_COUNT := (COUNT => Count, others => <>);
            CH7_CTRL_TRIG := Control;

         when 8 =>
            CH8_READ_ADDR := From;
            CH8_WRITE_ADDR := To;
            CH8_TRANS_COUNT := (COUNT => Count, others => <>);
            CH8_CTRL_TRIG := Control;

         when 9 =>
            CH9_READ_ADDR := From;
            CH9_WRITE_ADDR := To;
            CH9_TRANS_COUNT := (COUNT => Count, others => <>);
            CH9_CTRL_TRIG := Control;

         when 10 =>
            CH10_READ_ADDR := From;
            CH10_WRITE_ADDR := To;
            CH10_TRANS_COUNT := (COUNT => Count, others => <>);
            CH10_CTRL_TRIG := Control;

         when 11 =>
            CH11_READ_ADDR := From;
            CH11_WRITE_ADDR := To;
            CH11_TRANS_COUNT := (COUNT => Count, others => <>);
            CH11_CTRL_TRIG := Control;

         when 12 =>
            CH12_READ_ADDR := From;
            CH12_WRITE_ADDR := To;
            CH12_TRANS_COUNT := (COUNT => Count, others => <>);
            CH12_CTRL_TRIG := Control;

         when 13 =>
            CH13_READ_ADDR := From;
            CH13_WRITE_ADDR := To;
            CH13_TRANS_COUNT := (COUNT => Count, others => <>);
            CH13_CTRL_TRIG := Control;

         when 14 =>
            CH14_READ_ADDR := From;
            CH14_WRITE_ADDR := To;
            CH14_TRANS_COUNT := (COUNT => Count, others => <>);
            CH14_CTRL_TRIG := Control;

         when 15 =>
            CH15_READ_ADDR := From;
            CH15_WRITE_ADDR := To;
            CH15_TRANS_COUNT := (COUNT => Count, others => <>);
            CH15_CTRL_TRIG := Control;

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

         when 12 =>
            CH12_CTRL_TRIG := Control;

         when 13 =>
            CH13_CTRL_TRIG := Control;

         when 14 =>
            CH14_CTRL_TRIG := Control;

         when 15 =>
            CH15_CTRL_TRIG := Control;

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

         when 12 =>
            Control := CH12_CTRL_TRIG;

         when 13 =>
            Control := CH13_CTRL_TRIG;

         when 14 =>
            Control := CH14_CTRL_TRIG;

         when 15 =>
            Control := CH15_CTRL_TRIG;

         when others =>
            Control := (others => <>);
      end case;
   end Get_Control;

   procedure Get_Remaining (Count : out Count_Type) is
      Value : CH0_TRANS_COUNT_Register;
   begin
      case Number is
         when 0 =>
            Value := CH0_TRANS_COUNT;

         when 1 =>
            Value := CH1_TRANS_COUNT;

         when 2 =>
            Value := CH2_TRANS_COUNT;

         when 3 =>
            Value := CH3_TRANS_COUNT;

         when 4 =>
            Value := CH4_TRANS_COUNT;

         when 5 =>
            Value := CH5_TRANS_COUNT;

         when 6 =>
            Value := CH6_TRANS_COUNT;

         when 7 =>
            Value := CH7_TRANS_COUNT;

         when 8 =>
            Value := CH8_TRANS_COUNT;

         when 9 =>
            Value := CH9_TRANS_COUNT;

         when 10 =>
            Value := CH10_TRANS_COUNT;

         when 11 =>
            Value := CH11_TRANS_COUNT;

         when 12 =>
            Value := CH12_TRANS_COUNT;

         when 13 =>
            Value := CH13_TRANS_COUNT;

         when 14 =>
            Value := CH14_TRANS_COUNT;

         when 15 =>
            Value := CH15_TRANS_COUNT;

         when others =>
            Value := (others => <>);
      end case;
      Count := Value.COUNT;
   end Get_Remaining;

end RP_HAL.DMA_Registers;
