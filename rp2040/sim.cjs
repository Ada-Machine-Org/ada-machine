// SPDX-License-Identifier: Apache-2.0
//
// Runs an image for the RP2040 in rp2040js and writes what it sent, as JSON.
//
//   node sim.cjs PACKAGES OPTIONS
//
// PACKAGES is the directory node_modules with rp2040js. OPTIONS is JSON:
//   elf      the image
//   console  address of the buffer of Ada.Text_IO (format of SEGGER RTT), or null
//   seconds  limit, in simulated time
//   expect   {result: [regular expression]}: if all of them are there, it ends
//   crystal  frequency in Hz
//   sensor   common/bme280_registers.txt: what the sensor has in its registers
//   input    {"uart0": "text"}: what the UART receives, one character after the
//            other at its baud rate, as soon as the receiver is on
//
// rp2040js is more patient than the chip: all peripherals work while they are
// in reset and without a pin, and nothing takes time. This program reports such
// mistakes as an error, and has its own model of the UARTs and of the time that
// I2C and SPI take. The chapters are those of the RP2040 datasheet.
//
// The board has a BME280 at I2C0 (address 0x76) and at SPI0 (selected by GPIO
// 17), and a memory with 256 bytes at I2C1 (address 0x50).
'use strict';
const fs = require('fs');
const path = require('path');

const [packages, json] = process.argv.slice(2);
const options = JSON.parse(json);
//  Version 1.4.4 does not export the clock that only goes on with "tick"
const library = (file) => require(path.join(packages, 'rp2040js', file));
const clock = new (library('dist/cjs/clock/simulation-clock.js').SimulationClock)();
const mcu = new (library('').RP2040)(clock);
mcu.xoscFreq = options.crystal;
const result = { console: '', uart0: '', uart1: '', errors: '' };
const errors = new Set(), notes = new Set();
const hex = (value) => (value >>> 0).toString(16);
function fail(text) { errors.add(`${text} (pc ${hex(mcu.core.PC)})`); }
class Notes {
  error(part, text) { notes.add(`${part}: ${text}`); }
  warn(part, text) { this.error(part, text); }
  info() {}
  debug() {}
}
mcu.logger = new Notes();
//  For each bit of RESETS.RESET: what happens to the model when a program sets it
const onReset = {};
//  -> a function that gives all numbers and flags of a peripheral of rp2040js the
//  values that they have now, and empties its FIFOs
function remember(unit) {
  const values = Object.entries(unit).filter(([, v]) => ['number', 'boolean'].includes(typeof v));
  return () => {
    Object.assign(unit, Object.fromEntries(values));
    for (const fifo of [unit.rxFIFO, unit.txFIFO]) if (fifo) fifo.reset();
  };
}

// --- The image -----------------------------------------------------------------

const file = fs.readFileSync(options.elf);
const headers = file.readUInt32LE(28), entrySize = file.readUInt16LE(42), count = file.readUInt16LE(44);
for (let i = 0; i < count; i++) {
  const h = headers + i * entrySize;
  const [type, offset, , physical, size] = [0, 4, 8, 12, 16].map((k) => file.readUInt32LE(h + k));
  if (type === 1 && size) mcu.flash.set(file.subarray(offset, offset + size), physical - 0x10000000);
}

// --- UARTs -------------------------------------------------------------------------

//  rp2040js sends each byte at once and has no FIFO for it, no BUSY, no levels
//  for the interrupts, and serves the DMA without UARTDMACR. This replaces these
//  parts, after chapter 4.2 and the manual of the PL011.
const TX_PINS = [[0, 12, 16, 28], [4, 8, 20, 24]], RX_PINS = [[1, 13, 17, 29], [5, 9, 21, 25]];
const [SPI_FUNCTION, UART_FUNCTION, I2C_FUNCTION] = [1, 2, 3];
const connected = (pins, f) => pins.some((p) => mcu.gpio[p].functionSelect === f);
const isInput = (pins, f) => pins.some((p) => mcu.gpio[p].functionSelect === f && mcu.gpio[p].inputEnable);
const LEVELS = [4, 8, 16, 24, 28];
const [RX_IRQ, TX_IRQ, RT_IRQ] = [1 << 4, 1 << 5, 1 << 6];

