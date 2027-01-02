--  SPDX-License-Identifier: Apache-2.0
--
with STM32_HAL.Clocks;
with STM32_PAC;

package body STM32_HAL.SPI_Controller
  with SPARK_Mode
is
   use STM32_HAL.SPI_Registers;
   use type STM32_PAC.Bits_16;
   use type HAL.Bus_Status;

   procedure Enable_Clock is new Clocks.Enable_SPI (S);

   type Event is (Can_Send, Byte_Received, Idle);

   procedure Wait (For_Event : Event; Status : out HAL.Bus_Status)
   with Always_Terminates;

   function Prescaler (Clock, Speed : HAL.Positive_Hertz) return BR_Field
   with Pre => Clock / 256 < Speed;
   --  The smallest one that is slow enough

   ---------------
   -- Prescaler --
   ---------------

   function Prescaler (Clock, Speed : HAL.Positive_Hertz) return BR_Field is
      Rate : HAL.Hertz := (Clock - 1) / 2 + 1;
      --  Rounded up, so that the result is never too fast
   begin
      for Choice in Div2 .. Div128 loop
         if Rate <= Speed then
            return Choice;
         end if;
         Rate := Rate / 2 + Rate mod 2;
      end loop;
      return Div256;
   end Prescaler;

   ---------------
   -- Configure --
   ---------------

   procedure Configure
     (Clock : HAL.Positive_Hertz;
      Speed : HAL.Positive_Hertz;
      Mode  : HAL.SPI_Mode)
   is
      Setup : CR1_Register :=
        (MSTR   => Master,
         BR     => Prescaler (Clock, Speed),
         CPOL   =>
           (case Mode is
              when HAL.Mode_0 | HAL.Mode_1 => IdleLow,
              when HAL.Mode_2 | HAL.Mode_3 => IdleHigh),
         CPHA   =>
           (case Mode is
              when HAL.Mode_0 | HAL.Mode_2 => FirstEdge,
              when HAL.Mode_1 | HAL.Mode_3 => SecondEdge),
         SSM    => Enabled,
         SSI    => SlaveNotSelected,
         --  Without these two, a low level at NSS would end the controller
         --  mode
         others => <>);
   begin
      Enable_Clock;
      S.CR1 := (others => <>);
      S.CR2 := (others => <>);
      S.CR1 := Setup;
      --  Mode and speed must not change while SPE is set, so it is a second
      --  write
      Setup.SPE := Enabled;
      S.CR1 := Setup;
   end Configure;

   ----------
   -- Wait --
   ----------

   procedure Wait (For_Event : Event; Status : out HAL.Bus_Status) is
      Flags : SR_Register;
   begin
      for Poll in 1 .. Polls loop
         Flags := S.SR;
         if (case For_Event is
               when Can_Send => Flags.TXE = Empty,
               when Byte_Received => Flags.RXNE = NotEmpty,
               when Idle => Flags.BSY = NotBusy)
         then
            Status := HAL.Ok;
            return;
         end if;
      end loop;
      Status := HAL.Timeout;
   end Wait;

   --------------
   -- Transfer --
   --------------

   procedure Transfer
     (Data_Out : HAL.Storage_Array;
      Data_In  : out HAL.Storage_Array;
      Status   : out HAL.Bus_Status)
   is
      Word : STM32_PAC.Bits_16;
   begin
      Data_In := [others => 0];
      Status := HAL.Ok;
      --  One byte after the other: the next one is sent when the last one was
      --  read, so nothing can be lost
      for Offset in 0 .. Data_Out'Length - 1 loop
         Wait (Can_Send, Status);
         exit when Status /= HAL.Ok;
         S.DR :=
           STM32_PAC.Bits_16
             (Data_Out (Data_Out'First + HAL.Storage_Offset (Offset)));
         Wait (Byte_Received, Status);
         exit when Status /= HAL.Ok;
         Word := S.DR;
         Data_In (Data_In'First + HAL.Storage_Offset (Offset)) :=
           HAL.Storage_Element (Word mod 2**8);
      end loop;
      --  RXNE comes half a bit before the end. The manual wants TXE first,
      --  and then BSY: TXE is set for long when the last byte has been
      --  received
      if Status = HAL.Ok then
         Wait (Idle, Status);
      end if;
   end Transfer;

end STM32_HAL.SPI_Controller;
