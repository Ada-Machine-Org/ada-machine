--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  STM32G474 -- L2 root package (§6.1): child packages carry the
--  standardized names/profiles of the portable convention (.Clock,
--  .GPIO, .I2C1, .RNG). A type declaration and no "with" clauses here:
--  Pure holds, not just Preelaborate.
package STM32G474
  with Pure, SPARK_Mode
is
   --  Shared MCU-specific type used by the convention packages (§6.1).
   --  Pins by their datasheet names, so that port and bit are one value.
   --  This spike's STM32G474.GPIO only wires GPIOA (the status LED,
   --  PA5) -- add PB0 .. when a second port is needed (§9 rule 1: curate
   --  exactly what's used).
   type Pin_Id is
     (PA0, PA1, PA2,  PA3,  PA4,  PA5,  PA6,  PA7,
      PA8, PA9, PA10, PA11, PA12, PA13, PA14, PA15)
     with Discard_Names;     --  no table of the names in the program
end STM32G474;