mcu.uart.forEach((uart, n) => {
  const name = `uart${n}`;
  const sending = [], received = [];
  let busy = false, status = 0, levels = 0x12, dma = 0;
  const size = () => uart.fifosEnabled ? 32 : 1;
  const sendLevel = () => uart.fifosEnabled ? LEVELS[levels & 7] : 0;
  const receiveLevel = () => uart.fifosEnabled ? LEVELS[(levels >> 3) & 7] : 1;
  const bit = () => 1e9 / (uart.baudDivider ? uart.baudRate : 9600);
  const update = () => {
    if (received.length < receiveLevel()) status &= ~RX_IRQ;
    if (!received.length) status &= ~RT_IRQ;
    mcu.setInterrupt(uart.irq, !!(status & uart.interruptMask));
    for (const [on, channel] of [[dma & 2 && uart.enabled && sending.length < size(), uart.dreq.tx],
      [dma & 1 && received.length, uart.dreq.rx]]) {
      if (on) mcu.dma.setDREQ(channel); else mcu.dma.clearDREQ(channel);
    }
  };
  const sender = clock.createAlarm(() => { busy = false; next(); update(); });
  const next = () => {
    if (busy || !sending.length || !uart.enabled || !uart.txEnabled) return;
    const value = sending.shift();
    if (sending.length === sendLevel()) status |= TX_IRQ;
    if (!connected(TX_PINS[n], UART_FUNCTION)) fail(`${name} sends without a pin`);
    if (value !== 13) result[name] += String.fromCharCode(value);
    busy = true;
    sender.schedule(10 * bit());
  };
  const silence = clock.createAlarm(() => { if (received.length) status |= RT_IRQ; update(); });
  const receive = (value) => {
    if (received.length >= size()) { fail(`${name} lost a byte: its FIFO is full`); return; }
    received.push(value);
    if (received.length >= receiveLevel()) status |= RX_IRQ;
    silence.schedule(32 * bit());
    update();
  };
  const original = { read: uart.readUint32.bind(uart), write: uart.writeUint32.bind(uart) };
  onReset[22 + n] = () => {
    sending.length = received.length = 0;
    sender.cancel();
    silence.cancel();
    busy = false;
    [status, levels, dma] = [0, 0x12, 0];
    for (const offset of [0x30, 0x38, 0x2c, 0x24, 0x28]) original.write(offset, offset === 0x30 ? 0x300 : 0);
    update();
  };
  uart.readUint32 = (offset) => {
    switch (offset) {
      case 0x00: {
        if (!received.length) fail(`${name}: nothing to read`);
        const value = received.shift() || 0;
        update();
        return value;
      }
      case 0x04: return 0;
      case 0x18:
        return (busy || sending.length ? 8 : 0) | (received.length ? 0 : 16) | (sending.length >= size() ? 32 : 0)
          | (received.length >= size() ? 64 : 0) | (sending.length ? 0 : 128);
      case 0x34: return levels;
      case 0x3c: return status;
      case 0x40: return status & uart.interruptMask;
      case 0x44: return 0;
      case 0x48: return dma;
    }
    return original.read(offset);
  };
  uart.writeUint32 = (offset, value) => {
    switch (offset) {
      case 0x00:
        if (!uart.enabled || !uart.txEnabled) fail(`${name} gets a byte while it is off`);
        if (sending.length >= size()) fail(`${name} gets a byte while its FIFO is full`);
        else sending.push(value & 0xff);
        next();
        break;
      case 0x24: case 0x28: case 0x2c:
        if (uart.enabled) fail(`${name}: speed or format changed while it is on`);
        original.write(offset, value);
        break;
      case 0x34: levels = value & 0x3f; break;
      case 0x44: status &= ~uart.rawWriteValue; break;
      case 0x48: dma = value & 7; break;
      default: original.write(offset, value);
    }
    update();
  };
  uart.checkInterrupts = update;
  uart.onBaudRateChange = (rate) => { result[`${name}_baud`] = `${rate}\n`; };

  const text = Buffer.from((options.input || {})[name] || '', 'latin1');
  let done = 0;
  const alarm = clock.createAlarm(() => {
    if (done >= text.length) return;
    if (uart.enabled && uart.rxEnabled && isInput(RX_PINS[n], UART_FUNCTION)) receive(text[done++]);
    alarm.schedule(10 * bit());
  });
  if (text.length) alarm.schedule(0);
});

// --- Devices ------------------------------------------------------------------------

