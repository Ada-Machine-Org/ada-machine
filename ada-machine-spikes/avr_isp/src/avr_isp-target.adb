--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Machine.SPI;

package body AVR_ISP.Target
  with SPARK_Mode
is
   pragma Unevaluated_Use_Of_Old (Allow);

   use Machine.GPIO;
   use type Machine.SPI.Transaction_Status;

   --  Times from the data sheet, with a margin
   Enable_Ms : constant := 25;      --  from RESET low to the first
                                    --  instruction: 20
   Erase_Ms  : constant := 12;      --  a chip erase: 9 (tWD_ERASE)

   --  Limits, far above what the chip needs
   Rise_Limit_Ms  : constant := 20;    --  RESET, with a capacitor at it
   Write_Limit_Ms : constant := 50;    --  a page: 4.5 (tWD_FLASH)
   Erase_Limit_Ms : constant := 200;

   type Page_Set is array (Page_Number) of Boolean;
   Written : Page_Set := (others => False);    --  since the last erase

   --  The chip sends back the first byte of an instruction while it receives
   --  the second. The data sheet says so only for Enable_Programming, so Open
   --  finds out whether this chip does it always. If so, every answer shows
   --  whether chip and programmer still count the same bits: after a
   --  disturbed clock, data could be taken for instructions.
   Is_Echoing : Boolean := False;

   ---------------
   -- The wires --
   ---------------

   function Is_Permitted (Op : Operation) return Boolean is
     (case Op is
         when Enable_Programming               => True,
         when Read_Operation                   => True,
         when Erase_Chip                       =>
           Current.Stage /= Closed and then Is_Supported (Current.Chip),
         when Load_Low | Load_High | Write_Page => Current.Stage = Blank);

   --  The only place that sends anything to the chip.
   procedure Shift (I : Instruction; Answer : out Wire_Bytes;
                    Status : in out Outcome)
     with Pre  => Is_Permitted (I.Op),
          Post => (if Status'Old /= Ok then Status = Status'Old
                   else Status in Ok | Bus_Fault)
   is
      Wire   : constant Wire_Bytes := To_Wire (I);
      Result : Machine.SPI.Transaction_Status := Machine.SPI.Ok;
   begin
      Answer := (others => 0);
      if Status /= Ok then
         return;
      end if;
      pragma Assert (not May_Write_Fuses_Or_Lock_Bits (Wire));
      pragma Assert
        (if May_Change_Memory (Wire)
         then Is_Supported (Current.Chip)
              and then (I.Op = Erase_Chip or else Current.Stage = Blank));
      SPI.Exchange (Wire, Answer, 1_000, Result);
      if Result /= Machine.SPI.Ok then
         Status := Bus_Fault;
      end if;
   end Shift;

   --  One instruction in programming mode.
   procedure Execute (I : Instruction; Value : out Byte;
                      Status : in out Outcome)
     with Pre  => Is_Permitted (I.Op),
          Post => (if Status'Old /= Ok then Status = Status'Old)
   is
      Answer : Wire_Bytes;
      Wire   : constant Wire_Bytes := To_Wire (I);
   begin
      Shift (I, Answer, Status);
      Value := Answer (4);
      if Status = Ok and then Is_Echoing and then Answer (2) /= Wire (1) then
         Status := Target_Lost;
      end if;
   end Execute;

   procedure Get_Signature (Chip : out Signature; Status : in out Outcome)
     with Post => (if Status'Old /= Ok then Status = Status'Old)
   is
   begin
      Chip := (others => 0);
      for Index in Chip'Range loop
         Execute ((Read_Signature, Index), Chip (Index), Status);
         pragma Loop_Invariant
           (if Status'Loop_Entry /= Ok then Status = Status'Loop_Entry);
      end loop;
   end Get_Signature;

   --  Whatever the chip has answered or done is worth something only if it is
   --  still there. A cut wire reads as all ones or zeros.
   procedure Check_Presence (Status : in out Outcome)
     with Post => (if Status'Old /= Ok then Status = Status'Old)
   is
      Chip_Now : Signature;
   begin
      Get_Signature (Chip_Now, Status);
      if Status = Ok
        and then (Current.Stage = Closed or else Chip_Now /= Current.Chip)
      then
         Status := Target_Lost;
      end if;
   end Check_Presence;

   procedure Wait_Until_Ready (Limit_Ms : Milliseconds;
                               Status   : in out Outcome)
     with Post => (if Status'Old /= Ok then Status = Status'Old)
   is
      Busy : Byte;
   begin
      for Ms in 1 .. Limit_Ms loop
         Execute ((Op => Poll_Busy), Busy, Status);
         if Status /= Ok or else (Busy and 1) = 0 then
            return;
         end if;
         Wait.Delay_Ms (1);
         pragma Loop_Invariant (Status = Ok and then Status'Loop_Entry = Ok);
      end loop;
      if Status = Ok then
         Status := Still_Busy;
      end if;
   end Wait_Until_Ready;

   --  After a failure nobody knows what the chip makes of the next
   --  instruction.
   procedure Give_Up_Unless_Ok (Status : Outcome)
     with Post => Now = (if Status = Ok then Now'Old else Closed)
   is
   begin
      if Status /= Ok then
         Close;
      end if;
   end Give_Up_Unless_Ok;

   --  RESET high for a moment and low again, then the instruction that opens
   --  programming mode; three times if there is no answer. The pulse makes
   --  the chip count the bits from the start, whatever SCK did before.
   procedure Enter (Status : in out Outcome)
     with Pre  => Status = Ok,
          Post => Status in Ok | Reset_Stays_Low | No_Target | Bus_Fault
   is
      Level_Now : Level;
      Answer    : Wire_Bytes;
   begin
      for Attempt in 1 .. 3 loop
         Reset_Out.Set (High);
         for Ms in Milliseconds range 1 .. Rise_Limit_Ms loop
            Level_Now := Reset_In.Get;
            exit when Level_Now = High;
            Wait.Delay_Ms (1);
         end loop;
         if Level_Now = Low then
            Status := Reset_Stays_Low;
            return;
         end if;
         --  At least two periods of the processor's clock. Not much longer:
         --  the chip's program starts some milliseconds later.
         Wait.Delay_Us (Half_Clock_Now);
         Reset_Out.Set (Low);
         Wait.Delay_Ms (Enable_Ms);

         Shift ((Op => Enable_Programming), Answer, Status);
         if Status /= Ok or else Answer (3) = 16#53# then
            return;
         end if;
         pragma Loop_Invariant (Status = Ok);
      end loop;
      Status := No_Target;
   end Enter;

   -----------------
   -- The session --
   -----------------

   procedure Close is
   begin
      Current := (Stage => Closed);
      Written := (others => False);
      Reset_Out.Set (High);              --  first: SCK still rests
      Release_Lines;
   end Close;

   procedure Open (Status : in out Outcome) is
      First, Second : Signature;
      Answer        : Wire_Bytes;
   begin
      if Status /= Ok then
         return;
      end if;
      Close;
      Reset_Out.Set (Low);
      Wait.Delay_Us (100);               --  now the chip's pins are inputs
      Take_Lines;
      for Clock of Clocks loop
         Half_Clock_Now := Clock;
         Set_Half_Clock (Clock);
         Status := Ok;
         Enter (Status);

         --  An answer may be luck if the clock is too fast.
         Is_Echoing := False;
         Shift ((Read_Signature, 0), Answer, Status);
         Is_Echoing := Status = Ok and then Answer (2) = 16#30#;
         Get_Signature (First, Status);
         Get_Signature (Second, Status);
         if Status = Ok then
            if First = Second and then First (0) = Atmel then
               Current := (Open, First);
               return;
            end if;
            Status := No_Target;
         end if;
         exit when Status = Reset_Stays_Low;
         pragma Loop_Invariant
           (Current.Stage = Closed and then Status /= Ok);
      end loop;
      --  Both mean that nobody answers as one should.
      if Status = Target_Lost then
         Status := No_Target;
      end if;
      Close;
   end Open;

   -------------
   -- Reading --
   -------------

   procedure Read (I      : Read_Instruction;
                   Value  : out Byte;
                   Status : in out Outcome) is
   begin
      Value := 0;
      if Status /= Ok then
         return;
      elsif Current.Stage = Closed then
         Status := Not_Open;
         return;
      end if;
      Execute (I, Value, Status);
      Give_Up_Unless_Ok (Status);
   end Read;

   procedure Read_Flash (From   : Word_Address;
                         Data   : out Byte_Array;
                         Status : in out Outcome) is
   begin
      Data := (others => 0);
      if Status /= Ok then
         return;
      elsif Current.Stage = Closed then
         Status := Not_Open;
         return;
      end if;
      for K in 0 .. Data'Length - 1 loop
         declare
            Word : constant Word_Address := From + Word_Address (K / 2);
         begin
            Execute ((if K mod 2 = 0 then (Read_Flash_Low, Word)
                      else (Read_Flash_High, Word)),
                     Data (Data'First + K), Status);
         end;
         exit when Status /= Ok;
         pragma Loop_Invariant (Status = Ok);
      end loop;
      Check_Presence (Status);
      Give_Up_Unless_Ok (Status);
   end Read_Flash;

   procedure Read_EEPROM (From   : EEPROM_Address;
                          Data   : out Byte_Array;
                          Status : in out Outcome) is
   begin
      Data := (others => 0);
      if Status /= Ok then
         return;
      elsif Current.Stage = Closed then
         Status := Not_Open;
         return;
      end if;
      for K in 0 .. Data'Length - 1 loop
         Execute ((Read_EEPROM, From + EEPROM_Address (K)),
                  Data (Data'First + K), Status);
         exit when Status /= Ok;
         pragma Loop_Invariant (Status = Ok);
      end loop;
      Check_Presence (Status);
      Give_Up_Unless_Ok (Status);
   end Read_EEPROM;

   -------------
   -- Writing --
   -------------

   procedure Erase (Status : in out Outcome) is
      Ignored, Lock_Bits : Byte;
   begin
      if Status /= Ok then
         return;
      elsif Current.Stage = Closed then
         Status := Not_Open;
         return;
      end if;
      Current := (Open, Current.Chip);        --  no longer Blank
      if not Is_Supported (Current.Chip) then
         Status := Other_Chip;
         return;
      end if;
      Check_Presence (Status);
      Execute ((Op => Erase_Chip), Ignored, Status);
      --  Both, poll and shortest time: what follows is a pulse on RESET, and
      --  that should not come while the chip erases.
      Wait.Delay_Ms (Erase_Ms);
      Wait_Until_Ready (Erase_Limit_Ms, Status);

      --  The lock bits lose their effect with the next start.
      if Status = Ok then
         Enter (Status);
      end if;
      Check_Presence (Status);
      Execute ((Op => Read_Lock_Bits), Lock_Bits, Status);
      if Status = Ok and then (Lock_Bits and 16#3F#) /= 16#3F# then
         Status := Still_Locked;
      end if;
      if Status = Ok then
         Written := (others => False);
         Current := (Blank, Current.Chip);
      else
         Close;
      end if;
   end Erase;

   procedure Write_Page (Page   : Page_Number;
                         Data   : Page_Data;
                         Status : in out Outcome)
   is
      Ignored : Byte;
   begin
      if Status /= Ok then
         return;
      elsif Current.Stage = Closed then
         Status := Not_Open;
         return;
      elsif Current.Stage /= Blank then
         Status := Not_Erased;
         return;
      elsif Written (Page) then
         Status := Already_Written;
         return;
      end if;
      for Offset in Page_Offset loop
         Execute ((Load_Low, Offset, Data (2 * Natural (Offset) + 1)),
                  Ignored, Status);
         Execute ((Load_High, Offset, Data (2 * Natural (Offset) + 2)),
                  Ignored, Status);
         exit when Status /= Ok;
         pragma Loop_Invariant (Status = Ok);
      end loop;
      Execute ((Write_Page, Page), Ignored, Status);
      Written (Page) := True;
      Wait_Until_Ready (Write_Limit_Ms, Status);
      Check_Presence (Status);
      Give_Up_Unless_Ok (Status);
   end Write_Page;

end AVR_ISP.Target;
