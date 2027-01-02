// SPDX-License-Identifier: Apache-2.0
//
// The SERCOM of the SAMD51 and the SAMD21 for Renode as UART, I2C controller and SPI
// controller, with a BME280 at the I2C address 0x76 and at the SPI. The model of
// Renode 1.17.1, UART.SAMD5_UART, is for the UART only.
//
// The model is strict instead of complete: it logs "MODEL ERROR" when the
// program does what the data sheet forbids, and the demo fails. The author of
// the drivers has written it, from the same data sheet. So it finds mistakes in
// the drivers, but not a wrong understanding of the data sheet.
//
// Facts: SAM D5x/E5x data sheet DS60001507N, chapters 33 to 36; for the sensor
// the data sheet of the BME280, BST-BME280-DS002. What the SAMD21 has in another
// way: its data sheet DS40001882, chapters 25 to 28.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using Antmicro.Renode.Core;
using Antmicro.Renode.Logging;
using Antmicro.Renode.Peripherals;
using Antmicro.Renode.Peripherals.Bus;
using Antmicro.Renode.Peripherals.UART;
using Antmicro.Renode.Time;

namespace Antmicro.Renode.Peripherals.SAMD
{
    public class SERCOM : IBytePeripheral, IWordPeripheral, IDoubleWordPeripheral, IKnownSize,
                          INumberedGPIOOutput, IGPIOReceiver, IUART
    {
        //  number: of the SERCOM. pad0: its pad 0 is at this pin of port A, with
        //  function C, and the other pads are at the next ones.
        public SERCOM(IMachine machine, int number, int pad0)
        {
            this.machine = machine;
            this.number = number;
            this.pad0 = pad0;
            lines = new Dictionary<int, IGPIO>();
            for(int i = 0; i < 6; i++) lines[i] = new GPIO();
            sensor = new Sensor(text => Bad(text));
            ResetRegisters();
        }

        //  0 to 3: interrupts. 4: the DMA trigger TX. 5: the DMA trigger RX.
        public IReadOnlyDictionary<int, IGPIO> Connections { get { return lines; } }

        public long Size { get { return 0x400; } }

        public void Reset()
        {
            ResetRegisters();
            Update();
        }

        //  The file common/bme280_registers.txt
        public void LoadSensor(string path) { sensor.Load(path); }

        //  What the program has set, for the demos
        public string Report { get { return report; } }

        //  0: the pin that selects the sensor for the SPI, low is selected
        public void OnGPIO(int input, bool high)
        {
            if(!high == selected) return;
            if(Mode == SPI && shifting) Bad("the sensor is released before the last bit is sent");
            selected = !high;
            sensor.Begin();
        }

        // ------------------------------------------------------------ registers

        public byte ReadByte(long o) { return (byte)Read(o, 1); }
        public ushort ReadWord(long o) { return (ushort)Read(o, 2); }
        public uint ReadDoubleWord(long o) { return Read(o, 4); }
        public void WriteByte(long o, byte v) { Write(o, 1, v); }
        public void WriteWord(long o, ushort v) { Write(o, 2, v); }
        public void WriteDoubleWord(long o, uint v) { Write(o, 4, v); }

        private bool Accepted(string what, long o, int size)
        {
            int right;
            if(!Chip.SercomBusClock(machine, number)) { Bad(what + " without the clock CLK_SERCOMn_APB", o); return false; }
            if(!Sizes.TryGetValue(o, out right)) { Bad(what + " of an unknown register", o); return false; }
            if(o == 0x0C) right = Mode == I2C ? 4 : Mode == SPI ? 1 : 2;
            if(Chip.IsSAMD21 && o == 0x08) { Bad(what + " of an unknown register", o); return false; }
            if(Chip.IsSAMD21 && o == 0x28) right = Mode == I2C ? 1 : Mode == SPI ? 4 : 2;
            if(size != right) { Bad(what + " with " + 8 * size + " bits", o); return false; }
            return true;
        }

        private uint Read(long o, int size)
        {
            if(!Accepted("read", o, size)) return 0;
            if((busy & SWRST) != 0 && o != 0x00 && o != 0x1C) Bad("read during the reset", o);
            switch(o)
            {
                case 0x00: return ctrla;
                case 0x04: return ctrlb;
                case 0x08: return ctrlc;
                case 0x0C: return baud;
                case 0x14:
                case 0x16: return enabled;
                case 0x18: return Flags;
                case 0x1A: return Status;
                case 0x1C: return Synchronize();
                case 0x24: return addr;
                case 0x28: return ReadData();
            }
            return 0;
        }

        private void Write(long o, int size, uint v)
        {
            if(!Accepted("write", o, size)) return;
            if((busy & SWRST) != 0) { Bad("write during the reset", o); return; }
            bool on = (ctrla & 2) != 0;
            switch(o)
            {
                case 0x00:
                    if((v & 1) != 0) { ResetRegisters(); Busy(SWRST); ctrla = 1; break; }
                    if((busy & ENABLE) != 0) Bad("write before ENABLE is synchronized", o);
                    if(on && ((v ^ ctrla) & ~2u) != 0) Bad("write while it is enabled", o);
                    if(((v ^ ctrla) & 2) != 0) { ctrla = v; Busy(ENABLE); if((v & 2) != 0) Start(); }
                    else ctrla = v;
                    break;
                case 0x04:
                    if((busy & CTRLB) != 0) Bad("write before CTRLB is synchronized", o);
                    WriteControlB(v, on);
                    break;
                case 0x08: if(on) Bad("write while it is enabled", o); ctrlc = v; break;
                case 0x0C: if(on) Bad("write while it is enabled", o); baud = v; break;
                case 0x14: enabled &= ~v; break;
                case 0x16: enabled |= v; break;
                case 0x18: flags &= ~v; break;
                case 0x1A: WriteStatus(v); break;
                case 0x24: WriteAddress(v); break;
                case 0x28: WriteData(v); break;
                default: Bad("write of a register that is not in the model", o); break;
            }
            Update();
        }

        private void ResetRegisters()
        {
            ctrla = ctrlb = ctrlc = baud = enabled = flags = busy = addr = status = 0;
            bus = UNKNOWN;
            received.Clear();
            waiting = null;
            shifting = reading = false;
            run++;
        }

        private uint Mode { get { return (ctrla >> 2) & 7; } }

        //  Writes cross from one clock to the other. Without the second clock they
        //  never do. Here they do when SYNCBUSY has been read three times.
        private void Busy(uint bits) { busy |= bits; polls = 3; }

        private uint Synchronize()
        {
            uint now = busy;
            if(busy != 0 && Clock != 0 && --polls == 0)
            {
                if((busy & SWRST) != 0) ctrla = 0;
                busy = 0;
            }
            return now;
        }

        private double Clock { get { return Chip.SercomClock(machine, number, text => Bad(text)); } }

        private void Start()
        {
            bits = 0;
            report = "no clock";
            if(Clock == 0) return;
            switch(Mode)
            {
                case UART:
                    if((ctrlb & 0x30000) != 0) Busy(CTRLB);
                    switch(ctrla >> 13 & 7)
                    {
                        case 0: bits = Clock / 16 * (1 - baud / 65536.0); break;
                        case 1:
                            bits = Clock / 16 / ((baud & 0x1FFF) + (baud >> 13) / 8.0);
                            if((baud & 0x1FFF) == 0) Bad("the divider is 0");
                            break;
                        default: Bad("SAMPR is not in the model", ctrla); break;
                    }
                    Pad(0);                              //  TxD, for all values of TXPO
                    if((ctrlb & 0x20000) != 0) Pad((int)(ctrla >> 20 & 3));
                    report = F("{0:0} baud", bits);
                    break;
                case I2C:
                    double low = ((baud >> 8 & 0xFF) + 5) / Clock, high = ((baud & 0xFF) + 5) / Clock;
                    if((baud >> 8 & 0xFF) == 0) low = high;
                    bits = Math.Round(1 / (low + high));
                    //  UM10204, table 10: the shortest times for the three modes
                    bool good = bits <= 100000 ? low >= 4.7e-6 && high >= 4.0e-6
                              : bits <= 400000 ? low >= 1.3e-6 && high >= 0.6e-6
                                               : low >= 0.5e-6 && high >= 0.26e-6;
                    if(!good || bits > 1000000) Bad(F("SCL is {0:0} ns low and {1:0} ns high", low * 1e9, high * 1e9));
                    if(bits > 400000 && (ctrla >> 24 & 3) != 1) Bad("SPEED does not fit", ctrla);
                    Pad(0);
                    Pad(1);
                    report = F("{0:0} Hz, low {1:0} ns, high {2:0} ns", bits, low * 1e9, high * 1e9);
                    break;
                case SPI:
                    if((ctrlb & 0x20000) != 0) Busy(CTRLB);
                    bits = Clock / 2 / (baud + 1);
                    Pad((ctrla >> 16 & 3) == 0 ? 0 : 3);
                    Pad(1);
                    Pad((int)(ctrla >> 20 & 3));
                    if((ctrla & 1u << 30) != 0) Bad("the lowest bit first");
                    report = F("{0:0} Hz, CPOL {1}, CPHA {2}", bits, ctrla >> 29 & 1, ctrla >> 28 & 1);
                    break;
                default: Bad("MODE is not in the model", ctrla); break;
            }
        }

        private void Pad(int pad)
        {
            if(!Chip.HasFunctionC(machine, pad0 + pad)) Bad(F("PA{0} is not connected to the SERCOM", pad0 + pad));
        }

        private void WriteControlB(uint v, bool on)
        {
            uint always = Mode == UART ? 0x30000u : Mode == SPI ? 0x20000u : 0x70000u;
            if(on && ((v ^ ctrlb) & ~always) != 0) Bad("write of CTRLB while it is enabled", v);
            if(Mode != I2C)
            {
                if(on) Busy(CTRLB);
                ctrlb = v;
                return;
            }
            ctrlb = v & ~0x30000u;
            if((v >> 16 & 3) != 0) Command(v >> 16 & 3, (v & 0x40000) != 0);
        }

        private uint Flags
        {
            get
            {
                if(Mode == I2C) return flags;
                uint f = flags;
                if((ctrla & 2) != 0 && busy == 0 && waiting == null && (Mode == SPI || (ctrlb & 0x10000) != 0)) f |= 1;
                if(received.Count > 0) f |= 4;
                return f;
            }
        }

        private uint Status { get { return Mode == I2C ? status | bus << 4 : status; } }

        private void WriteStatus(uint v)
        {
            status &= ~(v & (Mode == I2C ? 0x3u : 0x37u));
            if(Mode != I2C || (v >> 4 & 3) == 0) return;
            if((v >> 4 & 3) != IDLE) Bad("STATUS.BUSSTATE", v);
            if((busy & (ENABLE | SYSOP)) != 0) Bad("write before SYSOP is synchronized", 0x1A);
            bus = IDLE;
            Busy(SYSOP);
        }

        private uint ReadData()
        {
            if(Mode == I2C)
            {
                if((flags & SB) == 0) Bad("DATA is read before a byte has come");
                return data;
            }
            if(received.Count == 0) { Bad("DATA is read, but it is empty"); return 0; }
            uint value = received.Dequeue();
            Update();
            return value;
        }

        private void WriteData(uint v)
        {
            if(Mode == I2C) { SendByte((byte)v); return; }
            if((Flags & 1) == 0) { Bad("DATA is written, but DRE is 0"); return; }
            flags &= ~2u;
            waiting = (byte)v;
            if(!shifting) Shift();
        }

        private void After(double count, Action action)
        {
            if(bits <= 1) { Bad("there is no bit rate"); return; }
            uint started = run;
            machine.ScheduleAction(TimeInterval.FromMicroseconds((ulong)Math.Max(1, count * 1e6 / bits)), _ =>
            {
                if(started != run) return;
                action();
                Update();
            });
        }

        private void Update()
        {
            uint active = Flags & enabled;
            uint now = Flags;
            lines[0].Set((active & 1) != 0);
            lines[1].Set((active & 2) != 0);
            lines[2].Set((active & 4) != 0);
            lines[3].Set((active & 0xF8) != 0);
            lines[4].Set(Mode != I2C && (now & 1) != 0);
            lines[5].Set(Mode != I2C && (now & 4) != 0);
        }

        // ---------------------------------------------------------- UART and SPI

        private void Shift()
        {
            byte value = waiting.Value;
            waiting = null;
            shifting = true;
            After(Mode == UART ? 10 : 8, () =>
            {
                shifting = false;
                if(Mode == UART) { var sent = CharReceived; if(sent != null) sent(value); }
                else Receive(Exchange(value));
                if(waiting != null) Shift();
                else flags |= 2;
            });
        }

        private byte Exchange(byte value)
        {
            if(!selected) return 0xFF;
            uint mode = ctrla >> 28 & 3;              //  bit 0 is CPHA, bit 1 CPOL
            if(mode != 0 && mode != 3) Bad("the sensor only has the SPI modes 0 and 3");
            if(bits > 10000000) Bad("SCK is too fast for the sensor");
            return sensor.Exchange(value);
        }

        private void Receive(byte value)
        {
            if((ctrlb & 0x20000) == 0) return;
            if(received.Count == 2) { status |= 4; flags |= 0x80; Bad("a byte is lost, because the program did not read DATA"); return; }
            received.Enqueue(value);
        }

        public event Action<byte> CharReceived;

        //  From the monitor of Renode: what comes at RxD
        public void WriteChar(byte value)
        {
            if(Mode != UART || (ctrla & 2) == 0) { this.Log(LogLevel.Warning, "RxD: {0:X} is lost", value); return; }
            Receive(value);
            Update();
        }

        public uint BaudRate { get { return (uint)Math.Round(bits); } }
        public Bits StopBits { get { return Bits.One; } }
        public Parity ParityBit { get { return Parity.None; } }

        // ------------------------------------------------------------------ I2C

        private void WriteAddress(uint v)
        {
            if(Mode != I2C) { Bad("ADDR is not in the model for this mode"); return; }
            if((busy & SYSOP) != 0) Bad("write before SYSOP is synchronized", 0x24);
            if(bus == UNKNOWN || bus == BUSY) { Bad("ADDR is written, but the bus is not free"); return; }
            if(bus == OWNER && (flags & (MB | SB)) == 0) { Bad("ADDR is written while a byte is on the way"); return; }
            if(bus == OWNER && reading && !refused) Bad("a repeated START after a byte without NACK");
            Busy(SYSOP);
            addr = v;
            flags &= ~(MB | SB);
            status = 0;
            bus = OWNER;
            reading = (v & 1) != 0;
            refused = false;
            sensor.Begin();
            switch(v >> 1 & 0x3FF)
            {
                case 0x76: After(10, () => { if(reading) NextByte(); else flags |= MB; }); break;
                //  Three addresses for what a device can do wrong
                case 0x11: After(5, () => Lost(2)); break;
                case 0x12: After(5, () => Lost(3)); break;
                case 0x13: break;                    //  holds SCL for ever
                default: After(10, () => { flags |= MB; status |= RXNACK; }); break;
            }
        }

        private void Lost(uint reason)
        {
            flags |= MB | 0x80;
            status |= reason;
            bus = BUSY;
            //  The other controller is ready at some time
            After(50, () => { if(bus == BUSY) bus = IDLE; });
        }

        private void SendByte(byte v)
        {
            if((busy & SYSOP) != 0) Bad("write before SYSOP is synchronized", 0x28);
            if(bus != OWNER || reading || (flags & MB) == 0 || (status & RXNACK) != 0) { Bad("DATA is written, but the sensor does not wait for a byte"); return; }
            Busy(SYSOP);
            flags &= ~MB;
            After(9, () => { sensor.WriteI2C(v); flags |= MB; });
        }

        private void NextByte() { data = sensor.Next(); flags |= SB; }

        private void Command(uint command, bool refuse)
        {
            if((busy & SYSOP) != 0) Bad("write before SYSOP is synchronized", 0x04);
            if(bus != OWNER || (flags & (MB | SB)) == 0) { Bad("a command, but the bus is not stopped"); return; }
            Busy(SYSOP);
            if(reading && (flags & SB) != 0) refused = refuse;
            flags &= ~(MB | SB);
            if(command == 2)
            {
                if(!reading || refused) { Bad("the command to read a byte, but none can come"); return; }
                After(9, NextByte);
            }
            else if(command == 3)
            {
                //  A device that got an ACK sends the next byte, and can hold SDA
                //  low, so there is no STOP
                if(reading && (status & RXNACK) == 0 && !refused) Bad("STOP after a byte without NACK");
                After(1, () => bus = IDLE);
            }
            else Bad("CMD", command);
        }

        // -------------------------------------------------------------- the rest

        private static string F(string text, params object[] v) { return string.Format(CultureInfo.InvariantCulture, text, v); }
        private void Bad(string text) { this.Log(LogLevel.Error, "MODEL ERROR: SERCOM{0}: {1}", number, text); }
        private void Bad(string text, long value) { Bad(F("{0}: {1:X}", text, value)); }

        private const uint UART = 1, SPI = 3, I2C = 5;
        private const uint SWRST = 1, ENABLE = 2, CTRLB = 4, SYSOP = 4;
        private const uint MB = 1, SB = 2, RXNACK = 4;
        private const uint UNKNOWN = 0, IDLE = 1, OWNER = 2, BUSY = 3;
        //  Offset and number of bytes; BAUD has 4 for I2C, and 1 for SPI
        private readonly Dictionary<long, int> Sizes = new Dictionary<long, int>
        {
            {0x00, 4}, {0x04, 4}, {0x08, 4}, {0x0C, 2}, {0x14, 1}, {0x16, 1}, {0x18, 1}, {0x1A, 2}, {0x1C, 4},
            {0x24, 4}, {0x28, 4},
        };
        private readonly IMachine machine;
        private readonly int number, pad0;
        private readonly Dictionary<int, IGPIO> lines;
        private readonly Sensor sensor;
        private readonly Queue<byte> received = new Queue<byte>();
        private uint ctrla, ctrlb, ctrlc, baud, enabled, flags, busy, addr, status, bus, run;
        private int polls;
        private byte data;
        private byte? waiting;
        private bool shifting, reading, refused, selected;
        private double bits;
        private string report = "";
    }

