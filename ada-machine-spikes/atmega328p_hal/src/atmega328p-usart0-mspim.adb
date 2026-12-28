--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ATmega328P_PAC.USART0; use ATmega328P_PAC.USART0;
with ATmega328P_PAC.Port_D; use ATmega328P_PAC.Port_D;
with Interfaces; use Interfaces;

package body ATmega328P.USART0.MSPIM
  with SPARK_Mode
is
   --  Volatile reads alone into locals (SPARK RM 7.1.3(9)), as elsewhere.

   function Is_Active return Boolean is
      B : constant Unsigned_8 := UCSR0B;
      C : constant Unsigned_8 := UCSR0C;
   begin
      return (C and UCSR0C_UMSEL) = UCSR0C_UMSEL
        and then (B and (UCSR0B_TXEN0 or UCSR0B_RXEN0)) /= 0;
   end Is_Active;

   --  Clock = F_CPU / (2 * (UBRR0 + 1)). The smallest UBRR0 whose clock
   --  does not exceed Clock_Hz, capped at the 12-bit maximum.
   function Divisor (Clock_Hz : Unsigned_32) return Unsigned_16 is
      Two_F : constant Unsigned_32 := 2 * Clock_Hz;
      Div   : constant Unsigned_32 :=
        (ATmega328P_HAL_Config.F_CPU + Two_F - 1) / Two_F;   --  >= 1
   begin
      return Unsigned_16 (Unsigned_32'Min (Div - 1, 4095));
   end Divisor;

   --  Order is the datasheet's MSPIM initialization example (7810D
   --  §20.5.1): UBRR0 zero when the transmitter is enabled, "to ensure
   --  immediate initialization of the XCKn output"; XCK0 made an output
   --  (master, §20.3, preferably before enabling); mode and SPI settings
   --  in one UCSR0C write; RX/TX enable; only then the real UBRR0.
   procedure Enable (Cfg : Config := (others => <>)) is
      Ubrr : constant Unsigned_16 := Divisor (Cfg.Clock_Hz);
      Ddrd_Now : constant Unsigned_8 := DDRD;
      C : Unsigned_8 := UCSR0C_UMSEL;
   begin
      if Cfg.Mode >= 2 then
         C := C or UCSR0C_UCPOL0;
      end if;
      if Cfg.Mode mod 2 = 1 then
         C := C or UCSR0C_UCPHA0;
      end if;
      if not Cfg.MSB_First then
         C := C or UCSR0C_UDORD0;
      end if;
      UBRR0H := 0;
      UBRR0L := 0;
      DDRD   := Ddrd_Now or PD4_XCK0;
      UCSR0C := C;
      UCSR0B := UCSR0B_TXEN0 or UCSR0B_RXEN0;
      UBRR0H := Unsigned_8 (Shift_Right (Ubrr, 8) and 16#0F#);
      UBRR0L := Unsigned_8 (Ubrr and 16#FF#);
      Active := Master_SPI;
   end Enable;

   function Can_Push return Boolean is
      A : constant Unsigned_8 := UCSR0A;
   begin
      return (A and UCSR0A_UDRE0) /= 0;
   end Can_Push;

   --  See ATmega328P.USART0.UART.Put_Frame for why clearing TXC0 with a
   --  plain store is exact.
   procedure Push (Data : Machine.Byte;
                   Status : in out Machine.SPI.Bus_Status) is
   begin
      if Status /= Machine.SPI.Ok then
         return;                              --  chained
      end if;
      UCSR0A := UCSR0A_TXC0;
      UDR0   := Unsigned_8 (Data);
   end Push;

   function Can_Pop return Boolean is
      A : constant Unsigned_8 := UCSR0A;
   begin
      return (A and UCSR0A_RXC0) /= 0;
   end Can_Pop;

   procedure Pop (Data : out Machine.Byte;
                  Status : in out Machine.SPI.Bus_Status) is
   begin
      Data := 0;
      if Status /= Machine.SPI.Ok then
         return;                              --  chained
      end if;
      Data := Machine.Byte (UDR0);
   end Pop;
end ATmega328P.USART0.MSPIM;
