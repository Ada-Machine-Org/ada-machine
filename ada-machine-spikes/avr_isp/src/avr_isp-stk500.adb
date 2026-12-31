--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body AVR_ISP.STK500
  with SPARK_Mode
is
   use type Clock.Ticks, Machine.UART.Line_Status, Chip.Stage;

   Within_Ms : constant := 250;     --  between two bytes of a command
   Quiet_Ms  : constant := 20;      --  silence that ends garbage
   Send_Ms   : constant := 100;     --  until the port takes another byte

   Resp_Ok       : constant Byte := 16#10#;
   Resp_Failed   : constant Byte := 16#11#;
   Resp_NoDevice : constant Byte := 16#13#;
   Resp_InSync   : constant Byte := 16#14#;
   Resp_NoSync   : constant Byte := 16#15#;
   Sync_CRC_EOP  : constant Byte := 16#20#;

   type Command is
     (Get_Sync, Get_Sign_On, Set_Parameter, Get_Parameter, Set_Device,
      Set_Device_Ext, Enter_ProgMode, Leave_ProgMode, Chip_Erase,
      Load_Address, Universal, Prog_Flash, Prog_Data, Prog_Fuse, Prog_Lock,
      Prog_Fuse_Ext, Prog_Page, Read_Page, Read_Sign,
      None);

   function To_Command (Number : Byte) return Command is
     (case Number is
         when 16#30# => Get_Sync,
         when 16#31# => Get_Sign_On,
         when 16#40# => Set_Parameter,
         when 16#41# => Get_Parameter,
         when 16#42# => Set_Device,
         when 16#45# => Set_Device_Ext,
         when 16#50# => Enter_ProgMode,
         when 16#51# => Leave_ProgMode,
         when 16#52# => Chip_Erase,
         when 16#55# => Load_Address,
         when 16#56# => Universal,
         when 16#60# => Prog_Flash,
         when 16#61# => Prog_Data,
         when 16#62# => Prog_Fuse,
         when 16#63# => Prog_Lock,
         when 16#64# => Prog_Page,
         when 16#65# => Prog_Fuse_Ext,
         when 16#74# => Read_Page,
         when 16#75# => Read_Sign,
         when others => None);

   Max_Data : constant := 256;
   subtype Data_Length is Natural range 0 .. Max_Data;
   subtype Body_Length is Natural range 0 .. 3 + Max_Data;

   --  Of the part that is always there. Prog_Page says in it how much data
   --  follows, Set_Device_Ext how long it is itself.
   function Fixed_Length (Cmd : Command) return Body_Length is
     (case Cmd is
         when Get_Sync | Get_Sign_On | Enter_ProgMode | Leave_ProgMode
            | Chip_Erase | Read_Sign | None              => 0,
         when Get_Parameter | Set_Device_Ext | Prog_Data
            | Prog_Lock                                  => 1,
         when Set_Parameter | Load_Address | Prog_Flash
            | Prog_Fuse                                  => 2,
         when Prog_Page | Read_Page | Prog_Fuse_Ext      => 3,
         when Universal                                  => 4,
         when Set_Device                                 => 20);

   Command_Body : Byte_Array (1 .. Body_Length'Last) := (others => 0);
   Buffer       : Byte_Array (1 .. Max_Data) := (others => 0);

   --  How much data Prog_Page and Read_Page speak of
   type Any_Length is range 0 .. 2**16 - 1;
   function Announced return Any_Length is
     (Any_Length (Command_Body (1)) * 256 + Any_Length (Command_Body (2)));

   type Loaded_Address is mod 2**16;
   Address      : Loaded_Address := 0;
   Last_Outcome : Outcome := Ok;
   Last_Command : Clock.Ticks := 0;          --  when it ended

   --------------
   -- The line --
   --------------

   function Ticks_For (Ms : Milliseconds) return Clock.Ticks is
     (Clock.Ticks'Mod
        ((Long_Long_Integer (Ms) * Long_Long_Integer (Clock.Ticks_Per_Second)
          + 999) / 1_000 + 1));

   type Arrival is (A_Byte, Silence, Line_Error);

   procedure Receive (Limit : Milliseconds; Value : out Byte;
                      What  : out Arrival)
   is
      Start    : constant Clock.Ticks := Clock.Now;
      Length   : constant Clock.Ticks := Ticks_For (Limit);
      Now      : Clock.Ticks;
      Is_Ready : Boolean;
      Frame    : Port.Frame;
      Status   : Machine.UART.Line_Status := Machine.UART.Ok;
   begin
      Value := 0;
      loop
         Is_Ready := Port.Is_Rx_Ready;
         exit when Is_Ready;
         Now := Clock.Now;
         if Now - Start > Length then
            What := Silence;
            return;
         end if;
      end loop;
      Port.Get_Frame (Frame, Status);
      if Status = Machine.UART.Ok then
         Value := Byte'Mod (Frame);
         What  := A_Byte;
      else
         What := Line_Error;
      end if;
   end Receive;

   --  A line that is never quiet does not hold the program for ever.
   procedure Skip_To_Silence is
      Dropped : Byte;
      What    : Arrival;
   begin
      for I in 1 .. 4_096 loop
         Receive (Quiet_Ms, Dropped, What);
         exit when What = Silence;
      end loop;
      pragma Unreferenced (Dropped);
   end Skip_To_Silence;

   --  Drops the byte if the port does not take it in time.
   procedure Send (Value : Byte) is
      Start    : constant Clock.Ticks := Clock.Now;
      Now      : Clock.Ticks;
      Is_Ready : Boolean;
   begin
      loop
         Is_Ready := Port.Is_Tx_Ready;
         exit when Is_Ready;
         Now := Clock.Now;
         if Now - Start > Ticks_For (Send_Ms) then
            return;
         end if;
      end loop;
      Port.Put_Frame (Port.Frame'Mod (Value));
   end Send;

   procedure Send (Data : Byte_Array) is
   begin
      for Value of Data loop
         Send (Value);
      end loop;
   end Send;

   procedure Receive_Body (First, Last : Body_Length; Is_Good : out Boolean)
     with Pre => First >= 1
   is
      What : Arrival;
   begin
      Is_Good := True;
      for K in First .. Last loop
         Receive (Within_Ms, Command_Body (K), What);
         if What /= A_Byte then
            Is_Good := False;
            return;
         end if;
      end loop;
   end Receive_Body;

   --  Body and end mark. Data_Bytes: how much data follows in Prog_Page
   procedure Receive_Rest (Cmd        : Command;
                           Data_Bytes : out Data_Length;
                           Is_Good    : out Boolean)
     with Post => (if Cmd /= Prog_Page then Data_Bytes = 0)
   is
      End_Mark  : Byte;
      What      : Arrival;
   begin
      Data_Bytes := 0;
      Receive_Body (1, Fixed_Length (Cmd), Is_Good);
      if Is_Good and then Cmd = Prog_Page then
         if Announced not in 1 .. Max_Data then
            Is_Good := False;
         else
            Data_Bytes := Data_Length (Announced);
            Receive_Body (4, 3 + Data_Bytes, Is_Good);
         end if;
      elsif Is_Good and then Cmd = Set_Device_Ext then
         Receive_Body (2, Natural (Command_Body (1)), Is_Good);
      end if;
      if Is_Good then
         Receive (Within_Ms, End_Mark, What);
         Is_Good := What = A_Byte and then End_Mark = Sync_CRC_EOP;
      end if;
   end Receive_Rest;

   ------------------
   -- The commands --
   ------------------

   function Final (Result : Outcome) return Byte is
     (if Result = Ok then Resp_Ok else Resp_Failed);

   --  Before the chip is asked
   procedure Refuse is
   begin
      Last_Outcome := Refused;
      Send (Resp_Failed);
   end Refuse;

   procedure Do_Get_Parameter is
      Number : constant Byte := Command_Body (1);
      Value  : Byte := Number;
      Known  : Boolean := True;
   begin
      case Number is
         when 16#80#          => Value := 1;              --  hardware
         when 16#81#          => Value := 1;              --  software, major
         when 16#82#          => Value := 0;              --  minor
         when Parm_Firmware   => Value := Firmware_Mark;
         when Parm_Outcome    => Value := Outcome'Pos (Last_Outcome);
         when Parm_Half_Clock => Value := Byte'Mod (Chip.Half_Clock);
         when others          => Known := False;
      end case;
      Send (Value);
      Send (if Known then Resp_Ok else Resp_Failed);
   end Do_Get_Parameter;

   procedure Do_Universal is
      Wanted : constant Parsed := Parse (Command_Body (1 .. 4));
      Value  : Byte := 0;
   begin
      if Wanted.Is_Recognised then
         Last_Outcome := Ok;
         Chip.Read (Wanted.I, Value, Last_Outcome);
         Send (Value);
         Send (Final (Last_Outcome));
      else
         Send (Value);
         Refuse;
      end if;
   end Do_Universal;

   procedure Do_Read_Page is
      Kind   : constant Byte := Command_Body (3);
      Length : Data_Length;
   begin
      if Announced not in 1 .. Max_Data then
         Refuse;
         return;
      end if;
      Length := Data_Length (Announced);
      Buffer := (others => 0);
      if Kind = Character'Pos ('F')
        and then Address <= Loaded_Address (Word_Address'Last)
        and then 2 * Flash_Bytes (Address) + Flash_Bytes (Length)
                 <= Flash_Bytes'Last
      then
         Last_Outcome := Ok;
         Chip.Read_Flash (Word_Address (Address), Buffer (1 .. Length),
                          Last_Outcome);
      elsif Kind = Character'Pos ('E')
        and then Address <= Loaded_Address (EEPROM_Address'Last)
        and then EEPROM_Bytes (Address) + EEPROM_Bytes (Length)
                 <= EEPROM_Bytes'Last
      then
         Last_Outcome := Ok;
         Chip.Read_EEPROM (EEPROM_Address (Address), Buffer (1 .. Length),
                           Last_Outcome);
      else
         Send (Buffer (1 .. Length));
         Refuse;
         return;
      end if;
      Send (Buffer (1 .. Length));
      Send (Final (Last_Outcome));
   end Do_Read_Page;

   procedure Do_Prog_Page (Length : Data_Length) is
      Page_Words : constant := Page_Bytes / 2;
   begin
      if Command_Body (3) /= Character'Pos ('F')
        or else Length /= Page_Bytes
        or else Address > Loaded_Address (Word_Address'Last)
        or else Address mod Page_Words /= 0
      then
         Refuse;
         return;
      end if;
      Last_Outcome := Ok;
      Chip.Write_Page (Page_Number (Address / Page_Words),
                       Command_Body (4 .. 3 + Page_Bytes), Last_Outcome);
      Send (Final (Last_Outcome));
   end Do_Prog_Page;

   procedure Do_Read_Sign is
      Found : Signature := (others => 0);
   begin
      Last_Outcome := Ok;
      for Index in Signature_Index loop
         Chip.Read ((Read_Signature, Index), Found (Index), Last_Outcome);
      end loop;
      for Value of Found loop
         Send (Value);
      end loop;
      Send (Final (Last_Outcome));
   end Do_Read_Sign;

   procedure Do_Command (Cmd : Command; Data_Bytes : Data_Length) is
   begin
      Send (Resp_InSync);
      case Cmd is
         when Get_Sync =>
            Send (Resp_Ok);
         when Get_Sign_On =>
            for C of String'("AVR STK") loop
               Send (Character'Pos (C));
            end loop;
            Send (Resp_Ok);
         when Get_Parameter =>
            Do_Get_Parameter;
         when Set_Device | Set_Device_Ext =>
            Send (Resp_Ok);             --  the chip itself says what it is
         when Enter_ProgMode =>
            Last_Outcome := Ok;
            Chip.Open (Last_Outcome);
            Send (if Last_Outcome = Ok then Resp_Ok else Resp_NoDevice);
         when Leave_ProgMode =>
            Chip.Close;
            Send (Resp_Ok);
         when Chip_Erase =>
            Last_Outcome := Ok;
            Chip.Erase (Last_Outcome);
            Send (Final (Last_Outcome));
         when Load_Address =>
            Address := Loaded_Address (Command_Body (1))
                       + 256 * Loaded_Address (Command_Body (2));
            Send (Resp_Ok);
         when Universal =>
            Do_Universal;
         when Prog_Page =>
            Do_Prog_Page (Data_Bytes);
         when Read_Page =>
            Do_Read_Page;
         when Read_Sign =>
            Do_Read_Sign;
         when Set_Parameter | Prog_Flash | Prog_Data | Prog_Fuse
            | Prog_Lock | Prog_Fuse_Ext | None =>
            Refuse;
      end case;
   end Do_Command;

   procedure Serve (Patience : Milliseconds) is
      Number     : Byte;
      What       : Arrival;
      Cmd        : Command;
      Data_Bytes : Data_Length;
      Is_Good    : Boolean;
      Now        : Clock.Ticks;
   begin
      Receive (Patience, Number, What);
      if What /= Silence then
         Cmd := (if What = A_Byte then To_Command (Number) else None);
         if Cmd /= None then
            Receive_Rest (Cmd, Data_Bytes, Is_Good);
            if Is_Good then
               Do_Command (Cmd, Data_Bytes);
               Last_Command := Clock.Now;
               return;
            end if;
         end if;
         Skip_To_Silence;
         Send (Resp_NoSync);
      end if;

      if Chip.Now /= Chip.Closed then
         Now := Clock.Now;
         if Now - Last_Command > Ticks_For (Session_Limit_Ms) then
            Chip.Close;
         end if;
      end if;
   end Serve;

end AVR_ISP.STK500;
