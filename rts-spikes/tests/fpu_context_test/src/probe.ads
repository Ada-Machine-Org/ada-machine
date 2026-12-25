--  The data switch_probe.S works on. Library-level, because it is shared with
--  assembly by link name.
with Interfaces; use Interfaces;

package Probe is

   --  s0 .. s11 or fs0 .. fs11. Raw bits, compared as integers: a comparison
   --  of floating-point values could not tell a NaN pattern from a wrong one.
   type Registers is array (0 .. 11) of Unsigned_64
     with Convention => C, Volatile_Components;

   --  What context_switch.S saves and loads, in its order.
   type Context is record
      RA, SP : Unsigned_64;
      S      : Registers;
      FS     : Registers;
   end record with Convention => C;

   Context_A : Context
     with Export, Convention => C, External_Name => "probe_context_a";
   Context_B : Context
     with Export, Convention => C, External_Name => "probe_context_b";

   --  Loaded into fs0 .. fs11 by A before the first switch, and by B before
   --  the switch back.
   Pattern_A : Registers
     with Export, Convention => C, External_Name => "probe_pattern_a";
   Clobber   : Registers
     with Export, Convention => C, External_Name => "probe_clobber";

   --  What each side found after it was switched to.
   Seen_A     : Registers
     with Export, Convention => C, External_Name => "probe_seen_a";
   Seen_B     : Registers
     with Export, Convention => C, External_Name => "probe_seen_b";
   Seen_B_Int : Registers
     with Export, Convention => C, External_Name => "probe_seen_b_int";

   procedure Switch_Probe
     with Import, Convention => C, External_Name => "switch_probe";

end Probe;
