--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Binding_Store -- the binding as a record of Machine.Blocking.Record_Store,
--  with the tag of the protocol it is for. If Protocol does not speak that
--  one, the binding is not valid. A firmware with one protocol and one that
--  finds out store alike, so either can go on with the other's binding.
--
--  Firmware of before the record store kept one copy at address 0. As long as
--  there is no record in the present format, that one is read. It is never
--  written, so the earlier firmware can still use it.
--
--  Both procedures wait for the memory. Save takes up to 0.2 s and calls
--  While_Saving after every byte.
with FrSky.Generic_Protocol;
with Machine.NVM.Generic_Byte_Memory;
generic
   with package Protocol is new FrSky.Generic_Protocol (<>);
   with package Memory is new Machine.NVM.Generic_Byte_Memory (<>);
   with procedure While_Saving;
package Binding_Store
  with SPARK_Mode
is
   procedure Load (B : out Protocol.Full_Binding; Valid : out Boolean);

   --  Stored is False if the memory is worn out.
   procedure Save (B : Protocol.Full_Binding; Stored : out Boolean);
end Binding_Store;
