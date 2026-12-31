--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body FrSky.Receiver
  with SPARK_Mode
is
   use Protocol, Radio;
   use type Machine.GPIO.Level;

   Ms   : constant Ticks := Ticks (Ticks_Per_Ms);

   function To_Ticks (T : Machine.Microseconds) return Ticks is
     (Ticks (T) * Ms / 1_000);

   Slot_Time : constant Ticks := 9 * Ms;
   Hold      : constant Ticks := Hold_Ms * Ms;
   --  A listener that stays on one channel hears it after 47 slots, or 94
   --  if the first time was the receiver's own slot; then try another
   --  channel.
   Search_Time : constant Ticks := 1_000 * Ms;
   --  Bind packets follow each other every 9 ms.
   Tuning_Time : constant Ticks := 25 * Ms;
   --  Bind packets that end before all is learnt: the transmitter's user has
   --  stopped, perhaps to choose another protocol. Start over.
   Learning_Time : constant Ticks := 2_000 * Ms;

   --  Register values common to all protocols, transmitters and receivers.
   --  The others follow from Modem_Settings.
   Common_Settings : constant Radio.Settings :=
     ((IOCFG0,   16#01#),        --  GDO0: a whole packet is in the FIFO ...
      (FIFOTHR,  16#0E#),        --  ... and not merely a part of one
      (FREQ2,    16#5C#),
      (MDMCFG1,  16#23#), (MDMCFG0, 16#7A#),
      (MCSM1,    16#0C#),        --  after a packet: keep receiving
      (MCSM0,    16#08#),        --  calibrate only on command
      (FOCCFG,   16#16#), (BSCFG, 16#6C#),
      (AGCCTRL2, 16#03#), (AGCCTRL1, 16#40#), (AGCCTRL0, 16#91#),
      (FREND1,   16#56#), (FREND0, 16#10#),
      (FSCAL3,   16#A9#), (FSCAL2, 16#0A#), (FSCAL1, 16#00#),
      (FSCAL0,   16#11#), (FSTEST, 16#59#),
      (TEST2,    16#88#), (TEST1, 16#31#), (TEST0, 16#0B#));

   type Phase is
     (Stopped,
      Tuning,            --  binding: which frequency offsets are heard?
      Learning,          --  binding: collect what the packets tell
      Searching,         --  wait on one channel for the transmitter
      Listening,         --  locked: the slot belongs to the transmitter
      Reply_Due,         --  locked: before the reply
      Reply_Sent);       --  locked: until the next packet can come

   State      : Phase := Stopped;
   Condition  : Radio.Device_Status := Ok;
   Bind       : Binding;
   Extra      : Protocol.Details;
   Bind_To    : Protocol.Bind_Signal := Protocol.Bind_Signal'First;
   Values     : Channel_Banks := (others => Centred);
   Strength   : RSSI_dBm := RSSI_dBm'First;
   Partner    : Protocol.Link;         --  what the transmitter said last
   Ana1, Ana2 : Analogue_Value := 0;

   Calibrated : array (Hop_Index) of Radio.Calibration :=
     (others => Radio.No_Calibration);
   Bind_Calibration : Radio.Calibration := Radio.No_Calibration;

   Hop       : Hop_Index := 0;         --  the current slot's channel
   Due       : Ticks := 0;             --  when its packet ends (Listening),
                                       --  or since when we are in this phase
   Last_Good : Ticks := 0;             --  end of the last good packet

   --  For each bank: values came, and lately; and when.
   Flowing     : Bank_Set := (others => False);
   Last_Values : array (Bank) of Ticks := (others => 0);

   --  Packets with nothing but values of the upper bank, lately; and when the
   --  last one came.
   Enough_Whole : constant := 2;
   subtype Whole_Count is Natural range 0 .. Enough_Whole;
   Whole       : Whole_Count := 0;
   Last_Whole  : Ticks := 0;
   Missed      : Boolean := True;      --  the last slot's packet
   Untold      : Boolean := False;     --  New_Channels, held back by Poll

   --  Channels that Searching has listened on in vain, one after the other.
   subtype Search_Count is Natural range 0 .. Renew_After;
   Searched  : Search_Count := 0;

   --  Tuning: go through the offsets, note the first and last one heard.
   Offset_Step  : constant := 4;
   First_Offset : constant := -124;
   Last_Offset  : constant := 124;
   Silent_Steps : constant := 3;       --  so many without a packet: past it
   Trial        : Frequency_Offset := First_Offset;
   Low, High    : Frequency_Offset := 0;
   Heard        : Boolean := False;    --  a packet, at any offset so far
   subtype Step_Count is Natural range 0 .. Silent_Steps;
   Silence      : Step_Count := 0;     --  steps since the last one heard,
                                       --  counted no further than needed

   Have : Fragment_Set := (others => False);

   --  ---- Radio ----

   procedure Listen (On : Radio_Channel; Using : Radio.Calibration) is
   begin
      Radio.Tune (Radio.Channel_Number (On), Using, Condition);
      Radio.Command (SFRX, Condition);
      Radio.Command (SRX, Condition);
   end Listen;

   procedure Set_Offset (To : Frequency_Offset) is
   begin
      Radio.Set_Frequency_Offset (Radio.Frequency_Offset (To), Condition);
   end Set_Offset;

   procedure Set_Modem (M : Modem_Settings) is
   begin
      Radio.Configure
        (((PKTLEN,   Radio.Register_Value (M.PKTLEN)),
          (PKTCTRL1, Radio.Register_Value (M.PKTCTRL1)),
          (PKTCTRL0, Radio.Register_Value (M.PKTCTRL0)),
          (FSCTRL1,  Radio.Register_Value (M.FSCTRL1)),
          (FREQ1,    Radio.Register_Value (M.FREQ1)),
          (FREQ0,    Radio.Register_Value (M.FREQ0)),
          (MDMCFG4,  Radio.Register_Value (M.MDMCFG4)),
          (MDMCFG3,  Radio.Register_Value (M.MDMCFG3)),
          (MDMCFG2,  Radio.Register_Value (M.MDMCFG2)),
          (DEVIATN,  Radio.Register_Value (M.DEVIATN))),
         Condition);
   end Set_Modem;

   procedure Prepare (Listen_To : Address; M : Modem_Settings) is
   begin
      State := Stopped;
      Condition := Ok;
      Radio.Initialize (Condition);
      Radio.Configure (Common_Settings, Condition);
      Set_Modem (M);
      Radio.Set_Address (Radio.Address (Listen_To), Condition);
      Radio.Set_Power (Radio.Full_Power, Condition);
   end Prepare;

   procedure Read_Packet (P : out Packet; Intact : out Boolean) is
      Last : Packet_Index;
   begin
      P := (others => 0);
      --  Never read more than there is: the FIFO's answer is undefined.
      Radio.Read_FIFO
        (Byte_Array (P (Packet_Index'First .. Packet_Index'First)),
         Condition);
      Last := Last_Byte (P (Packet_Index'First), Extra);
      if Last > Packet_Index'First then
         Radio.Read_FIFO
           (Byte_Array (P (Packet_Index'First + 1 .. Last)), Condition);
      end if;
      Intact := Is_Intact (P, Extra);
   end Read_Packet;

   --  ---- Slots ----

   procedure Search (On : Hop_Index) is
   begin
      Hop := On;
      Due := Now;
      Missed := True;
      State := Searching;
      Listen (Bind.Hops (Hop), Calibrated (Hop));
   end Search;

   procedure Reply_If_Due is
      T : constant Ticks := Now;
   begin
      if T - Last_Good >= To_Ticks (Reply_After (Extra)) then
         Radio.Command (STX, Condition);       --  idle again when it is out
         State := Reply_Sent;
      end if;
   end Reply_If_Due;

   --  The radio is idle and tuned: get everything ready, so that only the
   --  command to send is left for the moment it is due. On a slow bus the
   --  frame takes longer than the wait, and that moment is now.
   procedure Prepare_Reply is
      Reply : Frame;
      Last  : Frame_Index;
   begin
      Radio.Command (SFTX, Condition);
      Make_Reply (Bind.Id, Partner, Strength, Ana1, Ana2, Reply, Last);
      Radio.Write_FIFO
        (Byte_Array (Reply (Frame_Index'First .. Last)), Condition);
      State := Reply_Due;
      Reply_If_Due;
   end Prepare_Reply;

   --  The slot whose packet was due at Due is over: on to the next one.
   --  Answer: the packet was received, so a telemetry slot may be used.
   procedure Next_Slot (Answer : Boolean) is
   begin
      Hop := Hop + Step (Partner);
      Next_Slot (Partner);
      Due := Due + Slot_Time;
      if not (Own_Slots (Extra) and then Is_Reply_Slot (Partner)) then
         State := Listening;
         Listen (Bind.Hops (Hop), Calibrated (Hop));
      elsif Answer then
         Radio.Tune
           (Radio.Channel_Number (Bind.Hops (Hop)), Calibrated (Hop),
            Condition);
         Prepare_Reply;
      else
         State := Reply_Sent;                  --  nobody sends in this slot
      end if;
   end Next_Slot;

   procedure Take_Data (P : Packet; At_Time : Ticks; What : in out Event) is
      Fresh : Bank_Set;
   begin
      Searched := 0;
      Missed := False;
      Take_Channels (P, Extra, Values, Fresh);
      for B in Bank loop
         if Fresh (B) then
            Flowing (B) := True;
            Last_Values (B) := At_Time;
         end if;
      end loop;
      if Fresh (Upper) and then not Fresh (Lower) then
         Last_Whole := At_Time;
         if Whole < Enough_Whole then
            Whole := Whole + 1;
         end if;
      end if;
      if Fresh (Outputs (Extra)) then
         What := New_Channels;
      end if;
      --  The timing holds even if a channel value did not.
      --  The chip's scale goes a little below what the frame can hold.
      Strength  := RSSI_dBm
        (Radio.dBm'Max
           (Signal_Strength (Radio.Signal_Code (Raw_Signal (P, Extra))), -128));
      Follow (P, Extra, Partner);
      Due       := At_Time;
      Last_Good := At_Time;
      if Own_Slots (Extra) or else not Wants_Reply (Extra) then
         Next_Slot (Answer => Wants_Reply (Extra));
      else
         Radio.Command (SIDLE, Condition);
         Prepare_Reply;
      end if;
   end Take_Data;

   --  ---- Binding ----

   procedure Try_Offset (Offset : Frequency_Offset) is
   begin
      Trial := Offset;
      Due := Now;
      Radio.Command (SIDLE, Condition);
      Set_Offset (Offset);
      Listen (Bind_Channel, Bind_Calibration);
   end Try_Offset;

   --  Go through the offsets with the radio set for Bind_To.
   procedure Start_Tuning is
   begin
      Extra := Expected (Bind_To);
      Heard := False;
      Silence := 0;
      State := Tuning;
      Try_Offset (First_Offset);
   end Start_Tuning;

   procedure Next_Offset (Packet_Heard : Boolean) is
   begin
      if Packet_Heard then
         if not Heard then
            Low := Trial;
         end if;
         High := Trial;
         Heard := True;
         Silence := 0;
      elsif Silence < Step_Count'Last then
         Silence := Silence + 1;
      end if;
      if Heard
        and then (Silence = Step_Count'Last or else Trial >= Last_Offset)
      then
         Bind.Offset :=
           Frequency_Offset ((Integer (Low) + Integer (High)) / 2);
         State := Learning;
         Bind.Id := (others => <>);
         Have := (others => False);
         Try_Offset (Bind.Offset);
      elsif Trial >= Last_Offset then
         --  Nobody is binding yet, or in another way.
         if Protocol.Bind_Signal'Last > Protocol.Bind_Signal'First then
            Bind_To :=
              (if Bind_To = Protocol.Bind_Signal'Last
               then Protocol.Bind_Signal'First
               else Protocol.Bind_Signal'Succ (Bind_To));
            Radio.Command (SIDLE, Condition);
            Set_Modem (Modem_To_Bind (Bind_To));
         end if;
         Start_Tuning;
      else
         Try_Offset (Trial + Offset_Step);
      end if;
   end Next_Offset;

   procedure Take_Bind_Packet (P : Packet; At_Time : Ticks;
                               What : in out Event) is
   begin
      Due := At_Time;
      Learn (P, Bind_To, Bind, Extra, Have);
      if (for all F of Have => F) then
         State := Stopped;
         Radio.Command (SIDLE, Condition);
         What := Bound;
      end if;
   end Take_Bind_Packet;

   --  ---- Public ----

   procedure Set_Up is
   begin
      Prepare (Bind.Id.A, Modem (Extra));
      Set_Offset (Bind.Offset);
      for H in Hop_Index loop
         Radio.Calibrate
           (Radio.Channel_Number (Bind.Hops (H)), Calibrated (H), Condition);
      end loop;
      Searched := 0;
   end Set_Up;

   procedure Start (B : Protocol.Full_Binding) is
   begin
      Bind := B.Common;
      Extra := B.Details;
      Flowing := (others => False);
      Whole := 0;
      Untold := False;
      Set_Up;
      Search (0);
   end Start;

   procedure Start_Binding is
   begin
      Bind := (others => <>);
      Flowing := (others => False);
      Whole := 0;
      Untold := False;
      Bind_To := Protocol.Bind_Signal'First;
      Prepare (Bind_Address, Modem_To_Bind (Bind_To));
      Radio.Calibrate
        (Radio.Channel_Number (Bind_Channel), Bind_Calibration, Condition);
      Start_Tuning;
   end Start_Binding;

   --  A packet waits to be read. Used is False if it is of no use here.
   procedure Take_Packet (T : Ticks; What : in out Event; Used : out Boolean)
     with Pre => State in Tuning | Learning | Searching | Listening
   is
      P : Packet;
   begin
      Read_Packet (P, Used);
      if not Used then                         --  debris: empty the FIFO
         Radio.Command (SIDLE, Condition);
         Radio.Command (SFRX, Condition);
         Radio.Command (SRX, Condition);
      elsif State in Tuning | Learning then
         Used := Is_Bind_Packet (P, Bind_To);
         if Used then
            if State = Tuning then
               Next_Offset (Packet_Heard => True);
            else
               Take_Bind_Packet (P, T, What);
            end if;
         end if;
      else
         --  If not, the radio stays in receive mode: another may follow.
         Used := Is_Own (P, Bind.Id, Extra);
         if Used then
            Take_Data (P, T, What);
         end if;
      end if;
   end Take_Packet;

   --  No packet: is it time for something?
   procedure Go_On (T : Ticks) is
   begin
      case State is
         when Stopped =>
            null;

         when Tuning =>
            if T - Due >= Tuning_Time then
               Next_Offset (Packet_Heard => False);
            end if;

         when Learning =>
            if T - Due >= Learning_Time then
               Start_Tuning;
            end if;

         when Searching =>
            if T - Due >= Search_Time then
               if Searched < Search_Count'Last then
                  Searched := Searched + 1;
               else
                  Set_Up;
               end if;
               Search (Hop + 1);
            end if;

         when Listening =>
            if T - Last_Good >= Hold then
               Search (Hop);
            elsif T - (Due + To_Ticks (Grace (Extra))) < Ticks'Last / 2 then
               Missed := True;
               Next_Slot (Answer => False);
            end if;

         when Reply_Due =>
            Reply_If_Due;

         when Reply_Sent =>
            if T - (Due + To_Ticks (Listen_After (Extra))) < Ticks'Last / 2
            then
               Next_Slot (Answer => False);
            end if;
      end case;
   end Go_On;

   procedure Poll (What : out Event) is
      T      : constant Ticks := Now;
      Signal : Machine.GPIO.Level;
      Used   : Boolean := False;
   begin
      What := None;
      if Condition /= Ok then
         State := Stopped;
         What := Radio_Fault;
         return;
      end if;
      if State in Tuning | Learning | Searching | Listening then
         Signal := GDO0.Get;
         if Signal = Machine.GPIO.High then
            Take_Packet (T, What, Used);
         end if;
      end if;
      if not Used then
         Go_On (T);
      end if;

      --  A reply that is due in a moment would wait for what the caller does
      --  with new values: tell of them when it is out.
      if What = New_Channels and then State = Reply_Due then
         Untold := True;
         What := None;
      elsif Untold and then State /= Reply_Due then
         Untold := False;
         What := New_Channels;
      end if;

      --  This may come while packets still do: with values that cannot be
      --  used, or for other channels.
      for B in Bank loop
         if Flowing (B) and then T - Last_Values (B) >= Hold then
            Flowing (B) := False;
            if B = Outputs (Extra) then
               What := Signal_Lost;
            end if;
         end if;
      end loop;
      if Whole > 0 and then T - Last_Whole >= Hold then
         Whole := 0;
      end if;
   end Poll;

   function Current_Channels return Channels is (Values (Outputs (Extra)));
   function Current_Reception return Reception is
     ((Values      => Values,
       Sixteen     => Hears_Sixteen,
       Frame_Lost  => Missed,
       In_Failsafe => not (Flowing (Lower) or else Flowing (Upper))));
   function Hears_Sixteen return Boolean is (Whole = Enough_Whole);
   function Current_Binding return Protocol.Full_Binding is
     ((Common => Bind, Details => Extra));
   function Is_Locked return Boolean is
     (State in Listening | Reply_Due | Reply_Sent);
   function RSSI return RSSI_dBm is (Strength);
   function Radio_Status return Radio.Device_Status is (Condition);
   function Speaks return Family is (Family_Of (Extra));
   function Shows_Voltage return Boolean is (A1_Is_Voltage (Extra));

   procedure Set_Analogue (A1, A2 : Analogue_Value) is
   begin
      Ana1 := A1;
      Ana2 := A2;
   end Set_Analogue;

end FrSky.Receiver;
