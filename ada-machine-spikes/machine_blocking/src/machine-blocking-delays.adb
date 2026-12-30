--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Machine.Blocking.Delays
  with SPARK_Mode
is

   use type Clock.Ticks;

   TPS : constant Long_Long_Integer :=
     Long_Long_Integer (Clock.Ticks_Per_Second);

   --  Ticks for Amount units of 1/Unit_Per_Second s, rounded up -- plus
   --  one tick per whole second: a HAL may round a fractional tick rate
   --  down (ATmega328P.Clock: 976.5625 -> 976), which loses less than one
   --  tick per second, and computing with the rounded rate alone made long
   --  waits too short (Delay_Ms (3_000) took 2,998.4 ms).
   function Ticks_For (Amount, Unit_Per_Second : Long_Long_Integer)
     return Long_Long_Integer
   is ((Amount * TPS + Unit_Per_Second - 1) / Unit_Per_Second
       + Amount / Unit_Per_Second)
     with Pre => Amount in 0 .. Long_Long_Integer (Microseconds'Last)
                 and then Unit_Per_Second in 1_000 | 1_000_000;

   --  Longest single wait, far below half of any Ticks modulus (>= 2**32),
   --  so Now - Start never wraps past it.
   Max_Chunk : constant := 2 ** 30;

   --  Wait until more than Need ticks have passed. Start is read somewhere
   --  inside a tick, so that first tick is only partly over: Need whole
   --  ticks are certain only once the difference exceeds Need (">=" let
   --  Delay_Ms (1) on the ATmega328P's 1.024 ms tick return after 0.17 ms).
   procedure Wait_Ticks (Need : Long_Long_Integer)
     with Pre => Need in 1 .. Max_Chunk
   is
      Start : constant Clock.Ticks := Clock.Now;
      Count : constant Clock.Ticks := Clock.Ticks (Need);
      Now   : Clock.Ticks;
   begin
      loop
         --  Clock.Now read alone into a local first: it is itself a
         --  volatile function (successive calls needn't agree), and
         --  SPARK's interfering-context rule (RM 7.1.3(9)) applies to
         --  its result exactly as it does to a volatile object.
         Now := Clock.Now;
         exit when Now - Start > Count;
      end loop;
   end Wait_Ticks;

   procedure Wait_Total (Total : Long_Long_Integer) is
      Left  : Long_Long_Integer := Total;
      Chunk : Long_Long_Integer;
   begin
      while Left > 0 loop
         Chunk := Long_Long_Integer'Min (Left, Max_Chunk);
         Wait_Ticks (Chunk);
         Left := Left - Chunk;
      end loop;
   end Wait_Total;

   --  Ticks are worked out for the whole time, rounded up, so the extra
   --  tick of Wait_Ticks is added once per call rather than once per
   --  millisecond (which would double Delay_Ms on the ATmega328P).
   procedure Delay_Us (Us : Microseconds) is
   begin
      Wait_Total (Ticks_For (Long_Long_Integer (Us), 1_000_000));
   end Delay_Us;

   procedure Delay_Ms (Ms : Milliseconds) is
   begin
      Wait_Total (Ticks_For (Long_Long_Integer (Ms), 1_000));
   end Delay_Ms;

end Machine.Blocking.Delays;
