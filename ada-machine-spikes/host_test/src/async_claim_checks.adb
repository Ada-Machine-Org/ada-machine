--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO;     use Ada.Text_IO;
with Machine.SPI;     use Machine.SPI;
with Mock_Async_Port; use Mock_Async_Port;
with Mock_Critical;
with Async_Bus;

package body Async_Claim_Checks
  with SPARK_Mode => Off     --  prints; the arbiter is proved via Async_Bus
is
   package Arb renames Async_Bus.Arbiter;

   procedure Run (All_Ok : out Boolean) is
      Ok_So_Far : Boolean := True;

      procedure Check (Name : String; Got, Want : String; Ok : Boolean) is
      begin
         Put_Line ((if Ok then "PASS  " else "FAIL  ") & "Async claim: " & Name
                   & ": got " & Got & ", want " & Want);
         Ok_So_Far := Ok_So_Far and then Ok;
      end Check;

      procedure Check_Bool (Name : String; Got, Want : Boolean) is
      begin
         Check (Name, Got'Image, Want'Image, Got = Want);
      end Check_Bool;

      procedure Check_Nat (Name : String; Got, Want : Natural) is
      begin
         Check (Name, Got'Image, Want'Image, Got = Want);
      end Check_Nat;

      procedure Check_Status (Name : String; Got, Want : Transaction_Status) is
      begin
         Check (Name, Got'Image, Want'Image, Got = Want);
      end Check_Status;

      function Log return String is
         Result : String (1 .. 64) := (others => ' ');
         Len    : Natural := 0;
         N      : constant Natural := Grants;
      begin
         for I in 1 .. N loop
            declare
               Name : constant String := Grant (I)'Image;
            begin
               if Len > 0 then
                  Len := Len + 1;
                  Result (Len) := ',';
               end if;
               Result (Len + 1 .. Len + Name'Length) := Name;
               Len := Len + Name'Length;
            end;
         end loop;
         return Result (1 .. Len);
      end Log;

      T : Transaction_Status;
      G, W : Boolean;
   begin
      Reset;
      Set_Idle (True);

      --  1. A free bus is granted at once, without a callback.
      T := Ok;
      Async_Bus.Sensor.Request (G, T);
      Check_Bool ("free bus: Request granted at once", G, True);
      Check_Nat ("free bus: no On_Grant for an immediate grant", Grants, 0);

      --  2. Contention queues, one slot per device.
      T := Ok;
      Async_Bus.Display.Request (G, T);
      Check_Bool ("held: Display queued, not granted", G, False);
      Check_Bool ("held: Display pending", Arb.Is_Pending (Display), True);
      T := Ok;
      Async_Bus.Radio.Request (G, T);
      Check_Bool ("held: Radio queued", Arb.Is_Pending (Radio), True);
      T := Ok;
      Async_Bus.Radio.Request (G, T);
      Check_Status ("held: a second Request by Radio is refused (rule 2)",
                    T, Busy);
      T := Ok;
      Async_Bus.Sensor.Request (G, T);
      Check_Status ("held: the holder's own Request is refused (rule 2)",
                    T, Busy);

      --  3. Release grants the next waiter round-robin, switching the
      --  interface while idle.
      Async_Bus.Sensor.Release;
      Check ("release: next waiter after Sensor granted", Log, "DISPLAY",
             Log = "DISPLAY");
      Check ("release: switched to Display's interface",
             Active_Format'Image, "TI_SSP", Active_Format = TI_SSP);
      T := Ok;
      Async_Bus.Sensor.Try_Acquire (T);
      Check_Status ("release: Try_Acquire while Display holds", T, Busy);

      --  4. A grant that needs a switch while the shifter is busy is
      --  deferred, and nobody jumps the queue meanwhile.
      Set_Idle (False);
      Async_Bus.Display.Release;
      Check_Nat ("not idle: grant to Radio deferred", Grants, 1);
      Check_Bool ("not idle: bus stays free", Arb.Is_Claimed, False);
      Check_Bool ("not idle: Radio still pending", Arb.Is_Pending (Radio), True);
      T := Ok;
      Async_Bus.Sensor.Try_Acquire (T);
      Check_Status ("not idle: Try_Acquire cannot jump the queue", T, Busy);
      T := Ok;
      Async_Bus.Display.Try_Acquire (T);     --  needs no switch, yet waits
      Check_Status ("not idle: not even on the active interface", T, Busy);
      T := Ok;
      Async_Bus.Display.Request (G, T);
      Check_Bool ("not idle: a Request queues behind Radio", G, False);
      Async_Bus.Display.Cancel (W);
      Arb.Service;
      Check_Nat ("not idle: Service while still busy grants nothing",
                 Grants, 1);
      Set_Idle (True);
      Arb.Service;
      Check ("idle: Service delivers the deferred grant", Log,
             "DISPLAY,RADIO", Log = "DISPLAY,RADIO");
      Check ("idle: switched back to Motorola", Active_Format'Image,
             "MOTOROLA", Active_Format = Motorola);

      --  5. Round-robin, not FIFO: after Radio, Sensor comes before
      --  Display, whatever order they asked in.
      T := Ok;
      Async_Bus.Display.Request (G, T);
      T := Ok;
      Async_Bus.Sensor.Request (G, T);
      Async_Bus.Radio.Release;
      Async_Bus.Sensor.Release;
      Async_Bus.Display.Release;
      Check ("round-robin: grant order", Log,
             "DISPLAY,RADIO,SENSOR,DISPLAY",
             Log = "DISPLAY,RADIO,SENSOR,DISPLAY");
      Check_Bool ("round-robin: bus free at the end", Arb.Is_Claimed, False);

      --  6. Cancel before and after the grant.
      Reset;
      T := Ok;
      Async_Bus.Sensor.Request (G, T);
      T := Ok;
      Async_Bus.Radio.Request (G, T);
      Async_Bus.Radio.Cancel (W);
      Check_Bool ("cancel pending: not granted", W, False);
      Check_Bool ("cancel pending: slot freed", Arb.Is_Pending (Radio), False);
      Async_Bus.Sensor.Release;
      Check_Nat ("cancel pending: no grant comes afterwards", Grants, 0);
      T := Ok;
      Async_Bus.Sensor.Request (G, T);
      T := Ok;
      Async_Bus.Radio.Request (G, T);
      Async_Bus.Sensor.Release;                 --  grants Radio
      Async_Bus.Radio.Cancel (W);
      Check_Bool ("cancel granted: reports the grant", W, True);
      Check_Bool ("cancel granted: bus released", Arb.Is_Claimed, False);

      --  7. A Release by a device that does not hold the bus does nothing.
      T := Ok;
      Async_Bus.Sensor.Request (G, T);
      Async_Bus.Display.Release;
      Check_Bool ("foreign release: Sensor still holds", Arb.Is_Claimed, True);
      Async_Bus.Sensor.Release;

      --  8. A pending error skips the request (§7.1 rule 1).
      T := Mode_Fault;
      Async_Bus.Sensor.Request (G, T);
      Check_Status ("chained: status kept", T, Mode_Fault);
      Check_Bool ("chained: nothing claimed", Arb.Is_Claimed, False);
      Check_Bool ("chained: nothing queued", Arb.Is_Pending (Sensor), False);

      --  Clean end.
      Check_Nat ("no port violation seen", Violations, 0);
      Check_Nat ("critical sections balanced", Natural'Max (0, Mock_Critical.Depth),
                 0);
      Check_Bool ("critical depth never negative", Mock_Critical.Depth >= 0, True);

      All_Ok := Ok_So_Far;
   end Run;
end Async_Claim_Checks;
