// SPDX-License-Identifier: Apache-2.0
//
// PORT and DMAC of the SAMD51 and the SAMD21 for Renode, as far as the demos
// need them. Strict instead of complete, like sercom.cs, which says more.
//
// Facts: SAM D5x/E5x data sheet DS60001507N, chapters 22 and 32, and SAM D21/DA1
// data sheet DS40001882, chapters 20 and 23.
using System;
using System.Collections.Generic;
using Antmicro.Renode.Core;
using Antmicro.Renode.Logging;
using Antmicro.Renode.Peripherals;
using Antmicro.Renode.Peripherals.Bus;
using Antmicro.Renode.Time;

namespace Antmicro.Renode.Peripherals.SAMD
{
    //  Group 0, which is port A. Its outputs are the GPIOs 0 to 31: high, if the
    //  pin is no output.
    public class PORT : IBytePeripheral, IDoubleWordPeripheral, IKnownSize, INumberedGPIOOutput
    {
        public PORT(IMachine machine)
        {
            lines = new Dictionary<int, IGPIO>();
            for(int i = 0; i < 32; i++) lines[i] = new GPIO();
            Update();
        }
        public IReadOnlyDictionary<int, IGPIO> Connections { get { return lines; } }
        public long Size { get { return 0x80; } }
        public void Reset()
        {
            direction = output = 0;
            Array.Clear(bytes, 0, 64);
            Update();
        }
        public byte ReadByte(long o) { if(o >= 0x30 && o < 0x60) return bytes[o - 0x30]; Bad("read", o); return 0; }
        public void WriteByte(long o, byte v) { if(o >= 0x30 && o < 0x60) bytes[o - 0x30] = v; else Bad("write", o); }
        public uint ReadDoubleWord(long o)
        {
            if(o < 0x10) return direction;
            if(o < 0x20) return output;
            Bad("read", o);
            return 0;
        }
        public void WriteDoubleWord(long o, uint v)
        {
            switch(o)
            {
                case 0x00: direction = v; break;
                case 0x04: direction &= ~v; break;
                case 0x08: direction |= v; break;
                case 0x0C: direction ^= v; break;
                case 0x10: output = v; break;
                case 0x14: output &= ~v; break;
                case 0x18: output |= v; break;
                case 0x1C: output ^= v; break;
                default: Bad("write", o); break;
            }
            Update();
        }
        private void Update()
        {
            uint level = output | ~direction;
            for(int i = 0; i < 32; i++) lines[i].Set((level >> i & 1) != 0);
        }
        private void Bad(string text, long value) { this.Log(LogLevel.Error, "MODEL ERROR: PORT: {0}: {1:X}", text, value); }

        private readonly Dictionary<int, IGPIO> lines;
        private readonly byte[] bytes = new byte[64];
        private uint direction, output;
    }

