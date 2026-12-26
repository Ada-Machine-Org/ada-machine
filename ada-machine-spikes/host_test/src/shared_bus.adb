--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Shared_Bus
  with SPARK_Mode
is
   use Mock_I2C_Bus;

   procedure Sensor_Acquire (Status : in out Machine.I2C.Transaction_Status)
   is
   begin
      Sensor_Claim.Acquire (Status);
      if Status = Machine.I2C.Ok then
         Note (Claim, BME280_Address);
      end if;
   end Sensor_Acquire;

   procedure Sensor_Release is
   begin
      Note (Unclaim, BME280_Address);
      Sensor_Claim.Release;
   end Sensor_Release;

   procedure Scratch_Acquire (Status : in out Machine.I2C.Transaction_Status)
   is
   begin
      Scratch_Claim.Acquire (Status);
      if Status = Machine.I2C.Ok then
         Note (Claim, Scratch_Address);
      end if;
   end Scratch_Acquire;

   procedure Scratch_Try_Acquire
     (Status : in out Machine.I2C.Transaction_Status)
   is
   begin
      Scratch_Claim.Try_Acquire (Status);
      if Status = Machine.I2C.Ok then
         Note (Claim, Scratch_Address);
      end if;
   end Scratch_Try_Acquire;

   procedure Scratch_Release is
   begin
      Note (Unclaim, Scratch_Address);
      Scratch_Claim.Release;
   end Scratch_Release;
end Shared_Bus;
