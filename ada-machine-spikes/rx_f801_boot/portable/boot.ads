--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Boot -- what the boot loader and the programs that it starts agree on.
--  Nothing here needs the chip, so host_test runs it too.
--
--  The flash of the ATmega328P:
--
--     16#0000#  the program, whole pages of 128 bytes
--     16#7780#  a page for the mark: "the program is complete"
--     16#7800#  the boot loader, up to the end; the chip starts here
--
--  The loader erases the mark before it changes anything else, and writes it
--  when it has seen that the program is right. Every page is written once
--  after an erase, as the data sheet wants it. So there is no moment,
--  whatever breaks off, at which half a program has the mark.
--
--  Whether it is right, the program says itself. The place of an interrupt
--  vector that it must not use, SPM_READY, holds in how many pages it is, and
--  a number that makes the checksum of all these pages 0.
--  tools/avr_image.py puts both there, and the mark into an image that has
--  the loader too.
with Interfaces;
with Machine;
package Boot
  with Pure, SPARK_Mode
is
   use type Interfaces.Unsigned_16, Machine.Byte;
   subtype Byte is Machine.Byte;

   type Address is range 0 .. 32 * 1024 - 1;
   Loader_Start : constant := 16#7800#;

   Page_Bytes : constant := 128;
   type Offset is mod 2 ** 8;
   type Bytes  is array (Offset range <>) of Byte;
   subtype Page_Offset is Offset range 0 .. Page_Bytes - 1;
   subtype Page_Data   is Bytes (Page_Offset);

   --  A page of the program: neither the mark's nor one of the loader's.
   Mark_Start    : constant := Loader_Start - Page_Bytes;
   Program_Pages : constant := Mark_Start / Page_Bytes;
   type Page_Number is mod 2 ** 8;
   subtype Program_Page is Page_Number range 0 .. Program_Pages - 1;

   --  The rest of its page is empty.
   type Mark_Place is mod 8;
   Mark : constant array (Mark_Place) of Byte :=
     (16#41#, 16#64#, 16#61#, 16#20#, 16#6F#, 16#6B#, 16#0D#, 16#0A#);
                                                         --  "Ada ok", CR, LF
   --  How many pages; the byte after it is 0. The checksum's two bytes
   --  follow.
   Count_At : constant Address := 16#64#;

   --  CRC with the polynomial 16#1021#, highest bit first.
   type Checksum is new Interfaces.Unsigned_16;
   Checksum_Start : constant Checksum := 16#FFFF#;
   Checksum_Good  : constant Checksum := 0;
   procedure Add (Value : Byte; To : in out Checksum)
     with Always_Terminates;

   type Arrival is (A_Byte, Damage, Beat);       --  see Boot.Loader

   --  ---- At a start ----

   --  Nobody waits for an upload in flight. A model that flies is not
   --  switched on with a bridge from channel 8 to GND, and if channel 8 is
   --  low for another reason, the program binds, which is no better.
   type Reset_Causes is record
      Power_On, Watchdog : Boolean;
   end record;
   function May_Look_For_Jumper (Why : Reset_Causes) return Boolean is
     (Why.Power_On and then not Why.Watchdog);
end Boot;
