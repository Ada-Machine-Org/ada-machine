--  SPDX-License-Identifier: Apache-2.0

with RP_HAL.Resets;

package body RP_HAL.I2C
  with SPARK_Mode
is
   use RP_PAC;

   --  Each flag has an enumeration type of its own
   use type RP_PAC.I2C.ABORT_K_Field;
   use type RP_PAC.I2C.ABRT_7B_ADDR_NOACK_Field;
   use type RP_PAC.I2C.ABRT_TXDATA_NOACK_Field;
   use type RP_PAC.I2C.ARB_LOST_Field;
   use type RP_PAC.I2C.IC_EN_Field;
   use type RP_PAC.I2C.RFNE_Field;
   use type RP_PAC.I2C.STOP_DET_Field;
   use type RP_PAC.I2C.TFNF_Field;
   use type RP_PAC.I2C.TX_ABRT_Field;

   package R renames RP_PAC.I2C;

   FIFO_Size : constant := 16;
   --  Of each of both FIFOs: IC_TX_BUFFER_DEPTH, IC_RX_BUFFER_DEPTH

   type Progress is
     (Going,
      Aborted,
      --  The peripheral has set TX_ABRT
      Stuck);

   --------------------
   -- Look_For_Abort --
   --------------------

   procedure Look_For_Abort (State : in out Progress)
   with Pre => State /= Aborted, Post => State in State'Old | Aborted
   is
      Flags : constant R.IC_RAW_INTR_STAT_Register := U.IC_RAW_INTR_STAT;
   begin
      if Flags.TX_ABRT = R.ACTIVE then
         State := Aborted;
      end if;
   end Look_For_Abort;

   -------------
   -- Disable --
   -------------

   procedure Disable is
   begin
      U.IC_ENABLE := (ENABLE => R.DISABLED, others => <>);
      for Poll in 1 .. Max_Polls loop
         declare
            Value : constant R.IC_ENABLE_STATUS_Register :=
              U.IC_ENABLE_STATUS;
         begin
            exit when Value.IC_EN = R.DISABLED;
         end;
      end loop;
   end Disable;

   ---------------
   -- Configure --
   ---------------

   procedure Configure (Clock, Speed : Positive_Hertz) is
      --  Chapter 4.3.14: with the edges, SCL is high for HCNT + SPKLEN + 7
      --  cycles, and low for LCNT + 1.
      Period : constant Hertz := (Clock + Speed - 1) / Speed;
      Low    : constant Hertz := (Period * 3 + 4) / 5;
      --  60 %: the fast modes ask for a longer low half
      Spike  : constant Hertz := Hertz'Max (1, Clock / 20_000_000);
      --  Shorter than 50 ns is no edge
      Hold   : constant Hertz :=
        (if Speed <= 400_000
         then Clock / 1_000_000 * 300 / 1_000 + 1
         else Clock / 1_000_000 * 120 / 1_000 + 1);
      --  SDA changes so many cycles after SCL is low: 300 ns are more than the
      --  longest edge of the fast mode, 120 ns than that of the fast mode plus
   begin
      pragma Assert (Clock / 1_000_000 <= Clock / Speed);
      pragma Assert (Period in Clock / Speed .. Clock / Speed + 1);
      pragma Assert (Period in 48 .. 20_001);
      pragma Assert (Spike <= Period / 20 + 1);
      pragma Assert (Low <= Period * 3 / 5 + 1);
      pragma Assert (Period - Low - Spike - 7 in 6 .. 20_000);
      pragma Assert (Low - 1 in 8 .. 20_000);

      Resets.Restart (if Number = 0 then Resets.I2C0 else Resets.I2C1);
      Disable;

      --  All of these can only be written while the peripheral is off. FAST is
      --  for all speeds up to 1 MHz: it only says which two counters are used
      U.IC_CON :=
        (MASTER_MODE      => R.ENABLED,
         SPEED            => R.SPEED_FAST,
         IC_RESTART_EN    => R.ENABLED,
         IC_SLAVE_DISABLE => R.SLAVE_DISABLED,
         others           => <>);
      U.IC_FS_SCL_HCNT :=
        (IC_FS_SCL_HCNT => Bits_16 (Period - Low - Spike - 7), others => <>);
      U.IC_FS_SCL_LCNT := (IC_FS_SCL_LCNT => Bits_16 (Low - 1), others => <>);
      U.IC_FS_SPKLEN := (IC_FS_SPKLEN => Bits_8 (Spike), others => <>);
      U.IC_SDA_HOLD := (IC_SDA_TX_HOLD => Bits_16 (Hold), others => <>);
   end Configure;

   ------------------
   -- Connect_Pins --
   ------------------

   procedure Connect_Pins (SDA, SCL : Pins.Pin_Number) is
   begin
      Pins.Connect (SDA, Pins.I2C, Pins.Up);
      Pins.Connect (SCL, Pins.I2C, Pins.Up);
   end Connect_Pins;

   -----------
   -- Start --
   -----------

   procedure Start (Address : I2C_Address) is
   begin
      --  IC_TAR can only be written while the peripheral is off. This also
      --  empties both FIFOs
      Disable;
      U.IC_TAR := (IC_TAR => Bits_10 (Address), others => <>);
      U.IC_ENABLE := (ENABLE => R.ENABLED, others => <>);

      --  Reading it clears all flags of the last transfer
      declare
         Cleared : constant R.IC_CLR_INTR_Register := U.IC_CLR_INTR;
         --  After an abort, the FIFO takes nothing until this one is read
         Free    : constant R.IC_CLR_TX_ABRT_Register := U.IC_CLR_TX_ABRT;
         pragma Unreferenced (Cleared, Free);
      begin
         null;
      end;
   end Start;

   ----------
   -- Send --
   ----------

   procedure Send (Data : Storage_Array; Stop : Boolean; State : out Progress)
   with Pre => Data'Length in Transfer_Length
   is
   begin
      State := Going;
      for I in Data'Range loop
         --  Wait for room in the FIFO
         State := Stuck;
         for Poll in 1 .. Max_Polls loop
            declare
               Flags : constant R.IC_STATUS_Register := U.IC_STATUS;
            begin
               if Flags.TFNF = R.NOT_FULL then
                  State := Going;
                  exit;
               end if;
            end;
         end loop;

         --  After an error, the peripheral throws away what is written to the
         --  FIFO, so it always has room then
         Look_For_Abort (State);
         exit when State /= Going;

         U.IC_DATA_CMD :=
           (DAT    => Bits_8 (Data (I)),
            CMD    => R.WRITE,
            STOP   => (if Stop and I = Data'Last then R.ENABLE else R.DISABLE),
            others => <>);
      end loop;
   end Send;

   -------------
   -- Receive --
   -------------

   procedure Receive
     (Data : out Storage_Array; Restart : Boolean; State : out Progress)
   with Pre => Data'Length in Transfer_Length
   is
      Asked    : Storage_Count := 0;
      --  How many commands for one byte each are in the FIFO or done
      Received : Storage_Count := 0;
      Polls    : Natural := 0;
   begin
      Data := [others => 0];
      State := Going;

      while Received < Data'Length loop
         pragma Loop_Invariant (Asked in Received .. Data'Length);
         pragma Loop_Invariant (Polls < Max_Polls);
         pragma Loop_Invariant (State = Going);

         declare
            Flags : constant R.IC_STATUS_Register := U.IC_STATUS;
         begin
            if Flags.RFNE = R.NOT_EMPTY and then Received < Asked then
               declare
                  Value : constant R.IC_DATA_CMD_Register := U.IC_DATA_CMD;
               begin
                  Data (Data'First + Received) := Storage_Element (Value.DAT);
                  Received := Received + 1;
                  Polls := 0;
               end;

            elsif Asked < Data'Length
              and then Asked - Received < FIFO_Size
              and then Flags.TFNF = R.NOT_FULL
            then
               --  Never more than what the FIFO for receiving can take
               U.IC_DATA_CMD :=
                 (CMD     => R.READ,
                  RESTART =>
                    (if Restart and Asked = 0 then R.ENABLE else R.DISABLE),
                  STOP    =>
                    (if Asked + 1 = Data'Length then R.ENABLE else R.DISABLE),
                  others  => <>);
               Asked := Asked + 1;

            else
               Look_For_Abort (State);
               Polls := Polls + 1;
               if State = Going and then Polls = Max_Polls then
                  State := Stuck;
               end if;
               exit when State /= Going;
            end if;
         end;
      end loop;
   end Receive;

   ------------
   -- Finish --
   ------------

   --  Waits for the STOP and says what happened
   procedure Finish (State : Progress; Status : out Bus_Status) is
      Final : Progress := State;
      Lost  : Boolean := False;
   begin
      Status := Ok;

      if Final /= Stuck then
         Final := Stuck;
         for Poll in 1 .. Max_Polls loop
            declare
               Flags : constant R.IC_RAW_INTR_STAT_Register :=
                 U.IC_RAW_INTR_STAT;
            begin
               --  The last byte can still be refused, and then TX_ABRT comes
               --  before the STOP
               if Flags.TX_ABRT = R.ACTIVE then
                  declare
                     Source : constant R.IC_TX_ABRT_SOURCE_Register :=
                       U.IC_TX_ABRT_SOURCE;
                  begin
                     if Source.ARB_LOST = R.ABRT_LOST_GENERATED then
                        Status := Arbitration_Lost;
                        Lost := True;
                     elsif Source.ABRT_7B_ADDR_NOACK = R.ACTIVE
                       or else Source.ABRT_TXDATA_NOACK
                               = R.ABRT_TXDATA_NOACK_GENERATED
                     then
                        Status := No_Acknowledge;
                     elsif Status = Ok then
                        Status := Bus_Error;
                     end if;
                  end;
               end if;

               --  Who lost the bus makes no STOP
               if Flags.STOP_DET = R.ACTIVE or else Lost then
                  Final := Going;
                  exit;
               end if;
            end;
         end loop;
      end if;

      if Final = Stuck then
         Status := Timeout;

         --  Makes a STOP if it can, and empties the FIFO. The bit goes back to
         --  0 when this is done
         U.IC_ENABLE :=
           (ENABLE => R.ENABLED, ABORT_K => R.ENABLED, others => <>);
         for Poll in 1 .. Max_Polls loop
            declare
               Value : constant R.IC_ENABLE_Register := U.IC_ENABLE;
            begin
               exit when Value.ABORT_K = R.DISABLE;
            end;
         end loop;
      end if;

      Disable;
   end Finish;

   -----------
   -- Write --
   -----------

   procedure Write
     (Address : I2C_Address; Data : Storage_Array; Status : out Bus_Status)
   is
      State : Progress;
   begin
      Start (Address);
      Send (Data, Stop => True, State => State);
      Finish (State, Status);
   end Write;

   ----------
   -- Read --
   ----------

   procedure Read
     (Address : I2C_Address;
      Data    : out Storage_Array;
      Status  : out Bus_Status)
   is
      State : Progress;
   begin
      Start (Address);
      Receive (Data, Restart => False, State => State);
      Finish (State, Status);
   end Read;

   ----------------
   -- Write_Read --
   ----------------

   procedure Write_Read
     (Address  : I2C_Address;
      Data_Out : Storage_Array;
      Data_In  : out Storage_Array;
      Status   : out Bus_Status)
   is
      State : Progress;
   begin
      Start (Address);
      Send (Data_Out, Stop => False, State => State);
      if State = Going then
         Receive (Data_In, Restart => True, State => State);
      else
         Data_In := [others => 0];
      end if;
      Finish (State, Status);
   end Write_Read;

end RP_HAL.I2C;
