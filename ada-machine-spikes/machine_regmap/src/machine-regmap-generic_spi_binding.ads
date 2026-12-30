--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Register map over an SPI device, BME280-style convention: bit 7 of
--  the register address is 1 for read, 0 for write.
with Machine.SPI, Machine.Blocking.Generic_SPI_Master,
     Machine.SPI.Generic_Chip_Select, Machine.Regmap.Generic_Device;
generic
   with package Bus is new Machine.Blocking.Generic_SPI_Master (<>);
                                    --  blocking full-duplex exchanges
   with package CS  is new Machine.SPI.Generic_Chip_Select (<>);
                                    --  chip select, polarity set by the wiring
   Timeout_Ms : Milliseconds := 100;     --  per register access
   with procedure Acquire
     (Status : in out Machine.SPI.Transaction_Status) is null;
   with procedure Release is null;
                                    --  bus claim (README §8.5, §14.1): wire a
                                    --  Machine.Blocking.Bus_Claim device view
                                    --  when the bus is shared; default: the
                                    --  bus belongs to this device alone, and
                                    --  the null calls fold away
package Machine.Regmap.Generic_SPI_Binding
  with SPARK_Mode
is
   --  Ghost model of the claim (§8.5 rule 4), the binding-side twin of
   --  Machine.Async.SPI's In_Critical: True between a successful Acquire
   --  and its Release. Each access resets it on entry instead of
   --  requiring it (no Pre that would leak to callers), and "not Claimed"
   --  on exit is the proof that every path releases the bus -- the error
   --  paths included (§7.1 rule 8). Acquire is called only from the top
   --  of an access, never while Claimed, so the claim is non-recursive
   --  by construction (rule 2).
   Claimed : Boolean := False with Ghost;

   procedure Write_Reg (Reg : Reg_Address; Value : Byte;
                        Status : in out Access_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old)  --  §7.1 rule 1
                  and then not Claimed;            --  §8.5 rule 4

   procedure Read_Regs (Start : Reg_Address; Data : out Byte_Array;
                        Status : in out Access_Status)
     with Post => (if Status'Old /= Ok
                   then Status = Status'Old
                        and then (for all I in Data'Range => Data (I) = 0))
                  and then not Claimed;

   package As_Device is new Machine.Regmap.Generic_Device
     (Write_Reg => Write_Reg, Read_Regs => Read_Regs);
end Machine.Regmap.Generic_SPI_Binding;
