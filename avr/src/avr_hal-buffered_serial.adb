--  SPDX-License-Identifier: Apache-2.0
--
package body AVR_HAL.Buffered_Serial
  with SPARK_Mode
is

   package Queues renames HAL.Byte_Queue;

   protected body Buffers is

      procedure Start
        (Clock        : Clock_Hertz;
         Baud         : Plain.Baud_Rate;
         Double_Speed : Boolean) is
      begin
         --  Here and not before the call: nobody else may use the registers
         --  while the handler can run
         Plain.Configure (Clock, Baud, Double_Speed);
         --  A task that waits for space goes on. Without this it would wait for
         --  ever, because the interrupt that makes space is off now
         Queues.Clear (Outgoing);
         Queues.Clear (Incoming);
         Has_Room := True;
         Has_Data := False;
         U.UCSRB :=
           (TXEN => True, RXEN => True, RXCIE => True, others => <>);
      end Start;

      entry Put (Item : HAL.Storage_Element) when Has_Room is
      begin
         if not Queues.Is_Full (Outgoing) then
            Queues.Put (Outgoing, Item);
         end if;
         Has_Room := not Queues.Is_Full (Outgoing);
         --  The interrupt comes as long as UDR is empty
         U.UCSRB.UDRIE := True;
      end Put;

      entry Wait_For (Item : out HAL.Storage_Element) when Has_Data is
      begin
         if Queues.Is_Empty (Incoming) then
            Item := 0;
         else
            Queues.Get (Incoming, Item);
         end if;
         Has_Data := not Queues.Is_Empty (Incoming);
      end Wait_For;

      procedure Get (Item : out HAL.Storage_Element; Found : out Boolean) is
      begin
         Found := not Queues.Is_Empty (Incoming);
         if Queues.Is_Empty (Incoming) then
            Item := 0;
         else
            Queues.Get (Incoming, Item);
         end if;
         Has_Data := not Queues.Is_Empty (Incoming);
      end Get;

      procedure Take_Lost (Lost : out Boolean) is
      begin
         Lost := Data_Lost;
         Data_Lost := False;
      end Take_Lost;

      procedure Handle is
         State   : constant AVR_PAC.USART.UCSRA_Register := U.UCSRA;
         Control : constant AVR_PAC.USART.UCSRB_Register := U.UCSRB;
         Byte    : AVR_PAC.Bits_8;
         Item    : HAL.Storage_Element;
      begin
         if State.RXC then
            --  This also ends the interrupt
            Byte := U.UDR;
            if State.FE or else State.DOR or else Queues.Is_Full (Incoming)
            then
               Data_Lost := True;
            end if;
            if not Queues.Is_Full (Incoming) then
               Queues.Put (Incoming, HAL.Storage_Element (Byte));
               Has_Data := True;
            end if;
         end if;

         --  UDRE is set most of the time, also if it is not the reason
         if State.UDRE and Control.UDRIE then
            if Queues.Is_Empty (Outgoing) then
               U.UCSRB.UDRIE := False;
            else
               Queues.Get (Outgoing, Item);
               U.UDR := AVR_PAC.Bits_8 (Item);
               --  Not for each byte: waking a task takes longer than sending
               --  one
               if Queues.Length (Outgoing) <= Transmit_Capacity / 2 then
                  Has_Room := True;
               end if;
            end if;
         end if;
      end Handle;

   end Buffers;

   procedure Configure
     (Clock        : Clock_Hertz;
      Baud         : Plain.Baud_Rate;
      Double_Speed : Boolean := False) is
   begin
      Buffers.Start (Clock, Baud, Double_Speed);
   end Configure;

   procedure Write (Item : HAL.Storage_Element) is
   begin
      Buffers.Put (Item);
   end Write;

   procedure Write (Data : HAL.Storage_Array) is
   begin
      for Element of Data loop
         Buffers.Put (Element);
      end loop;
   end Write;

   procedure Read (Item : out HAL.Storage_Element; Found : out Boolean) is
   begin
      Buffers.Get (Item, Found);
   end Read;

   procedure Wait_For (Item : out HAL.Storage_Element) is
   begin
      Buffers.Wait_For (Item);
   end Wait_For;

   procedure Take_Lost (Lost : out Boolean) is
   begin
      Buffers.Take_Lost (Lost);
   end Take_Lost;

end AVR_HAL.Buffered_Serial;
