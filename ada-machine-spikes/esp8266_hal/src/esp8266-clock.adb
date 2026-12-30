--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ESP8266_PAC.Timer; use ESP8266_PAC.Timer;
with Interfaces;        use Interfaces;

package body ESP8266.Clock
  with SPARK_Mode
is

   procedure Enable is
   begin
      --  LOAD = 0, so it makes no difference whether the counter is reloaded
      --  at the end or just overflows.
      FRC2_CTRL := FRC2_CTRL_DIV_16 or FRC2_CTRL_ENABLE;
      FRC2_LOAD := 0;
   end Enable;

   function Now return Ticks is
      Count : constant Unsigned_32 := FRC2_COUNT;       --  read alone
   begin
      return Ticks (Count);
   end Now;

end ESP8266.Clock;
