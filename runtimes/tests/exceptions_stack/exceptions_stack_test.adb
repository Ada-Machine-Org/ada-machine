--  Exceptions handled in a loop, next to an object of dynamic size. The call
--  that raises has arguments on the stack. The compiler makes room for them
--  before the call, and the handler has to give it back.

with Checks;  use Checks;
with Raising; use Raising;
with System.Storage_Elements;

procedure Exceptions_Stack_Test is

   use type System.Storage_Elements.Integer_Address;

   Size  : Natural := 20 with Volatile;
   Count : Natural := 0;

   procedure Loops (N : Natural) with No_Inline;

   procedure Loops (N : Natural) is
      Text : String (1 .. N) := (others => 'x');
      pragma Volatile (Text);
   begin
      for Round in 1 .. 50 loop
         begin
            Raises (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, Round);
         exception
            when Lost =>
               Count := Count + 1;
         end;
      end loop;
      Check ((for all C of Text => C = 'x'), "the object keeps its value");
   end Loops;

begin
   Loops (Size);
   Check (Count = 50, "every exception is handled");
   Check (Sum = 50 * 66 + 1275, "the arguments");
   Check (First = Last, "the stack is as large as before");
   Finish;
end Exceptions_Stack_Test;
