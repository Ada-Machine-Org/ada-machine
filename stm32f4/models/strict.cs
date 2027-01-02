//  SPDX-License-Identifier: Apache-2.0
//
//  Models of USART, I2C, SPI and DMA of the STM32F4 for Renode, and of the
//  devices at the buses. The models of Renode forgive much. These ones are strict
//  instead of complete: they need time for each bit, and they log "MODEL ERROR"
//  when the program does what the reference manual forbids, or uses a peripheral
//  without its clock or its pins. tools/simulators.py fails a demo with such a
//  line.
//
//  Written from the knowledge of reference manual RM0090: chapters 10 (DMA),
//  27 (I2C), 28 (SPI) and 30 (USART). Only what the demos need is there.
using System;
using System.Collections.Generic;
using System.IO;
using System.Globalization;
using System.Linq;
using Antmicro.Renode.Core;
using Antmicro.Renode.Logging;
using Antmicro.Renode.Peripherals;
using Antmicro.Renode.Peripherals.Bus;
using Antmicro.Renode.Peripherals.UART;
using Antmicro.Renode.Time;

namespace Antmicro.Renode.Peripherals.Strict
{
    public abstract class Strict : IDoubleWordPeripheral, IWordPeripheral, IBytePeripheral, IKnownSize
    {
        protected Strict(IMachine machine, long enableRegister, int enableBit)
        {
            this.machine = machine;
            this.enableRegister = enableRegister;
            this.enableBit = enableBit;
        }

        public abstract void Reset();
        protected abstract uint Read(long offset);
        protected abstract void Write(long offset, uint value);

        public uint ReadDoubleWord(long o) { return Clocked() ? Read(o) : 0; }
        public ushort ReadWord(long o) { return (ushort)ReadDoubleWord(o); }
        public byte ReadByte(long o) { return (byte)ReadDoubleWord(o); }
        public void WriteDoubleWord(long o, uint v) { if(Clocked()) Write(o, v); }
        public void WriteWord(long o, ushort v) { WriteDoubleWord(o, v); }
        public void WriteByte(long o, byte v) { WriteDoubleWord(o, v); }

        public long Size { get { return 0x400; } }

        protected void Bad(string text) { this.Log(LogLevel.Error, "MODEL ERROR: " + text); }

        protected void After(double seconds, Action what)
        {
            var mine = generation;
            machine.ScheduleAction(TimeInterval.FromNanoseconds((ulong)(seconds * 1e9) + 1),
                                   _ => { if(mine == generation) what(); });
        }

        //  For CheckPin: remembers each bit that the program sets in OTYPER, also if it
        //  clears it later: reading gives 0 in Renode, so a second pin seems to clear
        //  the first
        protected void WatchPort(char port)
        {
            machine.SystemBus.AddWatchpointHook(0x40020004UL + 0x400UL * (ulong)(port - 'A'),
                SysbusAccessWidth.DoubleWord, Access.Write,
                (cpu, address, width, value) => outputTypes[port - 'A'] |= (uint)value);
        }

        //  What After() still wants to do does not happen any more
        protected void Forget() { generation++; }

        protected void CheckPin(char port, int pin, int function, bool openDrain)
        {
            var b = 0x40020000UL + 0x400UL * (ulong)(port - 'A');
            var bus = machine.SystemBus;
            var mode = bus.ReadDoubleWord(b) >> (2 * pin) & 3;
            //  The model of Renode for a port does not keep OTYPER
            var type = outputTypes[port - 'A'] >> pin & 1;
            var af = bus.ReadDoubleWord(b + (pin < 8 ? 0x20UL : 0x24UL)) >> (4 * (pin % 8)) & 15;
            if(mode != 2 || af != function || type != (openDrain ? 1 : 0))
            {
                Bad($"P{port}{pin}: mode {mode}, function {af}, open drain {type}");
            }
        }

