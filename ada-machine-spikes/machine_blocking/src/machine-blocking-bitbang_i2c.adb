--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Times: UM10204 (the I2C specification), table 10.
package body Machine.Blocking.Bitbang_I2C
  with SPARK_Mode
is
   use Machine.GPIO, Machine.I2C;

   --  Half a clock period. Whole microseconds that satisfy the longer of the
   --  two halves, the low one (4.7, 1.3 and 0.5 us).
   subtype Below_1_Ms is Microseconds range 0 .. 999;
   Half : constant Below_1_Ms :=
     (case Speed is
         when Standard_Mode  => 5,
         when Fast_Mode      => 2,
         when Fast_Mode_Plus => 1);

   --  What is left of the time that targets may hold SCL.
   type Allowance is record
      Ms : Milliseconds;
      Us : Below_1_Ms;
   end record;

   --  Between any two of the procedures below, SCL is low within a
   --  transaction, and both lines are let go outside of one.

   --  Let go of SCL and wait until it is high, for as long as Left allows.
   --  Then it stays high for half a period.
   procedure Raise_Clock (Left   : in out Allowance;
                          Status : in out Transaction_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old)
                  and then Status in Status'Old | Timed_Out
   is
      Line : Level;
   begin
      SCL_Out.Set (High);
      Wait.Delay_Us (Half);
      Line := SCL_In.Get;
      if Line = High then
         return;                         --  the usual case
      end if;
      while Line = Low loop
         pragma Loop_Invariant (Status = Status'Loop_Entry);
         pragma Loop_Variant (Decreases => Left.Ms, Decreases => Left.Us);
         if Left.Us >= Half then
            Left.Us := Left.Us - Half;
         elsif Left.Ms > 0 then
            Left := (Ms => Left.Ms - 1, Us => Left.Us + (1_000 - Half));
         else
            if Status = Ok then
               Status := Timed_Out;
            end if;
            return;
         end if;
         Wait.Delay_Us (Half);
         Line := SCL_In.Get;
      end loop;
      Wait.Delay_Us (Half);
   end Raise_Clock;

   --  One clock with SDA as Bit; Line is what SDA was meanwhile.
   procedure Clock_Bit (Bit    : Level;
                        Line   : out Level;
                        Left   : in out Allowance;
                        Status : in out Transaction_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old)
                  and then Status in Status'Old | Timed_Out
   is
   begin
      SDA_Out.Set (Bit);
      Wait.Delay_Us (Half);
      Raise_Clock (Left, Status);
      Line := SDA_In.Get;
      SCL_Out.Set (Low);
   end Clock_Bit;

   --  From SCL low: SDA rises while SCL is high. Also after an error, and
   --  even if SCL does not rise: then this lets go of both lines.
   procedure Send_Stop (Left   : in out Allowance;
                        Status : in out Transaction_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old)
                  and then Status in Status'Old | Timed_Out
   is
   begin
      SDA_Out.Set (Low);
      Wait.Delay_Us (Half);
      Raise_Clock (Left, Status);
      SDA_Out.Set (High);
      Wait.Delay_Us (Half);              --  bus free time before a START
   end Send_Stop;

   --  Nine clocks with SDA let go. A target that is sending finds no
   --  acknowledge after at most nine, and stops; one that was acknowledging
   --  is past it.
   procedure Free_Bus (Left   : in out Allowance;
                       Status : in out Transaction_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old)
                  and then Status in Status'Old | Timed_Out | Bus_Error
   is
      Line : Level;
   begin
      SCL_Out.Set (Low);
      for I in 1 .. 9 loop
         pragma Loop_Invariant
           ((if Status'Loop_Entry /= Ok then Status = Status'Loop_Entry)
            and then Status in Status'Loop_Entry | Timed_Out);
         Clock_Bit (High, Line, Left, Status);
         exit when Status = Timed_Out;
      end loop;
      Send_Stop (Left, Status);
      Line := SDA_In.Get;
      if Line = Low and then Status = Ok then
         Status := Bus_Error;
      end if;
   end Free_Bus;

   --  From both lines let go: SDA falls while SCL is high.
   procedure Send_Start (Left   : in out Allowance;
                         Status : in out Transaction_Status)
     with Pre  => Status = Ok,
          Post => Status in Ok | Timed_Out | Bus_Error
   is
      Line : Level;
   begin
      Raise_Clock (Left, Status);        --  it is, unless a target holds it
      if Status /= Ok then
         return;
      end if;
      Line := SDA_In.Get;
      if Line = Low then
         Free_Bus (Left, Status);
         if Status /= Ok then
            return;
         end if;
      end if;
      SDA_Out.Set (Low);
      Wait.Delay_Us (Half);
      SCL_Out.Set (Low);
   end Send_Start;

   --  The same within a transaction, from SCL low.
   procedure Send_Repeated_Start (Left   : in out Allowance;
                                  Status : in out Transaction_Status)
     with Pre  => Status = Ok,
          Post => Status in Ok | Timed_Out | Bus_Error
   is
      Line : Level;
   begin
      SDA_Out.Set (High);
      Wait.Delay_Us (Half);
      Raise_Clock (Left, Status);
      if Status = Ok then
         Line := SDA_In.Get;
         if Line = Low then
            Status := Bus_Error;
         end if;
         SDA_Out.Set (Low);
         Wait.Delay_Us (Half);
      end if;
      SCL_Out.Set (Low);
   end Send_Repeated_Start;

   procedure Send_Byte (Data   : Byte;
                        Nack   : Transaction_Status;
                        Left   : in out Allowance;
                        Status : in out Transaction_Status)
     with Pre => Status = Ok
   is
      Rest : Byte := Data;
      Bit  : Level;
      Line : Level;
   begin
      for I in 1 .. 8 loop
         pragma Loop_Invariant (Status = Ok);
         Bit := (if Rest >= 16#80# then High else Low);
         Clock_Bit (Bit, Line, Left, Status);
         if Status = Ok and then Line = Low and then Bit = High then
            Status := Bus_Error;         --  somebody else pulls SDA
         end if;
         if Status /= Ok then
            return;
         end if;
         Rest := Rest * 2;
      end loop;
      Clock_Bit (High, Line, Left, Status);
      if Status = Ok and then Line = High then
         Status := Nack;
      end if;
   end Send_Byte;

   procedure Receive_Byte (Data    : out Byte;
                           Is_Last : Boolean;
                           Left    : in out Allowance;
                           Status  : in out Transaction_Status)
     with Pre => Status = Ok
   is
      Line : Level;
   begin
      Data := 0;
      for I in 1 .. 8 loop
         pragma Loop_Invariant (Status = Ok);
         Clock_Bit (High, Line, Left, Status);
         if Status /= Ok then
            return;
         end if;
         Data := Data * 2 + (if Line = High then 1 else 0);
      end loop;
      --  No acknowledge for the last byte: the target lets go of SDA, so
      --  that there can be a STOP.
      Clock_Bit ((if Is_Last then High else Low), Line, Left, Status);
   end Receive_Byte;

   --  The body of both transactions, up to the STOP. Is_Open: there was a
   --  START.
   procedure Transfer (Address  : Address_7_Bit;
                       Command  : Byte_Array;
                       Response : in out Byte_Array;
                       Left     : in out Allowance;
                       Is_Open  : out Boolean;
                       Status   : in out Transaction_Status)
     with Pre => Status = Ok
   is
      Header : constant Byte := Byte (Address) * 2;
   begin
      Send_Start (Left, Status);
      Is_Open := Status = Ok;
      if Status /= Ok then
         return;
      end if;

      if Command'Length > 0 or else Response'Length = 0 then
         Send_Byte (Header, Nack_Address, Left, Status);
         for I in Command'Range loop
            exit when Status /= Ok;
            Send_Byte (Command (I), Nack_Data, Left, Status);
         end loop;
         if Status /= Ok or else Response'Length = 0 then
            return;
         end if;
         Send_Repeated_Start (Left, Status);
      end if;

      if Status = Ok then
         Send_Byte (Header + 1, Nack_Address, Left, Status);
      end if;
      for I in Response'Range loop
         exit when Status /= Ok;
         Receive_Byte (Response (I), I = Response'Last, Left, Status);
      end loop;
   end Transfer;

   --  The STOP, and a look whether it was one: after an error in the middle
   --  of a byte the target may still hold SDA.
   procedure Conclude (Left   : in out Allowance;
                       Status : in out Transaction_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old)
   is
      Freed    : Transaction_Status := Ok;
      SDA, SCL : Level;
   begin
      Send_Stop (Left, Status);
      SCL := SCL_In.Get;
      SDA := SDA_In.Get;
      if SCL = High and then SDA = Low then
         Free_Bus (Left, Freed);
         if Status = Ok then
            Status := Freed;
         end if;
      end if;
   end Conclude;

   procedure Write_Read (Address    : Machine.I2C.Address_7_Bit;
                         Command    : Byte_Array;
                         Response   : out Byte_Array;
                         Timeout_Ms : Milliseconds;
                         Status     : in out Machine.I2C.Transaction_Status)
   is
      Left    : Allowance := (Ms => Timeout_Ms, Us => 0);
      Is_Open : Boolean;
   begin
      Response := (others => 0);
      if Status /= Ok then
         return;                              --  chained (§7.1)
      end if;
      Transfer (Address, Command, Response, Left, Is_Open, Status);
      if Is_Open then
         Conclude (Left, Status);
      end if;
      if Status /= Ok then
         Response := (others => 0);
      end if;
   end Write_Read;

   procedure Write (Address    : Machine.I2C.Address_7_Bit;
                    Data       : Byte_Array;
                    Timeout_Ms : Milliseconds;
                    Status     : in out Machine.I2C.Transaction_Status)
   is
      Nothing : Byte_Array (1 .. 0);
   begin
      Write_Read (Address, Data, Nothing, Timeout_Ms, Status);
   end Write;

   procedure Recover (Timeout_Ms : Milliseconds;
                      Status     : in out Machine.I2C.Transaction_Status)
   is
      Left : Allowance := (Ms => Timeout_Ms, Us => 0);
   begin
      if Status /= Ok then
         return;
      end if;
      Raise_Clock (Left, Status);
      if Status = Ok then
         Free_Bus (Left, Status);
      end if;
   end Recover;

end Machine.Blocking.Bitbang_I2C;
