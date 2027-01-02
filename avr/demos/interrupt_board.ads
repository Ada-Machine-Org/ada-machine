--  SPDX-License-Identifier: Apache-2.0
--
--  Two USARTs of an ATmega2560 with interrupts, and a task that sends

pragma Profile (Jorvik);
pragma Partition_Elaboration_Policy (Sequential);

with AVR_HAL.Buffered_Serial;
with AVR_PAC.USART;
with HAL.Text;

package Interrupt_Board
  with SPARK_Mode
is

   package Console is new AVR_HAL.Buffered_Serial (AVR_PAC.USART.USART0);
   package Output is new HAL.Text (Console.Write);

   package Port is new
     AVR_HAL.Buffered_Serial
       (AVR_PAC.USART.USART1,
        Transmit_Capacity => 8,
        Receive_Capacity  => 16);

   protected Ready is
      procedure Open;
      entry Wait;
   private
      Is_Open : Boolean := False;
   end Ready;
   --  The task waits until Port has its baud rate

   task Sender;
   --  Sends the bytes 0 to 199 to Port

end Interrupt_Board;
