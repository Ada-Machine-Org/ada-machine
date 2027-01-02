--  SPDX-License-Identifier: Apache-2.0
--
with SAMD_HAL.SERCOM_Data;
with SAMD_HAL.SERCOM_Values;
with SAMD_PAC;

package body SAMD_HAL.I2C
  with SPARK_Mode
is
   use SAMD_PAC.SERCOM;
   use type HAL.Bus_Status;
   use type SAMD_PAC.Bits_11;

   package Data_Register is new SAMD_HAL.SERCOM_Data (U);

   --  Values of CTRLB.CMD: table 36-4. The package has no names for them.
   Command_Read : constant SAMD_PAC.Bits_2 := 2;
   Command_Stop : constant SAMD_PAC.Bits_2 := 3;

   type Direction is (Writing, Reading);

   procedure Wait_Synchronized (Status : out HAL.Bus_Status)
   with Post => Status in HAL.Ok | HAL.Timeout;
   --  Until the SERCOM has taken over what was written (chapter 36.6.6)

   procedure Wait_Idle (Status : out HAL.Bus_Status);
   --  Until the bus is free

   procedure Wait_Step (Status : out HAL.Bus_Status);
   --  Until the address or a byte is over

   procedure Start
     (Address  : HAL.I2C_Address;
      Towards  : Direction;
      Repeated : Boolean;
      Status   : out HAL.Bus_Status);
   --  START and the address. If nobody answers, also STOP.

   procedure Command
     (Code   : SAMD_PAC.Bits_2;
      Refuse : Boolean;
      Status : in out HAL.Bus_Status);
   --  Refuse: answer the byte that came with NACK. Keeps a Status that is not
   --  Ok

   procedure Send (Data : HAL.Storage_Array; Status : out HAL.Bus_Status);

   procedure Receive
     (Data : out HAL.Storage_Array; Status : out HAL.Bus_Status)
   with Pre => Data'Length in HAL.Transfer_Length;
   --  The first byte is on the way already. Ends with STOP.

   procedure Wait_Synchronized (Status : out HAL.Bus_Status) is
   begin
      for Poll in 1 .. Poll_Limit loop
         declare
            Busy : constant I2CM_SYNCBUSY_Register := U.I2CM_SYNCBUSY;
         begin
            if not (Busy.SWRST or Busy.ENABLE or Busy.SYSOP) then
               Status := HAL.Ok;
               return;
            end if;
         end;
      end loop;
      Status := HAL.Timeout;
   end Wait_Synchronized;

   procedure Wait_Idle (Status : out HAL.Bus_Status) is
   begin
      for Poll in 1 .. Poll_Limit loop
         declare
            State : constant I2CM_STATUS_Register := U.I2CM_STATUS;
         begin
            if SAMD_HAL.SERCOM_Values.Is_Idle (State) then
               Status := HAL.Ok;
               return;
            end if;
         end;
      end loop;
      Status := HAL.Timeout;
   end Wait_Idle;

   procedure Wait_Step (Status : out HAL.Bus_Status) is
   begin
      for Poll in 1 .. Poll_Limit loop
         declare
            Flags : constant I2CM_INTFLAG_Register := U.I2CM_INTFLAG;
            State : I2CM_STATUS_Register;
         begin
            if Flags.MB or Flags.SB then
               State := U.I2CM_STATUS;
               --  A bus error sets ARBLOST, too, so it comes first
               if State.BUSERR or State.ARBLOST then
                  --  The bus does not belong to this controller any more
                  U.I2CM_INTFLAG := (MB => True, others => <>);
                  Status :=
                    (if State.BUSERR
                     then HAL.Bus_Error
                     else HAL.Arbitration_Lost);
               elsif State.RXNACK then
                  Status := HAL.No_Acknowledge;
               else
                  Status := HAL.Ok;
               end if;
               return;
            end if;
         end;
      end loop;
      Status := HAL.Timeout;
   end Wait_Step;

   procedure Command
     (Code   : SAMD_PAC.Bits_2;
      Refuse : Boolean;
      Status : in out HAL.Bus_Status)
   is
      Taken_Over : HAL.Bus_Status;
   begin
      U.I2CM_CTRLB := (CMD => Code, ACKACT => Refuse, others => <>);
      Wait_Synchronized (Taken_Over);
      if Status = HAL.Ok then
         Status := Taken_Over;
      end if;
   end Command;

   procedure Start
     (Address  : HAL.I2C_Address;
      Towards  : Direction;
      Repeated : Boolean;
      Status   : out HAL.Bus_Status) is
   begin
      --  Writing ADDR while the bus is busy would start the transfer at any
      --  time later, also after the limit
      if not Repeated then
         Wait_Idle (Status);
         if Status /= HAL.Ok then
            return;
         end if;
      end if;
      U.I2CM_ADDR :=
        (ADDR   =>
           2 * SAMD_PAC.Bits_11 (Address)
           + (if Towards = Reading then 1 else 0),
         others => <>);
      Wait_Synchronized (Status);
      if Status = HAL.Ok then
         Wait_Step (Status);
      end if;
      if Status = HAL.No_Acknowledge then
         Command (Command_Stop, Refuse => True, Status => Status);
      end if;
   end Start;

   procedure Send (Data : HAL.Storage_Array; Status : out HAL.Bus_Status) is
   begin
      Status := HAL.Ok;
      for Element of Data loop
         Data_Register.Put_I2C (Element);
         Wait_Synchronized (Status);
         if Status = HAL.Ok then
            Wait_Step (Status);
         end if;
         if Status = HAL.No_Acknowledge then
            Command (Command_Stop, Refuse => True, Status => Status);
         end if;
         exit when Status /= HAL.Ok;
      end loop;
   end Send;

   procedure Receive
     (Data : out HAL.Storage_Array; Status : out HAL.Bus_Status) is
   begin
      Data := [others => 0];
      Status := HAL.Ok;
      for I in Data'Range loop
         --  The byte has come, and the controller holds SCL low
         Data_Register.Get_I2C (Data (I));
         if I = Data'Last then
            Command (Command_Stop, Refuse => True, Status => Status);
         else
            Command (Command_Read, Refuse => False, Status => Status);
            if Status = HAL.Ok then
               Wait_Step (Status);
            end if;
         end if;
         exit when Status /= HAL.Ok;
      end loop;
   end Receive;

   procedure Configure
     (Clock  : HAL.Positive_Hertz;
      Speed  : Bus_Speed;
      Status : out HAL.Bus_Status)
   is
      subtype Cycles is HAL.Hertz range 10 .. 510;
      Both    : constant Cycles := (Clock - 1) / Speed + 1 - 10;
      --  Of the clock, for one period of SCL. The SERCOM itself adds 5 to the
      --  low and 5 to the high time: chapter 36.6.2.4.1
      Low     : constant HAL.Hertz range 1 .. 255 :=
        (if Speed <= 100_000
         then Both - Both / 2
         else HAL.Hertz'Min ((Both + 10) * 2 / 3 - 5, 255));
      --  The fast modes want the low time about twice as long as the high time
      Control : I2CM_CTRLA_Register;
   begin
      --  A reset that still waits for the clock must not be disturbed
      Wait_Synchronized (Status);
      if Status /= HAL.Ok then
         return;
      end if;
      U.I2CM_CTRLA := (SWRST => True, others => <>);
      Wait_Synchronized (Status);
      if Status /= HAL.Ok then
         return;
      end if;

      Control :=
        (MODE    => MODE_I2C_MASTER,
         SPEED   =>
           (if Speed <= 400_000
            then SPEED_STANDARD_AND_FAST_MODE
            else SPEED_FASTPLUS_MODE),
         SDAHOLD => (if Speed <= 400_000 then SDAHOLD_450NS else SDAHOLD_75NS),
         others  => <>);
      U.I2CM_CTRLA := Control;
      U.I2CM_BAUD :=
        (BAUDLOW => SAMD_PAC.Bits_8 (Low),
         BAUD    => SAMD_PAC.Bits_8 (Both - Low),
         others  => <>);

      --  These registers can only be written while ENABLE is not set
      Control.ENABLE := True;
      U.I2CM_CTRLA := Control;
      Wait_Synchronized (Status);
      if Status /= HAL.Ok then
         return;
      end if;

      --  The SERCOM does not know the state of the bus after the start, and
      --  does nothing until it does
      U.I2CM_STATUS := SAMD_HAL.SERCOM_Values.Bus_Idle;
      Wait_Synchronized (Status);
   end Configure;

   procedure Write
     (Address : HAL.I2C_Address;
      Data    : HAL.Storage_Array;
      Status  : out HAL.Bus_Status) is
   begin
      Start (Address, Writing, Repeated => False, Status => Status);
      if Status = HAL.Ok then
         Send (Data, Status);
      end if;
      if Status = HAL.Ok then
         Command (Command_Stop, Refuse => False, Status => Status);
      end if;
   end Write;

   procedure Read
     (Address : HAL.I2C_Address;
      Data    : out HAL.Storage_Array;
      Status  : out HAL.Bus_Status) is
   begin
      Start (Address, Reading, Repeated => False, Status => Status);
      if Status = HAL.Ok then
         Receive (Data, Status);
      else
         Data := [others => 0];
      end if;
   end Read;

   procedure Write_Read
     (Address  : HAL.I2C_Address;
      Data_Out : HAL.Storage_Array;
      Data_In  : out HAL.Storage_Array;
      Status   : out HAL.Bus_Status) is
   begin
      Start (Address, Writing, Repeated => False, Status => Status);
      if Status = HAL.Ok then
         Send (Data_Out, Status);
      end if;
      if Status = HAL.Ok then
         Start (Address, Reading, Repeated => True, Status => Status);
      end if;
      if Status = HAL.Ok then
         Receive (Data_In, Status);
      else
         Data_In := [others => 0];
      end if;
   end Write_Read;

end SAMD_HAL.I2C;
