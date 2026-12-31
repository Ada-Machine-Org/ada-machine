--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  AVR_ISP.Target -- one ATmega328P in programming mode, over an SPI master
--  (mode 0, MSB first) and the RESET line.
--
--  The rules:
--    - Fuses, lock bits and EEPROM are never written: AVR_ISP has no
--      instruction for it, and every byte to the chip comes from there.
--    - The chip is erased only by Erase, and a page is written only after an
--      Erase of the same session, once: writing does not erase.
--    - Both only if the chip says that it is an ATmega328P or ATmega328.
--    - RESET is pulled low or let go, never driven high, and all lines are
--      let go outside of a session.
--  The body has them as a predicate of its state and as the precondition of
--  the one procedure that every instruction to the chip goes through.
--
--  Chained like the drivers: with a Status other than Ok, nothing happens.
--  After an error the session is Closed; only a refusal (Other_Chip,
--  Not_Erased, Already_Written) leaves it open.
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Machine.Blocking.Generic_SPI_Master, Machine.Blocking.Generic_Delays;
generic
   with package SPI  is new Machine.Blocking.Generic_SPI_Master (<>);
   with package Wait is new Machine.Blocking.Generic_Delays (<>);

   --  How long one level of SPI's clock has to last at least.
   with procedure Set_Half_Clock (Us : Microseconds);

   --  RESET, open drain: High lets go of it, and the chip's pull-up resistor
   --  raises it. Reset_In is the same line, read back.
   with package Reset_Out is new Machine.GPIO.Generic_Digital_Out (<>);
   with package Reset_In  is new Machine.GPIO.Generic_Digital_In (<>);

   --  SCK and MOSI become outputs, both low. RESET is low at that time, so
   --  that the chip does not drive them.
   with procedure Take_Lines;
   --  All four lines become inputs.
   with procedure Release_Lines;
package AVR_ISP.Target
  with SPARK_Mode
is
   pragma Unevaluated_Use_Of_Old (Allow);

   type Stage is
     (Closed,              --  the chip runs, or there is none
      Open,                --  programming mode: may be read, perhaps erased
      Blank);              --  erased: pages may be written

   function Now return Stage;

   --  Sound if the stage is not Closed.
   function Chip return Signature;

   --  The clock that worked, in use since the last Open.
   function Half_Clock return Microseconds;

   --  Restarts the chip into programming mode. Tries three clocks: for a
   --  processor clock of at least 0.5 MHz, 100 kHz, 16 kHz.
   procedure Open (Status : in out Outcome)
     with Post => (if Status'Old /= Ok then Status = Status'Old
                                            and then Now = Now'Old
                   else (Status = Ok) = (Now = Open)
                        and then Now /= Blank);

   --  Lets go of all lines: the chip's own program starts.
   procedure Close
     with Post => Now = Closed;

   procedure Read (I      : Read_Instruction;
                   Value  : out Byte;
                   Status : in out Outcome)
     with Post => (if Status'Old /= Ok then Status = Status'Old
                   elsif Status /= Ok then Now = Closed)
                  and then Now in Now'Old | Closed;

   --  Flash from the low byte of From on. The data is good if Status is Ok:
   --  the chip still answered afterwards.
   procedure Read_Flash (From   : Word_Address;
                         Data   : out Byte_Array;
                         Status : in out Outcome)
     with Pre  => Data'Length <= 256
                  and then 2 * Flash_Bytes (From) + Data'Length
                           <= Flash_Bytes'Last,
          Post => (if Status'Old /= Ok then Status = Status'Old
                   elsif Status /= Ok then Now = Closed)
                  and then Now in Now'Old | Closed;

   procedure Read_EEPROM (From   : EEPROM_Address;
                          Data   : out Byte_Array;
                          Status : in out Outcome)
     with Pre  => Data'Length <= 256
                  and then EEPROM_Bytes (From) + Data'Length
                           <= EEPROM_Bytes'Last,
          Post => (if Status'Old /= Ok then Status = Status'Old
                   elsif Status /= Ok then Now = Closed)
                  and then Now in Now'Old | Closed;

   --  Erases flash and lock bits, and the EEPROM too unless the fuse EESAVE
   --  is programmed.
   procedure Erase (Status : in out Outcome)
     with Post => (if Status'Old /= Ok then Status = Status'Old
                                            and then Now = Now'Old
                   else (Status = Ok) = (Now = Blank)
                        and then (if Now = Blank then Is_Supported (Chip))
                        and then (if Status not in Ok | Other_Chip
                                  then Now = Closed));

   procedure Write_Page (Page   : Page_Number;
                         Data   : Page_Data;
                         Status : in out Outcome)
     with Post => (if Status'Old /= Ok then Status = Status'Old
                   elsif Status not in Ok | Not_Erased | Already_Written
                   then Now = Closed)
                  and then Now in Now'Old | Closed
                  and then (if Now'Old /= Blank then Status /= Ok);

private

   --  The state. Blank with another chip does not exist.
   type Session (Stage : Target.Stage := Closed) is record
      case Stage is
         when Closed       => null;
         when Open | Blank => Chip : Signature;
      end case;
   end record
     with Dynamic_Predicate =>
       (if Session.Stage = Blank then Is_Supported (Session.Chip));

   Current : Session := (Stage => Closed);

   type Half_Clocks is array (1 .. 3) of Microseconds;
   --  The data sheet asks for more than 2 periods of the processor's clock
   --  per level, 3 from 12 MHz on.
   Clocks : constant Half_Clocks := (5, 25, 150);

   Half_Clock_Now : Microseconds range 1 .. 1_000 := Clocks (1);

   function Now return Stage is (Current.Stage);
   function Chip return Signature is
     (if Current.Stage = Closed then (others => 0) else Current.Chip);
   function Half_Clock return Microseconds is (Half_Clock_Now);

end AVR_ISP.Target;
