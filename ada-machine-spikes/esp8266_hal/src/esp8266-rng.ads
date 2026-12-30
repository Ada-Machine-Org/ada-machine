--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266.RNG -- the random number register, as Machine.RNG.Generic_Source.
--  Like the ESP32-C3's it is one register without ready or error flags.
--
--  NOT FOR KEYS. Espressif documents neither the source of the numbers nor
--  what it needs. The register belongs to the radio, which is off here, and
--  esp_random of the SDK mixes in noise from the ADC as well. Whether the
--  register changes at all without the radio, a board has to show.
with ESP8266_PAC.WDEV;
with Interfaces;
use type Interfaces.Unsigned_32;
with Machine.RNG;
use type Machine.RNG.Rng_Status;

package ESP8266.RNG
  with Preelaborate, SPARK_Mode
is
   function Is_Ready return Boolean is (True)
     with Inline_Always;

   procedure Get_Word (Value  : out Interfaces.Unsigned_32;
                       Status : in out Machine.RNG.Rng_Status)
     with Inline_Always,
          Global => (Input => ESP8266_PAC.WDEV.WDEV_RAND),
          Post   => (if Status'Old /= Machine.RNG.Ok
                     then Status = Status'Old and then Value = 0);
end ESP8266.RNG;
