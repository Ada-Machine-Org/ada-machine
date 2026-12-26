--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Ticking_Clock -- a clock that advances one tick (1 ms) on every read,
--  so a bus-claim Acquire spinning on a held bus reaches its timeout.
--  Modelled for SPARK as external state that changes on its own
--  (Async_Writers), which is what a free-running hardware timer is.
package Ticking_Clock
  with SPARK_Mode,
       Abstract_State => (State with External => Async_Writers),
       Initializes    => null    --  external: changes on its own
is
   type Ticks is mod 2 ** 32;
   Ticks_Per_Second : constant := 1_000;

   function Now return Ticks
     with Volatile_Function, Global => (Input => State);
end Ticking_Clock;
