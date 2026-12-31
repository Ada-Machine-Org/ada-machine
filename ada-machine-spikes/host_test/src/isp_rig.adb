--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Isp_Rig
  with SPARK_Mode => Off
is
   procedure Set_Half_Clock (Us : Microseconds) is
   begin
      Half_Period := Us;
   end Set_Half_Clock;

   procedure Half_Clock is
   begin
      Mock.Delay_Us (Half_Period);
   end Half_Clock;
end Isp_Rig;