    //  The registers of a BME280 with both of its interfaces
    public class Sensor
    {
        public Sensor(Action<string> bad) { this.bad = bad; }

        public void Load(string path)
        {
            foreach(var line in File.ReadAllLines(path))
            {
                var words = line.Split('#')[0].Split(new[] {' '}, StringSplitOptions.RemoveEmptyEntries);
                if(words.Length == 0) continue;
                int at = Convert.ToInt32(words[0], 16);
                for(int i = 1; i < words.Length; i++) registers[at++] = Convert.ToByte(words[i], 16);
            }
            loaded = true;
        }

        //  START, or the pin CSB goes low
        public void Begin() { first = true; }

        public byte Next()
        {
            if(!loaded) bad("the sensor has no registers: LoadSensor");
            return registers[pointer++ & 0xFF];
        }

        //  The address of a register, then its value, then the next pair
        public void WriteI2C(byte v)
        {
            if(first) pointer = v;
            else registers[pointer & 0xFF] = v;
            first = !first;
        }

        //  The same, but bit 7 of the address says what to do
        public byte Exchange(byte v)
        {
            if(first)
            {
                sending = (v & 0x80) != 0;
                pointer = v | 0x80;
                first = false;
                return 0xFF;
            }
            if(sending) return Next();
            registers[pointer & 0xFF] = v;
            first = true;
            return 0xFF;
        }

        private readonly Action<string> bad;
        private readonly byte[] registers = new byte[256];
        private int pointer;
        private bool first = true, sending, loaded;
    }
}
