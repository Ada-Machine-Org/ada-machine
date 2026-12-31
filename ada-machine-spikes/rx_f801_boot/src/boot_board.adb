--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ATmega328P.Generic_Pin;
with ATmega328P_HAL_Config; use ATmega328P_HAL_Config;
with ATmega328P_PAC.Timer0; use ATmega328P_PAC.Timer0;
with ATmega328P_PAC.USART0; use ATmega328P_PAC.USART0;
with ATmega328P_PAC.Watchdog; use ATmega328P_PAC.Watchdog;
with Interfaces; use Interfaces;
with Machine.GPIO; use Machine.GPIO;
with Rx_Wiring; use Rx_Wiring;
with System.Machine_Code; use System.Machine_Code;

package body Boot_Board
  with SPARK_Mode
is
   use ATmega328P;
   use type Flash.Address;

   package Jumper   is new Generic_Pin (Servo_8_Pin);
   package LED      is new Generic_Pin (LED_Pin);
   package Radio_CS is new Generic_Pin (Radio_CS_Pin);
   package RX       is new Generic_Pin (Telemetry_Pin);

   --  The Uno's rate. 16 MHz with double speed (U2X0) give 117 647, which is
   --  2.1 % more; the usual single speed gives 111 111, 3.5 % less.
   Baud    : constant := 115_200;
   Divider : constant := (F_CPU + 4 * Baud) / (8 * Baud);
   pragma Compile_Time_Error
     (abs (F_CPU / Divider - 8 * Baud) > 8 * Baud / 40,
      "115200 baud are more than 2.5 % off at this F_CPU");
   UCSR0A_U2X0 : constant := 2#10#;

   procedure Get_Reset_Causes (Why : out Reset_Causes) is
      Flags : constant Unsigned_8 := MCUSR;
   begin
      Why := (Power_On => (Flags and MCUSR_PORF) /= 0,
              Watchdog => (Flags and MCUSR_WDRF) /= 0);
   end Get_Reset_Causes;

   --  This many looks at a register take 2 to 3 ms. The HAL's delays would
   --  need more room.
   type Tries is mod 2 ** 12;

   --  A servo's lead has some capacitance, and the pull-up up to 50 kOhm. So
   --  low counts only if it lasts.
   procedure Look_For_Jumper (Found : out Boolean) is
      Now : Level;
   begin
      Jumper.Configure_Input (Pull_Up => True);
      for Try in Tries loop
         Now := Jumper.Get;
         exit when Now = High;
      end loop;
      Jumper.Configure_Input (Pull_Up => False);
      Found := Now = Low;
   end Look_For_Jumper;

   type Beat_Number is mod 2 ** 4;
   Beat_Now : Beat_Number := 0;

   procedure Open is
   begin
      Watchdog.Enable (Watchdog.T_1_S);
      Radio_CS.Configure_Output (High);
      LED.Configure_Output (High);
      RX.Configure_Input (Pull_Up => True);         --  nothing may be there
      TCCR0B := TCCR0B_CS0_DIV_1024;                --  61 overflows a second
      UBRR0L := Divider - 1;
      UCSR0A := UCSR0A_U2X0;
      UCSR0B := UCSR0B_RXEN0 + UCSR0B_TXEN0;        --  8N1 is the default
   end Open;

   procedure Close is
      Line : Unsigned_8;
   begin
      for Try in Tries loop             --  the last two bytes are still going
         Line := UCSR0A;
      end loop;
      UCSR0B := 0;
      UCSR0A := 0;
      UBRR0L := 0;
      TCCR0B := 0;
      TIFR0  := TIFR0_TOV0;
      RX.Configure_Input (Pull_Up => False);
      LED.Configure_Input (Pull_Up => False);
      Radio_CS.Configure_Input (Pull_Up => False);
      Watchdog.Back_To_Reset;
   end Close;

   procedure Listen (Value : out Byte; What : out Arrival) is
      Timer, Line, Data : Unsigned_8;
   begin
      loop
         Timer := TIFR0;
         if (Timer and TIFR0_TOV0) /= 0 then
            TIFR0 := TIFR0_TOV0;
            Watchdog.Serve;
            Beat_Now := Beat_Now + 1;
            LED.Set (if Beat_Now < 8 then High else Low);
            Value := 0;
            What := Beat;
            return;
         end if;
         Line := UCSR0A;
         if (Line and UCSR0A_RXC0) /= 0 then
            Data := UDR0;
            Value := Byte (Data);
            What := (if (Line and (UCSR0A_FE0 or UCSR0A_DOR0)) = 0
                     then A_Byte else Damage);
            return;
         end if;
      end loop;
   end Listen;

   procedure Send (Value : Byte) is
      Line : Unsigned_8;
   begin
      loop
         Line := UCSR0A;
         exit when (Line and UCSR0A_UDRE0) /= 0;
      end loop;
      UDR0 := Unsigned_8 (Value);
   end Send;

   procedure Read (From : Address; Value : out Byte) is
   begin
      Flash.Read (Flash.Address (From), Value);
   end Read;

   --  The only place that changes the flash. No_Inline: room
   procedure Perform (What       : Flash.Action;
                      At_Address : Flash.Address;
                      Word       : Unsigned_16)
     with Global => (In_Out => Flash.Contents, Output => Flash.Regs.SPMCSR),
          Pre    => At_Address < Loader_Start,
          No_Inline
   is
   begin
      Flash.Perform (What, At_Address, Word);
   end Perform;

   procedure Finish (What : Flash.Action; At_Address : Flash.Address)
     with Pre => At_Address < Loader_Start, No_Inline
   is
   begin
      Perform (What, At_Address, 0);
      Perform (Flash.Make_Readable, 0, 0);
   end Finish;

   function Start_Of (Page : Program_Page) return Flash.Address is
     (Flash.Address (Page) * Page_Bytes);

   procedure Erase (Page : Program_Page) is
   begin
      Finish (Flash.Erase, Start_Of (Page));
   end Erase;

   procedure Program (Page : Program_Page; Data : Page_Data) is
      type Word_Number is mod Page_Bytes / 2;
      Place : Page_Offset;
   begin
      for Word in Word_Number loop
         Place := Page_Offset (Word) * 2;
         Perform (Flash.Fill, Start_Of (Page) + Flash.Address (Place),
                  Unsigned_16 (Data (Place))
                  + 256 * Unsigned_16 (Data (Place + 1)));
      end loop;
      Finish (Flash.Write, Start_Of (Page));
   end Program;

   procedure Erase_Mark is
   begin
      Finish (Flash.Erase, Mark_Start);
   end Erase_Mark;

   procedure Write_Mark is
      Place : Mark_Place := 0;
   begin
      loop
         Perform (Flash.Fill, Mark_Start + Flash.Address (Place),
                  Unsigned_16 (Mark (Place))
                  + 256 * Unsigned_16 (Mark (Place + 1)));
         Place := Place + 2;
         exit when Place = 0;
      end loop;
      Finish (Flash.Write, Mark_Start);
   end Write_Mark;

   procedure Start_Program
     with SPARK_Mode => Off    --  inline assembler
   is
   begin
      Asm ("jmp 0", Volatile => True);
      loop
         null;
      end loop;
   end Start_Program;

end Boot_Board;