//  A BME280 (data sheet BST-BME280-DS002, chapter 6): registers with the numbers
//  0x80 to 0xFF. options.sensor is common/bme280_registers.txt.
class Sensor {
  constructor() {
    this.registers = new Uint8Array(256);
    for (const line of fs.readFileSync(options.sensor, 'latin1').split('\n')) {
      if (!/^[0-9A-F]/.test(line)) continue;
      const [first, ...bytes] = line.trim().split(' ').map((x) => parseInt(x, 16));
      bytes.forEach((b, k) => { this.registers[first + k] = b; });
    }
    this.place = 0;
  }
  //  I2C: writing is pairs of number and value, after the number for reading
  start(reading) { this.number = !reading; }
  write(value) {
    if (this.number) this.place = value; else this.registers[this.place] = value;
    this.number = !this.number;
    return true;
  }
  read() { const value = this.registers[this.place]; this.place = (this.place + 1) & 255; return value; }
  //  SPI: bit 7 of the number is 1 for reading, and the number has it always
  select() { this.first = true; }
  exchange(value) {
    if (this.first) {
      this.first = false; this.reading = !!(value & 0x80); this.place = value | 0x80; this.number = false;
      return 0xff;
    }
    if (this.reading) return this.read();
    if (this.number) this.place = value | 0x80; else this.registers[this.place] = value;
    this.number = !this.number;
    return 0xff;
  }
}

//  A memory with 256 bytes behind I2C, without a time for writing, as an FRAM
class Memory {
  constructor() { this.bytes = new Uint8Array(256); this.place = 0; }
  start(reading) { this.first = !reading; }
  write(value) {
    if (this.first) this.place = value;
    else { this.bytes[this.place] = value; this.place = (this.place + 1) & 255; }
    this.first = false;
    return true;
  }
  read() { const value = this.bytes[this.place]; this.place = (this.place + 1) & 255; return value; }
}

// --- I2C ----------------------------------------------------------------------------

//  The devices, with the time that each step takes. At STUCK, a device holds SCL
//  low for ever. result.i2c0 has a line for each transfer: S and Sr are START and
//  repeated START, P is STOP, "-" means that a byte was refused.
const STUCK = 0x42;
const I2C_DEVICES = [{ 0x76: new Sensor() }, { 0x50: new Memory() }];
const I2C_PINS = [0, 1].map((n) => [0, 1].map((k) => [0, 4, 8, 12, 16, 20, 24, 28].map((p) => p + 2 * n + k)
  .filter((p) => p < 30)));
mcu.i2c.forEach((i2c, n) => {
  const name = `i2c${n}`;
  let device, line = '', read = 0, written = 0, lost = false;
  result[name] = '';
  const period = () => 1e9 / mcu.clkSys * (i2c.sclHighPeriod + i2c.spikelen + 7 + i2c.sclLowPeriod + 1);
  let generation = 0;
  const later = (bits, action) => {
    const mine = generation;
    clock.createAlarm(() => { if (mine === generation) action(); }).schedule(bits * period());
  };
  const restart = remember(i2c);
  onReset[3 + n] = () => {
    generation++;
    if (line) result[name] += `${line} reset\n`;
    line = '';
    read = written = 0;
    lost = false;
    restart();
    i2c.checkInterrupts();
  };
  const bytes = () => {
    const text = (written ? ` ${written} out` : '') + (read ? ` ${read} in` : '');
    written = read = 0;
    return text;
  };
  i2c.onStart = (again) => {
    for (const pins of I2C_PINS[n]) {
      if (!isInput(pins, I2C_FUNCTION)) fail(`${name} has no pin for SDA or SCL`);
      if (pins.some((p) => mcu.gpio[p].functionSelect === I2C_FUNCTION && mcu.gpio[p].pulldownEnabled)) {
        fail(`${name}: a pin pulls down`);
      }
    }
    line += again ? `${bytes()} Sr` : 'S';
    result[`${name}_hz`] = `${Math.round(1e9 / period())}\n`;
    later(1, () => i2c.completeStart());
  };
  i2c.onConnect = (address, mode) => {
    line += ` ${address.toString(16)}${mode ? 'R' : 'W'}`;
    if (address === STUCK) {
      const look = () => {
        if (i2c.enable & 2) { lost = true; i2c.completeConnect(false); } else later(10, look);
      };
      look();
      return;
    }
    device = I2C_DEVICES[n][address];
    if (device) device.start(!!mode); else line += '-';
    later(9, () => i2c.completeConnect(!!device));
  };
  i2c.onWriteByte = (value) => { written++; device.write(value); later(9, () => i2c.completeWrite(true)); };
  i2c.onReadByte = () => { read++; later(9, () => i2c.completeRead(device.read())); };
  i2c.onStop = () => {
    result[name] += `${line}${bytes()}${lost ? ' aborted' : ''} P\n`;
    line = '';
    lost = false;
    later(1, () => i2c.completeStop());
  };
  const write = i2c.writeUint32.bind(i2c);
  i2c.writeUint32 = (offset, value) => {
    //  Chapter 4.3.17: these registers cannot be written while it is on
    if (i2c.enable & 1 && [0x00, 0x04, 0x1c, 0x20, 0x7c, 0xa0].includes(offset)) {
      fail(`${name}: register ${offset.toString(16)} is written while it is on`);
    }
    if (offset === 0x10 && i2c.txFIFO.full) fail(`${name}: its FIFO is full`);
    //  rp2040js knows only one value of IC_SDA_HOLD
    if (offset !== 0x7c) write(offset, value);
  };
  const push = i2c.pushRX.bind(i2c);
  i2c.pushRX = (value) => { if (i2c.rxFIFO.full) fail(`${name} lost a byte: its FIFO is full`); push(value); };
});

