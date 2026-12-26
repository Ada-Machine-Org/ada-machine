--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Companion signature to Machine.UART.Generic_Port (§6.3, §8.6): the
--  modem control lines of a UART that has them. Same data phase as
--  Generic_Port, plus capability -- so it is composed with the base
--  signature from the same L2 package, not a variant of it.
--
--  Polled and never blocking, like everything in L2. "Asserted" is the
--  logical state (RS-232 "on"), independent of pin polarity, which is
--  the L2's business. Changes of the inputs are reported through the
--  UART's existing Event_Set as Modem_Change; RI reports only its
--  trailing edge (asserted -> not asserted), as the 16550's TERI does.
--
--  Hardware RTS/CTS flow control is NOT this signature: it is a Config
--  field of the UART (framing of the same data phase), because the
--  driver never touches the lines.
generic
   with procedure Set_RTS (Asserted : Boolean);   --  request to send
   with procedure Set_DTR (Asserted : Boolean);   --  data terminal ready
   with function  Get_CTS return Boolean;         --  clear to send
   with function  Get_DSR return Boolean;         --  data set ready
   with function  Get_DCD return Boolean;         --  data carrier detect
   with function  Get_RI  return Boolean;         --  ring indicator
package Machine.UART.Generic_Modem_Lines
  with Pure, SPARK_Mode
is end Machine.UART.Generic_Modem_Lines;
