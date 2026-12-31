--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Failsafe_Store -- the transmitter's settings for the failsafe as a record
--  of Machine.Blocking.Record_Store, behind the one of the binding.
--
--  The record says whose settings these are. It counts only for a binding
--  with the same transmitter, receiver number and variant, so another
--  transmitter's are never used, whatever wrote the binding.
--
--  Settings arrive in flight, when nothing may wait for the memory. Keep only
--  notes them. Step writes them, one byte each time.
with FrSky.Failsafe;
with FrSky.Generic_Protocol;
with Machine.NVM.Generic_Byte_Memory;
generic
   with package Protocol is new FrSky.Generic_Protocol (<>);
   with package Memory is new Machine.NVM.Generic_Byte_Memory (<>);
   with procedure While_Saving;
package Failsafe_Store
  with SPARK_Mode,
       Abstract_State => Pending,
       Initializes    => Pending
is
   --  Settings that change all the time, say because the user is trying them
   --  out, must not wear out the memory: after each save, so many calls of
   --  Step go by before the next one begins. That is a minute or two with one
   --  call for every packet, or every second one. The memory is good for
   --  100_000 saves, thus for 70 days of that without a break.
   Pause : constant := 6_600;

   --  All off if there are none for B. Waits for the memory.
   procedure Load (B : Protocol.Full_Binding;
                   S : out FrSky.Failsafe.Setting_Banks);

   --  For a new binding: forget them. Waits for the memory, up to 0.15 s, and
   --  calls While_Saving after every byte.
   procedure Clear;

   procedure Keep (B : Protocol.Full_Binding;
                   S : FrSky.Failsafe.Setting_Banks)
     with Global => (In_Out => Pending);

   --  Call it now and then when there is time: some 20 us, once for each save
   --  about 1 ms.
   procedure Step;
end Failsafe_Store;