// --- SPI ----------------------------------------------------------------------------

//  A sensor at SPI0, selected with GPIO 17. rp2040js moves each byte at once.
const SPI_DEVICES = [{ select: 17, sensor: new Sensor(), modes: [0, 3], highest: 10e6 }, null];
const SPI_PINS = [[0, 4, 16, 20], [8, 12, 24, 28]];
mcu.spi.forEach((spi, n) => {
  const name = `spi${n}`;
  const device = SPI_DEVICES[n];
  const selected = () => device && mcu.gpio[device.select].functionSelect === 5 && mcu.gpio[device.select].value === 0;
  if (device) {
    mcu.gpio[device.select].addListener((state, old) => {
      if (spi.busy) fail(`${name}: the device is selected or released during a byte`);
      if (state === 0 && old !== 0) device.sensor.select();
    });
  }
  const restart = remember(spi);
  onReset[16 + n] = () => {
    alarm.cancel();
    restart();
    spi.checkInterrupts();
    spi.updateDMATx();
    spi.updateDMARx();
  };
  let answer = 0;
  const alarm = clock.createAlarm(() => {
    if (spi.rxFIFO.full) fail(`${name} lost a byte: its FIFO is full`);
    spi.completeTransmit(answer);
  });
  spi.onTransmit = (value) => {
    const mode = (spi.control0 >> 6 & 1) * 2 + (spi.control0 >> 7 & 1);
    if (!spi.enabled) fail(`${name} gets a byte while it is off`);
    const pins = SPI_PINS[n].filter((p) => p < 30);
    if (!connected(pins.map((p) => p + 2), SPI_FUNCTION) || !connected(pins.map((p) => p + 3).filter((p) => p < 30), SPI_FUNCTION)
      || !isInput(pins, SPI_FUNCTION)) fail(`${name} has no pin for RX, SCK or TX`);
    result[`${name}_hz`] = `${Math.round(spi.clockFrequency)}\n`;
    answer = 0;
    if (!selected()) fail(`${name} sends, but no device is selected`);
    else {
      if (!device.modes.includes(mode)) fail(`${name}: the device has no mode ${mode}`);
      if (spi.clockFrequency > device.highest) fail(`${name} is too fast for the device`);
      answer = device.sensor.exchange(value & 0xff);
    }
    alarm.schedule(spi.dataBits * 1e9 / spi.clockFrequency);
  };
  //  Chapter 4.4.3.16: requests for the DMA only with these bits
  const send = spi.updateDMATx.bind(spi), receive = spi.updateDMARx.bind(spi);
  spi.updateDMATx = () => { if (spi.dmaControl & 2) send(); else mcu.dma.clearDREQ(spi.dreq.tx); };
  spi.updateDMARx = () => { if (spi.dmaControl & 1) receive(); else mcu.dma.clearDREQ(spi.dreq.rx); };
  const write = spi.writeUint32.bind(spi);
  spi.writeUint32 = (offset, value) => {
    if (offset === 0x08 && spi.txFIFO.full) fail(`${name}: its FIFO is full`);
    if (spi.enabled && (offset === 0x00 || offset === 0x10)) fail(`${name}: speed or format changed while it is on`);
    write(offset, value);
    if (offset === 0x24) { spi.updateDMATx(); spi.updateDMARx(); }
  };
  spi.updateDMATx();
  spi.updateDMARx();
});

// --- Resets ----------------------------------------------------------------------

