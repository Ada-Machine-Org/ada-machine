--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  What Machine.Blocking.Record_Store decides without knowing the record:
--  which of its two places is the newer one, and the checksum. No state, no
--  generic parameters, so all stores of a program share it.
package Machine.Blocking.Record_Rules
  with Pure, SPARK_Mode
is
   type Place is (A, B);
   function Other (P : Place) return Place is (if P = A then B else A);

   --  Saves are numbered 1, 2, 3, 1, 2, ... No_Turn: nothing usable is there.
   type Turn_Or_None is range 0 .. 3 with Size => 8;
   No_Turn : constant Turn_Or_None := 0;
   subtype Turn is Turn_Or_None range 1 .. 3;

   function Next (T : Turn_Or_None) return Turn is
     (if T = Turn'Last then Turn'First else T + 1);

   --  Of two successive turns the second is the newer one. If there is one
   --  record only, that is it.
   type Turns is array (Place) of Turn_Or_None;
   function Newest (T : Turns) return Place is
     (if T (A) /= No_Turn and then (T (B) = No_Turn or else T (A) = Next (T (B)))
      then A else B);

   --  Why a loss of power cannot take the last record: Save writes to the
   --  place that is not the newest. While it is busy there, that place has no
   --  turn, and the newest stays the newest. When it is done, that place is.
   --  T: before; Busy, Done: during and after such a Save.
   procedure Lemma_Never_None (T, Busy, Done : Turns)
     with Ghost,
          Pre  => Busy (Newest (T)) = T (Newest (T))
                  and then Busy (Other (Newest (T))) = No_Turn
                  and then Done (Newest (T)) = T (Newest (T))
                  and then Done (Other (Newest (T))) = Next (T (Newest (T))),
          Post => (if T (A) /= No_Turn or else T (B) /= No_Turn
                   then T (Newest (T)) /= No_Turn
                     and then Newest (Busy) = Newest (T))
                  and then Newest (Done) = Other (Newest (T));

   --  CRC with the polynomial 16#1021#, highest bit first. It finds every
   --  error that is confined to 16 successive bits, thus every single damaged
   --  byte; of all others it misses one in 65_536.
   type Checksum is mod 2 ** 16;
   Start : constant Checksum := 16#FFFF#;
   function Update (C : Checksum; Data : Byte) return Checksum;
end Machine.Blocking.Record_Rules;
