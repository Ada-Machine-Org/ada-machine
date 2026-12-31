--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  The loader proper, on this board.
pragma SPARK_Mode;
with Boot.Loader;
with Boot_Board; use Boot_Board;
package Uploads is new Boot.Loader
  (Listen, Send, Read, Erase, Program, Erase_Mark, Write_Mark);
pragma Preelaborate (Uploads);
