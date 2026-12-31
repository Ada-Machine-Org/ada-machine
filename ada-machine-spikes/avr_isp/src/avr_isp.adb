--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body AVR_ISP
  with SPARK_Mode
is

   function To_Wire (I : Instruction) return Wire_Bytes is
     (case I.Op is
         when Enable_Programming => (16#AC#, 16#53#, 0, 0),
         when Poll_Busy          => (16#F0#, 0, 0, 0),
         when Read_Signature     => (16#30#, 0, Byte (I.Index), 0),
         when Read_Calibration   => (16#38#, 0, 0, 0),
         when Read_Low_Fuse      => (16#50#, 0, 0, 0),
         when Read_High_Fuse     => (16#58#, 16#08#, 0, 0),
         when Read_Extended_Fuse => (16#50#, 16#08#, 0, 0),
         when Read_Lock_Bits     => (16#58#, 0, 0, 0),
         when Read_Flash_Low     =>
           (16#20#, Byte (I.Word / 256), Byte (I.Word mod 256), 0),
         when Read_Flash_High    =>
           (16#28#, Byte (I.Word / 256), Byte (I.Word mod 256), 0),
         when Read_EEPROM        =>
           (16#A0#, Byte (I.Cell / 256), Byte (I.Cell mod 256), 0),
         when Load_Low           => (16#40#, 0, Byte (I.Offset), I.Data),
         when Load_High          => (16#48#, 0, Byte (I.Offset), I.Data),
         when Write_Page         =>
           (16#4C#, Byte (I.Page / 4), Byte (I.Page mod 4) * 64, 0),
         when Erase_Chip         => (16#AC#, 16#80#, 0, 0));

   function Parse (Wire : Wire_Bytes) return Parsed is
      High : Byte renames Wire (2);
      Low  : Byte renames Wire (3);
      I    : Instruction := (Op => Poll_Busy);
   begin
      case Wire (1) is
         when 16#30# =>
            if Low <= Byte (Signature_Index'Last) then
               I := (Read_Signature, Index => Signature_Index (Low));
            end if;
         when 16#38# =>
            I := (Op => Read_Calibration);
         when 16#50# =>
            I := (if High = 0 then (Op => Read_Low_Fuse)
                  else (Op => Read_Extended_Fuse));
         when 16#58# =>
            I := (if High = 0 then (Op => Read_Lock_Bits)
                  else (Op => Read_High_Fuse));
         when 16#20# | 16#28# =>
            if High < 16#40# then
               declare
                  Word : constant Word_Address :=
                    Word_Address (High) * 256 + Word_Address (Low);
               begin
                  I := (if Wire (1) = 16#20# then (Read_Flash_Low, Word)
                        else (Read_Flash_High, Word));
               end;
            end if;
         when 16#A0# =>
            if High < 4 then
               I := (Read_EEPROM,
                     EEPROM_Address (High) * 256 + EEPROM_Address (Low));
            end if;
         when others =>
            null;
      end case;
      --  Whatever did not fit any case above differs here.
      return (if I.Op in Read_Operation and then To_Wire (I) = Wire
              then (Is_Recognised => True, I => I)
              else (Is_Recognised => False));
   end Parse;

end AVR_ISP;
