--  SPDX-License-Identifier: Apache-2.0

with System.Storage_Elements;

package body RP_HAL.Serial_Interrupt
  with SPARK_Mode
is
   use RP_PAC;
   use type System.Storage_Elements.Integer_Address;

   --  Chapter 2.1.2: each register is there again at these distances. A 1 that is
   --  written there sets or clears the bit, and the others keep their values.
   --  rp_pac has no objects for them, but the generic package for the registers
   --  takes any address. U.Base is that of the formal package.
   package Setting is new
     RP_PAC.UART.Instance (U.Base + 16#2000#, U.Interrupt_Number);
   package Clearing is new
     RP_PAC.UART.Instance (U.Base + 16#3000#, U.Interrupt_Number);

   ----------
   -- Port --
   ----------

   protected body Port is

      ---------------
      -- Fill_FIFO --
      ---------------

      procedure Fill_FIFO is
      begin
         while not Is_Empty (Outgoing) loop
            declare
               Flags : constant UART.UARTFR_Register := U.UARTFR;
               Item  : Storage_Element;
            begin
               exit when Flags.TXFF;
               Get (Outgoing, Item);
               U.UARTDR := (DATA => Bits_8 (Item), others => <>);
            end;
         end loop;
         Has_Room := not Is_Full (Outgoing);

         --  The UART sets the flag for this interrupt only when the FIFO goes
         --  from more than half full to half full. If bytes are left in the
         --  queue, the FIFO was full just now, so this will happen.
         if Is_Empty (Outgoing) then
            Clearing.UARTIMSC := (TXIM => True, others => <>);
         else
            Setting.UARTIMSC := (TXIM => True, others => <>);
         end if;
      end Fill_FIFO;

      ---------
      -- Put --
      ---------

      entry Put (Item : Storage_Element) when Has_Room is
      begin
         --  Has_Room says the same, but GNATprove does not know that
         if not Is_Full (Outgoing) then
            Put (Outgoing, Item);
         end if;
         Fill_FIFO;
      end Put;

      ---------
      -- Get --
      ---------

      entry Get (Item : out Storage_Element) when Has_Data is
      begin
         if Is_Empty (Incoming) then
            --  Never: Has_Data is False then
            Item := 0;
         else
            Get (Incoming, Item);
         end if;
         Has_Data := not Is_Empty (Incoming);
      end Get;

      -------------
      -- Try_Get --
      -------------

      procedure Try_Get (Item : out Storage_Element; Available : out Boolean)
      is
      begin
         Available := not Is_Empty (Incoming);
         if Available then
            Get (Incoming, Item);
            Has_Data := not Is_Empty (Incoming);
         else
            Item := 0;
         end if;
      end Try_Get;

      --------------
      -- Get_Lost --
      --------------

      procedure Get_Lost (Count : out Natural) is
      begin
         Count := Lost;
      end Get_Lost;

      -----------
      -- Start --
      -----------

      procedure Start (Clock, Baud : Positive_Hertz) is
      begin
         --  Here and not before the call: nobody else may use the registers
         --  while the handler can run
         Line.Configure (Clock, Baud);
         --  A task that waits for space goes on. Without this it would wait for
         --  ever, because the interrupt that makes space is off now
         Clear (Outgoing);
         Clear (Incoming);
         Has_Room := True;
         Has_Data := False;
         --  RT comes if the FIFO is less than half full, but nothing more
         --  arrives for the time of 32 bits
         Setting.UARTIMSC := (RXIM => True, RTIM => True, others => <>);
      end Start;

      ------------
      -- Handle --
      ------------

      procedure Handle is
      begin
         --  First the flags, then the FIFOs: what happens in between sets them
         --  again
         U.UARTICR :=
           (RXIC => True, RTIC => True, TXIC => True, others => <>);

         loop
            declare
               Flags : constant UART.UARTFR_Register := U.UARTFR;
            begin
               exit when Flags.RXFE;
            end;
            declare
               Data : constant UART.UARTDR_Register := U.UARTDR;
            begin
               --  OE: the byte is good, but the FIFO was full before, and bytes
               --  were lost
               if Data.OE and Lost < Natural'Last then
                  Lost := Lost + 1;
               end if;
               if Data.FE or Data.PE or Data.BE or Is_Full (Incoming) then
                  if Lost < Natural'Last then
                     Lost := Lost + 1;
                  end if;
               else
                  Put (Incoming, Storage_Element (Data.DATA));
                  Has_Data := True;
               end if;
            end;
         end loop;

         Fill_FIFO;
      end Handle;

   end Port;

   ---------------
   -- Configure --
   ---------------

   procedure Configure (Clock, Baud : Positive_Hertz) is
   begin
      Port.Start (Clock, Baud);
   end Configure;

   -----------
   -- Write --
   -----------

   procedure Write (Data : Storage_Array) is
   begin
      for Item of Data loop
         Port.Put (Item);
      end loop;
   end Write;

   ----------
   -- Read --
   ----------

   procedure Read (Item : out Storage_Element; Available : out Boolean) is
   begin
      Port.Try_Get (Item, Available);
   end Read;

   ---------------
   -- Wait_Read --
   ---------------

   procedure Wait_Read (Item : out Storage_Element) is
   begin
      Port.Get (Item);
   end Wait_Read;

   --------------
   -- Get_Lost --
   --------------

   procedure Get_Lost (Count : out Natural) is
   begin
      Port.Get_Lost (Count);
   end Get_Lost;

end RP_HAL.Serial_Interrupt;
