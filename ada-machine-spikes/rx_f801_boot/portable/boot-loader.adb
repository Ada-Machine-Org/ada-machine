--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Boot.Loader
  with SPARK_Mode
is
   In_Sync  : constant Byte := 16#14#;
   Done     : constant Byte := 16#10#;
   Refused  : constant Byte := 16#11#;
   End_Mark : constant Byte := 16#20#;

   type Beats is mod 2 ** 8;
   Per_Command : constant := 16;              --  0.26 s, for all of its bytes
   Left : Beats := 0;

   type Stage is (Deaf, Synchronised, Open);
   Now : Stage := Deaf;

   At_Address : Address := 0;

   procedure Look (Runnable : out Boolean) is
      Value : Byte;
   begin
      Runnable := False;
      for K in Mark'Range loop
         Read (Mark_Start + Address (K), Value);
         if Value /= Mark (K) then
            return;
         end if;
      end loop;
      Runnable := True;
   end Look;

   ---------------
   -- Receiving --
   ---------------

   --  Time_Left becomes 0 if no byte comes in that time, or a damaged one.
   procedure Next (Value : out Byte; Time_Left : in out Beats) is
      What : Arrival;
   begin
      loop
         Listen (Value, What);
         case What is
            when A_Byte => return;
            when Damage => Time_Left := 0;
            when Beat   =>
               if Left > 0 then
                  Left := Left - 1;
               end if;
               Time_Left := Time_Left - 1;
         end case;
         exit when Time_Left = 0;
      end loop;
   end Next;

   --  The letters themselves, since a table of them takes room.
   subtype Command is Byte;
   Synchronise   : constant Command := Character'Pos ('0');
   Parameter     : constant Command := Character'Pos ('A');
   Set_Device    : constant Command := Character'Pos ('B');
   Set_Extended  : constant Command := Character'Pos ('E');
   Start_Session : constant Command := Character'Pos ('P');
   End_Session   : constant Command := Character'Pos ('Q');
   Load_Address  : constant Command := Character'Pos ('U');
   Universal     : constant Command := Character'Pos ('V');
   Write_Page    : constant Command := Character'Pos ('d');
   Read_Page     : constant Command := Character'Pos ('t');
   Signature     : constant Command := Character'Pos ('u');

   --  What follows the letter, with Write_Page's data and the end mark.
   Head_Bytes : constant := 3;
   subtype Message is Bytes (0 .. Head_Bytes + Page_Bytes);
   Rest : Message := (others => 0);

   Unknown : constant Offset := Offset'Last;
   --  Where the end mark is
   function Length (C : Command) return Offset is
     (case C is
         when Synchronise | Start_Session | End_Session | Signature => 0,
         when Parameter    => 1,
         when Load_Address => 2,
         when Read_Page    => Head_Bytes,
         when Set_Extended | Universal => 4,
         when Set_Device   => 20,
         when Write_Page   => Head_Bytes + Page_Bytes,
         when others       => Unknown);

   procedure Receive (C : Command; Good : out Boolean) is
      Time : Beats := Per_Command;
      Last : constant Offset := Length (C);
   begin
      Good := Last /= Unknown;
      if Good then
         for Place in 0 .. Last loop
            Next (Rest (Place), Time);
            exit when Time = 0;
         end loop;
         Good := Time > 0 and then Rest (Last) = End_Mark;
      end if;
   end Receive;

   ---------------
   -- The flash --
   ---------------

   Is_Flash : constant Byte := Character'Pos ('F');

   procedure Write_Buffer (Page : Program_Page; Runnable : in out Boolean) is
   begin
      if Runnable then
         Erase_Mark;
         Runnable := False;
      end if;
      Erase (Page);
      Program (Page, Rest (Head_Bytes .. Head_Bytes + Page_Bytes - 1));
   end Write_Buffer;

   --  Look at the whole program, and mark it if it is right.
   procedure Complete (Runnable : out Boolean) is
      Sum   : Checksum := Checksum_Start;
      Count : Byte;
      Value : Byte;
   begin
      Runnable := False;
      Read (Count_At, Count);
      if Count in 1 .. Program_Pages then
         for A in Address range 0 .. Address (Count) * Page_Bytes - 1 loop
            Read (A, Value);
            Add (Value, Sum);
         end loop;
         if Sum = Checksum_Good then
            Erase_Mark;             --  it may be half there from a try before
            Write_Mark;
            Look (Runnable);
         end if;
      end if;
   end Complete;

   ------------------
   -- The commands --
   ------------------

   procedure Answer (Value : Byte)
     with No_Inline
   is
   begin
      Send (Value);
   end Answer;

   --  Is_Over: the tool has done what it wanted.
   procedure Obey (C        : Command;
                   Runnable : in out Boolean;
                   Is_Over  : out Boolean)
     with Post => (if Is_Over then Runnable)
   is
      Ok : Boolean := True;
   begin
      Is_Over := False;
      if C = Start_Session then
         Now := Open;
      elsif Now = Deaf then
         Now := Synchronised;
      end if;
      if Now = Open and then C /= Synchronise then
         Left := Patience;
      end if;

      Answer (In_Sync);
      case C is
         when Parameter =>
            Answer (1);
         when Universal =>
            Answer (0);
         when Signature =>
            Answer (16#1E#);
            Answer (16#95#);
            Answer (16#0F#);
         when Load_Address =>
            Ok := Rest (1) < Byte (Address'Last / 512 + 1);
            if Ok then
               At_Address :=
                 2 * (Address (Rest (0)) + 256 * Address (Rest (1)));
            end if;
         when Write_Page =>
            Ok := Now = Open
              and then Rest (0) = 0 and then Rest (1) = Page_Bytes
              and then Rest (2) = Is_Flash
              and then At_Address mod Page_Bytes = 0
              and then At_Address < Mark_Start;
            if Ok then
               Write_Buffer (Program_Page (At_Address / Page_Bytes), Runnable);
            end if;
         when Read_Page =>
            --  Rest (1) is 0 for every tool: a page at a time.
            Ok := Rest (2) = Is_Flash and then Rest (0) = 0;
            if Ok then
               declare
                  From  : Address := At_Address;
                  Value : Byte;
               begin
                  for K in 1 .. Rest (1) loop
                     Read (From, Value);
                     Answer (Value);
                     exit when From = Address'Last;
                     From := From + 1;
                  end loop;
               end;
            end if;
         when End_Session =>
            if not Runnable then
               Complete (Runnable);
            end if;
            Ok := Runnable;
            Is_Over := Ok;
         when others =>
            null;
      end case;
      Answer (if Ok then Done else Refused);
   end Obey;

   procedure Run (Runnable : in out Boolean) is
      Letter  : Byte;
      Time    : Beats;
      Good    : Boolean;
      Is_Over : Boolean := False;
   begin
      Left := Patience;
      loop
         Time := (if Runnable then Left else Beats'Last);
         Next (Letter, Time);
         Good := Time > 0
           and then (Now /= Deaf or else Letter = Synchronise);
         if Good then
            Receive (Letter, Good);
            if Good then
               Obey (Letter, Runnable, Is_Over);
            end if;
         end if;
         if not Good then
            Now := Deaf;
         end if;
         exit when Runnable and then (Is_Over or else Left = 0);
      end loop;
   end Run;

end Boot.Loader;
