--  SPDX-License-Identifier: Apache-2.0
--
package body STM32_HAL.Interrupt_Serial
  with SPARK_Mode
is
   use STM32_PAC.USART;
   use HAL.Byte_Queue;
   use type STM32_PAC.Bits_9;

   ----------
   -- Port --
   ----------

   protected body Port is

      procedure Start (Clock, Baud : HAL.Positive_Hertz) is
         Control : CR1_Register;
      begin
         --  Here and not before the call: nobody else may use the registers
         --  while the handler can run
         Basic.Configure (Clock, Baud);
         Control := U.CR1;
         Control.RXNEIE := Enabled;
         --  A task that waits for space goes on. Without this it would wait for
         --  ever, because the interrupt that makes space is off now
         Clear (To_Send);
         Clear (Received);
         Has_Room := True;
         Has_Data := False;
         U.CR1 := Control;
      end Start;

      entry Put (Item : HAL.Storage_Element) when Has_Room is
         Control : CR1_Register;
      begin
         if not Is_Full (To_Send) then
            Put (To_Send, Item);
         end if;
         Has_Room := not Is_Full (To_Send);
         --  TXE is set while there is nothing to send, so the interrupt comes
         --  as soon as it is enabled, and the handler sends the first byte
         Control := U.CR1;
         Control.TXEIE := Enabled;
         U.CR1 := Control;
      end Put;

      entry Wait_And_Get (Item : out HAL.Storage_Element) when Has_Data is
         Success : Boolean;
      begin
         Get (Item, Success);
         pragma Unreferenced (Success);
      end Wait_And_Get;

      procedure Get (Item : out HAL.Storage_Element; Success : out Boolean) is
      begin
         Success := not Is_Empty (Received);
         if Success then
            Get (Received, Item);
         else
            Item := 0;
         end if;
         Has_Data := not Is_Empty (Received);
      end Get;

      procedure Take_Lost (Count : out Natural) is
      begin
         Count := Lost;
         Lost := 0;
      end Take_Lost;

      procedure Handle is
         Flags   : constant SR_Register := U.SR;
         Control : CR1_Register;
         Data    : DR_Register;
         Item    : HAL.Storage_Element;
      begin
         --  RXNEIE is also for ORE. Reading SR and then DR clears both:
         --  without reading DR, an overrun would bring the interrupt again
         --  and again
         if Flags.RXNE or else Flags.ORE = Overrun then
            Data := U.DR;
            if Flags.RXNE then
               if Flags.FE = Error
                 or else Flags.NF = Noise
                 or else Is_Full (Received)
               then
                  Lost := (if Lost < Natural'Last then Lost + 1 else Lost);
               else
                  Put (Received, HAL.Storage_Element (Data.DR mod 2**8));
                  Has_Data := True;
               end if;
            end if;
            if Flags.ORE = Overrun and then Lost < Natural'Last then
               Lost := Lost + 1;
            end if;
         end if;

         if Flags.TXE = TxEmpty then
            if Is_Empty (To_Send) then
               Control := U.CR1;
               Control.TXEIE := Disabled;
               U.CR1 := Control;
            else
               Get (To_Send, Item);
               U.DR := (DR => STM32_PAC.Bits_9 (Item), others => <>);
               Has_Room := True;
            end if;
         end if;
      end Handle;

   end Port;

   ---------------
   -- Configure --
   ---------------

   procedure Configure (Clock, Baud : HAL.Positive_Hertz) is
   begin
      Port.Start (Clock, Baud);
   end Configure;

   -----------
   -- Write --
   -----------

   procedure Write (Data : HAL.Storage_Array) is
   begin
      for Item of Data loop
         Port.Put (Item);
      end loop;
   end Write;

   ----------
   -- Read --
   ----------

   procedure Read (Item : out HAL.Storage_Element; Success : out Boolean) is
   begin
      Port.Get (Item, Success);
   end Read;

   -------------------
   -- Wait_And_Read --
   -------------------

   procedure Wait_And_Read (Item : out HAL.Storage_Element) is
   begin
      Port.Wait_And_Get (Item);
   end Wait_And_Read;

   ---------------
   -- Take_Lost --
   ---------------

   procedure Take_Lost (Count : out Natural) is
   begin
      Port.Take_Lost (Count);
   end Take_Lost;

end STM32_HAL.Interrupt_Serial;
