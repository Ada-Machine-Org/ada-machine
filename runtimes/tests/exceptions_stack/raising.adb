package body Raising is

   use System.Storage_Elements;

   procedure Raises (A, B, C, D, E, F, G, H, I, J, K, L : Integer) is
      Mark : Integer with Volatile;
   begin
      Mark := A + B + C + D + E + F + G + H + I + J + K + L;
      Sum  := Sum + Mark;
      Last := To_Integer (Mark'Address);
      if First = 0 then
         First := Last;
      end if;
      raise Lost;
   end Raises;

end Raising;
