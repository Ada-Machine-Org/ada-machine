--  SPDX-License-Identifier: Apache-2.0
--
with STM32_HAL.Clocks;

package body STM32_HAL.DMA_Stream
  with SPARK_Mode
is
   use STM32_PAC.DMA;

   procedure Enable_DMA is new Clocks.Enable_DMA (D);

   --  The registers of a stream have its number in their names, and there is
   --  no array of them. The types are the same for all streams, so the choice
   --  of the register is only in these small subprograms. The compiler knows
   --  Number, so one line of each remains.

   procedure Read_Control (Value : out ST0_CR_Register)
   with Inline;
   procedure Write_Control (Value : ST0_CR_Register)
   with Inline;
   procedure Write_Buffer_Control (Value : ST0_FCR_Register)
   with Inline;
   procedure Write_Length (Value : ST0_NDTR_Register)
   with Inline;
   procedure Write_Peripheral (Value : STM32_PAC.Bits_32)
   with Inline;
   procedure Write_Memory (Value : STM32_PAC.Bits_32)
   with Inline;

   procedure Start
     (Control    : ST0_CR_Register;
      Buffered   : Boolean;
      Peripheral : Integer_Address;
      Memory     : Integer_Address;
      Length     : HAL.Transfer_Length);
   --  Control is without EN

   ------------------
   -- Read_Control --
   ------------------

   procedure Read_Control (Value : out ST0_CR_Register) is
   begin
      case Number is
         when 0 => Value := D.ST0_CR;
         when 1 => Value := D.ST1_CR;
         when 2 => Value := D.ST2_CR;
         when 3 => Value := D.ST3_CR;
         when 4 => Value := D.ST4_CR;
         when 5 => Value := D.ST5_CR;
         when 6 => Value := D.ST6_CR;
         when 7 => Value := D.ST7_CR;
      end case;
   end Read_Control;

   -------------------
   -- Write_Control --
   -------------------

   procedure Write_Control (Value : ST0_CR_Register) is
   begin
      case Number is
         when 0 => D.ST0_CR := Value;
         when 1 => D.ST1_CR := Value;
         when 2 => D.ST2_CR := Value;
         when 3 => D.ST3_CR := Value;
         when 4 => D.ST4_CR := Value;
         when 5 => D.ST5_CR := Value;
         when 6 => D.ST6_CR := Value;
         when 7 => D.ST7_CR := Value;
      end case;
   end Write_Control;

   --------------------------
   -- Write_Buffer_Control --
   --------------------------

   procedure Write_Buffer_Control (Value : ST0_FCR_Register) is
   begin
      case Number is
         when 0 => D.ST0_FCR := Value;
         when 1 => D.ST1_FCR := Value;
         when 2 => D.ST2_FCR := Value;
         when 3 => D.ST3_FCR := Value;
         when 4 => D.ST4_FCR := Value;
         when 5 => D.ST5_FCR := Value;
         when 6 => D.ST6_FCR := Value;
         when 7 => D.ST7_FCR := Value;
      end case;
   end Write_Buffer_Control;

   ------------------
   -- Write_Length --
   ------------------

   procedure Write_Length (Value : ST0_NDTR_Register) is
   begin
      case Number is
         when 0 => D.ST0_NDTR := Value;
         when 1 => D.ST1_NDTR := Value;
         when 2 => D.ST2_NDTR := Value;
         when 3 => D.ST3_NDTR := Value;
         when 4 => D.ST4_NDTR := Value;
         when 5 => D.ST5_NDTR := Value;
         when 6 => D.ST6_NDTR := Value;
         when 7 => D.ST7_NDTR := Value;
      end case;
   end Write_Length;

   ----------------------
   -- Write_Peripheral --
   ----------------------

   procedure Write_Peripheral (Value : STM32_PAC.Bits_32) is
   begin
      case Number is
         when 0 => D.ST0_PAR := Value;
         when 1 => D.ST1_PAR := Value;
         when 2 => D.ST2_PAR := Value;
         when 3 => D.ST3_PAR := Value;
         when 4 => D.ST4_PAR := Value;
         when 5 => D.ST5_PAR := Value;
         when 6 => D.ST6_PAR := Value;
         when 7 => D.ST7_PAR := Value;
      end case;
   end Write_Peripheral;

   ------------------
   -- Write_Memory --
   ------------------

   procedure Write_Memory (Value : STM32_PAC.Bits_32) is
   begin
      case Number is
         when 0 => D.ST0_M0AR := Value;
         when 1 => D.ST1_M0AR := Value;
         when 2 => D.ST2_M0AR := Value;
         when 3 => D.ST3_M0AR := Value;
         when 4 => D.ST4_M0AR := Value;
         when 5 => D.ST5_M0AR := Value;
         when 6 => D.ST6_M0AR := Value;
         when 7 => D.ST7_M0AR := Value;
      end case;
   end Write_Memory;

   -----------------
   -- Clear_Flags --
   -----------------

   procedure Clear_Flags is
   begin
      case Number is
         when 0 =>
            D.LIFCR :=
              (CFEIF0  => CFEIF0_Clear,
               CDMEIF0 => CDMEIF0_Clear,
               CTEIF0  => CTEIF0_Clear,
               CHTIF0  => CHTIF0_Clear,
               CTCIF0  => CTCIF0_Clear,
               others  => <>);
         when 1 =>
            D.LIFCR :=
              (CFEIF1  => CFEIF1_Clear,
               CDMEIF1 => CDMEIF1_Clear,
               CTEIF1  => CTEIF1_Clear,
               CHTIF1  => CHTIF1_Clear,
               CTCIF1  => CTCIF1_Clear,
               others  => <>);
         when 2 =>
            D.LIFCR :=
              (CFEIF2  => CFEIF2_Clear,
               CDMEIF2 => CDMEIF2_Clear,
               CTEIF2  => CTEIF2_Clear,
               CHTIF2  => CHTIF2_Clear,
               CTCIF2  => CTCIF2_Clear,
               others  => <>);
         when 3 =>
            D.LIFCR :=
              (CFEIF3  => CFEIF3_Clear,
               CDMEIF3 => CDMEIF3_Clear,
               CTEIF3  => CTEIF3_Clear,
               CHTIF3  => CHTIF3_Clear,
               CTCIF3  => CTCIF3_Clear,
               others  => <>);
         when 4 =>
            D.HIFCR :=
              (CFEIF4  => CFEIF4_Clear,
               CDMEIF4 => CDMEIF4_Clear,
               CTEIF4  => CTEIF4_Clear,
               CHTIF4  => CHTIF4_Clear,
               CTCIF4  => CTCIF4_Clear,
               others  => <>);
         when 5 =>
            D.HIFCR :=
              (CFEIF5  => CFEIF5_Clear,
               CDMEIF5 => CDMEIF5_Clear,
               CTEIF5  => CTEIF5_Clear,
               CHTIF5  => CHTIF5_Clear,
               CTCIF5  => CTCIF5_Clear,
               others  => <>);
         when 6 =>
            D.HIFCR :=
              (CFEIF6  => CFEIF6_Clear,
               CDMEIF6 => CDMEIF6_Clear,
               CTEIF6  => CTEIF6_Clear,
               CHTIF6  => CHTIF6_Clear,
               CTCIF6  => CTCIF6_Clear,
               others  => <>);
         when 7 =>
            D.HIFCR :=
              (CFEIF7  => CFEIF7_Clear,
               CDMEIF7 => CDMEIF7_Clear,
               CTEIF7  => CTEIF7_Clear,
               CHTIF7  => CHTIF7_Clear,
               CTCIF7  => CTCIF7_Clear,
               others  => <>);
      end case;
   end Clear_Flags;

   ----------
   -- Look --
   ----------

   procedure Look (Finished : out Boolean; Status : out HAL.Bus_Status) is
      Complete : TCIF0_Field;
      Error    : TEIF0_Field;
   begin
      if Number < 4 then
         declare
            Flags : constant LISR_Register := D.LISR;
         begin
            case Number is
               when 0 =>
                  Complete := Flags.TCIF0;
                  Error := Flags.TEIF0;
               when 1 =>
                  Complete := Flags.TCIF1;
                  Error := Flags.TEIF1;
               when 2 =>
                  Complete := Flags.TCIF2;
                  Error := Flags.TEIF2;
               when 3 =>
                  Complete := Flags.TCIF3;
                  Error := Flags.TEIF3;
               when others =>
                  raise Program_Error;
            end case;
         end;
      else
         declare
            Flags : constant HISR_Register := D.HISR;
         begin
            case Number is
               when 4 =>
                  Complete := Flags.TCIF4;
                  Error := Flags.TEIF4;
               when 5 =>
                  Complete := Flags.TCIF5;
                  Error := Flags.TEIF5;
               when 6 =>
                  Complete := Flags.TCIF6;
                  Error := Flags.TEIF6;
               when 7 =>
                  Complete := Flags.TCIF7;
                  Error := Flags.TEIF7;
               when others =>
                  raise Program_Error;
            end case;
         end;
      end if;
      --  The stream also stops with an error of the FIFO or of the direct
      --  mode only if the program configured it in a way that this package
      --  does not
      Status := (if Error = STM32_PAC.DMA.Error then HAL.Bus_Error else HAL.Ok);
      Finished :=
        Complete = STM32_PAC.DMA.Complete or Error = STM32_PAC.DMA.Error;
   end Look;

   ------------------
   -- Enable_Clock --
   ------------------

   procedure Enable_Clock is
   begin
      Enable_DMA;
   end Enable_Clock;

   ----------
   -- Stop --
   ----------

   procedure Stop is
      Control : ST0_CR_Register;
   begin
      Write_Control ((others => <>));
      --  EN stays 1 until the transfer of the current item has ended. This
      --  needs some cycles of the memory, so there is no limit
      loop
         Read_Control (Control);
         exit when Control.EN = Disabled;
      end loop;
      Clear_Flags;
   end Stop;

   -----------
   -- Start --
   -----------

   procedure Start
     (Control    : ST0_CR_Register;
      Buffered   : Boolean;
      Peripheral : Integer_Address;
      Memory     : Integer_Address;
      Length     : HAL.Transfer_Length)
   is
      Running : ST0_CR_Register := Control;
   begin
      --  The registers can only be written while EN is 0, and the stream does
      --  not start while a flag of the last transfer is set
      Stop;
      Write_Peripheral (STM32_PAC.Bits_32 (Peripheral));
      Write_Memory (STM32_PAC.Bits_32 (Memory));
      Write_Length ((NDT => STM32_PAC.Bits_16 (Length), others => <>));
      Write_Buffer_Control
        ((DMDIS  => (if Buffered then Disabled else Enabled),
          FTH    => Half,
          others => <>));
      --  DMDIS disables the direct mode: then the FIFO is in use
      Write_Control (Control);
      Running.EN := Enabled;
      Write_Control (Running);
   end Start;

   ----------------
   -- Start_Copy --
   ----------------

   procedure Start_Copy
     (Source, Target : Integer_Address; Length : HAL.Transfer_Length) is
   begin
      --  Here the peripheral side is the source. Copying needs the FIFO
      Start
        (Control    =>
           (DIR    => DIR_MemoryToMemory,
            PINC   => Incremented,
            MINC   => Incremented,
            others => <>),
         Buffered   => True,
         Peripheral => Source,
         Memory     => Target,
         Length     => Length);
   end Start_Copy;

   -------------------
   -- Start_Sending --
   -------------------

   procedure Start_Sending
     (Channel     : Channel_Number;
      Source      : Integer_Address;
      Register    : Integer_Address;
      Length      : HAL.Transfer_Length;
      With_Events : Boolean := False) is
   begin
      Start
        (Control    =>
           (DIR    => DIR_MemoryToPeripheral,
            MINC   => Incremented,
            CHSEL  => STM32_PAC.Bits_3 (Channel),
            TCIE   => (if With_Events then Enabled else Disabled),
            TEIE   => (if With_Events then Enabled else Disabled),
            others => <>),
         Buffered   => False,
         Peripheral => Register,
         Memory     => Source,
         Length     => Length);
   end Start_Sending;

   ----------
   -- Wait --
   ----------

   procedure Wait (Status : out HAL.Bus_Status) is
      Finished : Boolean;
   begin
      loop
         Look (Finished, Status);
         exit when Finished;
      end loop;
   end Wait;

end STM32_HAL.DMA_Stream;
