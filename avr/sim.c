/* SPDX-License-Identifier: Apache-2.0
 *
 * A board with an ATmega328P or ATmega2560, for the demos: the processor and
 * its peripherals are from simavr 1.6, the devices on the buses are here.
 * simavr forgives much. So this program also looks for what the data sheet
 * forbids, and reports it as an error: a byte for a USART or a bus that still
 * works, a wrong baud rate, a bus that is too fast, pins of the SPI that are
 * inputs, a device that is not selected.
 *
 *    sim IMAGE.bin MCU HERTZ SECONDS REGISTERS [KEY=VALUE]...
 *
 *    REGISTERS        common/bme280_registers.txt
 *    baudN=BITS       what the program must set for USART N. Default: 38400
 *    inputN=HEX       bytes that USART N receives, without a pause
 *    loopN=1          RXD of USART N is connected to its TXD
 *    speed=HERTZ      the highest clock that the I2C may have. Default: 400000
 *
 * On the I2C:
 *    0x50   EEPROM like 24C02: 256 bytes, pages of 8. It does not answer for
 *           3 ms after each write
 *    0x51   accepts the address and two bytes, and refuses the third
 *    0x52   holds the clock, so that nothing goes on
 *    0x53   another controller is faster with its address
 *    0x54   a disturbance makes a bus error
 *    0x76   BME280
 * On the SPI: BME280, selected by SS.
 * Pin 7 of port D: the times of its changes are in the result.
 *
 * It writes JSON: uart0 to uart3, pin, notes, errors.
 */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "sim_avr.h"
#include "avr_ioport.h"
#include "avr_spi.h"
#include "avr_twi.h"
#include "avr_uart.h"

enum { TWBR = 0xB8, TWSR, TWAR, TWDR, TWCR };
enum { SPCR = 0x4C, SPSR, SPDR };
enum { PINB = 0x23, DDRB, PORTB };

typedef struct { char *data; size_t size; } text_t;

static avr_t *avr;
static text_t errors, notes, pin_changes;
static uint8_t sensor[256];
static uint32_t i2c_speed = 400000;

static void add(text_t *t, const char *format, ...)
{
	char line[300];
	va_list args;
	va_start(args, format);
	int size = vsnprintf(line, sizeof line, format, args);
	va_end(args);
	if (t->size > 100000)
		return;
	t->data = realloc(t->data, t->size + size + 1);
	memcpy(t->data + t->size, line, size + 1);
	t->size += size;
}

#define error(...) \
	do { static int shown; if (shown++ >= 5) break; \
	     add(&errors, "cycle %llu: ", (unsigned long long)avr->cycle); \
	     add(&errors, __VA_ARGS__); add(&errors, "\n"); } while (0)

/* The sensor: the same registers for both buses --------------------------- */

static void load_sensor(const char *path)
{
	char line[400];
	FILE *f = fopen(path, "r");
	if (!f) { perror(path); exit(2); }
	while (fgets(line, sizeof line, f)) {
		char *p = line, *end;
		if (*p == '#')
			continue;
		int address = -1;
		for (;;) {
			long value = strtol(p, &end, 16);
			if (end == p)
				break;
			if (address < 0) address = value; else sensor[address++ & 255] = value;
			p = end;
		}
	}
	fclose(f);
}

static void write_sensor(uint8_t address, uint8_t value)
{
	/* ctrl_hum, ctrl_meas, config and reset */
	if (address != 0xF2 && address != 0xF4 && address != 0xF5 && address != 0xE0)
		error("the register %02X of the sensor is read only", address);
	else
		sensor[address] = value;
}

/* USART ------------------------------------------------------------------- */

typedef struct {
	int number, there;
	uint16_t base;
	uint32_t baud;
	text_t sent;
	avr_cycle_count_t shift_end, buffer_end;
	const char *input;
	avr_irq_t *irq;
	avr_uart_t *uart;
} usart_t;
static usart_t usarts[4] = {
	{.number = 0, .base = 0xC0}, {.number = 1, .base = 0xC8},
	{.number = 2, .base = 0xD0}, {.number = 3, .base = 0x130}};

static uint32_t bit_time(usart_t *u)
{
	uint32_t divider = avr->data[u->base + 4] + 256 * (avr->data[u->base + 5] & 15) + 1;
	return divider * (avr->data[u->base] & 2 ? 8 : 16);
}