//  Address of a peripheral, its bit in RESETS.RESET, its name
const IN_RESET = [
  [0x4003c000, 16, 'SPI0'], [0x40040000, 17, 'SPI1'], [0x40044000, 3, 'I2C0'], [0x40048000, 4, 'I2C1'],
  [0x40034000, 22, 'UART0'], [0x40038000, 23, 'UART1'], [0x50000000, 2, 'DMA'], [0x40014000, 5, 'IO_BANK0'],
  [0x4001c000, 8, 'PADS_BANK0'], [0x4004c000, 0, 'ADC'], [0x40050000, 14, 'PWM'], [0x40054000, 21, 'TIMER'],
  [0x50200000, 10, 'PIO0'], [0x50300000, 11, 'PIO1'],
];
const channels = mcu.dma.channels.map(remember), controller = remember(mcu.dma);
onReset[2] = () => {
  mcu.dma.channels.forEach((channel, n) => { channel.abort(); channels[n](); });
  controller();
  mcu.dma.checkInterrupts();
};
const resets = mcu.peripherals[0x4000c];
//  25 bits. The boot ROM has used the flash (IO_QSPI, PADS_QSPI) and SYSCFG, and all
//  others are in reset
const PERIPHERALS = 2 ** 25 - 1;
let inReset = [6, 9, 18].reduce((bits, used) => bits - 2 ** used, PERIPHERALS);
Object.defineProperties(resets, {
  reset: {
    get: () => inReset,
    set(value) {
      const fresh = value & ~inReset;
      inReset = value;
      for (const [bit, action] of Object.entries(onReset)) if (fresh >> bit & 1) action();
    },
  },
  reset_done: { get: () => PERIPHERALS - inReset, set() {} },
});
for (const [address, bit, name] of IN_RESET) {
  const unit = mcu.peripherals[(address >>> 14) << 2];
  for (const method of ['readUint32', 'writeUint32Atomic']) {
    const original = unit[method].bind(unit);
    unit[method] = (...args) => {
      if ((resets.reset >>> bit) & 1) fail(`${name} is used while it is in reset`);
      return original(...args);
    };
  }
}

// --- Running it ----------------------------------------------------------------------

//  Chapter 2.8.1: the boot ROM copies the first 256 bytes of the flash to the
//  end of the RAM and starts them there
mcu.sram.set(mcu.flash.subarray(0, 256), 0x41f00);
mcu.core.SP = 0x20041f00;
mcu.core.PC = 0x20041f00;

//  The text of Ada.Text_IO is in a ring buffer in memory: its address, its size and
//  the place of the writer are the words 7 to 9 of the block at options.console, and
//  this program is the reader with the word 10. The name is there when it is ready.
const NAME = Buffer.from('SEGGER RTT');
function readConsole() {
  if (!options.console) return;
  const at = (address) => address - 0x20000000;
  const start = at(options.console);
  if (NAME.compare(mcu.sram, start, start + NAME.length)) return;
  const [buffer, size, writer, reader] = [7, 8, 9, 10].map((n) => mcu.sramView.getUint32(start + 4 * n, true));
  const bytes = Buffer.from(mcu.sram.buffer, mcu.sram.byteOffset + at(buffer), size);
  const parts = reader <= writer ? [bytes.subarray(reader, writer)] : [bytes.subarray(reader), bytes.subarray(0, writer)];
  for (const part of parts) result.console += part.toString('latin1');
  mcu.sramView.setUint32(start + 40, writer, true);
}

const wanted = Object.entries(options.expect).flatMap(([k, v]) => v.map((x) => [k, new RegExp(x, 'm')]));
const finished = () => wanted.length > 0 && wanted.every(([k, x]) => x.test(result[k] || ''));
const end = options.seconds * 1e9, core = mcu.core;
//  One instruction, or if the processor sleeps, the time until something happens
function step() {
  const asleep = core.waiting;
  const time = asleep ? Math.max(clock.nanosToNextAlarm, 0) || 1000 : core.executeInstruction() / mcu.clkSys * 1e9;
  clock.tick(time);
  if (asleep) core.checkForInterrupts();
}
try {
  do {
    for (let k = 0; k < 4096 && clock.nanos < end; k++) step();
    readConsole();
  } while (clock.nanos < end && !finished());
} catch (e) {
  fail(`stopped: ${e.message}`);
}
//  What rp2040js itself does not have, as a register that it does not know
result.notes = [...notes].slice(0, 20).join('\n');
result.errors = [...errors].slice(0, 20).join('\n');
console.log(JSON.stringify(result));
