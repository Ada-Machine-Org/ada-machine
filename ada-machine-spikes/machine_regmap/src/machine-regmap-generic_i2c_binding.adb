--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Machine.Regmap.Generic_I2C_Binding
  with SPARK_Mode
is

   use Machine.I2C;

   function To_Access (T : Transaction_Status) return Access_Status is
     (case T is
         when Machine.I2C.Ok        => Machine.Regmap.Ok,
         when Machine.I2C.Timed_Out => Machine.Regmap.Timed_Out,
         when Machine.I2C.Busy      => Machine.Regmap.Busy,
         when others                => Bus_Fault);

   --  Every access is one claim: Acquire is the first chained step (a
   --  refused claim skips the transfer), Release the rule-7 teardown that
   --  runs whether the transfer failed or not (§7.1 rule 8).

   procedure Write_Reg (Reg : Reg_Address; Value : Byte;
                        Status : in out Access_Status)
   is
      T : Transaction_Status := Machine.I2C.Ok;
   begin
      Claimed := False;                     --  ghost: see .ads
      if Status /= Machine.Regmap.Ok then
         return;                            --  chained
      end if;
      Acquire (T);
      if T = Machine.I2C.Ok then
         Claimed := True;
         Bus.Write (Device_Address, (1 => Byte (Reg), 2 => Value),
                    Timeout_Ms, T);
         Release;
         Claimed := False;
      end if;
      if T /= Machine.I2C.Ok then
         Status := To_Access (T);
      end if;
   end Write_Reg;

   procedure Read_Regs (Start : Reg_Address; Data : out Byte_Array;
                        Status : in out Access_Status)
   is
      T : Transaction_Status := Machine.I2C.Ok;
   begin
      Claimed := False;
      Data := (others => 0);
      if Status /= Machine.Regmap.Ok then
         return;                            --  chained
      end if;
      Acquire (T);
      if T = Machine.I2C.Ok then
         Claimed := True;
         Bus.Write_Read (Device_Address, (1 => Byte (Start)), Data,
                         Timeout_Ms, T);
         Release;
         Claimed := False;
      end if;
      if T /= Machine.I2C.Ok then
         Status := To_Access (T);
      end if;
   end Read_Regs;

end Machine.Regmap.Generic_I2C_Binding;