static void usart_out(struct avr_irq_t *irq, uint32_t value, void *param)
{
	usart_t *u = param;
	avr_cycle_count_t now = avr->cycle, frame = 10 * bit_time(u);
	double baud = (double)avr->frequency / bit_time(u);
	if (baud > 1.025 * u->baud || baud < 0.975 * u->baud)
		error("USART%d has %.0f baud, not %u", u->number, baud, u->baud);
	if (avr->data[u->base + 2] != 6)
		error("USART%d has not 8 bits, no parity, one stop bit", u->number);
	if (now < u->buffer_end)
		error("USART%d gets a byte, but UDR is not empty", u->number);
	if (now >= u->shift_end) {
		u->shift_end = now + frame;
	} else {
		u->buffer_end = u->shift_end;
		u->shift_end += frame;
	}
	char c = value;
	add(&u->sent, "%c", c ? c : '?');
}

static avr_cycle_count_t usart_in(avr_t *a, avr_cycle_count_t when, void *param)
{
	usart_t *u = param;
	char digits[3] = {u->input[0], u->input[0] ? u->input[1] : 0, 0};
	if (!digits[0])
		return 0;
	if (avr->data[u->base + 1] & 0x10) {       /* RXEN */
		u->input += 2;
		avr_raise_irq(u->irq + UART_IRQ_INPUT, strtol(digits, NULL, 16));
		/* simavr counts 11 bits for a byte */
		return when + 11 * bit_time(u);
	}
	return when + 1000;
}

/* I2C --------------------------------------------------------------------- */

static avr_irq_t *twi;
static struct {
	int active, device, reading, count, hang, state, fresh;
	uint8_t address;
	uint8_t memory[256], page[8];
	int page_size;
	avr_cycle_count_t busy_until;
} bus = {.state = -1};

static void twi_reply(uint8_t kind, uint8_t data)
{
	avr_raise_irq(twi + TWI_IRQ_INPUT, avr_twi_irq_msg(kind, bus.device << 1, data));
}

static void twi_stop(void)
{
	if (bus.device == 0x50 && bus.page_size) {
		for (int i = 0; i < bus.page_size; i++)
			bus.memory[(bus.address & 0xF8) | ((bus.address + i) & 7)] = bus.page[i];
		bus.busy_until = avr->cycle + avr->frequency / 1000 * 3;
	}
	bus.active = bus.page_size = 0;
}

static void twi_out(struct avr_irq_t *irq, uint32_t value, void *param)
{
	avr_twi_msg_irq_t m = {.u.v = value};
	uint8_t kind = m.u.twi.msg, data = m.u.twi.data;
	if (kind & TWI_COND_STOP) {
		twi_stop();
	} else if (kind & TWI_COND_START) {
		uint32_t bit = 16 + 2 * avr->data[TWBR] * (1 << 2 * (avr->data[TWSR] & 3));
		static uint32_t last;
		if (bit != last)
			add(&notes, "I2C: %u Hz\n", avr->frequency / bit);
		last = bit;
		if (avr->frequency / bit > i2c_speed)
			error("the I2C has %u Hz, more than %u", avr->frequency / bit, i2c_speed);
		bus.device = m.u.twi.addr >> 1;
		bus.reading = m.u.twi.addr & 1;
		bus.count = 0;
		bus.active = 1;
		switch (bus.device) {
		case 0x50:
			if (avr->cycle >= bus.busy_until)
				twi_reply(TWI_COND_ACK, 1);
			break;
		case 0x51:
		case 0x76: twi_reply(TWI_COND_ACK, 1); break;
		case 0x52: bus.hang = 1; break;
		case 0x53: bus.state = 0x38; bus.fresh = 1; break;
		case 0x54: bus.state = 0x00; bus.fresh = 1; break;
		}
	} else if (kind & TWI_COND_WRITE) {
		int ok = 1;
		if (bus.device == 0x51)
			ok = bus.count < 2;
		else if (bus.count == 0)
			bus.address = data;
		else if (bus.device == 0x50 && bus.page_size < 8)
			bus.page[bus.page_size++] = data;
		else if (bus.device == 0x76) {
			/* pairs of address and value */
			if (bus.count & 1) write_sensor(bus.address, data); else bus.address = data;
		}
		bus.count++;
		if (ok)
			twi_reply(TWI_COND_ACK, 1);
	} else if (kind & TWI_COND_READ) {
		uint8_t *from = bus.device == 0x50 ? bus.memory : sensor;
		twi_reply(TWI_COND_READ, from[bus.address++]);
		bus.active = (kind & TWI_COND_ACK) != 0;
	}
}

