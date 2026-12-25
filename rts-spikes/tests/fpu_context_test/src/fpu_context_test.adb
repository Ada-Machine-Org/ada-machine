--  RTS-PRODUCTION.md A4, "FPU context": the runtime's __gnat_context_switch
--  gives each side of a switch its own fs0 .. fs11 back.
--
--  WHAT IT CATCHES. The upstream file (GNAT 15.1.2, 15.3.1 and 16.1.0) loads
--  the integer registers from the incoming context but fs0 .. fs11 from the
--  OUTGOING one, so a task resumes with the FPU registers of the task it
--  replaced. AdaCore/bb-runtimes 86367b9 fixes it; so does our copy.
--
--  WHAT IT DOES NOT COVER. The scheduler: the contexts are hand-made and the
--  switch is called directly (switch_probe.S), because no tasking image reaches
--  main under QEMU today (PLIC_INIT).
with Interfaces;  use Interfaces;
with Probe;       use Probe;
with Test_Report; use Test_Report;

procedure Fpu_Context_Test is

   --  A distinct value per register and per owner, so that both a foreign
   --  register file and a permuted one are visible.
   procedure Fill (R : out Registers; Tag : Unsigned_64) is
   begin
      for N in R'Range loop
         R (N) := Shift_Left (Tag, 32) or Unsigned_64 (N);
      end loop;
   end Fill;

   function Holds (R : Registers; Tag : Unsigned_64) return Boolean is
     (for all N in R'Range =>
        R (N) = (Shift_Left (Tag, 32) or Unsigned_64 (N)));

   Tag_A       : constant := 16#4000_AAAA#;
   Tag_B       : constant := 16#4000_BBBB#;
   Tag_B_Int   : constant := 16#1234_5678#;
   Tag_Clobber : constant := 16#4000_CCCC#;

begin
   Start ("fpu_context_test");

   Fill (Pattern_A,    Tag_A);
   Fill (Context_B.S,  Tag_B_Int);
   Fill (Context_B.FS, Tag_B);
   Fill (Clobber,      Tag_Clobber);

   Switch_Probe;

   Check (Holds (Seen_B_Int, Tag_B_Int),
          "the incoming context gets its own s0 .. s11 (control)");
   Check (Holds (Context_A.FS, Tag_A),
          "the outgoing context's fs0 .. fs11 are saved");
   Check (Holds (Seen_B, Tag_B),
          "the incoming context gets its own fs0 .. fs11");
   Check (Holds (Seen_A, Tag_A),
          "the first context gets its fs0 .. fs11 back after the other used the FPU");
   Check (not Holds (Seen_B, Tag_A),
          "no FPU register leaks from the outgoing context");

   Finish;
end Fpu_Context_Test;