        private bool Clocked()
        {
            var on = (machine.SystemBus.ReadDoubleWord((ulong)(0x40023800 + enableRegister)) >> enableBit & 1) != 0;
            if(!on) Bad("used without its clock");
            return on;
        }

        protected const double PCLK1 = 42e6, PCLK2 = 84e6;
        protected readonly IMachine machine;
        private readonly long enableRegister;
        private readonly int enableBit;
        private readonly uint[] outputTypes = new uint[8];
        private int generation;
    }

    public class StrictUSART2 : Strict, IUART
    {
        public StrictUSART2(IMachine machine) : base(machine, 0x40, 17)
        {
            IRQ = new GPIO();
            WatchPort('A');
            Reset();
        }

        public override void Reset()
        {
            Forget();
            cr1 = cr2 = cr3 = brr = 0;
            sr = TXE | TC;
            statusRead = sending = false;
            Update();
        }

        public void WriteChar(byte value)
        {
            if((cr1 & (UE | RE)) != (UE | RE)) { Bad("a byte comes, but the receiver is off"); return; }
            if((sr & RXNE) != 0) { sr |= ORE; Bad("overrun"); }
            else { received = value; sr |= RXNE; }
            Update();
        }

        protected override uint Read(long o)
        {
            switch(o)
            {
                case 0x00: statusRead = true; return sr;
                case 0x04:
                    sr &= ~RXNE;
                    if(statusRead) sr &= ~0x1Fu;
                    statusRead = false;
                    Update();
                    return received;
                case 0x08: return brr;
                case 0x0C: return cr1;
                case 0x10: return cr2;
                case 0x14: return cr3;
            }
            Bad($"read {o:X}");
            return 0;
        }

        protected override void Write(long o, uint v)
        {
            switch(o)
            {
                case 0x00:
                    if((sr & RXNE) != 0 && (v & RXNE) == 0) Bad("writing SR cleared RXNE: a byte is lost");
                    sr &= v | ~(RXNE | TC | LBD | CTS);
                    break;
                case 0x04: WriteData(v); break;
                case 0x08:
                    if(v < 16) Bad("BRR is too small");
                    if((cr1 & UE) != 0) Bad("BRR written while UE is set");
                    brr = v;
                    break;
                case 0x0C: cr1 = v; break;
                case 0x10: cr2 = v; break;
                case 0x14: cr3 = v; break;
                default: Bad($"write {o:X}"); break;
            }
            Update();
        }

        public bool WantsData { get { return (cr3 & DMAT) != 0 && (cr1 & TE) != 0 && (sr & TXE) != 0; } }
        public Action DataWanted = () => { };
        public void Feed(byte value) { statusRead = false; WriteData(value); Update(); }

        private void WriteData(uint v)
        {
            if((cr1 & (UE | TE)) != (UE | TE)) { Bad("DR written while the transmitter is off"); return; }
            if((sr & TXE) == 0) { Bad("DR written while TXE is 0"); return; }
            if(statusRead) sr &= ~TC;
            statusRead = false;
            toSend = (byte)v;
            sr &= ~TXE;
            if(!sending) Send();
        }

        private void Send()
        {
            CheckPin('A', 2, 7, false);
            var rate = PCLK1 / brr;
            if(Math.Abs(rate / 115200 - 1) > 0.01) Bad($"{rate} baud");
            var value = toSend;
            sending = true;
            sr |= TXE;
            After(10 / rate, () =>
            {
                sending = false;
                CharReceived?.Invoke(value);
                if((sr & TXE) == 0) Send();
                else sr |= TC;
                Update();
            });
        }

        private void Update()
        {
            IRQ.Set(((sr & TXE) != 0 && (cr1 & 0x80) != 0) || ((sr & TC) != 0 && (cr1 & 0x40) != 0)
                    || ((sr & (RXNE | ORE)) != 0 && (cr1 & 0x20) != 0));
            if(WantsData) After(1e-7, () => DataWanted());
        }