static uint8_t twcr_read(avr_t *a, avr_io_addr_t address, void *param)
{
	return avr->data[TWCR] & (bus.hang ? 0x7F : 0xFF);
}

static uint8_t twsr_read(avr_t *a, avr_io_addr_t address, void *param)
{
	return bus.state >= 0 ? bus.state | (avr->data[TWSR] & 3) : avr->data[TWSR];
}

static void twcr_write(avr_t *a, avr_io_addr_t address, uint8_t value, void *param)
{
	if (!(value & 4)) {
		bus.hang = 0;
		bus.state = -1;
	}
	if (bus.fresh) {
		/* this is still the write that sent the address */
		bus.fresh = 0;
	} else if (bus.state >= 0 && value & 0x80) {
		if (bus.state == 0x38 && value & 0x10)
			error("STOP on an I2C that belongs to another controller");
		if (bus.state == 0 && !(value & 0x10))
			error("a bus error ends only with TWSTO");
		bus.state = -1;
	}
}

static void twdr_write(avr_t *a, avr_io_addr_t address, uint8_t value, void *param)
{
	if (!(avr->data[TWCR] & 0x80))
		error("TWDR is written while the TWI works");
}

/* SPI --------------------------------------------------------------------- */

static avr_irq_t *spi;
static int ss = 2, mosi = 3, sck = 5;             /* ATmega328P */
static struct {
	int count, reading;
	uint8_t address;
	avr_cycle_count_t end;
} link_;

static void spdr_write(avr_t *a, avr_io_addr_t address, uint8_t value, void *param)
{
	static const int rates[] = {4, 16, 64, 128};
	uint8_t control = avr->data[SPCR];
	int cycles = rates[control & 3] >> (avr->data[SPSR] & 1);
	int pins = 1 << ss | 1 << mosi | 1 << sck;
	static int last;
	if (cycles != last)
		add(&notes, "SPI: %u Hz\n", avr->frequency / cycles);
	last = cycles;
	if (avr->cycle < link_.end)
		error("SPDR is written while the SPI works");
	if ((control & 0x50) != 0x50)
		error("the SPI is not switched on as controller");
	if ((avr->data[DDRB] & pins) != pins)
		error("SS, MOSI or SCK is no output");
	if (avr->data[PORTB] & 1 << ss)
		error("SPI without a selected device");
	if (control & 0x20 || (control >> 2 & 3) == 1 || (control >> 2 & 3) == 2)
		error("the sensor has mode 0 and 3, and the highest bit first");
	if (avr->frequency / cycles > 10000000)
		error("the SPI is too fast for the sensor");
	link_.end = avr->cycle + 8 * cycles;
}

static void spi_out(struct avr_irq_t *irq, uint32_t value, void *param)
{
	uint8_t answer = 0xFF;
	if (link_.count == 0) {
		link_.reading = value >> 7;
		link_.address = value | 0x80;
	} else if (link_.reading) {
		answer = sensor[link_.address++];
	} else if (link_.count & 1) {
		write_sensor(link_.address, value);
	} else {
		link_.address = value | 0x80;
	}
	link_.count++;
	avr_raise_irq(spi + SPI_IRQ_INPUT, answer);
}

static void select_changed(struct avr_irq_t *irq, uint32_t value, void *param)
{
	if (avr->cycle < link_.end)
		error("SS changes while the SPI works");
	link_.count = 0;
}

static void pin_changed(struct avr_irq_t *irq, uint32_t value, void *param)
{
	static avr_cycle_count_t last;
	add(&pin_changes, "%u after %llu cycles\n", value,
	    (unsigned long long)(avr->cycle - last));
	last = avr->cycle;
}

/* ------------------------------------------------------------------------- */

static void quiet(avr_t *a, const int level, const char *format, va_list args)
{
	if (level == LOG_ERROR) {
		char line[200];
		vsnprintf(line, sizeof line, format, args);
		error("simavr: %s", line);
	}
}

static void print(const char *name, text_t *t, const char *end)
{
	printf("\"%s\": \"", name);
	for (size_t i = 0; i < t->size; i++) {
		unsigned char c = t->data[i];
		if (c == '\r')
			continue;
		if (c == '"' || c == '\\' || c < ' ' || c > '~')
			printf("\\u%04x", c);
		else
			putchar(c);
	}
	printf("\"%s", end);
}

