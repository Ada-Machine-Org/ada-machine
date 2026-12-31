--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body FrSky.Failsafe
  with SPARK_Mode
is
   procedure Add (To : in out Collection; C : Channel; S : Setting) is
   begin
      if To.Have (C) and then To.Told (C) /= S then
         To.Spoiled := True;
      end if;
      To.Have (C) := True;
      To.Told (C) := S;
   end Add;
end FrSky.Failsafe;
