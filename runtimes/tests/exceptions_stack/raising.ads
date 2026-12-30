with System.Storage_Elements;

package Raising is

   --  In a package of its own, so that the compiler does not adapt the
   --  procedure to its only call

   Lost : exception;

   First, Last : System.Storage_Elements.Integer_Address := 0;
   --  Where the stack was at the first and at the last call

   Sum : Natural := 0;

   procedure Raises (A, B, C, D, E, F, G, H, I, J, K, L : Integer);

end Raising;