        public GPIO IRQ { get; private set; }
        public uint BaudRate { get { return 115200; } }
        public Bits StopBits { get { return Bits.One; } }
        public Parity ParityBit { get { return Parity.None; } }
        [field: Antmicro.Migrant.Transient]
        public event Action<byte> CharReceived;

        private uint sr, cr1, cr2, cr3, brr;
        private byte toSend, received;
        private bool statusRead, sending;
        private const uint ORE = 8, RXNE = 0x20, TC = 0x40, TXE = 0x80, LBD = 0x100, CTS = 0x200;
        private const uint RE = 4, TE = 8, UE = 0x2000, DMAT = 0x80;
    }

    //  The DMA knows one request: USART2 sends with stream 6 of DMA1, channel 4
    public class StrictDMA : Strict, INumberedGPIOOutput
    {
        public StrictDMA(IMachine machine, int number, StrictUSART2 usart2 = null)
            : base(machine, 0x30, 20 + number)
        {
            this.number = number;
            this.usart2 = usart2;
            Connections = Enumerable.Range(0, 8).ToDictionary(i => i, i => (IGPIO)new GPIO());
            streams = Enumerable.Range(0, 8).Select(i => new Stream()).ToArray();
            if(usart2 != null) usart2.DataWanted += Serve;
            Reset();
        }

        public override void Reset()
        {
            Forget();
            foreach(var s in streams) { s.cr = s.ndtr = s.par = s.m0ar = s.flags = 0; s.fcr = 0x21; }
            Update();
        }

        protected override uint Read(long o)
        {
            if(o == 0x0 || o == 0x4)
            {
                uint v = 0;
                for(var i = 0; i < 4; i++) v |= streams[i + (int)o].flags << Shift[i];
                return v;
            }
            if(o < 0x10 || o >= 0xD0) { Bad($"read {o:X}"); return 0; }
            var s = streams[(o - 0x10) / 0x18];
            switch((o - 0x10) % 0x18)
            {
                case 0x00: return s.cr;
                case 0x04: return s.ndtr;
                case 0x08: return s.par;
                case 0x0C: return s.m0ar;
                case 0x14: return s.fcr;
                default: return 0;
            }
        }

        protected override void Write(long o, uint v)
        {
            if(o == 0x8 || o == 0xC)
            {
                for(var i = 0; i < 4; i++) streams[i + (int)o - 8].flags &= ~(v >> Shift[i]);
                Update();
                return;
            }
            if(o < 0x10 || o >= 0xD0) { Bad($"write {o:X}"); return; }
            var n = (int)(o - 0x10) / 0x18;
            var s = streams[n];
            var on = (s.cr & 1) != 0;
            var part = (o - 0x10) % 0x18;
            if(part != 0 && on) Bad($"stream {n}: register {part:X} written while EN is set");
            switch(part)
            {
                case 0x00:
                    if(!on)
                    {
                        s.cr = v;
                        if((v & 1) != 0) Start(n, s);
                    }
                    else if((v & 1) == 0)
                    {
                        //  EN stays until the current item has ended, and then TCIF is set
                        s.stopping = true;
                        After(1e-6, () => { s.stopping = false; End(s); });
                    }
                    else if(v != s.cr) Bad($"stream {n}: CR changed while EN is set");
                    break;
                case 0x04: s.ndtr = v & 0xFFFF; break;
                case 0x08: s.par = v; break;
                case 0x0C: s.m0ar = v; break;
                case 0x10: break;
                case 0x14: s.fcr = (v & 0x87) | 0x20; break;
            }
            Update();
        }

