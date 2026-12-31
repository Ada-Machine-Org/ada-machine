--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  FrSky.Generic_Protocol -- signature of a protocol, as FrSky.Receiver and
--  a store for bindings need it. No code; FrSky.D8.Protocol,
--  FrSky.D16.Protocol, FrSky.LR12.Protocol and FrSky.Auto.Protocol are
--  instances.
--
--  What differs from protocol to protocol is asked with the Details, since
--  FrSky.Auto knows only from them which one it is. Where there is one answer
--  only, the compiler sees it, and the question costs nothing.
with FrSky.Failsafe;
with Machine; use Machine;
generic
   --  What binding yields beyond FrSky.Binding.
   type Details is private;
   with function Family_Of (D : Details) return Family;

   --  ---- Packets ----

   --  A packet as read from the radio: a length byte, what it announces, and
   --  two status bytes that the CC2500 appends. If a protocol has packets of
   --  several lengths, the type has room for the longest.
   type Packet_Index is range <>;
   type Packet is array (Packet_Index) of Byte;
   --  The last status byte of the packet that begins with this length byte;
   --  Packet_Index'First if no packet of this protocol does.
   with function Last_Byte (Length : Byte; D : Details) return Packet_Index;
   --  Arrived as it was sent. The other functions are asked about intact
   --  packets only.
   with function Is_Intact (P : Packet; D : Details) return Boolean;
   with function Raw_Signal (P : Packet; D : Details)
     return Raw_Signal_Strength;

   --  If packets come in pieces (see FrSky.Piece), they are put together in
   --  an Assembly, and Last_Byte is not asked.
   with function In_Pieces (D : Details) return Boolean;
   type Assembly is private;
   with procedure Start_Packet (A : in out Assembly);
   with procedure Take_Piece (A    : in out Assembly;
                              Data : Piece;
                              How  : out Progress);
   --  Signal: as measured. Asked when Take_Piece has said Complete.
   with function To_Packet (A : Assembly; Signal : Raw_Signal_Strength)
     return Packet;

   --  ---- Binding ----

   --  A stored binding keeps the first Stored_Details bytes of the Details'
   --  image. Valid is False for an image that To_Image does not make, and for
   --  a family that is not this protocol's.
   with function Stored_Details (F : Family) return Details_Count;
   with function To_Image (D : Details) return Details_Image;
   with procedure To_Details (F     : Family;
                              I     : Details_Image;
                              D     : out Details;
                              Valid : out Boolean);

   --  What the radio can listen for while binding. One setting may not hear
   --  every variant of the protocol; binding then goes through all of these.
   type Bind_Signal is (<>);
   with function Modem_To_Bind (S : Bind_Signal) return Modem_Settings;
   with function Tuning (S : Bind_Signal) return Tuning_Plan;
   --  What is known from listening for S, before a packet tells more.
   with function Expected (S : Bind_Signal) return Details;
   with function Is_Bind_Packet (P : Packet; S : Bind_Signal) return Boolean;
   --  Take what a bind packet tells. Have says which fragments are there and
   --  starts all False; when all are True, B and D are complete.
   with procedure Learn (P    : Packet;
                         S    : Bind_Signal;
                         B    : in out Binding;
                         D    : in out Details;
                         Have : in out Fragment_Set);

   --  ---- In operation ----

   with function Modem (D : Details) return Modem_Settings;
   with function Is_Own (P : Packet; Id : Transmitter_Id; D : Details)
     return Boolean;

   --  What the last packet said, as far as the next slots depend on it.
   type Link is private;
   with procedure Follow (P : Packet; D : Details; L : in out Link);
   with procedure Next_Slot (L : in out Link);
   with function Step (L : Link) return Hop_Index;
                                       --  in the hop table, per slot
   with function Slot_Time (D : Details) return Microseconds;

   --  Take the packet's values. Fresh says for which banks it had any. A
   --  channel that the transmitter says it does not have becomes No_Value.
   with procedure Take_Channels (P      : Packet;
                                 D      : Details;
                                 Values : in out Channel_Banks;
                                 Fresh  : out Bank_Set);
   --  Add the settings for the failsafe that the packet has, and say for
   --  which banks there were any. Left out: the protocol does not send them.
   with procedure Take_Failsafe (P     : Packet;
                                 D     : Details;
                                 Found : in out Failsafe.Collections;
                                 Fresh : in out Bank_Set) is null;
   --  The bank for the servo outputs, as set in the transmitter's model.
   with function Outputs (D : Details) return Bank;

   --  ---- Telemetry ----

   --  Either some slots are the receiver's, with a radio channel of their
   --  own; or the reply follows the packet in the same slot and on the same
   --  channel.
   with function Own_Slots (D : Details) return Boolean;
   with function Is_Reply_Slot (L : Link) return Boolean;
                                       --  asked if Own_Slots
   with function Wants_Reply (D : Details) return Boolean;
   --  When to send, counted from the end of the packet, and when to listen
   --  again, counted from when the slot's packet ends or would have ended.
   with function Reply_After (D : Details) return Microseconds;
   with function Listen_After (D : Details) return Microseconds;

   --  The transmitter shows A1 as the receiver's voltage, in steps of 0.1 V.
   --  Otherwise its user decides what A1 is.
   with function A1_Is_Voltage (D : Details) return Boolean;

   type Frame_Index is range <>;
   type Frame is array (Frame_Index) of Byte;
   --  The reply is Reply (Reply'First .. Last).
   with procedure Make_Reply (Id     : Transmitter_Id;
                              L      : in out Link;
                              RSSI   : RSSI_dBm;
                              A1, A2 : Analogue_Value;
                              Reply  : out Frame;
                              Last   : out Frame_Index);

   --  A slot is given up this long after its packet's end was due: late
   --  enough for jitter, early enough to be on the next channel in time.
   with function Grace (D : Details) return Microseconds;
package FrSky.Generic_Protocol
  with Pure, SPARK_Mode
is
   type Full_Binding is record
      Common  : Binding;
      Details : Generic_Protocol.Details;
   end record;
end FrSky.Generic_Protocol;
