--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Machine; use Machine;
with Machine.GPIO; use Machine.GPIO;
package body Radio_Checks
  with SPARK_Mode
is
   use Radio_Report;
   use all type Radio.Strobe, Radio.Register, Radio.Status_Register;
   use type Radio.Device_Status, Radio.Register_Value;
   use type Radio.Power_Code;

   -------------------------------------
   -- The only way to change anything --
   -------------------------------------

   --  All of these do nothing when Status is not Ok. The contracts keep
   --  GNATprove from looking into them again at every call.
   procedure Send (S : Silent_Strobe; Status : in out Radio.Device_Status)
     with Always_Terminates;
   procedure Set (Reg : Silent_Register; To : Raw;
                  Status : in out Radio.Device_Status)
     with Always_Terminates;
   procedure Get (Reg : Radio.Register; Value : out Raw;
                  Status : in out Radio.Device_Status)
     with Always_Terminates;
   procedure Get_Once (Reg : Radio.Status_Register; Value : out Raw;
                       Status : in out Radio.Device_Status)
     with Always_Terminates;
   --  Until two readings agree (datasheet, "SPI Read").
   procedure Get (Reg : Radio.Status_Register; Value : out Raw;
                  Status : in out Radio.Device_Status)
     with Always_Terminates;
   --  To the reset values; the crystal goes on running.
   procedure Reset (Status : in out Radio.Device_Status);

   procedure Send (S : Silent_Strobe; Status : in out Radio.Device_Status) is
   begin
      Radio.Command (S, Status);
   end Send;

   procedure Set (Reg : Silent_Register; To : Raw;
                  Status : in out Radio.Device_Status) is
   begin
      Radio.Write (Reg, Radio.Register_Value (To), Status);
   end Set;

   procedure Get (Reg : Radio.Register; Value : out Raw;
                  Status : in out Radio.Device_Status)
   is
      V : Radio.Register_Value;
   begin
      Radio.Read (Reg, V, Status);
      Value := Raw (V);
   end Get;

   procedure Get_Once (Reg : Radio.Status_Register; Value : out Raw;
                       Status : in out Radio.Device_Status)
   is
      V : Radio.Register_Value;
   begin
      Radio.Read (Reg, V, Status);
      Value := Raw (V);
   end Get_Once;

   procedure Get (Reg : Radio.Status_Register; Value : out Raw;
                  Status : in out Radio.Device_Status)
   is
      V, Before : Radio.Register_Value;
   begin
      Radio.Read (Reg, V, Status);
      for Try in 1 .. 4 loop
         Before := V;
         Radio.Read (Reg, V, Status);
         exit when V = Before;
      end loop;
      Value := Raw (V);
   end Get;

   type Setting is record
      Reg   : Silent_Register;
      Value : Raw;
   end record;
   type Settings is array (Positive range <>) of Setting;

   procedure Set (List : Settings; Status : in out Radio.Device_Status) is
   begin
      for S of List loop
         Set (S.Reg, S.Value, Status);
      end loop;
   end Set;

   procedure Reset (Status : in out Radio.Device_Status) is
   begin
      Send (SRES, Status);
      Wait.Delay_Us (1_000);
   end Reset;

   GDO0_Low   : constant Raw := 16#2F#;
   GDO0_High  : constant Raw := 16#6F#;
   GDO0_Clock : constant Raw := 16#3F#;       --  crystal / 192
   GDO0_Lock  : constant Raw := 16#0A#;       --  lock detector

   -------------
   -- Answers --
   -------------

   --  The chip is selected. After how many ticks is SO low?
   procedure Await_SO_Low (Took : out Count; Is_Low : out Boolean) is
      Limit  : constant Ticks := 20 * Ticks (Ticks_Per_Ms);
      Start  : constant Ticks := Now;
      Moment : Ticks;
      Passed : Ticks;
      At_SO  : Level;
   begin
      Took := 0;
      Is_Low := False;
      for Poll in Count loop
         At_SO := SO.Get;
         Moment := Now;
         Passed := Moment - Start;
         if At_SO = Low then
            Is_Low := True;
            Took := (if Passed < Ticks (Count'Last) then Count (Passed)
                     else Count'Last);
            return;
         end if;
         exit when Passed > Limit;
      end loop;
   end Await_SO_Low;

   procedure Look_At_SO (Finding : out SO_Finding) is
      At_SO  : Level;
      Took   : Count;
      Is_Low : Boolean;
   begin
      Finding := Normal;
      CS.Deassert;
      Pull_SO_Up (True);
      Wait.Delay_Us (20);
      At_SO := SO.Get;
      Pull_SO_Up (False);
      if At_SO = Low then
         Finding := Held_Low;
         return;
      end if;

      --  A pulse at CSN, as for a reset (datasheet, "Manual Reset")
      CS.Assert;
      Wait.Delay_Us (10);
      CS.Deassert;
      Wait.Delay_Us (50);
      CS.Assert;
      Await_SO_Low (Took, Is_Low);
      CS.Deassert;
      if Is_Low then
         return;
      end if;

      --  Does somebody drive SO high, and is it the chip?
      Discharge_SO;
      At_SO := SO.Get;
      if At_SO = High then
         Finding := Held_High;
         return;
      end if;
      CS.Assert;
      Wait.Delay_Us (2);
      At_SO := SO.Get;
      CS.Deassert;
      Finding := (if At_SO = High then Never_Low else Released);
   end Look_At_SO;

   Rounds : constant := 1_000;

   procedure Check_Answers (R      : in out Report;
                            Status : in out Radio.Device_Status)
     with Post => R.Results (Answers) /= Not_Run
   is
      Answer : Radio.Status_Byte;
      V      : Raw;
      Good_Status : constant Raw := 16#0F#;   --  idle, 15 or more bytes free
      Good_Part   : constant Raw := 16#80#;
   begin
      R.Status_Byte := Good_Status;
      R.Part := Good_Part;
      for Round in 1 .. Rounds loop
         Radio.Command (Silent_Strobe'(SNOP), Answer, Status);
         if Raw (Answer) /= Good_Status then
            R.Status_Byte := Raw (Answer);
            R.Status_Errors := Next (R.Status_Errors);
         end if;
         Get_Once (PARTNUM, V, Status);
         if V /= Good_Part then
            R.Part := V;
            R.Part_Errors := Next (R.Part_Errors);
         end if;
         Get_Once (VERSION, V, Status);
         if Round = 1 then
            R.Version := V;
         elsif V /= R.Version then
            R.Version_Errors := Next (R.Version_Errors);
         end if;
      end loop;
      R.Rounds := Rounds;
      R.Results (Answers) :=
        (if R.Status_Errors = 0 and then R.Part_Errors = 0
           and then R.Version_Errors = 0 and then Status = Radio.Ok
         then Passed else Failed);
   end Check_Answers;

   ------------
   -- Memory --
   ------------

   --  Registers of which every bit can be written, and that do nothing while
   --  the chip is idle
   type Writable is array (Positive range <>) of Silent_Register;
   Test_Registers : constant Writable :=
     (SYNC1, SYNC0, PKTLEN, ADDR, CHANNR, FSCTRL0, FREQ1, FREQ0, MDMCFG3,
      MDMCFG0, WOREVT1, WOREVT0);
   type Raws is array (Positive range <>) of Raw;
   Patterns : constant Raws :=
     (16#00#, 16#FF#, 16#55#, 16#AA#, 16#01#, 16#02#, 16#04#, 16#08#,
      16#10#, 16#20#, 16#40#, 16#80#);

   --  Each register gets another value, so that a wrong address shows.
   function Value_For (Pattern, Number : Positive) return Raw is
     (Patterns (Pattern) xor Raw (17 * (Number - 1)))
     with Pre => Pattern in Patterns'Range and then Number in 1 .. 12;

   procedure Check_Registers (R      : in out Report;
                              Status : in out Radio.Device_Status)
     with Post => R.Results = R.Results'Old
   is
      V : Raw;
   begin
      for Reg in Radio.Register loop
         declare
            A : constant Register_Address := Radio.Register'Pos (Reg);
         begin
            Get (Reg, V, Status);
            R.Registers (A) := V;
            if A < First_Unjudged and then V /= Reset_Values (A) then
               R.Reset_Errors := Next (R.Reset_Errors);
            end if;
         end;
      end loop;

      for P in Patterns'Range loop
         for N in Test_Registers'Range loop
            Set (Test_Registers (N), Value_For (P, N), Status);
         end loop;
         for N in Test_Registers'Range loop
            Get (Test_Registers (N), V, Status);
            R.Written := Next (R.Written);
            if V /= Value_For (P, N) then
               R.Write_Errors := Next (R.Write_Errors);
               R.Wrong_Bits := R.Wrong_Bits or (V xor Value_For (P, N));
            end if;
         end loop;
      end loop;
   end Check_Registers;

   --  PATABLE, which has no use here, and stays at the least power.
   procedure Check_Table (R      : in out Report;
                          Status : in out Radio.Device_Status)
     with Post => R.Results = R.Results'Old
   is
      Wanted, Got : Radio.Power_Table;
   begin
      for P in Patterns'Range loop
         for A in Wanted'Range loop
            Wanted (A) := Radio.Power_Code
              (Patterns (P) xor (17 * Raw (A)));
         end loop;
         Radio.Write_Power_Table (Wanted, Status);
         Radio.Read_Power_Table (Got, Status);
         for A in Wanted'Range loop
            if Got (A) /= Wanted (A) then
               R.Table_Errors := Next (R.Table_Errors);
            end if;
         end loop;
      end loop;
      Radio.Write_Power_Table ((others => 0), Status);
   end Check_Table;

   --  Without a radio link, the bytes in the FIFO for transmission cannot be
   --  read back, only counted.
   procedure Check_FIFO (R      : in out Report;
                         Status : in out Radio.Device_Status)
     with Post => R.Results = R.Results'Old
   is
   begin
      Send (SFTX, Status);
      Radio.Write_FIFO ((1 .. Fill_Size => 16#A5#), Status);
      Get (TXBYTES, R.Fill_Full, Status);
      Send (SFTX, Status);
      Get (TXBYTES, R.Fill_Empty, Status);
   end Check_FIFO;

   procedure Check_Memory (R      : in out Report;
                           Status : in out Radio.Device_Status)
     with Post => R.Results (Memory) /= Not_Run
   is
   begin
      Reset (Status);
      Check_Registers (R, Status);
      Check_Table (R, Status);
      Check_FIFO (R, Status);
      Reset (Status);
      R.Results (Memory) :=
        (if R.Reset_Errors = 0 and then R.Write_Errors = 0
           and then R.Table_Errors = 0 and then R.Fill_Full = Fill_Size
           and then R.Fill_Empty = 0
         then Passed else Failed);
   end Check_Memory;

   ----------
   -- GDO0 --
   ----------

   --  Without a pull-up: a line that nobody drives keeps its level for a
   --  while, so it cannot follow.
   procedure Check_GDO0 (R      : in out Report;
                         Status : in out Radio.Device_Status)
     with Post => R.Results (GDO0_Line) /= Not_Run
   is
      Seen : Level;
   begin
      for Round in 1 .. 200 loop
         Set (IOCFG0, GDO0_Low, Status);
         Wait.Delay_Us (5);
         Seen := GDO0.Get;
         if Seen /= Low then
            R.Low_Errors := Next (R.Low_Errors);
         end if;
         Set (IOCFG0, GDO0_High, Status);
         Wait.Delay_Us (5);
         Seen := GDO0.Get;
         if Seen /= High then
            R.High_Errors := Next (R.High_Errors);
         end if;
         R.Toggles := Next (R.Toggles);
      end loop;
      R.Results (GDO0_Line) :=
        (if R.Low_Errors = 0 and then R.High_Errors = 0
         then Passed else Failed);
   end Check_GDO0;

   -------------
   -- Crystal --
   -------------

   Periods : constant := 4_000;               --  29.5 ms

   --  How long do Periods periods at GDO0 take? 0: there is no clock.
   procedure Time_Clock (Took : out Count) is

      --  Until the level is there; half a period lasts 3.7 us, and a round
      --  here at least 0.3 us.
      procedure Await (Wanted : Level; Is_There : out Boolean)
        with Inline_Always;
      procedure Await (Wanted : Level; Is_There : out Boolean) is
         type Tries is range 1 .. 250 with Size => 8;
         Seen : Level;
      begin
         Is_There := False;
         for T in Tries loop
            Seen := GDO0.Get;
            if Seen = Wanted then
               Is_There := True;
               exit;
            end if;
         end loop;
      end Await;

      Start, Stop : Ticks;
      Is_There    : Boolean;
   begin
      Took := 0;
      Await (Low, Is_There);
      if not Is_There then
         return;
      end if;
      Await (High, Is_There);
      Start := Now;
      for P in Count range 1 .. Periods loop
         exit when not Is_There;
         Await (Low, Is_There);
         exit when not Is_There;
         Await (High, Is_There);
      end loop;
      Stop := Now;
      if Is_There and then Stop - Start <= Ticks (Count'Last) then
         Took := Count (Stop - Start);
      end if;
   end Time_Clock;

   type Long is range 0 .. 2 ** 31 - 1;
   --  26 MHz / 192 is 135.4 kHz.
   function Nominal_Ticks return Long is
     (Periods * 192 * Long (Ticks_Per_Ms) / 26_000)
     with Pre => Ticks_Per_Ms in 1_000 .. 2_000;

   --  Is_Running: without the crystal, the chip takes no further command.
   procedure Check_Crystal (R          : in out Report;
                            Is_Running : out Boolean;
                            Status     : in out Radio.Device_Status)
     with Pre => Ticks_Per_Ms in 1_000 .. 2_000
   is
      Is_On_Time : Boolean := True;
   begin
      R.Ticks_Per_Ms := Ticks_Per_Ms;

      --  Off, and on again by selecting the chip
      Send (SXOFF, Status);
      Wait.Delay_Us (1_000);
      CS.Assert;
      Await_SO_Low (R.Start_Ticks, Is_Running);
      CS.Deassert;
      if not Is_Running then
         R.Results (Crystal) := Failed;
         return;
      end if;
      Wait.Delay_Us (1_000);

      if R.Results (GDO0_Line) = Passed then
         R.Clock_Periods := Periods;
         Set (IOCFG0, GDO0_Clock, Status);
         Wait.Delay_Us (100);
         Hold_Interrupts;
         Time_Clock (R.Clock_Ticks);
         Allow_Interrupts;
         Set (IOCFG0, GDO0_Low, Status);
         --  One in a thousand. Crystals are 20 times better, but this is
         --  the limit for "broken"; what a link needs is in the report.
         Is_On_Time := abs (Long (R.Clock_Ticks) - Nominal_Ticks)
                       <= Nominal_Ticks / 1_000;
      end if;
      R.Results (Crystal) :=
        (if not Is_On_Time then Failed
         elsif R.Results (GDO0_Line) = Passed then Passed
         else Not_Run);
   end Check_Crystal;

   -----------------
   -- Synthesizer --
   -----------------

   --  2400.0 MHz, and 330 kHz from channel to channel: channel 252 is at
   --  2483.2 MHz. The FSCAL values are those that TI gives for calibration.
   Band_Settings : constant Settings :=
     ((FREQ2, 16#5C#), (FREQ1, 16#4E#), (FREQ0, 16#C5#),
      (MDMCFG1, 16#23#), (MDMCFG0, 16#A0#),
      (FSCAL3, 16#A9#), (FSCAL2, 16#0A#), (FSCAL1, 16#00#),
      (FSCAL0, 16#11#),
      (AGCCTRL2, 16#03#), (AGCCTRL1, 16#40#), (AGCCTRL0, 16#91#));

   Idle_State : constant Raw := 1;            --  MARCSTATE
   subtype Receiving is Raw range 16#0D# .. 16#0F#;
   No_Lock    : constant Raw := 16#3F#;       --  FSCAL1

   procedure Check_Synthesizer (R      : in out Report;
                                Status : in out Radio.Device_Status)
     with Post => R.Results (Synthesizer) /= Not_Run
   is
      State : Raw;
      Seen  : Level;
   begin
      Set (Band_Settings, Status);
      Set (IOCFG0, GDO0_Lock, Status);
      for N in Band_Point loop
         R.Points (N).Channel := 36 * Raw (N);
         Set (CHANNR, R.Points (N).Channel, Status);
         Send (SCAL, Status);
         Wait.Delay_Us (1_000);               --  721 us at 26 MHz
         Get (MARCSTATE,  R.Points (N).State,  Status);
         Get (FSCAL3,     R.Points (N).FSCAL3, Status);
         Get (FSCAL2,     R.Points (N).FSCAL2, Status);
         Get (FSCAL1,     R.Points (N).FSCAL1, Status);
         Get (VCO_VC_DAC, R.Points (N).VCO,    Status);
         if (R.Points (N).FSCAL1 and 16#3F#) = No_Lock
           or else R.Points (N).State /= Idle_State
         then
            R.Lock_Errors := Next (R.Lock_Errors);
         end if;

         Send (SRX, Status);
         Wait.Delay_Us (300);
         Get (MARCSTATE, State, Status);
         Seen := GDO0.Get;
         if State not in Receiving then
            R.State_Errors := Next (R.State_Errors);
         end if;
         if Seen = High then
            R.Detector_High := Next (R.Detector_High);
         end if;
         Send (SIDLE, Status);
         Send (SFRX, Status);
      end loop;
      Set (IOCFG0, GDO0_Low, Status);
      --  The lock detector is only reported: according to the datasheet it
      --  is the change that counts, not the level.
      R.Results (Synthesizer) :=
        (if R.Lock_Errors = 0 and then R.State_Errors = 0
         then Passed else Failed);
   end Check_Synthesizer;

   --------------
   -- Receiver --
   --------------

   Sweeps : constant := 32;
   Steps  : constant := 8;                    --  channels in a part
   Too_Weak   : constant Strength := -92;     --  -118 dBm: below the noise
   Too_Strong : constant Strength := 84;      --   -30 dBm

   procedure Check_Receiver (R      : in out Report;
                             Status : in out Radio.Device_Status)
     with Post => R.Results (Receiver) /= Not_Run
   is
      type Sum is range -2 ** 23 .. 2 ** 23;
      type Sums is array (Band_Point) of Sum;
      Total  : Sums := (others => 0);
      Code   : Raw;
      State  : Raw;
      S      : Strength;
      Least  : Strength := Strength'Last;
      Most   : Strength := Strength'First;
      Number : constant := Sweeps * Steps;
      Is_Plausible : Boolean;

      --  How many values are in the total of part P, at this point?
      function Added (Sweep : Positive; Part : Band_Point; Step : Natural;
                      P : Band_Point) return Sum is
        (Sum (Sweep - 1) * Steps
         + (if P < Part then Steps elsif P = Part then Sum (Step) else 0))
        with Ghost, Pre => Sweep <= Sweeps and then Step < Steps;
   begin
      Set (MCSM0, 16#14#, Status);            --  calibrate before reception
      for Sweep in 1 .. Sweeps loop
         pragma Loop_Invariant
           (for all P in Band_Point =>
              Total (P) in (-128) * Added (Sweep, 0, 0, P)
                        .. 127 * Added (Sweep, 0, 0, P));
         for Part in Band_Point loop
            pragma Loop_Invariant
              (for all P in Band_Point =>
                 Total (P) in (-128) * Added (Sweep, Part, 0, P)
                           .. 127 * Added (Sweep, Part, 0, P));
            for Step in 0 .. Steps - 1 loop
               pragma Loop_Invariant
                 (for all P in Band_Point =>
                    Total (P) in (-128) * Added (Sweep, Part, Step, P)
                              .. 127 * Added (Sweep, Part, Step, P));
               Set (CHANNR, 32 * Raw (Part) + 4 * Raw (Step), Status);
               Send (SRX, Status);
               Wait.Delay_Us (1_500);
               Get (MARCSTATE, State, Status);
               Get_Once (RSSI, Code, Status);  --  it never stands still
               Send (SIDLE, Status);
               Send (SFRX, Status);
               if State not in Receiving then
                  R.Not_Receiving := Next (R.Not_Receiving);
               end if;
               S := (if Code >= 128 then Strength (Integer (Code) - 256)
                     else Strength (Code));
               Total (Part) := Total (Part) + Sum (S);
               R.Band (Part).Least := Strength'Min (R.Band (Part).Least, S);
               R.Band (Part).Most  := Strength'Max (R.Band (Part).Most, S);
               Least := Strength'Min (Least, S);
               Most  := Strength'Max (Most, S);
            end loop;
         end loop;
      end loop;
      R.Samples := Number;
      for Part in Band_Point loop
         R.Band (Part).Average := Strength (Total (Part) / Number);
      end loop;
      Is_Plausible := Least < Most and then Most > Too_Weak
        and then Least < Too_Strong;
      --  Now and then the noise looks like the start of a packet.
      R.Results (Receiver) :=
        (if Is_Plausible and then R.Not_Receiving <= Number / 4
         then Passed else Failed);
   end Check_Receiver;

   procedure Run (R : out Report) is
      Is_Running : Boolean;
      Status     : Radio.Device_Status := Radio.Ok;
   begin
      R := (others => <>);
      Look_At_SO (R.SO);
      if R.SO /= Normal then
         R.Results (if R.SO = Never_Low then Crystal else Answers) := Failed;
         return;
      end if;
      Reset (Status);
      Check_Answers (R, Status);
      if R.Part_Errors < R.Rounds then
         Check_Memory (R, Status);
         Check_GDO0 (R, Status);
         Check_Crystal (R, Is_Running, Status);
         if not Is_Running then
            return;
         end if;
         Check_Synthesizer (R, Status);
         Check_Receiver (R, Status);
      end if;
      Reset (Status);
      Send (SPWD, Status);
      if Status /= Radio.Ok then              --  the bus itself has failed
         R.Results (Answers) := Failed;
      end if;
   end Run;

end Radio_Checks;
