--  SPDX-License-Identifier: Apache-2.0
--
--  Text over a driver that writes bytes, for the demo programs

generic
   with procedure Write (Data : Storage_Array);
package HAL.Text
  with SPARK_Mode
is

   procedure Put (Item : String);

   procedure Put_Line (Item : String);
   --  Ends the line with CR and LF

end HAL.Text;
