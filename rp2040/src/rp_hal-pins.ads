--  SPDX-License-Identifier: Apache-2.0
--
--  Chapter 2.19: what a pin is connected to, and its pad.

package RP_HAL.Pins
  with SPARK_Mode
is
   type Pin_Number is range 0 .. 29;
   --  The pins of an RP2040 or an RP2350A. An RP2350B has 48.

   type Pin_Function is (SPI, UART, I2C, PWM, SIO)
   with Size => 5;
   for Pin_Function use (SPI => 1, UART => 2, I2C => 3, PWM => 4, SIO => 5);
   --  Chapter 2.19.2: FUNCSEL means the same for each pin. The packages have
   --  names for it, but one type for each pin.

   type Pull is (None, Down, Up);

   procedure Connect
     (Pin : Pin_Number; To : Pin_Function; Resistor : Pull := None);
   --  Also releases the two units for the pins from reset. Not for two tasks
   --  at the same time: see RP_HAL.Resets

   --  The table in chapter 2.19.2 follows these rules. They are for the
   --  contracts of the drivers: a UART does not say that it has no pin.

   function UART_Of (Pin : Pin_Number) return Unit_Number
   is (Unit_Number (((Pin + 4) / 8) mod 2));

   function I2C_Of (Pin : Pin_Number) return Unit_Number
   is (Unit_Number ((Pin / 2) mod 2));

   function SPI_Of (Pin : Pin_Number) return Unit_Number
   is (Unit_Number ((Pin / 8) mod 2));

   function Is_UART_TX (Pin : Pin_Number) return Boolean
   is (Pin mod 4 = 0);

   function Is_UART_RX (Pin : Pin_Number) return Boolean
   is (Pin mod 4 = 1);

   function Is_I2C_SDA (Pin : Pin_Number) return Boolean
   is (Pin mod 2 = 0);

   function Is_I2C_SCL (Pin : Pin_Number) return Boolean
   is (Pin mod 2 = 1);

   function Is_SPI_RX (Pin : Pin_Number) return Boolean
   is (Pin mod 4 = 0);

   function Is_SPI_SCK (Pin : Pin_Number) return Boolean
   is (Pin mod 4 = 2);

   function Is_SPI_TX (Pin : Pin_Number) return Boolean
   is (Pin mod 4 = 3);

   --  A pin that the program sets itself. SIO has registers that set and clear
   --  single pins, so this is safe with several tasks.

   procedure Make_Output (Pin : Pin_Number; High : Boolean);

   procedure Set (Pin : Pin_Number; High : Boolean);

end RP_HAL.Pins;