int main(int count, char **args)
{
	if (count < 6) {
		fprintf(stderr, "sim IMAGE.bin MCU HERTZ SECONDS REGISTERS [KEY=VALUE]...\n");
		return 2;
	}
	avr_global_logger_set(quiet);
	avr = avr_make_mcu_by_name(args[2]);
	FILE *f = fopen(args[1], "rb");
	if (!avr || !f) { fprintf(stderr, "no %s or no image\n", args[2]); return 2; }
	avr_init(avr);
	avr->frequency = atoi(args[3]);
	avr->log = LOG_ERROR;
	static uint8_t image[1 << 18];
	size_t size = fread(image, 1, sizeof image, f);
	fclose(f);
	avr_loadcode(avr, image, size, 0);
	avr->codeend = avr->flashend;
	load_sensor(args[5]);
	memset(bus.memory, 0xFF, sizeof bus.memory);
	if (!strcmp(args[2], "atmega2560")) {
		ss = 0; sck = 1; mosi = 2;
	}

	int loops = 0;
	for (int i = 0; i < 4; i++) {
		usarts[i].baud = 38400;
		usarts[i].input = "";
	}
	for (int i = 6; i < count; i++) {
		int n = strcspn(args[i], "0123"), loop;
		unsigned u = args[i][n] - '0';
		char *value = strchr(args[i], '=');
		value = value ? value + 1 : "";
		if (!strncmp(args[i], "baud", 4) && u < 4)
			usarts[u].baud = atoi(value);
		else if (!strncmp(args[i], "input", 5) && u < 4)
			usarts[u].input = value;
		else if (sscanf(args[i], "loop%d=1", &loop) == 1 && u < 4)
			loops |= 1 << u;
		else if (!strncmp(args[i], "speed=", 6))
			i2c_speed = atoi(value);
		else {
			fprintf(stderr, "what is %s?\n", args[i]);
			return 2;
		}
	}
	for (int i = 0; i < 4; i++) {
		usart_t *u = usarts + i;
		uint32_t flags = 0;
		if (avr_ioctl(avr, AVR_IOCTL_UART_SET_FLAGS('0' + i), &flags))
			continue;
		u->there = 1;
		u->irq = avr_io_getirq(avr, AVR_IOCTL_UART_GETIRQ('0' + i), 0);
		avr_irq_register_notify(u->irq + UART_IRQ_OUTPUT, usart_out, u);
		if (loops >> i & 1)
			avr_connect_irq(u->irq + UART_IRQ_OUTPUT, u->irq + UART_IRQ_INPUT);
		avr_cycle_timer_register(avr, 1000, usart_in, u);
	}
	twi = avr_io_getirq(avr, AVR_IOCTL_TWI_GETIRQ(0), 0);
	spi = avr_io_getirq(avr, AVR_IOCTL_SPI_GETIRQ(0), 0);
	avr_irq_t *port = avr_io_getirq(avr, AVR_IOCTL_IOPORT_GETIRQ('B'), 0);
	if (!twi || !spi || !port) { fprintf(stderr, "no TWI, SPI or port B\n"); return 2; }
	avr_irq_register_notify(twi + TWI_IRQ_OUTPUT, twi_out, NULL);
	avr_register_io_read(avr, TWCR, twcr_read, NULL);
	avr_register_io_read(avr, TWSR, twsr_read, NULL);
	avr_register_io_write(avr, TWCR, twcr_write, NULL);
	avr_register_io_write(avr, TWDR, twdr_write, NULL);
	avr_irq_register_notify(spi + SPI_IRQ_OUTPUT, spi_out, NULL);
	avr_register_io_write(avr, SPDR, spdr_write, NULL);
	avr_irq_register_notify(port + ss, select_changed, NULL);
	port = avr_io_getirq(avr, AVR_IOCTL_IOPORT_GETIRQ('D'), 0);
	avr_irq_register_notify(port + 7, pin_changed, NULL);

	avr_cycle_count_t end = atof(args[4]) * avr->frequency;
	int state = cpu_Running;
	while (avr->cycle < end && state != cpu_Done && state != cpu_Crashed)
		state = avr_run(avr);
	if (state == cpu_Crashed)
		error("the processor stopped at %04X", avr->pc);
	printf("{");
	for (int i = 0; i < 4; i++) {
		char name[] = {'u', 'a', 'r', 't', '0' + i, 0};
		if (usarts[i].there && !(loops >> i & 1))
			print(name, &usarts[i].sent, ", ");
	}
	print("pin", &pin_changes, ", ");
	print("notes", &notes, ", ");
	print("errors", &errors, "}\n");
	return 0;
}
