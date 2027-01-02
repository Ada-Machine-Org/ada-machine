--  SPDX-License-Identifier: Apache-2.0
--
package body SAMD_HAL.Serial_Interrupt
  with SPARK_Mode
is
   use SAMD_PAC.SERCOM;
   use HAL.Byte_Queue;
   use type HAL.Bus_Status;

   protected body Port is

      procedure Start
        (Clock, Baud : HAL.Positive_Hertz; Status : out HAL.Bus_Status) is
      begin
         --  Here and not before the call: nobody else may use the registers
         --  while the handler can run
         Polled.Configure (Clock, Baud, Status);
         --  A task that waits for space goes on. Without this it would wait for
         --  ever, because the interrupt that makes space is off now
         Clear (Transmit);
         Clear (Receive);
         Space := True;
         if Status = HAL.Ok then
            U.USART_INT_INTENSET := (RXC => True, others => <>);
         end if;
      end Start;

      entry Put (Item : HAL.Storage_Element) when Space is
      begin
         if not Is_Full (Transmit) then
            Put (Transmit, Item);
         end if;
         Space := not Is_Full (Transmit);
         --  DRE is set as long as the register is empty, so the interrupt
         --  comes at once if nothing is on its way
         U.USART_INT_INTENSET := (DRE => True, others => <>);
      end Put;

      procedure Get (Item : out HAL.Storage_Element; Available : out Boolean) is
      begin
         Available := not Is_Empty (Receive);
         if Available then
            Get (Receive, Item);
         else
            Item := 0;
         end if;
      end Get;

      procedure Handle is
         Flags     : constant USART_INT_INTFLAG_Register := U.USART_INT_INTFLAG;
         Enabled   : constant USART_INT_INTENSET_Register :=
           U.USART_INT_INTENSET;
         Item      : HAL.Storage_Element;
         Available : Boolean;
      begin
         Polled.Read (Item, Available);
         if Available and then not Is_Full (Receive) then
            Put (Receive, Item);
         end if;
         --  DRE is set most of the time, also if it is not the reason
         if Flags.DRE and Enabled.DRE then
            if Is_Empty (Transmit) then
               U.USART_INT_INTENCLR := (DRE => True, others => <>);
            else
               Get (Transmit, Item);
               Space := True;
               Data_Register.Put_USART (Item);
            end if;
         end if;
      end Handle;

   end Port;

   procedure Configure
     (Clock, Baud : HAL.Positive_Hertz; Status : out HAL.Bus_Status) is
   begin
      Port.Start (Clock, Baud, Status);
   end Configure;

   procedure Write (Data : HAL.Storage_Array) is
   begin
      for Element of Data loop
         Port.Put (Element);
      end loop;
   end Write;

   procedure Read (Item : out HAL.Storage_Element; Available : out Boolean) is
   begin
      Port.Get (Item, Available);
   end Read;

end SAMD_HAL.Serial_Interrupt;
