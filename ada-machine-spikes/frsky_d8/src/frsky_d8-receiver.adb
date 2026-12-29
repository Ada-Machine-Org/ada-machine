--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body FrSky_D8.Receiver
  with SPARK_Mode
is
   use Radio;
   use type Machine.GPIO.Level;

   Ms   : constant Ticks := Ticks (Ticks_Per_Ms);
   Slot_Time : constant Ticks := 9 * Ms;
   --  A packet is on air for 7.2 ms of its slot, so 1.8 ms pass between the
   --  end of one and the start of the next. A slot is given up this long
   --  after the packet's end was due: late enough for jitter, early enough
   --  to be on the next channel in time.
   Grace       : constant Ticks := Ms;
   Reply_After : constant Ticks := Ms * 138 / 100;   --  from the packet's end
   Hold        : constant Ticks := Hold_Ms * Ms;
   --  A listener that stays on one channel hears it after 47 slots, or 94
   --  if the first time was a telemetry slot; then try another channel.
   Search_Time : constant Ticks := 1_000 * Ms;
   --  Bind packets follow each other every 9 ms.
   Tuning_Time : constant Ticks := 25 * Ms;

   --  Register values of the protocol, common to transmitters and receivers.
   Protocol_Settings : constant Radio.Settings :=
     ((IOCFG0,   16#01#),        --  GDO0: a whole packet is in the FIFO ...
      (FIFOTHR,  16#0E#),        --  ... and not merely a part of one
      (PKTLEN,   16#19#),
      (PKTCTRL1, 16#0D#),        --  drop bad CRC, append status, check ADDR
      (PKTCTRL0, 16#05#),
      (FSCTRL1,  16#08#),
      (FREQ2,    16#5C#), (FREQ1, 16#76#), (FREQ0, 16#27#),
      (MDMCFG4,  16#AA#), (MDMCFG3, 16#39#), (MDMCFG2, 16#11#),
      (MDMCFG1,  16#23#), (MDMCFG0, 16#7A#), (DEVIATN, 16#42#),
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
      Learning,          --  binding: collect the ten fragments
      Searching,         --  wait on one channel for the transmitter
      Listening,         --  locked: the slot belongs to the transmitter
      Reply_Due,         --  locked: telemetry slot, before the reply
      Reply_Sent);       --  locked: telemetry slot, the rest of it

   State      : Phase := Stopped;
   Condition  : Radio.Device_Status := Ok;
   Bind       : Binding;
   Values     : Channels := Centred;
   Strength   : RSSI_dBm := RSSI_dBm'First;
   To_Echo    : Telemetry_Counter := 0;
   Ana1, Ana2 : Analogue_Value := 0;

   Calibrated : array (Hop_Index) of Radio.Calibration :=
     (others => Radio.No_Calibration);
   Bind_Calibration : Radio.Calibration := Radio.No_Calibration;

   Hop       : Hop_Index := 0;         --  the current slot's channel
   Counter   : Slot_Counter := 0;      --  the current slot's number
   Due       : Ticks := 0;             --  when its packet ends (Listening),
                                       --  or since when we are in this phase
   Last_Good : Ticks := 0;             --  end of the last good packet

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

   type Fragment_Set is array (Fragment_Number) of Boolean;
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

   procedure Prepare (Listen_To : Address) is
   begin
      State := Stopped;
      Condition := Ok;
      Radio.Initialize (Condition);
      Radio.Configure (Protocol_Settings, Condition);
      Radio.Set_Address (Radio.Address (Listen_To), Condition);
      Radio.Set_Power (Radio.Full_Power, Condition);
   end Prepare;

   --  ---- Slots ----

   procedure Search (On : Hop_Index) is
   begin
      Hop := On;
      Due := Now;
      State := Searching;
      Listen (Bind.Hops (Hop), Calibrated (Hop));
   end Search;

   --  The slot whose packet was due at Due is over: on to the next one.
   --  Answer: the packet was received, so a telemetry slot may be used.
   procedure Next_Slot (Answer : Boolean) is
   begin
      Hop     := Hop + 1;
      Counter := Counter + 1;
      Due     := Due + Slot_Time;
      if not Is_Telemetry_Slot (Counter) then
         State := Listening;
         Listen (Bind.Hops (Hop), Calibrated (Hop));
      elsif Answer then
         State := Reply_Due;
         Radio.Tune
           (Radio.Channel_Number (Bind.Hops (Hop)), Calibrated (Hop),
            Condition);
         Radio.Command (SFTX, Condition);
         --  Now, so that only the command to send is left for the moment it
         --  is due: on a slow bus the frame takes longer than the wait.
         Radio.Write_FIFO
           (Telemetry (Bind.Id, Ana1, Ana2,
                       RSSI => Strength,
                       Echo => To_Echo),
            Condition);
      else
         State := Reply_Sent;                  --  nobody sends in this slot
      end if;
   end Next_Slot;

   procedure Take_Data (P : Packet; At_Time : Ticks; What : in out Event)
     with Pre => Is_Intact (P);

   procedure Take_Data (P : Packet; At_Time : Ticks; What : in out Event) is
      New_Values : Channels;
      Valid      : Boolean;
   begin
      if not Is_From (P, Bind.Id) then
         --  The radio stays in receive mode: another packet may follow.
         return;
      end if;
      Decode (P, New_Values, Valid);
      if Valid then
         Values := New_Values;
         What := New_Channels;
      end if;
      --  The timing holds even if a channel value did not.
      --  The chip's scale goes a little below what the frame can hold.
      Strength  := RSSI_dBm
        (Radio.dBm'Max
           (Signal_Strength (Radio.Signal_Code (Raw_Signal (P))), -128));
      To_Echo   := Echo (P);
      Counter   := Slot (P);
      Due       := At_Time;
      Last_Good := At_Time;
      Next_Slot (Answer => True);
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
         Try_Offset (Bind.Offset);
      elsif Trial >= Last_Offset then
         Silence := 0;
         Try_Offset (First_Offset);            --  nobody is binding yet
      else
         Try_Offset (Trial + Offset_Step);
      end if;
   end Next_Offset;

   procedure Take_Fragment (P : Packet; What : in out Event)
     with Pre => Is_Bind_Packet (P);

   procedure Take_Fragment (P : Packet; What : in out Event) is
   begin
      if Bind_Id (P) /= Bind.Id then           --  the first one, or another
         Bind.Id := Bind_Id (P);               --  transmitter: start over
         Have := (others => False);
      end if;
      Store_Fragment (P, Bind.Hops);
      Have (Fragment (P)) := True;
      if (for all F of Have => F) then
         State := Stopped;
         Radio.Command (SIDLE, Condition);
         What := Bound;
      end if;
   end Take_Fragment;

   --  ---- Public ----

   procedure Start (B : Binding) is
   begin
      Bind := B;
      Prepare (B.Id.A);
      Set_Offset (B.Offset);
      for H in Hop_Index loop
         Radio.Calibrate
           (Radio.Channel_Number (B.Hops (H)), Calibrated (H), Condition);
      end loop;
      Search (0);
   end Start;

   procedure Start_Binding is
   begin
      Bind := (others => <>);
      Have := (others => False);
      Heard := False;
      Silence := 0;
      Prepare (Bind_Address);
      Radio.Calibrate
        (Radio.Channel_Number (Bind_Channel), Bind_Calibration, Condition);
      State := Tuning;
      Try_Offset (First_Offset);
   end Start_Binding;

   procedure Poll (What : out Event) is
      T       : constant Ticks := Now;
      Waiting : Boolean := False;         --  a packet, now in P
      P       : Packet := (others => 0);
      Signal  : Machine.GPIO.Level;
   begin
      What := None;
      if Condition /= Ok then
         State := Stopped;
         What := Radio_Fault;
         return;
      end if;
      Signal := GDO0.Get;
      if State in Tuning | Learning | Searching | Listening
        and then Signal = Machine.GPIO.High
      then
         Radio.Read_FIFO (P, Condition);
         Waiting := Is_Intact (P);
         if not Waiting then                   --  debris: empty the FIFO
            Radio.Command (SIDLE, Condition);
            Radio.Command (SFRX, Condition);
            Radio.Command (SRX, Condition);
         end if;
      end if;

      case State is
         when Stopped =>
            null;

         when Tuning =>
            if Waiting and then Is_Bind_Packet (P) then
               Next_Offset (Packet_Heard => True);
            elsif T - Due >= Tuning_Time then
               Next_Offset (Packet_Heard => False);
            end if;

         when Learning =>
            if Waiting and then Is_Bind_Packet (P) then
               Take_Fragment (P, What);
            end if;

         when Searching =>
            if Waiting then
               Take_Data (P, T, What);
            elsif T - Due >= Search_Time then
               Search (Hop + 1);
            end if;

         when Listening =>
            if Waiting then
               Take_Data (P, T, What);
            elsif T - Last_Good >= Hold then
               What := Signal_Lost;
               Search (Hop);
            elsif T - (Due + Grace) < Ticks'Last / 2 then
               Next_Slot (Answer => False);
            end if;

         when Reply_Due =>
            if T - Last_Good >= Reply_After then
               Radio.Command (STX, Condition); --  idle again when it is out
               State := Reply_Sent;
            end if;

         when Reply_Sent =>
            if T - (Due + Grace) < Ticks'Last / 2 then
               Next_Slot (Answer => False);
            end if;
      end case;
   end Poll;

   function Current_Channels return Channels is (Values);
   function Current_Binding return Binding is (Bind);
   function Is_Locked return Boolean is
     (State in Listening | Reply_Due | Reply_Sent);
   function RSSI return RSSI_dBm is (Strength);
   function Radio_Status return Radio.Device_Status is (Condition);

   procedure Set_Analogue (A1, A2 : Analogue_Value) is
   begin
      Ana1 := A1;
      Ana2 := A2;
   end Set_Analogue;

end FrSky_D8.Receiver;
