--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ATmega328P_PAC.USART0; use ATmega328P_PAC.USART0;
with Interfaces; use Interfaces;

package body ATmega328P.USART0
  with SPARK_Mode
is
   function Is_Idle return Boolean is
      A : constant Unsigned_8 := UCSR0A;     --  volatile reads alone into
      B : constant Unsigned_8 := UCSR0B;     --  locals (SPARK RM 7.1.3(9))
   begin
      return (B and UCSR0B_TXEN0) = 0
        or else ((A and UCSR0A_UDRE0) /= 0 and then (A and UCSR0A_TXC0) /= 0);
   end Is_Idle;

   procedure Disable is
   begin
      UCSR0B := 0;
      Active := Off;
   end Disable;
end ATmega328P.USART0;
