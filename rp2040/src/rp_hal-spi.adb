--  SPDX-License-Identifier: Apache-2.0

with RP_HAL.Resets;

package body RP_HAL.SPI
  with SPARK_Mode
is
   use RP_PAC;
   use type RP_PAC.Bits_16;

   FIFO_Size : constant := 8;

   function Rounded_Up (Value, By : Positive_Hertz) return Hertz
   is ((Value + By - 1) / By)
   with
     Pre  => By <= 254 and then Value <= 256 * By,
     Post => Rounded_Up'Result in 1 .. 256;

   ---------------
   -- Configure --
   ---------------

   procedure Configure (Clock, Speed : Positive_Hertz; Mode : SPI_Mode) is
      --  Chapter 4.4.3.4: the speed is Clock / (Prescaler * (1 + SCR)), and
      --  Prescaler is even
      Ratio     : constant Hertz :=
        Clock / Speed + (if Clock rem Speed = 0 then 0 else 1);
      Half      : constant Hertz := (Ratio + 511) / 512;
      Prescaler : constant Hertz := 2 * Half;
      Divider   : constant Hertz := Rounded_Up (Ratio, Prescaler);
   begin
      pragma Assert (Ratio <= 127 * 512);
      pragma Assert (Half in 1 .. 127);

      Resets.Restart (if Number = 0 then Resets.SPI0 else Resets.SPI1);

      U.SSPCR0 :=
        (DSS    => 7,
         SPO    => Mode in Mode_2 | Mode_3,
         SPH    => Mode in Mode_1 | Mode_3,
         SCR    => Bits_8 (Divider - 1),
         others => <>);
      U.SSPCPSR := (CPSDVSR => Bits_8 (Prescaler), others => <>);
      U.SSPCR1 := (SSE => True, others => <>);
   end Configure;

   ------------------
   -- Connect_Pins --
   ------------------

   procedure Connect_Pins (RX, SCK, TX : Pins.Pin_Number) is
   begin
      Pins.Connect (RX, Pins.SPI);
      Pins.Connect (SCK, Pins.SPI);
      Pins.Connect (TX, Pins.SPI);
   end Connect_Pins;

   --------------
   -- Transfer --
   --------------

   procedure Transfer
     (Data_Out : Storage_Array;
      Data_In  : out Storage_Array;
      Status   : out Bus_Status)
   is
      Sent     : Storage_Count := 0;
      Received : Storage_Count := 0;
      Polls    : Natural := 0;
   begin
      Data_In := [others => 0];
      Status := Ok;

      while Received < Data_Out'Length loop
         pragma Loop_Invariant (Sent in Received .. Data_Out'Length);
         pragma Loop_Invariant (Polls < Max_Polls);

         declare
            Flags : constant RP_PAC.SPI.SSPSR_Register := U.SSPSR;
         begin
            --  Receiving first: if the FIFO for it is full, a byte is lost. And
            --  never more bytes on the way than it can take
            if Flags.RNE and then Received < Sent then
               declare
                  Value : constant RP_PAC.SPI.SSPDR_Register := U.SSPDR;
               begin
                  Data_In (Data_In'First + Received) :=
                    Storage_Element (Value.DATA and 16#FF#);
                  Received := Received + 1;
                  Polls := 0;
               end;

            elsif Flags.TNF
              and then Sent < Data_Out'Length
              and then Sent - Received < FIFO_Size
            then
               U.SSPDR :=
                 (DATA   => Bits_16 (Data_Out (Data_Out'First + Sent)),
                  others => <>);
               Sent := Sent + 1;

            else
               Polls := Polls + 1;
               if Polls = Max_Polls then
                  Status := Timeout;
                  return;
               end if;
            end if;
         end;
      end loop;

      --  The last byte arrives half a clock before the clock is at rest
      for Poll in 1 .. Max_Polls loop
         declare
            Flags : constant RP_PAC.SPI.SSPSR_Register := U.SSPSR;
         begin
            if not Flags.BSY then
               return;
            end if;
         end;
      end loop;
      Status := Timeout;
   end Transfer;

end RP_HAL.SPI;
