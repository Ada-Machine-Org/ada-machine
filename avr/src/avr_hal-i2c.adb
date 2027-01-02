--  SPDX-License-Identifier: Apache-2.0
--
with AVR_PAC.TWI;

package body AVR_HAL.I2C
  with SPARK_Mode
is
   use AVR_PAC;
   use type HAL.Bus_Status;
   use type Interfaces.Unsigned_8;

   --  TWS, the upper five bits of TWSR: the numbers of the data sheet, divided
   --  by 8. The package has no names for them.

   Bus_Error        : constant Bits_5 := Bits_5 (16#00# / 8);
   Started          : constant Bits_5 := Bits_5 (16#08# / 8);
   Started_Again    : constant Bits_5 := Bits_5 (16#10# / 8);
   Write_Accepted   : constant Bits_5 := Bits_5 (16#18# / 8);
   Write_Refused    : constant Bits_5 := Bits_5 (16#20# / 8);
   Data_Accepted    : constant Bits_5 := Bits_5 (16#28# / 8);
   Data_Refused     : constant Bits_5 := Bits_5 (16#30# / 8);
   Arbitration_Lost : constant Bits_5 := Bits_5 (16#38# / 8);
   Read_Accepted    : constant Bits_5 := Bits_5 (16#40# / 8);
   Read_Refused     : constant Bits_5 := Bits_5 (16#48# / 8);
   Received         : constant Bits_5 := Bits_5 (16#50# / 8);
   Received_Last    : constant Bits_5 := Bits_5 (16#58# / 8);

   procedure Configure (Clock : Clock_Hertz; Speed : Bus_Speed) is
      --  SCL = Clock / (16 + 2 * TWBR * 4 ** TWPS)
      Cycles : constant HAL.Hertz := (Clock - 1) / Speed + 1;
      --  For one bit, rounded up
      Half   : constant HAL.Hertz := (Cycles - 16 + 1) / 2;
   begin
      if Half <= 255 then
         TWI.TWSR := (TWPS => TWI.V1, others => <>);
         TWI.TWBR := Bits_8 (Half);
      elsif Half <= 4 * 255 then
         TWI.TWSR := (TWPS => TWI.V4, others => <>);
         TWI.TWBR := Bits_8 ((Half + 3) / 4);
      else
         TWI.TWSR := (TWPS => TWI.V64, others => <>);
         TWI.TWBR := Bits_8 ((Half + 63) / 64);
      end if;
      TWI.TWCR := (TWEN => True, others => <>);
   end Configure;

   procedure Wait (Status : out HAL.Bus_Status; State : out Bits_5)
   with Post => Status in HAL.Ok | HAL.Timeout;
   --  Until the TWI has done what it was told

   procedure Wait (Status : out HAL.Bus_Status; State : out Bits_5) is
   begin
      for Poll in 1 .. Polls loop
         declare
            Control : constant TWI.TWCR_Register := TWI.TWCR;
         begin
            if Control.TWINT then
               declare
                  Register : constant TWI.TWSR_Register := TWI.TWSR;
               begin
                  Status := HAL.Ok;
                  State := Register.TWS7_3;
                  return;
               end;
            end if;
         end;
      end loop;
      Status := HAL.Timeout;
      State := Bus_Error;
   end Wait;

   function Meaning (State : Bits_5) return HAL.Bus_Status
   is (case State is
         when Started
            | Started_Again
            | Write_Accepted
            | Data_Accepted
            | Read_Accepted
            | Received
            | Received_Last => HAL.Ok,
         when Write_Refused | Data_Refused | Read_Refused =>
           HAL.No_Acknowledge,
         when Arbitration_Lost => HAL.Arbitration_Lost,
         when others => HAL.Bus_Error);

   procedure Start
     (Address : HAL.I2C_Address;
      Reading : Boolean;
      Status  : out HAL.Bus_Status);
   --  START, or a repeated one, and the address

   procedure Start
     (Address : HAL.I2C_Address;
      Reading : Boolean;
      Status  : out HAL.Bus_Status)
   is
      State : Bits_5;
   begin
      --  Writing 1 clears TWINT, and then the TWI begins
      TWI.TWCR :=
        (TWINT => True, TWSTA => True, TWEN => True, others => <>);
      Wait (Status, State);
      if Status = HAL.Ok then
         Status := Meaning (State);
      end if;
      if Status = HAL.Ok then
         TWI.TWDR := 2 * Bits_8 (Address) + (if Reading then 1 else 0);
         TWI.TWCR := (TWINT => True, TWEN => True, others => <>);
         Wait (Status, State);
         if Status = HAL.Ok then
            Status := Meaning (State);
         end if;
      end if;
   end Start;

   procedure Send
     (Data : HAL.Storage_Array; Status : in out HAL.Bus_Status)
   with Pre => Data'Length in HAL.Transfer_Length;
   --  If Status is Ok. The same for Receive

   procedure Send
     (Data : HAL.Storage_Array; Status : in out HAL.Bus_Status)
   is
      State : Bits_5;
   begin
      for Element of Data loop
         exit when Status /= HAL.Ok;
         TWI.TWDR := Bits_8 (Element);
         TWI.TWCR := (TWINT => True, TWEN => True, others => <>);
         Wait (Status, State);
         if Status = HAL.Ok then
            Status := Meaning (State);
         end if;
      end loop;
   end Send;

   procedure Receive
     (Data : out HAL.Storage_Array; Status : in out HAL.Bus_Status)
   with Pre => Data'Length in HAL.Transfer_Length;

   procedure Receive
     (Data : out HAL.Storage_Array; Status : in out HAL.Bus_Status)
   is
      State : Bits_5;
      Byte  : Bits_8;
   begin
      Data := [others => 0];
      for I in Data'Range loop
         exit when Status /= HAL.Ok;
         --  No acknowledge after the last byte tells the device to stop
         TWI.TWCR :=
           (TWINT  => True,
            TWEN   => True,
            TWEA   => I /= Data'Last,
            others => <>);
         Wait (Status, State);
         if Status = HAL.Ok then
            Status := Meaning (State);
            Byte := TWI.TWDR;
            Data (I) := HAL.Storage_Element (Byte);
         end if;
      end loop;
   end Receive;

   procedure Finish (Status : in out HAL.Bus_Status);
   --  Releases the bus, after each kind of end

   procedure Finish (Status : in out HAL.Bus_Status) is
      Stopped : Boolean := False;
   begin
      case Status is
         when HAL.Ok | HAL.No_Acknowledge | HAL.Bus_Error =>
            --  After a bus error, this sends no STOP, but releases the lines.
            --  It does not set TWINT, and the next START must wait for it.
            TWI.TWCR :=
              (TWINT => True, TWSTO => True, TWEN => True, others => <>);
            for Poll in 1 .. Polls loop
               declare
                  Control : constant TWI.TWCR_Register := TWI.TWCR;
               begin
                  if not Control.TWSTO then
                     Stopped := True;
                     exit;
                  end if;
               end;
            end loop;
            if not Stopped then
               Status := HAL.Timeout;
            end if;

         when HAL.Arbitration_Lost =>
            --  The bus belongs to the other controller
            TWI.TWCR := (TWINT => True, TWEN => True, others => <>);

         when HAL.Timeout =>
            null;
      end case;

      if Status = HAL.Timeout then
         --  Switched off, the TWI ends whatever it did
         TWI.TWCR := (others => <>);
         TWI.TWCR := (TWEN => True, others => <>);
      end if;
   end Finish;

   procedure Write
     (Address : HAL.I2C_Address;
      Data    : HAL.Storage_Array;
      Status  : out HAL.Bus_Status) is
   begin
      Start (Address, Reading => False, Status => Status);
      Send (Data, Status);
      Finish (Status);
   end Write;

   procedure Read
     (Address : HAL.I2C_Address;
      Data    : out HAL.Storage_Array;
      Status  : out HAL.Bus_Status) is
   begin
      Start (Address, Reading => True, Status => Status);
      Receive (Data, Status);
      Finish (Status);
   end Read;

   procedure Write_Read
     (Address  : HAL.I2C_Address;
      Data_Out : HAL.Storage_Array;
      Data_In  : out HAL.Storage_Array;
      Status   : out HAL.Bus_Status) is
   begin
      Start (Address, Reading => False, Status => Status);
      Send (Data_Out, Status);
      if Status = HAL.Ok then
         Start (Address, Reading => True, Status => Status);
      end if;
      Receive (Data_In, Status);
      Finish (Status);
   end Write_Read;

end AVR_HAL.I2C;
