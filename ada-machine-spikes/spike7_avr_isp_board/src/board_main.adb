--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  The program is Main of spike7_avr_isp. This one only adds the crash report,
--  which needs the runtime of the board.
with Crash_Report; pragma Unreferenced (Crash_Report);
with Main;

procedure Board_Main is
begin
   Main;
end Board_Main;
