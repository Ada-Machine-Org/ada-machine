--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266.HAL_Info -- what this HAL crate implements (§6.1). Every True has
--  its instantiation in tests/conformance.ads.
with Machine.HAL_Info;
package ESP8266.HAL_Info
  with Pure, SPARK_Mode
is
   Provided : constant Machine.HAL_Info.Descriptor :=
     (Has_GPIO  => True,
      Has_UART  => True,
      Has_I2C   => False,    --  none in the chip: Machine.Blocking.Bitbang_I2C
      Has_Clock => True,
      Has_RNG   => True,     --  not known to be random, see ESP8266.RNG
      others    => False);   --  the ADC is there, but has no flag here (D8)
end ESP8266.HAL_Info;
