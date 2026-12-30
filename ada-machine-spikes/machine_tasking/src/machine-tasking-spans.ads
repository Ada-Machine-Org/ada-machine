--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Machine's durations as Ada.Real_Time spans. Not through
--  Ada.Real_Time.Milliseconds/Microseconds: those take an Integer, which
--  the standard lets be 16 bits wide (ARCHITECTURE §6.6). Duration has
--  nanosecond steps and holds both types' whole range, so the conversion
--  is exact.
with Ada.Real_Time;
package Machine.Tasking.Spans
  with SPARK_Mode
is
   function Span_Of_Ms (Ms : Milliseconds) return Ada.Real_Time.Time_Span is
     (Ada.Real_Time.To_Time_Span (Duration (Ms) / 1_000));

   function Span_Of_Us (Us : Microseconds) return Ada.Real_Time.Time_Span is
     (Ada.Real_Time.To_Time_Span (Duration (Us) / 1_000 / 1_000));
end Machine.Tasking.Spans;
