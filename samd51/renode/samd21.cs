// SPDX-License-Identifier: Apache-2.0
//
// GCLK and PM of the SAMD21 for Renode, as far as the demos need them. Strict
// instead of complete, like sercom.cs, which says more.
//
// Facts: SAM D21/DA1 data sheet DS40001882, chapters 15 and 16.
using System;
using Antmicro.Renode.Core;
using Antmicro.Renode.Logging;
using Antmicro.Renode.Peripherals;
using Antmicro.Renode.Peripherals.Bus;

namespace Antmicro.Renode.Peripherals.SAMD
{
    //  What a SERCOM asks the other peripherals, as in samd51.cs
    public static class Chip
    {
        public const bool IsSAMD21 = true;

        public static bool SercomBusClock(IMachine machine, int number)
        {
            return (machine.SystemBus.ReadDoubleWord(0x40000420) >> (2 + number) & 1) != 0;
        }

        //  In Hz, or 0 if there is none
        public static double SercomClock(IMachine machine, int number, Action<string> bad)
        {
            uint channel = GCLK.Instance.Channel(0x14 + number);               //  chapter 15.8.3
            if((channel & 0x4000) == 0) return 0;
            if((channel >> 8 & 0xF) != 0) { bad("the model knows only the generator 0"); return 0; }
            return 48e6;
        }

        public static bool HasFunctionC(IMachine machine, int pin)
        {
            uint two = machine.SystemBus.ReadByte((ulong)(0x41004430 + pin / 2));
            uint configuration = machine.SystemBus.ReadByte((ulong)(0x41004440 + pin));
            return (configuration & 1) != 0 && ((pin & 1) == 0 ? two & 0xF : two >> 4) == 2;
        }
    }

    //  Only CLKCTRL. Generator 0 has the 48 MHz that the runtime would set, but
    //  the registers for that read as 0, so its start-up leaves the clocks alone.
    public class GCLK : IBytePeripheral, IWordPeripheral, IDoubleWordPeripheral, IKnownSize
    {
        public GCLK(IMachine machine) { Instance = this; }
        public static GCLK Instance { get; private set; }
        public uint Channel(int number) { return channel[number]; }
        public long Size { get { return 0x400; } }
        public void Reset() { Array.Clear(channel, 0, 64); polls = 0; }

        //  STATUS.SYNCBUSY
        public byte ReadByte(long o) { return (byte)(o == 1 && polls > 0 && polls-- > 0 ? 0x80 : 0); }
        public void WriteByte(long o, byte v) { Bad("write with 8 bits", o); }
        public ushort ReadWord(long o) { return (ushort)(o == 2 ? channel[chosen] : 0); }
        public void WriteWord(long o, ushort v)
        {
            if(o != 2) { Bad("write with 16 bits", o); return; }
            uint old = channel[v & 0x3F];
            if((old & v & 0x4000) != 0 && ((old ^ v) & 0xF00) != 0) Bad("GEN of a channel that is on", v);
            channel[v & 0x3F] = v;
            chosen = v & 0x3F;
            polls = 3;
        }
        public uint ReadDoubleWord(long o) { return 0; }
        public void WriteDoubleWord(long o, uint v) { Bad("write with 32 bits", o); }

        private void Bad(string text, long value) { this.Log(LogLevel.Error, "MODEL ERROR: GCLK: {0}: {1:X}", text, value); }

        private readonly uint[] channel = new uint[64];
        private int polls, chosen;
    }

    //  Only the masks. With a rate of 1 or 2 for the buses nothing else counts here
    public class PM : IBytePeripheral, IDoubleWordPeripheral, IKnownSize
    {
        public PM(IMachine machine) { Reset(); }
        public long Size { get { return 0x400; } }
        public void Reset() { masks = new uint[] {0x7F, 0x7F, 0x7F, 0x10000}; }
        public byte ReadByte(long o) { return 0; }
        public void WriteByte(long o, byte v) { }
        public uint ReadDoubleWord(long o) { return o >= 0x14 && o < 0x24 ? masks[(o - 0x14) / 4] : 0; }
        public void WriteDoubleWord(long o, uint v) { if(o >= 0x14 && o < 0x24) masks[(o - 0x14) / 4] = v; }
        private uint[] masks;
    }
}
