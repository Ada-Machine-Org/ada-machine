--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ATmega328P.Critical_Section;
with ATmega328P_PAC.Timer1; use ATmega328P_PAC.Timer1;

package body ATmega328P.Timer1
  with SPARK_Mode,
       Refined_State => (State => (Overflows, Next))
is
   use Interfaces;

   Overflows : Unsigned_16 := 0
     with Volatile, Async_Readers, Async_Writers;
   Next      : Unsigned_16 := 0                    --  OCR1A's value
     with Volatile, Async_Readers, Async_Writers;

   procedure Set_Compare (To : Unsigned_16) is
   begin
      Next := To;
      OCR1AH := Unsigned_8 (Shift_Right (To, 8));  --  high byte first
      OCR1AL := Unsigned_8 (To and 16#FF#);
   end Set_Compare;

   function Counter return Unsigned_16
     with Volatile_Function, Global => (Input => (TCNT1L, TCNT1H))
   is
      Low  : constant Unsigned_8 := TCNT1L;        --  low byte first
      High : constant Unsigned_8 := TCNT1H;
   begin
      return Unsigned_16 (High) * 256 + Unsigned_16 (Low);
   end Counter;

   procedure Enable is
   begin
      TCCR1A := 0;                                 --  normal mode
      TIMSK1 := 0;
      TCCR1B := 0;
      TCNT1H := 0;
      TCNT1L := 0;
      Overflows := 0;
      Next := 0;
      TIFR1 := TIFR1_TOV1 or TIFR1_OCF1A;
      TIMSK1 := TIMSK1_TOIE1;
      TCCR1B := TCCR1B_CS1_DIV_8;
   end Enable;

   --  The three belong to one moment, so no interrupt may come in between.
   --  Outside SPARK because of that alone: a function cannot say that it
   --  holds off interrupts and lets them in again. Keep it this small.
   procedure Snapshot (Count, High : out Unsigned_16; Flags : out Unsigned_8)
     with Inline_Always, Always_Terminates,
          Global => (Input => (Overflows, TCNT1L, TCNT1H, TIFR1));

   procedure Snapshot (Count, High : out Unsigned_16; Flags : out Unsigned_8)
     with SPARK_Mode => Off
   is
      Mask : constant Critical_Section.Mask_State := Critical_Section.Enter;
   begin
      Count := Counter;
      High  := Overflows;
      Flags := TIFR1;
      Critical_Section.Leave (Mask);
   end Snapshot;

   function Now return Ticks is
      Count, High : Unsigned_16;
      Flags       : Unsigned_8;
   begin
      Snapshot (Count, High, Flags);
      --  An overflow whose handler had to wait. If it came after the counter
      --  was read, that reading is a large number, and does not include it.
      if (Flags and TIFR1_TOV1) /= 0 and then Count < 16#8000# then
         High := High + 1;
      end if;
      return Ticks (High) * 2 ** 16 + Ticks (Count);
   end Now;

   procedure On_Overflow is
      Before : constant Unsigned_16 := Overflows;
   begin
      Overflows := Before + 1;
   end On_Overflow;

   procedure Start_Compare (After : Unsigned_16) is
      Mask  : constant Critical_Section.Mask_State := Critical_Section.Enter;
      Start : constant Unsigned_16 := Counter;
   begin
      Set_Compare (Start + After);
      TIFR1 := TIFR1_OCF1A;
      TIMSK1 := TIMSK1_TOIE1 or TIMSK1_OCIE1A;
      Critical_Section.Leave (Mask);
   end Start_Compare;

   procedure Advance_Compare (By : Unsigned_16) is
      Last : constant Unsigned_16 := Next;
   begin
      Set_Compare (Last + By);
   end Advance_Compare;

end ATmega328P.Timer1;
