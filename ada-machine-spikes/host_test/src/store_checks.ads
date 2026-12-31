--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Store_Checks -- Machine.Blocking.Record_Store on a simulated memory that
--  loses its power at every byte, ages and wears out; and spike 5's
--  Binding_Store with bindings of its present and its earlier format.
package Store_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end Store_Checks;
