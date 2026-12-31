--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Binding_Store -- the binding, kept in the EEPROM with a checksum and the
--  tag of the protocol it is for. If Protocol does not speak that one, the
--  binding is not valid. A firmware with one protocol and one that finds out
--  store alike, so either can go on with the other's binding.
--  Both procedures wait for the EEPROM; Save takes up to 0.2 s, and calls
--  While_Saving after every byte.
with FrSky.Generic_Protocol;
generic
   with package Protocol is new FrSky.Generic_Protocol (<>);
   with procedure While_Saving;
package Binding_Store
  with SPARK_Mode
is
   procedure Load (B : out Protocol.Full_Binding; Valid : out Boolean);
   procedure Save (B : Protocol.Full_Binding);
end Binding_Store;
