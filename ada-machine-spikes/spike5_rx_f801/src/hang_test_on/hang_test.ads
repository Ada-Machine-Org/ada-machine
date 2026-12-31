--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Hang_Test -- the other image: NOT FOR USE IN A MODEL. The main loop stops
--  for ever 10 seconds after the first values, to show on the board that the
--  watchdog ends this. After the restart it does the same again.
--
--  Only -XRX_HANG_TEST=on builds it, into a directory and under a name of its
--  own; no setting in alire.toml does.
package Hang_Test
  with SPARK_Mode
is
   After_Ms : constant := 10_000;
   procedure Values_Arrived;
end Hang_Test;
