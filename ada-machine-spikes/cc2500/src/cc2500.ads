--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  CC2500 -- portable driver for TI's CC2500 2.4 GHz transceiver, the
--  receiver chip of the RX-F801 (spike 5). It knows the chip: header bytes,
--  registers, strobes, FIFOs, calibration. It knows no radio protocol:
--  which values go into the registers is the protocol's business
--  (FrSky_D8.Receiver).
--
--  Not over Machine.Regmap.Generic_Device, unlike the BME280: strobes are
--  one-byte transactions, addresses 16#30# .. 16#3D# mean a strobe or a
--  status register depending on the burst bit, and the FIFO is read through
--  one address without increment. The register-map contract has none of it.
--
--  Every procedure chains on Status (README §7.1): it does nothing unless
--  Status is Ok on entry.
with Machine; use Machine;
with Machine.Blocking.Generic_SPI_Master, Machine.Blocking.Generic_Delays;
with Machine.SPI.Generic_Chip_Select;
generic
   with package Bus  is new Machine.Blocking.Generic_SPI_Master (<>);
   with package CS   is new Machine.SPI.Generic_Chip_Select (<>);
   with package Wait is new Machine.Blocking.Generic_Delays (<>);
package CC2500
  with SPARK_Mode
is
   type Device_Status is
     (Ok,
      Not_Found,       --  something else, or nothing, answers on the bus
      Bus_Fault,
      Timed_Out);

   --  Configuration registers (datasheet, "Configuration Registers").
   type Register is
     (IOCFG2, IOCFG1, IOCFG0, FIFOTHR, SYNC1, SYNC0, PKTLEN, PKTCTRL1,
      PKTCTRL0, ADDR, CHANNR, FSCTRL1, FSCTRL0, FREQ2, FREQ1, FREQ0,
      MDMCFG4, MDMCFG3, MDMCFG2, MDMCFG1, MDMCFG0, DEVIATN, MCSM2, MCSM1,
      MCSM0, FOCCFG, BSCFG, AGCCTRL2, AGCCTRL1, AGCCTRL0, WOREVT1, WOREVT0,
      WORCTRL, FREND1, FREND0, FSCAL3, FSCAL2, FSCAL1, FSCAL0, RCCTRL1,
      RCCTRL0, FSTEST, PTEST, AGCTEST, TEST2, TEST1, TEST0);

   --  Command strobes.
   type Strobe is
     (SRES, SFSTXON, SXOFF, SCAL, SRX, STX, SIDLE, SWOR, SPWD, SFRX, SFTX,
      SWORRST, SNOP);
   for Strobe use
     (SRES => 16#30#, SFSTXON => 16#31#, SXOFF => 16#32#, SCAL => 16#33#,
      SRX  => 16#34#, STX     => 16#35#, SIDLE => 16#36#, SWOR => 16#38#,
      SPWD => 16#39#, SFRX    => 16#3A#, SFTX  => 16#3B#,
      SWORRST => 16#3C#, SNOP => 16#3D#);

   --  Bit fields, whose meaning depends on the register: modular, so that
   --  they can be masked.
   type Register_Value is new Byte;
   type Setting is record
      Reg   : Register;
      Value : Register_Value;
   end record;
   type Settings is array (Positive range <>) of Setting;

   --  Reset the chip and check that it is a CC2500 (Not_Found otherwise).
   --  Afterwards it is idle with its registers at their reset values.
   --  Takes about 1.2 ms.
   procedure Initialize (Status : in out Device_Status);

   procedure Write (Reg : Register; Value : Register_Value;
                    Status : in out Device_Status);
   procedure Read  (Reg : Register; Value : out Register_Value;
                    Status : in out Device_Status);
   procedure Configure (List : Settings; Status : in out Device_Status);
   procedure Command (S : Strobe; Status : in out Device_Status);

   --  The types of one-byte values state their size: left to itself, the
   --  compiler takes two bytes each on AVR.

   --  With address check enabled (PKTCTRL1), only packets for this address
   --  are received.
   type Address is range 0 .. 255 with Size => 8;
   procedure Set_Address (To : Address; Status : in out Device_Status);

   --  Added to the carrier frequency, to make up for the crystals' errors;
   --  in units of the crystal frequency / 2 ** 14, 1.6 kHz at 26 MHz.
   type Frequency_Offset is range -128 .. 127 with Size => 8;
   procedure Set_Frequency_Offset (To     : Frequency_Offset;
                                   Status : in out Device_Status);

   --  Output power for transmission: entry 0 of PATABLE. Codes from a table
   --  (datasheet, "Output Power Programming"), not in the order of power.
   type Power_Code is range 0 .. 255 with Size => 8;
   Full_Power : constant Power_Code := 16#FF#;                   --  +1 dBm
   procedure Set_Power (Code : Power_Code; Status : in out Device_Status);

   --  The FIFOs hold 64 bytes each; how much is in them is the caller's to
   --  know, from the packet format or a GDO pin.
   subtype FIFO_Length is Positive range 1 .. 64;
   procedure Read_FIFO  (Data : out Byte_Array;
                         Status : in out Device_Status)
     with Pre => Data'Length in FIFO_Length;
   procedure Write_FIFO (Data : Byte_Array;
                         Status : in out Device_Status)
     with Pre => Data'Length in FIFO_Length;

   --  Fast hopping (datasheet, "Frequency Hopping and Multi-Channel
   --  Systems"): calibrate each channel once, keep the result, and restore
   --  it on every hop, instead of waiting 0.7 ms per hop.
   type Calibration is private;
   No_Calibration : constant Calibration;

   --  The channel's frequency follows from FREQ and the spacing in MDMCFG.
   type Channel_Number is range 0 .. 255 with Size => 8;

   --  Both leave the chip idle on Channel. Calibrate takes about 1 ms.
   procedure Calibrate (Channel : Channel_Number; Result : out Calibration;
                        Status : in out Device_Status);
   procedure Tune (Channel : Channel_Number; Using : Calibration;
                   Status : in out Device_Status);

   --  The status byte the chip appends to a packet, as signal strength.
   --  The datasheet's offset depends on the data rate (69 .. 72 dB).
   type Signal_Code is range 0 .. 255 with Size => 8;
   type dBm is range -136 .. -8;
   function Signal_Strength (Code : Signal_Code) return dBm is
     (dBm ((if Code >= 128 then Integer (Code) - 256
            else Integer (Code)) / 2 - 72));

   --  For tests of the chip itself.

   --  Status registers (datasheet, "Status Register Details").
   type Status_Register is
     (PARTNUM, VERSION, FREQEST, LQI, RSSI, MARCSTATE, WORTIME1, WORTIME0,
      PKTSTATUS, VCO_VC_DAC, TXBYTES, RXBYTES, RCCTRL1_STATUS,
      RCCTRL0_STATUS);
   --  Registers that the radio changes meanwhile can come out wrong, though
   --  rarely: read them again until two values agree.
   procedure Read (Reg : Status_Register; Value : out Register_Value;
                   Status : in out Device_Status);

   --  A command, and the status byte that the chip sends back meanwhile.
   type Status_Byte is new Byte;
   procedure Command (S : Strobe; Answer : out Status_Byte;
                      Status : in out Device_Status);

   --  The whole PATABLE.
   type Power_Table is array (Address range 0 .. 7) of Power_Code;
   procedure Write_Power_Table (Data : Power_Table;
                                Status : in out Device_Status);
   procedure Read_Power_Table (Data : out Power_Table;
                               Status : in out Device_Status);

private
   type Calibration is record
      F3, F2, F1 : Register_Value := 0;
   end record;
   No_Calibration : constant Calibration := (others => 0);
end CC2500;