        private void Start(int n, Stream s)
        {
            if(s.flags != 0) Bad($"stream {n}: started while flags {s.flags:X} are set");
            if(s.ndtr == 0) Bad($"stream {n}: started with nothing to do");
            if((s.cr & 0x7800) != 0) Bad("the model only knows bytes");
            CheckMemory(s.m0ar);
            s.done = 0;
            if((s.cr >> 6 & 3) == 2)
            {
                if(number != 2) Bad("only DMA2 copies memory");
                if((s.fcr & 4) == 0) Bad("copying needs the FIFO");
                if((s.cr & 0x600) != 0x600) Bad("the addresses do not change");
                CheckMemory(s.par);
                After(s.ndtr * 4 / 168e6, () =>
                {
                    for(uint i = 0; i < s.ndtr; i++)
                    {
                        machine.SystemBus.WriteByte(s.m0ar + i, machine.SystemBus.ReadByte(s.par + i));
                    }
                    s.ndtr = 0;
                    End(s);
                });
            }
            else
            {
                if((s.cr >> 6 & 3) != 1 || usart2 == null || n != 6 || (s.cr >> 25 & 7) != 4 || s.par != 0x40004404
                   || (s.cr & 0x600) != 0x400)
                {
                    Bad($"stream {n}: no peripheral asks for CR {s.cr:X} and PAR {s.par:X}");
                }
                After(1e-7, Serve);
            }
        }

        private void Serve()
        {
            var s = streams[6];
            if((s.cr & 1) == 0 || s.stopping || s.ndtr == 0 || !usart2.WantsData) return;
            var item = machine.SystemBus.ReadByte(s.m0ar + s.done++);
            s.ndtr--;
            usart2.Feed(item);
            if(s.ndtr == 0) End(s);
        }

        private void End(Stream s)
        {
            s.cr &= ~1u;
            s.flags |= 0x30;
            Update();
        }

        private void CheckMemory(uint address)
        {
            if(address >> 20 != 0x080 && (address < 0x20000000 || address >= 0x20020000))
            {
                Bad($"the DMA does not reach {address:X}");
            }
        }

        private void Update()
        {
            for(var i = 0; i < 8; i++)
            {
                var s = streams[i];
                Connections[i].Set(((s.flags & 0x20) != 0 && (s.cr & 0x10) != 0)
                                   || ((s.flags & 0x08) != 0 && (s.cr & 0x04) != 0));
            }
        }

        public IReadOnlyDictionary<int, IGPIO> Connections { get; private set; }

        private class Stream
        {
            public uint cr, ndtr, par, m0ar, fcr, flags, done;
            public bool stopping;
        }

        private static readonly int[] Shift = { 0, 6, 16, 22 };
        private readonly Stream[] streams;
        private readonly int number;
        private readonly StrictUSART2 usart2;
    }

    //  The registers of a BME280, for both buses
    public class SensorMemory
    {
        public void Load(string path)
        {
            foreach(var line in File.ReadAllLines(path).Where(x => x.Trim() != "" && !x.StartsWith("#")))
            {
                var b = line.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries)
                            .Select(x => byte.Parse(x, NumberStyles.HexNumber)).ToArray();
                Array.Copy(b, 1, memory, b[0], b.Length - 1);
            }
        }

        public byte Read(byte address)
        {
            if(address == 0xF3 && busy > 0) { busy--; return 8; }
            return memory[address];
        }

        public void Write(byte address, byte value)
        {
            memory[address] = value;
            //  A measurement takes some time
            if(address == 0xF4 && (value & 3) != 0) busy = 3;
        }

