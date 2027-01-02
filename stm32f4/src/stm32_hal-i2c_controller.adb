--  SPDX-License-Identifier: Apache-2.0
--
with STM32_HAL.Clocks;

package body STM32_HAL.I2C_Controller
  with SPARK_Mode
is
   use STM32_PAC.I2C;
   use type HAL.Storage_Offset;

   procedure Enable_Clock is new Clocks.Enable_I2C (I);

   type Event is
     (Start_Sent,
      --  SB
      Address_Acknowledged,
      --  ADDR
      Byte_Received,
      --  RxNE
      Register_Empty,
      --  TxE
      Transfer_Finished
      --  BTF: both the data register and the shift register wait
     );

   procedure Wait (For_Event : Event; Status : out HAL.Bus_Status)
   with Always_Terminates;
   --  Also ends if there is an error

   procedure Begin_Transfer
     (Address : HAL.I2C_Address; Reading : Boolean; Status : out HAL.Bus_Status)
   with Always_Terminates;
   --  START and the address. Afterwards ADDR is set, and the clock of the bus
   --  waits until Clear_Address

   procedure Clear_Address
   with Inline, Always_Terminates;

   procedure Send (Data : HAL.Storage_Array; Status : in out HAL.Bus_Status)
   with
     Pre  =>
       Data'Length in HAL.Transfer_Length and then Status = HAL.Ok,
     Always_Terminates;
   --  Afterwards the last byte is acknowledged

   procedure Receive
     (Data : out HAL.Storage_Array; Status : in out HAL.Bus_Status)
   with
     Pre =>
       Data'Length in HAL.Transfer_Length and then Status = HAL.Ok,
     Always_Terminates;
   --  Including STOP

   procedure Finish (Status : in out HAL.Bus_Status)
   with Always_Terminates;
   --  Ends a transfer that had an error, and waits until the bus is free

   ---------------
   -- Configure --
   ---------------

   procedure Configure (Clock : Possible_Clock; Speed : Possible_Speed) is
      Megahertz : constant HAL.Hertz := Clock / 1_000_000;
   begin
      Enable_Clock;
      --  This also ends a transfer that a reset of the processor interrupted
      I.CR1 := (SWRST => Reset, others => <>);
      I.CR1 := (others => <>);
      I.CR2 :=
        (FREQ => STM32_PAC.Bits_6 (Megahertz), others => <>);
      if Speed <= 100_000 then
         --  High and low time are CCR cycles each, and at least 4. The rise
         --  time may be 1000 ns
         I.CCR :=
           (F_S    => Standard_K,
            CCR    =>
              STM32_PAC.Bits_12
                (HAL.Hertz'Max (4, (Clock + 2 * Speed - 1) / (2 * Speed))),
            others => <>);
         I.TRISE :=
           (TRISE => STM32_PAC.Bits_6 (Megahertz + 1), others => <>);
      else
         --  High time CCR cycles, low time 2 * CCR. The rise time may be 300
         --  ns
         I.CCR :=
           (F_S    => Fast,
            DUTY   => Duty2_1,
            CCR    =>
              STM32_PAC.Bits_12 ((Clock + 3 * Speed - 1) / (3 * Speed)),
            others => <>);
         I.TRISE :=
           (TRISE => STM32_PAC.Bits_6 (Megahertz * 300 / 1000 + 1),
            others => <>);
      end if;
      I.CR1 := (PE => Enabled, others => <>);
   end Configure;

   ----------
   -- Wait --
   ----------

   procedure Wait (For_Event : Event; Status : out HAL.Bus_Status) is
      Flags     : SR1_Register;
      Disturbed : Boolean := False;
   begin
      for Poll in 1 .. Polls loop
         Flags := I.SR1;
         if Flags.ARLO then
            Status := HAL.Arbitration_Lost;
            return;
         elsif Flags.AF then
            Status := HAL.No_Acknowledge;
            return;
         elsif Flags.BERR then
            --  The flag can come without a reason, and the transfer goes on:
            --  see the specification. Writing 0 clears a flag, and writing 1
            --  keeps it
            Disturbed := True;
            I.SR1 :=
              (BERR     => False,
               ARLO     => True,
               AF       => True,
               OVR      => True,
               PECERR   => True,
               TIMEOUT  => True,
               SMBALERT => True,
               others   => <>);
         elsif (case For_Event is
                  when Start_Sent => Flags.SB = Start,
                  when Address_Acknowledged => Flags.ADDR = Match,
                  when Byte_Received => Flags.RxNE = NotEmpty,
                  when Register_Empty => Flags.TxE = Empty,
                  when Transfer_Finished => Flags.BTF = Finished)
         then
            Status := HAL.Ok;
            return;
         end if;
      end loop;
      Status := (if Disturbed then HAL.Bus_Error else HAL.Timeout);
   end Wait;

   --------------------
   -- Begin_Transfer --
   --------------------

   procedure Begin_Transfer
     (Address : HAL.I2C_Address; Reading : Boolean; Status : out HAL.Bus_Status)
   is
      use type STM32_PAC.Bits_8;
   begin
      I.CR1 := (PE => Enabled, ACK => ACK, START => Start, others => <>);
      Wait (Start_Sent, Status);
      if Status = HAL.Ok then
         I.DR :=
           (DR     =>
              2 * STM32_PAC.Bits_8 (Address) + (if Reading then 1 else 0),
            others => <>);
         Wait (Address_Acknowledged, Status);
      end if;
   end Begin_Transfer;

   -------------------
   -- Clear_Address --
   -------------------

   procedure Clear_Address is
      Flags : SR1_Register;
      State : SR2_Register;
   begin
      --  Reading SR1 and then SR2 clears ADDR
      Flags := I.SR1;
      State := I.SR2;
      pragma Unreferenced (Flags, State);
   end Clear_Address;

   ----------
   -- Send --
   ----------

   procedure Send (Data : HAL.Storage_Array; Status : in out HAL.Bus_Status) is
   begin
      Clear_Address;
      for Item of Data loop
         Wait (Register_Empty, Status);
         exit when Status /= HAL.Ok;
         I.DR := (DR => STM32_PAC.Bits_8 (Item), others => <>);
      end loop;
      if Status = HAL.Ok then
         Wait (Transfer_Finished, Status);
      end if;
   end Send;

   -------------
   -- Receive --
   -------------

   procedure Receive
     (Data : out HAL.Storage_Array; Status : in out HAL.Bus_Status)
   is
      procedure Take (Index : HAL.Storage_Offset)
      with Pre => Index in Data'Range;

      procedure Take (Index : HAL.Storage_Offset) is
         Value : constant DR_Register := I.DR;
      begin
         Data (Index) := HAL.Storage_Element (Value.DR);
      end Take;

   begin
      Data := [others => 0];
      if Data'Length = 1 then
         --  The only byte gets no ACK. This must be known before ADDR is
         --  cleared
         I.CR1 := (PE => Enabled, ACK => NAK, others => <>);
         Clear_Address;
         I.CR1 := (PE => Enabled, STOP => Stop, others => <>);
         Wait (Byte_Received, Status);
         if Status = HAL.Ok then
            Take (Data'First);
         end if;

      elsif Data'Length = 2 then
         --  POS: ACK is for the byte after the one that comes now
         I.CR1 := (PE => Enabled, ACK => NAK, POS => Next, others => <>);
         Clear_Address;
         Wait (Transfer_Finished, Status);
         if Status = HAL.Ok then
            I.CR1 := (PE => Enabled, POS => Next, STOP => Stop, others => <>);
            Take (Data'First);
            Take (Data'Last);
         end if;

      else
         Clear_Address;
         for Index in Data'Range loop
            exit when Data'Last - Index < 3;
            Wait (Byte_Received, Status);
            if Status /= HAL.Ok then
               return;
            end if;
            Take (Index);
         end loop;
         --  Third last byte in DR, second last one in the shift register: the
         --  clock waits, so there is time to refuse the last one
         Wait (Transfer_Finished, Status);
         if Status = HAL.Ok then
            I.CR1 := (PE => Enabled, ACK => NAK, others => <>);
            Take (Data'Last - 2);
            Wait (Transfer_Finished, Status);
         end if;
         if Status = HAL.Ok then
            I.CR1 := (PE => Enabled, STOP => Stop, others => <>);
            Take (Data'Last - 1);
            Take (Data'Last);
         end if;
      end if;
   end Receive;

   ------------
   -- Finish --
   ------------

   procedure Finish (Status : in out HAL.Bus_Status) is
      State : SR2_Register;
   begin
      if Status not in HAL.Ok | HAL.Arbitration_Lost then
         --  After a lost arbitration, the bus belongs to another controller
         I.CR1 := (PE => Enabled, STOP => Stop, others => <>);
      end if;
      if Status /= HAL.Ok then
         --  Writing 0 clears a flag. Writing 1 to the others keeps them
         I.SR1 :=
           (BERR     => False,
            ARLO     => False,
            AF       => False,
            OVR      => False,
            PECERR   => True,
            TIMEOUT  => True,
            SMBALERT => True,
            others   => <>);
      end if;
      --  CR1 must not be written while STOP is on its way. Hardware clears MSL
      --  when it is sent
      for Poll in 1 .. Polls loop
         State := I.SR2;
         if not State.MSL then
            return;
         end if;
      end loop;
      --  Something holds the bus. A reset of the peripheral is the only way
      --  out
      if Status = HAL.Ok then
         Status := HAL.Timeout;
      end if;
   end Finish;

   -----------
   -- Write --
   -----------

   procedure Write
     (Address : HAL.I2C_Address;
      Data    : HAL.Storage_Array;
      Status  : out HAL.Bus_Status) is
   begin
      Begin_Transfer (Address, Reading => False, Status => Status);
      if Status = HAL.Ok then
         Send (Data, Status);
      end if;
      if Status = HAL.Ok then
         I.CR1 := (PE => Enabled, STOP => Stop, others => <>);
      end if;
      Finish (Status);
   end Write;

   ----------
   -- Read --
   ----------

   procedure Read
     (Address : HAL.I2C_Address;
      Data    : out HAL.Storage_Array;
      Status  : out HAL.Bus_Status) is
   begin
      Begin_Transfer (Address, Reading => True, Status => Status);
      if Status = HAL.Ok then
         Receive (Data, Status);
      else
         Data := [others => 0];
      end if;
      Finish (Status);
   end Read;

   ----------------
   -- Write_Read --
   ----------------

   procedure Write_Read
     (Address  : HAL.I2C_Address;
      Data_Out : HAL.Storage_Array;
      Data_In  : out HAL.Storage_Array;
      Status   : out HAL.Bus_Status) is
   begin
      Begin_Transfer (Address, Reading => False, Status => Status);
      if Status = HAL.Ok then
         Send (Data_Out, Status);
      end if;
      if Status = HAL.Ok then
         --  The same as a first START, but without a STOP before
         Begin_Transfer (Address, Reading => True, Status => Status);
      end if;
      if Status = HAL.Ok then
         Receive (Data_In, Status);
      else
         Data_In := [others => 0];
      end if;
      Finish (Status);
   end Write_Read;

end STM32_HAL.I2C_Controller;
