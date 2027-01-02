--  SPDX-License-Identifier: Apache-2.0
--
--  The same as size_hal.adb, as one would write it by hand with the addresses
--  and bits of the data sheet: no packages with registers, no drivers. The
--  bytes on the I2C and the limit for waiting are the same.

with Interfaces;              use Interfaces;
with System.Storage_Elements; use System.Storage_Elements;

procedure Size_Plain is
   UCSR0A : Unsigned_8 with Volatile, Import, Address => To_Address (16#C0#);
   UCSR0B : Unsigned_8 with Volatile, Import, Address => To_Address (16#C1#);
   UCSR0C : Unsigned_8 with Volatile, Import, Address => To_Address (16#C2#);
   UBRR0  : Unsigned_16 with Volatile, Import, Address => To_Address (16#C4#);
   UDR0   : Unsigned_8 with Volatile, Import, Address => To_Address (16#C6#);
   TWBR   : Unsigned_8 with Volatile, Import, Address => To_Address (16#B8#);
   TWSR   : Unsigned_8 with Volatile, Import, Address => To_Address (16#B9#);
   TWDR   : Unsigned_8 with Volatile, Import, Address => To_Address (16#BB#);
   TWCR   : Unsigned_8 with Volatile, Import, Address => To_Address (16#BC#);

   TWINT : constant := 2#1000_0000#;
   TWSTA : constant := 2#0010_0000#;
   TWSTO : constant := 2#0001_0000#;
   TWEN  : constant := 2#0000_0100#;

   procedure Send (Item : Character) is
   begin
      while (UCSR0A and 2#0010_0000#) = 0 loop
         null;
      end loop;
      UCSR0A := 2#0100_0000#;
      UDR0 := Character'Pos (Item);
   end Send;

   function Command (Bits : Unsigned_8; State : Unsigned_8) return Boolean;
   --  Whether the TWI ends it with this state

   function Command (Bits : Unsigned_8; State : Unsigned_8) return Boolean is
   begin
      TWCR := TWINT or TWEN or Bits;
      for Poll in Unsigned_16 range 1 .. 65_535 loop
         if (TWCR and TWINT) /= 0 then
            return (TWSR and 16#F8#) = State;
         end if;
      end loop;
      TWCR := 0;
      return False;
   end Command;

   function Send_I2C (Item : Unsigned_8; State : Unsigned_8) return Boolean is
   begin
      TWDR := Item;
      return Command (0, State);
   end Send_I2C;

   Good : Boolean;
begin
   UBRR0 := 25;
   UCSR0C := 2#0000_0110#;
   UCSR0B := 2#0001_1000#;
   TWBR := 12;
   TWCR := TWEN;

   Good :=
     Command (TWSTA, 16#08#)
     and then Send_I2C (2 * 16#76#, 16#18#)
     and then Send_I2C (16#D0#, 16#28#)
     and then Command (TWSTA, 16#10#)
     and then Send_I2C (2 * 16#76# + 1, 16#40#)
     and then Command (0, 16#58#)
     and then TWDR = 16#60#;
   TWCR := TWINT or TWEN or TWSTO;
   if Good then
      Send ('O');
      Send ('K');
   end if;
   while (UCSR0A and 2#0100_0000#) = 0 loop
      null;
   end loop;
end Size_Plain;