        private readonly byte[] memory = new byte[256];
        private int busy;
    }

    //  I2C1 as the controller. At the bus:
    //     76  a BME280
    //     50  a memory of 256 bytes. It has no acknowledge for 5 ms after writing
    //     33  a device that holds the clock for ever after its address
    //     34  here another controller wins the arbitration
    //     35  the sensor, and the flag BERR comes without a reason
    //     36  the flag BERR comes, and then nothing goes on
    public class StrictI2C1 : Strict
    {
        public StrictI2C1(IMachine machine) : base(machine, 0x40, 21) { WatchPort('B'); Reset(); }

        public void LoadSensor(string path) { sensor.Load(path); }

        public override void Reset()
        {
            Clear();
            cr1 = cr2 = ccr = 0;
            trise = 2;
        }

        private void Clear()
        {
            Forget();
            sr1 = 0;
            controller = busy = sends = stopWanted = running = shiftFull = refused = false;
            sbSeen = addrSeen = false;
            phase = Phase.Idle;
        }

        protected override uint Read(long o)
        {
            switch(o)
            {
                case 0x00: return cr1;
                case 0x04: return cr2;
                case 0x10: return ReadData();
                case 0x14:
                    sbSeen |= (sr1 & SB) != 0;
                    addrSeen |= (sr1 & ADDR) != 0;
                    return sr1;
                case 0x18:
                    if(addrSeen && (sr1 & ADDR) != 0) AddressDone();
                    return (controller ? 1u : 0) | (busy ? 2u : 0) | (sends ? 4u : 0);
                case 0x1C: return ccr;
                case 0x20: return trise;
            }
            Bad($"read {o:X}");
            return 0;
        }

        protected override void Write(long o, uint v)
        {
            switch(o)
            {
                case 0x00: WriteControl(v); break;
                case 0x04: cr2 = v; break;
                case 0x10: WriteData((byte)v); break;
                case 0x14: sr1 &= v | 0x00FF; break;
                case 0x1C:
                case 0x20:
                    if((cr1 & PE) != 0) Bad("CCR or TRISE written while PE is set");
                    if(o == 0x1C) ccr = v;
                    else trise = v;
                    break;
                default: Bad($"write {o:X}"); break;
            }
        }

        private void WriteControl(uint v)
        {
            if((v & SWRST) != 0) { Reset(); cr1 = v; return; }
            if(stopWanted) Bad("CR1 written while STOP is not yet sent");
            if((cr1 & PE) == 0 && (v & PE) != 0) CheckSpeed();
            cr1 = v;
            if((v & START) != 0) Start();
            if((v & STOP) != 0)
            {
                if(!controller) { Bad("STOP without a transfer"); cr1 &= ~STOP; return; }
                stopWanted = true;
                if(phase == Phase.Sending && running) Bad("STOP while a byte is sent");
                if(!running) After(Bit, Stop);
            }
        }

        private void CheckSpeed()
        {
            var fast = (ccr & 0x8000) != 0;
            if((cr2 & 63) != 42) Bad("FREQ is not the clock of APB1");
            if((ccr & 0xFFF) < (fast ? 1 : 4)) Bad("CCR is too small");
            if(1 / Bit > (fast ? 400001 : 100001)) Bad($"the bus has {1 / Bit} Hz");
            if(1 / Bit < (fast ? 200000 : 50000)) Bad($"the bus has only {1 / Bit} Hz");
            if(trise != (fast ? 42 * 300 / 1000 + 1 : 43)) Bad("TRISE");
        }

        private void Start()
        {
            CheckPin('B', 8, 4, true);
            CheckPin('B', 9, 4, true);
            if(controller && (phase != Phase.Sending || (sr1 & BTF) == 0)) Bad("a repeated START inside of a byte");
            if((sr1 & 0xFF00) != 0) Bad($"START while error flags are set: {sr1:X}");
            phase = Phase.Idle;
            After(Bit, () =>
            {
                controller = busy = true;
                cr1 &= ~START;
                sr1 = SB;
                sbSeen = false;
                refused = shiftFull = false;
            });
        }

        private void Stop()
        {
            if(phase == Phase.Receiving && !refused) Bad("STOP, but the last byte was acknowledged");
            if(phase == Phase.Sending && device == 0x50 && written > 1) memoryBusy = true;
            if(memoryBusy) After(5e-3, () => memoryBusy = false);
            controller = busy = sends = stopWanted = false;
            cr1 &= ~STOP;
            phase = Phase.Idle;
            sr1 &= ~(TxE | (shiftFull ? 0 : BTF));
        }

        private void WriteData(byte v)
        {
            if((sr1 & SB) != 0)
            {
                if(!sbSeen) Bad("address written before SR1 was read");
                sr1 &= ~SB;
                device = (byte)(v >> 1);
                sends = (v & 1) == 0;
                running = true;
                After(9 * Bit, Addressed);
                return;
            }
            if(phase != Phase.Sending) { Bad("DR written outside of a transfer"); return; }
            if((sr1 & TxE) == 0) { Bad("DR written while TxE is 0"); return; }
            data = v;
            sr1 &= ~(TxE | BTF);
            if(!running) SendByte();
        }

        private void Addressed()
        {
            running = false;
            if(device == 0x34) { sr1 |= ARLO; controller = false; busy = false; return; }
            if((device == 0x50 && !memoryBusy) || device == 0x76 || device == 0x33
               || device == 0x35)
            {
                if(device == 0x35) sr1 |= BERR;
                sr1 |= ADDR;
                addrSeen = false;
                phase = Phase.Address;
            }
            else if(device == 0x36) sr1 |= BERR;
            else sr1 |= AF;
        }

        private void AddressDone()
        {
            sr1 &= ~ADDR;
            count = 0;
            if(sends) { phase = Phase.Sending; written = 0; sr1 |= TxE; }
            else { phase = Phase.Receiving; ReceiveByte(); }
        }

        private void SendByte()
        {
            var v = data;
            running = true;
            sr1 |= TxE;
            if(device == 0x33) return;
            After(9 * Bit, () =>
            {
                running = false;
                if(written++ == 0) pointer = v;
                else if(device == 0x50) memory[pointer++] = v;
                //  For the sensor: number, value, number, value ...
                else if(written % 2 == 0) sensor.Write(pointer, v);
                else pointer = v;
                if((sr1 & TxE) == 0) SendByte();
                else sr1 |= BTF;
            });
        }

        private void ReceiveByte()
        {
            running = true;
            if(device == 0x33) return;
            After(9 * Bit, () =>
            {
                running = false;
                var v = device == 0x50 ? memory[pointer++] : sensor.Read(pointer++);
                //  With POS, the bit ACK is for the byte after this one
                refused = (cr1 & ACK) == 0 && ((cr1 & POS) == 0 || count > 0);
                count++;
                if((sr1 & RxNE) != 0) { shift = v; shiftFull = true; sr1 |= BTF; }
                else { data = v; sr1 |= RxNE; }
                if(stopWanted) Stop();
                else if(!shiftFull) Next();
            });
        }

        private void Next()
        {
            if(refused) Bad("no STOP after the last byte: the chip reads one more");
            else ReceiveByte();
        }

        private byte ReadData()
        {
            var v = data;
            if((sr1 & RxNE) == 0) Bad("DR read while RxNE is 0");
            sr1 &= ~(RxNE | BTF);
            if(shiftFull)
            {
                shiftFull = false;
                data = shift;
                sr1 |= RxNE;
                if(controller && !stopWanted) Next();
            }
            return v;
        }

        //  The length of one bit in seconds
        private double Bit
        {
            get { return (ccr & 0xFFF) * ((ccr & 0x8000) == 0 ? 2 : (ccr & 0x4000) == 0 ? 3 : 25) / PCLK1; }
        }

        private enum Phase { Idle, Address, Sending, Receiving }

        private Phase phase;
        private uint cr1, cr2, ccr, trise, sr1;
        private bool controller, busy, sends, stopWanted, running, shiftFull, refused, sbSeen, addrSeen, memoryBusy;
        private byte data, shift, device, pointer;
        private int count, written;
        private readonly byte[] memory = new byte[256];
        private readonly SensorMemory sensor = new SensorMemory();
        private const uint PE = 1, START = 0x100, STOP = 0x200, ACK = 0x400, POS = 0x800, SWRST = 0x8000;
        private const uint SB = 1, ADDR = 2, BTF = 4, RxNE = 0x40, TxE = 0x80, BERR = 0x100, ARLO = 0x200, AF = 0x400;
    }

    //  SPI1 as the controller, with a BME280 that the pin PA4 selects
    public class StrictSPI1 : Strict, IGPIOReceiver
    {
        public StrictSPI1(IMachine machine) : base(machine, 0x44, 12) { WatchPort('A'); Reset(); }

        public void LoadSensor(string path) { sensor.Load(path); }

        public override void Reset()
        {
            Forget();
            cr1 = cr2 = 0;
            sr = TXE;
            sending = selected = false;
        }

        public void OnGPIO(int number, bool value)
        {
            if(sending || (sr & TXE) == 0) Bad("the select pin changes while a byte is on the wire");
            selected = !value;
            first = true;
        }

        protected override uint Read(long o)
        {
            switch(o)
            {
                case 0x00: return cr1;
                case 0x04: return cr2;
                case 0x08: return sr | (sending || (sr & TXE) == 0 ? BSY : 0);
                case 0x0C:
                    if((sr & RXNE) == 0) Bad("DR read while RXNE is 0");
                    sr &= ~RXNE;
                    return received;
            }
            Bad($"read {o:X}");
            return 0;
        }

        protected override void Write(long o, uint v)
        {
            switch(o)
            {
                case 0x00:
                    if((cr1 & SPE) != 0 && (v & SPE) != 0 && v != cr1) Bad("CR1 changed while SPE is set");
                    if((cr1 & SPE) == 0 && (v & SPE) != 0 && (v & 0x3F) != (cr1 & 0x3F)) Bad("mode written together with SPE");
                    if((v & SPE) != 0)
                    {
                        if((v & 0x304) != 0x304) Bad("not a controller with a free NSS pin");
                        if((v & 3) != 0 && (v & 3) != 3) Bad("the BME280 only knows mode 0 and 3");
                        if(8 / Byte(v) > 10e6) Bad($"the BME280 does not know {8 / Byte(v)} Hz");
                        if((v & 0x80) != 0 || (v & 0x800) != 0) Bad("not 8 bits with the highest one first");
                    }
                    cr1 = v;
                    break;
                case 0x04: cr2 = v; break;
                case 0x0C:
                    if((cr1 & SPE) == 0) { Bad("DR written while SPE is 0"); return; }
                    if((sr & TXE) == 0) { Bad("DR written while TXE is 0"); return; }
                    data = (byte)v;
                    sr &= ~TXE;
                    if(!sending) Send();
                    break;
                default: Bad($"write {o:X}"); break;
            }
        }

        private void Send()
        {
            CheckPin('A', 5, 5, false);
            CheckPin('A', 6, 5, false);
            CheckPin('A', 7, 5, false);
            if(!selected) Bad("no device is selected");
            var v = data;
            sending = true;
            sr |= TXE;
            //  RXNE comes with the last sample, BSY ends half a bit later
            After(Byte(cr1) * 15 / 16, () =>
            {
                if((sr & RXNE) != 0) { sr |= OVR; Bad("overrun"); }
                received = Exchange(v);
                sr |= RXNE;
                After(Byte(cr1) / 16, () =>
                {
                    sending = false;
                    if((sr & TXE) == 0) Send();
                });
            });
        }

        private byte Exchange(byte v)
        {
            if(first)
            {
                first = false;
                reading = (v & 0x80) != 0;
                pointer = (byte)(v | 0x80);
                isNumber = false;
                return 0xFF;
            }
            if(reading) return sensor.Read(pointer++);
            if(isNumber) pointer = (byte)(v | 0x80);
            else sensor.Write(pointer, v);
            isNumber = !isNumber;
            return 0xFF;
        }

        private static double Byte(uint control) { return 8 * (2 << (int)(control >> 3 & 7)) / PCLK2; }

        private uint cr1, cr2, sr;
        private byte data, received, pointer;
        private bool sending, selected, first, reading, isNumber;
        private readonly SensorMemory sensor = new SensorMemory();
        private const uint RXNE = 1, TXE = 2, OVR = 0x40, BSY = 0x80, SPE = 0x40;
    }
}
