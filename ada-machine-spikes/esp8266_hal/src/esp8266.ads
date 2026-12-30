--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266 -- L2 root package (§6.1).
package ESP8266
  with Pure, SPARK_Mode
is
   --  The pins of the GPIO block that a program can use. GPIO6 .. GPIO11 are
   --  missing: the flash that holds the program is on them. The data sheet
   --  numbers the pins, but a range cannot leave some out, and a predicate is
   --  not reported reliably (RATIONALE.md 6.8); hence the enumeration.
   --  GPIO16 belongs to another block and can do less, see ESP8266.GPIO16.
   --
   --  GPIO0, GPIO2 and GPIO15 select the boot mode: at reset, 0 and 2 have to
   --  be high and 15 low, or the program does not start.
   type Pin_Id is
     (GPIO0, GPIO1, GPIO2, GPIO3, GPIO4, GPIO5,
      GPIO12, GPIO13, GPIO14, GPIO15)
     with Discard_Names;     --  no table of the names in the program

   --  The same as the registers see it.
   type Pin_Number is range 0 .. 15;
   function Number_Of (Pin : Pin_Id) return Pin_Number is
     (case Pin is
         when GPIO0 .. GPIO5   => Pin_Id'Pos (Pin),
         when GPIO12 .. GPIO15 => Pin_Id'Pos (Pin) - Pin_Id'Pos (GPIO12) + 12)
     with Post => Number_Of'Result not in 6 .. 11;
end ESP8266;
