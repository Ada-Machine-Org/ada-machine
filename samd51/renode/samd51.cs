// SPDX-License-Identifier: Apache-2.0
//
// GCLK and MCLK of the SAMD51 for Renode, as far as the demos need
// them. Strict instead of complete, like sercom.cs, which says more.
//
// Facts: SAM D5x/E5x data sheet DS60001507N, chapters 14 and 15.
using System;
using Antmicro.Renode.Core;
using Antmicro.Renode.Logging;
using Antmicro.Renode.Peripherals;
using Antmicro.Renode.Peripherals.Bus;

namespace Antmicro.Renode.Peripherals.SAMD
{
    //  What a SERCOM asks the other peripherals. samd21.cs has the same class, and
    //  only one of both files is loaded.
    public static class Chip
    {
        public const bool IsSAMD21 = false;

        private static readonly uint[] Channel = {7, 8, 23, 24, 34, 35};              //  table 14-9
        private static readonly uint[] Mask = {0x14, 0x14, 0x18, 0x18, 0x20, 0x20};  //  MCLK.APBxMASK
        private static readonly int[] Bit = {12, 13, 9, 10, 0, 1};

        public static bool SercomBusClock(IMachine machine, int number)
        {
            return (machine.SystemBus.ReadDoubleWord(0x40000800 + Mask[number]) >> Bit[number] & 1) != 0;
        }

        //  In Hz, or 0 if there is none
        public static double SercomClock(IMachine machine, int number, Action<string> bad)
        {
            uint channel = GCLK.Instance.Channel(Channel[number]);
            if((channel & 0x40) == 0) return 0;
            uint generator = machine.SystemBus.ReadDoubleWord(0x40001C20 + 4 * (channel & 0xF));
            if((generator & 0x100) == 0) return 0;
            if((generator & 0x1F) != 6 || (generator >> 12 & 1) != 0) { bad("the model knows only the clock DFLL"); return 0; }
            return 48e6 / Math.Max(1, generator >> 16);
        }

        public static bool HasFunctionC(IMachine machine, int pin)
        {
            uint two = machine.SystemBus.ReadByte((ulong)(0x41008030 + pin / 2));
            uint configuration = machine.SystemBus.ReadByte((ulong)(0x41008040 + pin));
            return (configuration & 1) != 0 && ((pin & 1) == 0 ? two & 0xF : two >> 4) == 2;
        }
    }

    //  GENCTRL0 reads as 0 after the start, not as 0x106. With 0 the start-up code
    //  of the runtime does not set up the clocks, which are not in this model.
    public class GCLK : IDoubleWordPeripheral, IKnownSize
    {
        public GCLK(IMachine machine) { Instance = this; }
        public static GCLK Instance { get; private set; }

        //  What the program has written, also if it is not valid yet
        public uint Channel(uint number) { return channel[number]; }

        public long Size { get { return 0x400; } }
        public void Reset() { Array.Clear(generator, 0, 12); Array.Clear(channel, 0, 48); busy = 0; }

        public uint ReadDoubleWord(long o)
        {
            if(o == 4) { uint now = busy; if(busy != 0 && --polls == 0) busy = 0; return now; }
            if(o >= 0x20 && o < 0x50) return generator[(o - 0x20) / 4];
            if(o >= 0x80 && o < 0x140)
            {
                long c = (o - 0x80) / 4;
                //  CHEN changes a bit later than it is written
                uint now = shown[c];
                shown[c] = channel[c];
                return now;
            }
            return 0;
        }

        public void WriteDoubleWord(long o, uint v)
        {
            if(o >= 0x20 && o < 0x50)
            {
                long g = (o - 0x20) / 4;
                if((busy >> (int)(g + 2) & 1) != 0) Bad("GENCTRL before it is synchronized", g);
                generator[g] = v;
                busy |= 1u << (int)(g + 2);
                polls = 3;
            }
            else if(o >= 0x80 && o < 0x140)
            {
                long c = (o - 0x80) / 4;
                if(shown[c] != channel[c]) Bad("PCHCTRL before CHEN has changed", c);
                if((channel[c] & 0x40) != 0 && ((v ^ channel[c]) & 0xF) != 0) Bad("GEN of a channel that is on", c);
                channel[c] = v;
                shown[c] = v ^ ((v ^ shown[c]) & 0x40);
            }
            else Bad("write", o);
        }

        private void Bad(string text, long value) { this.Log(LogLevel.Error, "MODEL ERROR: GCLK: {0}: {1:X}", text, value); }

        private readonly uint[] generator = new uint[12], channel = new uint[48], shown = new uint[48];
        private uint busy;
        private int polls;
    }

    public class MCLK : IDoubleWordPeripheral, IKnownSize
    {
        public MCLK(IMachine machine) { Reset(); }
        public long Size { get { return 0x400; } }
        public void Reset()
        {
            Array.Clear(registers, 0, registers.Length);
            registers[4] = 0xFFFFFF;
            registers[5] = 0x7FF;
            registers[6] = 0x18056;
            registers[7] = 0x2000;
        }
        public uint ReadDoubleWord(long o) { return o < 0x24 ? registers[o / 4] : 0; }
        public void WriteDoubleWord(long o, uint v) { if(o < 0x24) registers[o / 4] = v; }
        private readonly uint[] registers = new uint[9];
    }
}
