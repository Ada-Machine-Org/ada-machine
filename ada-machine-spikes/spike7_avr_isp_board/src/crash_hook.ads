--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  For Crash_Report: the ATmega328P must not stay in RESET, with lines that
--  nobody controls, because this program has crashed.
with ISP_Board;
package Crash_Hook is
   procedure Make_Safe renames ISP_Board.Release_Lines;
end Crash_Hook;
