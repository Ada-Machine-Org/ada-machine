with Ada.Real_Time.Timing_Events;
with System;

package Raisers is

   Event : Ada.Real_Time.Timing_Events.Timing_Event;

   Zero : Integer := 0 with Volatile;

   protected Object with Interrupt_Priority => System.Interrupt_Priority'Last is

      procedure Handles
        (Event : in out Ada.Real_Time.Timing_Events.Timing_Event);

      procedure Propagates
        (Event : in out Ada.Real_Time.Timing_Events.Timing_Event);

      function Handled return Boolean;
      function Entered return Boolean;
      function Went_On return Boolean;

   private
      Was_Handled : Boolean := False;
      Was_Entered : Boolean := False;
      Has_Gone_On : Boolean := False;
   end Object;

end Raisers;
