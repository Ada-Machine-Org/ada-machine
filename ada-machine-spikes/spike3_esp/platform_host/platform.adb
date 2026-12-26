--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ESP32C3.UART0;

package body Platform
  with SPARK_Mode
is
   procedure Initialize is
   begin
      ESP32C3.UART0.Enable ((Baud_Hz => 115_200));
   end Initialize;
end Platform;
