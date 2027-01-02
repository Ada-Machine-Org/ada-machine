--  SPDX-License-Identifier: Apache-2.0
--
with SAMD_HAL.SERCOM_Data;
with SAMD_PAC;

package body SAMD_HAL.SPI
  with SPARK_Mode
is
   use SAMD_PAC.SERCOM;
   use type HAL.Bus_Status;

   package Data_Register is new SAMD_HAL.SERCOM_Data (U);

   type Event is (Space, Received, Sent);

   procedure Wait_Synchronized (Status : out HAL.Bus_Status)
   with Post => Status in HAL.Ok | HAL.Timeout;
   --  Until the SERCOM has taken over what was written (chapter 35.6.6)

   procedure Wait_For (What : Event; Status : out HAL.Bus_Status)
   with Post => Status in HAL.Ok | HAL.Timeout;

   procedure Wait_Synchronized (Status : out HAL.Bus_Status) is
   begin
      for Poll in 1 .. Poll_Limit loop
         declare
            Busy : constant SPIM_SYNCBUSY_Register := U.SPIM_SYNCBUSY;
         begin
            if not (Busy.SWRST or Busy.ENABLE or Busy.CTRLB) then
               Status := HAL.Ok;
               return;
            end if;
         end;
      end loop;
      Status := HAL.Timeout;
   end Wait_Synchronized;

   procedure Wait_For (What : Event; Status : out HAL.Bus_Status) is
   begin
      for Poll in 1 .. Poll_Limit loop
         declare
            Flags : constant SPIM_INTFLAG_Register := U.SPIM_INTFLAG;
         begin
            if (case What is
                  when Space    => Flags.DRE,
                  when Received => Flags.RXC,
                  when Sent     => Flags.TXC)
            then
               Status := HAL.Ok;
               return;
            end if;
         end;
      end loop;
      Status := HAL.Timeout;
   end Wait_For;

   procedure Configure
     (Clock, Speed : HAL.Positive_Hertz;
      Mode         : HAL.SPI_Mode;
      Status       : out HAL.Bus_Status)
   is
      Divider : constant HAL.Hertz range 0 .. 255 := (Clock - 1) / (2 * Speed);
      --  Clock / (2 * Speed) - 1, rounded up: table 33-2
      Control : SPIM_CTRLA_Register;
   begin
      --  A reset that still waits for the clock must not be disturbed
      Wait_Synchronized (Status);
      if Status /= HAL.Ok then
         return;
      end if;
      U.SPIM_CTRLA := (SWRST => True, others => <>);
      Wait_Synchronized (Status);
      if Status /= HAL.Ok then
         return;
      end if;

      Control :=
        (MODE   => MODE_SPI_MASTER,
         DOPO   => Output_Pads,
         DIPO   => Input_Pad,
         CPOL   =>
           (if Mode in HAL.Mode_2 | HAL.Mode_3 then IDLE_HIGH else IDLE_LOW),
         CPHA   =>
           (if Mode in HAL.Mode_1 | HAL.Mode_3
            then TRAILING_EDGE
            else LEADING_EDGE),
         DORD   => MSB,
         others => <>);
      U.SPIM_CTRLA := Control;
      U.SPIM_CTRLB := (RXEN => True, others => <>);
      U.SPIM_BAUD := SAMD_PAC.Bits_8 (Divider);

      --  These registers can only be written while ENABLE is not set
      Control.ENABLE := True;
      U.SPIM_CTRLA := Control;
      Wait_Synchronized (Status);
   end Configure;

   procedure Transfer
     (Data_Out : HAL.Storage_Array;
      Data_In  : out HAL.Storage_Array;
      Status   : out HAL.Bus_Status) is
   begin
      Data_In := [others => 0];
      Status := HAL.Ok;
      --  One byte after the other: so the receiver can't overflow, also when
      --  an interrupt takes long
      for I in Data_Out'Range loop
         Wait_For (Space, Status);
         exit when Status /= HAL.Ok;
         Data_Register.Put_SPI (Data_Out (I));
         Wait_For (Received, Status);
         exit when Status /= HAL.Ok;
         Data_Register.Get_SPI (Data_In (Data_In'First + (I - Data_Out'First)));
      end loop;
      if Status = HAL.Ok then
         --  The last bit comes half a period before the end of the clock
         Wait_For (Sent, Status);
      end if;
   end Transfer;

end SAMD_HAL.SPI;
