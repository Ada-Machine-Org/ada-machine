--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
--  (a GNAT runtime unit, modelled on the full GNAT runtime body)
--  Ada.Real_Time.Delays (body) for espidf_gnat_runtime, which ships
--  Ada.Real_Time but not this unit (see ../runtime-esp32c3.json). The spec is
--  AdaCore's (bb-runtimes, identical to the full GNAT runtime's); the
--  compiler calls Delay_Until for `delay until <Ada.Real_Time.Time>`.
--
--  The body follows the structure of the full-runtime implementation, the
--  one that fits this runtime: its System.Task_Primitives.Operations
--  (s-taprop__freertos.adb) offers Timed_Delay with the Absolute_RT mode,
--  not the Ravenscar-profile Delay_Until the bb-runtimes body would call.

with Ada.Exceptions;

with System.Soft_Links;
with System.Task_Primitives.Operations;
with System.Tasking;

package body Ada.Real_Time.Delays is

   package SSL  renames System.Soft_Links;
   package STPO renames System.Task_Primitives.Operations;

   Absolute_RT : constant := 2;
   --  System.OS_Primitives.Absolute_RT: the value the compiler and the
   --  tasking runtime agree on for a delay against the Real_Time clock.

   -----------------
   -- Delay_Until --
   -----------------

   procedure Delay_Until (T : Time) is
      Self_Id : constant System.Tasking.Task_Id := STPO.Self;

   begin
      --  With pragma Detect_Blocking active, Program_Error must be raised if
      --  this potentially blocking operation is called from a protected
      --  action.

      if System.Tasking.Detect_Blocking
        and then Self_Id.Common.Protected_Action_Nesting > 0
      then
         Ada.Exceptions.Raise_Exception
           (Program_Error'Identity, "potentially blocking operation");

      else
         SSL.Abort_Defer.all;
         STPO.Timed_Delay (Self_Id, To_Duration (T), Absolute_RT);
         SSL.Abort_Undefer.all;
      end if;
   end Delay_Until;

   -----------------
   -- To_Duration --
   -----------------

   function To_Duration (T : Time) return Duration is
   begin
      return To_Duration (Time_Span (T));
   end To_Duration;

end Ada.Real_Time.Delays;