    //  Without the priorities and events. GPIO inputs: the triggers, with the
    //  number of TRIGSRC. window: the SAMD21, which has the registers of one of
    //  12 channels, and CHID says of which. They are kept as the SAMD51 has them.
    public class DMAC : IBytePeripheral, IWordPeripheral, IDoubleWordPeripheral, IKnownSize,
                        INumberedGPIOOutput, IGPIOReceiver
    {
        public DMAC(IMachine machine, bool window = false)
        {
            this.window = window;
            this.machine = machine;
            lines = new Dictionary<int, IGPIO>();
            for(int i = 0; i < 5; i++) lines[i] = new GPIO();
            for(int i = 0; i < 32; i++) channels[i] = new Channel();
        }
        public IReadOnlyDictionary<int, IGPIO> Connections { get { return lines; } }
        public long Size { get { return 0x400; } }
        public void Reset()
        {
            control = table = writeBack = 0;
            chosen = 0;
            foreach(var c in channels) c.Clear();
            Update();
        }

        public void OnGPIO(int number, bool high)
        {
            requests[number] = high;
            if(high) foreach(var c in channels) if(c.Source == number && c.Enabled) Work(c);
        }

        public ushort ReadWord(long o) { if(o == 0) return (ushort)control; Bad("read with 16 bits", o); return 0; }

        public void WriteWord(long o, ushort v)
        {
            if(o != 0) { Bad("write with 16 bits", o); return; }
            if((v & 1) != 0)
            {
                if((control & 2) != 0) Bad("SWRST while DMAENABLE is set", v);
                else Reset();
                return;
            }
            control = v;
        }

        public uint ReadDoubleWord(long o)
        {
            if(o == 0x34) return table;
            if(o == 0x38) return writeBack;
            if(window && o == 0x44)
            {
                uint c = channels[chosen].Control;
                return (c & 0x3F00) | (c >> 20 & 3) << 22;
            }
            if(!window && o >= 0x40 && o < 0x240 && (o & 0xF) == 0) return channels[(o - 0x40) / 16].Control;
            Bad("read with 32 bits", o);
            return 0;
        }

        public void WriteDoubleWord(long o, uint v)
        {
            if(o == 0x34 || o == 0x38)
            {
                if((control & 2) != 0) Bad("write while DMAENABLE is set", o);
                if((v & 15) != 0 || v < 0x20000000 || v >= 0x20030000) Bad("the address of the descriptors", v);
                if(o == 0x34) table = v; else writeBack = v;
            }
            else if(o == 0x10)
            {
                for(int i = 0; i < 32; i++)
                    if((v >> i & 1) != 0)
                    {
                        if(!channels[i].Enabled) Bad("a trigger for a channel that is off", i);
                        else Work(channels[i]);
                    }
            }
            else if(window && o == 0x44)
            {
                var c = channels[chosen];
                if(c.Enabled) Bad("CHCTRLB of a channel that is on", chosen);
                if((v & ~0xC03F00u) != 0) Bad("CHCTRLB is not in the model", v);
                c.Control = (v & 0x3F00) | (v >> 22 & 3) << 20;
            }
            else if(!window && o >= 0x40 && o < 0x240 && (o & 0xF) == 0) WriteControl((int)(o - 0x40) / 16, v);
            else Bad("write with 32 bits", o);
        }

        public byte ReadByte(long o)
        {
            if(window)
            {
                if(o == 0x3F) return (byte)chosen;
                if(o == 0x40) return (byte)channels[chosen].Control;
                if(o > 0x40 && o < 0x50) o += 16 * chosen;
            }
            if(o >= 0x40 && o < 0x240)
            {
                var c = channels[(o - 0x40) / 16];
                switch(o & 0xF)
                {
                    case 0xC: case 0xD: return c.Interrupts;
                    case 0xE: return c.Flags;
                    case 0xF: return c.Status;
                }
            }
            Bad("read with 8 bits", o);
            return 0;
        }

        public void WriteByte(long o, byte v)
        {
            if(window)
            {
                if(o == 0x3F) { if(v > 11) Bad("CHID", v); chosen = v & 15; return; }
                if(o == 0x40) { WriteControl(chosen, (channels[chosen].Control & ~0xFFu) | v); return; }
                if(o > 0x40 && o < 0x50) o += 16 * chosen;
            }
            if(o >= 0x40 && o < 0x240)
            {
                var c = channels[(o - 0x40) / 16];
                switch(o & 0xF)
                {
                    case 0xC: c.Interrupts &= (byte)~v; Update(); return;
                    case 0xD: c.Interrupts |= v; Update(); return;
                    case 0xE: c.Flags &= (byte)~v; Update(); return;
                }
            }
            Bad("write with 8 bits", o);
        }

        private void WriteControl(int number, uint v)
        {
            var c = channels[number];
            c.Number = number;
            if((v & 1) != 0)
            {
                if(c.Enabled) Bad("SWRST of a channel that is on", number);
                else c.Clear();
                Update();
                return;
            }
            if(c.Enabled && ((v ^ c.Control) & ~2u) != 0) Bad("CHCTRLA of a channel that is on", number);
            bool starts = (v & 2) != 0 && !c.Enabled;
            c.Control = v;
            if(!starts) return;
            if((control & 0x102) != 0x102) Bad("a channel, but not DMAENABLE and LVLEN0", control);
            if((v & 0x0F000000) != 0) Bad("BURSTLEN is not in the model", v);
            c.Run++;
            Fetch(c, table + 16 * (uint)number);
            if(c.Source != 0 && requests[c.Source]) Work(c);
        }

        private void Fetch(Channel c, uint address)
        {
            uint word = Bus.ReadDoubleWord(address);
            c.Descriptor = word & 0xFFFF;
            c.Count = word >> 16;
            c.From = Bus.ReadDoubleWord(address + 4);
            c.To = Bus.ReadDoubleWord(address + 8);
            c.Next = Bus.ReadDoubleWord(address + 12);
            if((word & 1) == 0)
            {
                Bad("the descriptor is not VALID", c.Number);
                c.Flags |= 5;                           //  TERR and SUSP
                c.Status |= 4;
                return;
            }
            if((word & 0xF306) != 0) Bad("BTCTRL is not in the model", word & 0xFFFF);
            if(c.Count == 0) Bad("BTCNT is 0", c.Number);
        }

        //  One beat each microsecond, which is slow, so that the program has to wait
        private void Work(Channel c)
        {
            if(c.Working || (c.Flags & 1) != 0) return;
            c.Working = true;
            uint run = c.Run;
            machine.ScheduleAction(TimeInterval.FromMicroseconds(1), _ =>
            {
                c.Working = false;
                if(c.Run != run || !c.Enabled || c.Count == 0) return;
                uint from = (c.Descriptor & 0x400) != 0 ? c.From - c.Count : c.From;
                uint to = (c.Descriptor & 0x800) != 0 ? c.To - c.Count : c.To;
                byte value = Bus.ReadByte(from);
                if(to >= 0x20000000 && to < 0x40000000) Bus.WriteByte(to, value);
                else Write(to, value);
                c.Count--;
                Bus.WriteDoubleWord(writeBack + 16 * (uint)c.Number, c.Count << 16 | c.Descriptor);
                if(c.Count == 0)
                {
                    if((c.Descriptor & 8) != 0) c.Flags |= 2;
                    if(c.Next != 0) Fetch(c, c.Next);
                    else c.Control &= ~2u;
                    Update();
                }
                else if((c.Control >> 20 & 3) != 2 || requests[c.Source]) Work(c);
            });
        }

        //  A beat of 8 bits to the register DATA of a SERCOM, which the model of
        //  the SERCOM takes only with its full size
        private void Write(uint to, byte value)
        {
            if(window) Bus.WriteWord(to, value);
            else Bus.WriteDoubleWord(to, value);
        }

        private void Update()
        {
            bool other = false;
            for(int i = 0; i < 32; i++)
            {
                bool now = (channels[i].Flags & channels[i].Interrupts) != 0;
                if(i < 4) lines[i].Set(now); else other |= now;
            }
            lines[4].Set(other);
        }

        private void Bad(string text, long value) { this.Log(LogLevel.Error, "MODEL ERROR: DMAC: {0}: {1:X}", text, value); }

        private IBusController Bus { get { return machine.SystemBus; } }

        private class Channel
        {
            public void Clear() { Control = 0; Interrupts = Flags = Status = 0; Run++; Working = false; }
            public bool Enabled { get { return (Control & 2) != 0; } }
            public int Source { get { return (int)(Control >> 8 & 0x7F); } }
            public int Number;
            public uint Control, Run, Descriptor, Count, From, To, Next;
            public byte Interrupts, Flags, Status;
            public bool Working;
        }

        private readonly IMachine machine;
        private readonly Dictionary<int, IGPIO> lines;
        private readonly Channel[] channels = new Channel[32];
        private readonly bool[] requests = new bool[128];
        private readonly bool window;
        private int chosen;
        private uint control, table, writeBack;
    }
}
