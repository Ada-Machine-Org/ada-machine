--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Binding_Store -- the binding, kept in the EEPROM with a checksum.
--  Both procedures wait for the EEPROM; Save takes up to 0.2 s.
with FrSky_D8;
package Binding_Store
  with SPARK_Mode
is
   procedure Load (B : out FrSky_D8.Binding; Valid : out Boolean);
   procedure Save (B : FrSky_D8.Binding);
end Binding_Store;
