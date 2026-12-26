--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Machine.Regmap.Generic_SPI_Binding
  with SPARK_Mode
is

   use Machine.SPI;

   Read_Flag : constant Byte := 16#80#;

   function To_Access (T : Transaction_Status) return Access_Status is
     (case T is
         when Machine.SPI.Ok        => Machine.Regmap.Ok,
         when Machine.SPI.Timed_Out => Machine.Regmap.Timed_Out,
         when Machine.SPI.Busy      => Machine.Regmap.Busy,
         when others                => Bus_Fault);

   --  Every access is one claim, nested outside chip select (§8.5 rule 1):
   --  Acquire, assert CS, exchange, deassert CS, Release. Acquire is the
   --  first chained step; CS deassertion and Release run whether the
   --  exchange failed or not (§7.1 rules 7 and 8).

   procedure Write_Reg (Reg : Reg_Address; Value : Byte;
                        Status : in out Access_Status)
   is
      T  : Transaction_Status := Machine.SPI.Ok;
      RX : Byte_Array (1 .. 2);
   begin
      Claimed := False;                     --  ghost: see .ads
      if Status /= Machine.Regmap.Ok then
         return;                            --  chained
      end if;
      Acquire (T);
      if T = Machine.SPI.Ok then
         Claimed := True;
         CS.Assert;
         Bus.Exchange ((1 => Byte (Reg) and not Read_Flag, 2 => Value),
                       RX, Timeout_Ms, T);
         CS.Deassert;                       --  fail clean: CS restored always
         Release;
         Claimed := False;
      end if;
      if T /= Machine.SPI.Ok then
         Status := To_Access (T);
      end if;
   end Write_Reg;

   procedure Read_Regs (Start : Reg_Address; Data : out Byte_Array;
                        Status : in out Access_Status)
   is
      T  : Transaction_Status := Machine.SPI.Ok;
      TX : Byte_Array (1 .. Data'Length + 1) := (others => 0);
      RX : Byte_Array (1 .. Data'Length + 1);
   begin
      Claimed := False;
      Data := (others => 0);
      if Status /= Machine.Regmap.Ok then
         return;                            --  chained
      end if;
      TX (1) := Byte (Start) or Read_Flag;
      Acquire (T);
      if T = Machine.SPI.Ok then
         Claimed := True;
         CS.Assert;
         Bus.Exchange (TX, RX, Timeout_Ms, T);
         CS.Deassert;
         Release;
         Claimed := False;
         if T = Machine.SPI.Ok then         --  RX is only defined here
            for I in 1 .. Data'Length loop
               Data (Data'First + I - 1) := RX (I + 1);
            end loop;
         end if;
      end if;
      if T /= Machine.SPI.Ok then
         Status := To_Access (T);
      end if;
   end Read_Regs;

end Machine.Regmap.Generic_SPI_Binding;
