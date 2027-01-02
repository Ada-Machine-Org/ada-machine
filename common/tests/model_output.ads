--  SPDX-License-Identifier: Apache-2.0
--
--  Where the text of the test goes

with HAL;

package Model_Output
  with SPARK_Mode, Abstract_State => (State with External), Initializes => State
is
   procedure Write (Data : HAL.Storage_Array)
   with Global => (In_Out => State), Always_Terminates;
end Model_Output;
