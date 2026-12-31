--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  AVR_ISP -- in-system programming of an ATmega328P or ATmega328: the
--  instructions that its serial programming interface takes ("Serial
--  Programming Instruction Set" in the data sheet's chapter on memory
--  programming). AVR_ISP.Target speaks to a chip with them.
--
--  There is deliberately no operation that writes fuses, lock bits or the
--  EEPROM. A wrong fuse can make a chip unreachable for this interface.
with Machine; use Machine;

package AVR_ISP
  with Pure, SPARK_Mode
is
   --  Memory of the ATmega328P
   type Word_Address    is range 0 .. 16 * 1024 - 1;       --  flash, 16 bits
   type Flash_Bytes     is range 0 .. 32 * 1024;           --  8 bits each
   type Page_Number     is range 0 .. 255;
   type Page_Offset     is range 0 .. 63;                  --  in words
   type EEPROM_Address  is range 0 .. 1023;
   type EEPROM_Bytes    is range 0 .. 1024;
   type Signature_Index is range 0 .. 2;

   Page_Bytes : constant := 2 * (Page_Offset'Last + 1);
   subtype Page_Data is Byte_Array (1 .. Page_Bytes);

   type Signature is array (Signature_Index) of Byte;
   Atmel      : constant Byte := 16#1E#;      --  the first byte of all AVRs
   ATmega328P : constant Signature := (Atmel, 16#95#, 16#0F#);
   ATmega328  : constant Signature := (Atmel, 16#95#, 16#14#);

   --  The chips that may be erased and written
   function Is_Supported (Chip : Signature) return Boolean is
     (Chip = ATmega328P or else Chip = ATmega328);

   type Operation is
     (Enable_Programming,
      Poll_Busy, Read_Signature, Read_Calibration,
      Read_Low_Fuse, Read_High_Fuse, Read_Extended_Fuse, Read_Lock_Bits,
      Read_Flash_Low, Read_Flash_High, Read_EEPROM,
      Load_Low, Load_High,           --  the chip's page buffer
      Write_Page,
      Erase_Chip);
   subtype Read_Operation is Operation range Poll_Busy .. Read_EEPROM;

   type Instruction (Op : Operation := Poll_Busy) is record
      case Op is
         when Read_Signature =>
            Index : Signature_Index;
         when Read_Flash_Low | Read_Flash_High =>
            Word : Word_Address;
         when Read_EEPROM =>
            Cell : EEPROM_Address;
         when Load_Low | Load_High =>
            Offset : Page_Offset;
            Data   : Byte;
         when Write_Page =>
            Page : Page_Number;
         when others =>
            null;
      end case;
   end record;

   --  Cannot change anything in the chip
   subtype Read_Instruction is Instruction
     with Dynamic_Predicate => Read_Instruction.Op in Read_Operation;

   --  The four bytes on the wire
   subtype Wire_Bytes is Byte_Array (1 .. 4);

   --  The rules below are written down from the data sheet a second time,
   --  independently of To_Wire, and wider than its table: whatever is not
   --  known to be harmless counts as dangerous.

   --  16#AC# starts five instructions. Two are harmless in this respect:
   --  enable programming and erase the chip. The others write lock bits and
   --  the three fuses.
   function May_Write_Fuses_Or_Lock_Bits (Wire : Wire_Bytes) return Boolean is
     (Wire (1) = 16#AC# and then Wire (2) not in 16#53# | 16#80#);

   --  Reading, polling, loading the page buffer, enabling: these leave flash,
   --  EEPROM, fuses and lock bits as they are.
   function May_Change_Memory (Wire : Wire_Bytes) return Boolean is
     (Wire (1) not in 16#20# | 16#28# | 16#30# | 16#38# | 16#40# | 16#48#
                    | 16#50# | 16#58# | 16#A0# | 16#F0#
      and then not (Wire (1) = 16#AC# and then Wire (2) = 16#53#));

   function To_Wire (I : Instruction) return Wire_Bytes
     with Post =>
       not May_Write_Fuses_Or_Lock_Bits (To_Wire'Result)
       and then May_Change_Memory (To_Wire'Result)
                = (I.Op in Write_Page | Erase_Chip);

   --  The other way round, for instructions that come from outside: only a
   --  Read_Instruction is recognised, and only if every bit is as in the data
   --  sheet.
   type Parsed (Is_Recognised : Boolean := False) is record
      case Is_Recognised is
         when True  => I : Read_Instruction;
         when False => null;
      end case;
   end record;
   function Parse (Wire : Wire_Bytes) return Parsed
     with Post => (if Parse'Result.Is_Recognised
                   then To_Wire (Parse'Result.I) = Wire);

   --  How an operation ended. A position in this type goes to the computer:
   --  tools/avr_isp.py has the same list.
   type Outcome is
     (Ok,
      Not_Open,            --  not in programming mode
      Reset_Stays_Low,     --  RESET does not rise when released
      No_Target,           --  no answer to Enable_Programming
      Target_Lost,         --  answers no longer, or as another chip
      Still_Busy,          --  erasing or writing does not end
      Other_Chip,          --  may only be read
      Not_Erased,          --  a page can only be written after an erase
      Already_Written,     --  this page, since the last erase
      Still_Locked,        --  lock bits after an erase
      Bus_Fault,           --  from the SPI master
      Refused);            --  a command that is never carried out, or not
                           --  with these parameters

end AVR_ISP;
