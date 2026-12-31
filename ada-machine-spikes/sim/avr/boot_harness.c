/* SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception */
/* boot_harness.c -- run the RX-F801's boot loader (rx_f801_boot) in simavr,
 * with the receiver firmware behind it, as one image, the one that goes on
 * the board.
 *
 *   boot_harness <combined.hex> <update.hex>
 *   boot_harness --pty <seconds> <combined.hex> <update.hex>
 *
 * The first form checks: how long every kind of start takes, uploads in the
 * manner of our own programmer and of avrdude, the supply gone during any
 * change of the flash, noise, commands that must not do anything.
 *
 * The second gives the receiver's RX and TX a pseudo-terminal, whose name it
 * prints, and runs in real time, for a real tool. The receiver's supply is
 * switched on after so many seconds; until then, what the tool sends is lost.
 * Done when the program runs, or 30 seconds later.
 *
 * What it adds to simavr, whose SPM knows only the good case: a page counts
 * as written only if it was erased (it says so otherwise), erasing and
 * writing take 4.5 ms, in which only the upper 4 KB can be read, SPM has to
 * follow within four cycles, and must be in the boot section. It has no
 * model of the serial line's rate: the 2.1 % by which it is off are not in
 * here.
 *
 * Exit status: 0 all checks passed, 1 a check failed, 64 usage or set-up.
 */
#define _DEFAULT_SOURCE
#define _DARWIN_C_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

#include "sim_avr.h"
#include "sim_io.h"
#include "sim_irq.h"
#include "avr_eeprom.h"
#include "avr_ioport.h"
#include "avr_uart.h"

#define FREQ 16000000UL
#define US(n) ((avr_cycle_count_t)(n) * (FREQ / 1000000UL))
#define MS(n) US((avr_cycle_count_t)(n) * 1000)
#define BYTE_TIME (10 * FREQ / 115200)

#define FLASH 32768
#define LOADER 0x7800
#define MARK 0x7780
#define PAGE 128

/* addresses in data memory */
enum { PINB = 0x23, DDRB, PORTB, PINC, DDRC, PORTC, PIND, DDRD, PORTD,
       TIFR0 = 0x35, TCCR0B = 0x45, MCUSR = 0x54, SPMCSR = 0x57, SREG = 0x5F,
       WDTCSR = 0x60, TIMSK0 = 0x6E, UCSR0A = 0xC0, UCSR0B = 0xC1,
       UBRR0L = 0xC4 };
enum { PORF = 1, EXTRF = 2, BORF = 4, WDRF = 8 };

static avr_t *avr;
static uint8_t combined[FLASH], update[FLASH], eeprom[1024];
static int update_length;
static int checks_failed;

static void check(int ok, const char *format, ...)
{
	va_list a;
	va_start(a, format);
	printf("%s  boot loader: ", ok ? "PASS" : "FAIL");
	vprintf(format, a);
	printf("\n");
	va_end(a);
	if (!ok) checks_failed++;
	fflush(stdout);
}

/* ---- The flash ---------------------------------------------------------- */

static uint8_t buffer[PAGE];
static avr_cycle_count_t busy_until, command_at;
static int not_readable;            /* RWWSB */
static int changes, change_limit;   /* erased or written, so many times */
static int supply_gone;
static int offences;
static char offence[100];

static void offend(const char *format, ...)
{
	va_list a;
	va_start(a, format);
	if (!offences++) vsnprintf(offence, sizeof offence, format, a);
	va_end(a);
}

static uint16_t z(void) { return avr->data[30] | avr->data[31] << 8; }

static void change_page(int erase)
{
	int first = z() & ~(PAGE - 1);
	int last = ++changes == change_limit;

	if (first >= LOADER) { offend("page at %04X", first); return; }
	for (int k = 0; k < PAGE; k++) {
		uint8_t *cell = &avr->flash[first + k];
		uint8_t some = last ? rand() >> 7 : 0;     /* only some bits */
		if (erase) *cell |= last ? some : 0xFF;
		else {
			if (*cell != 0xFF) offend("%04X not erased", first + k);
			*cell &= buffer[k] | some;
		}
	}
	busy_until = avr->cycle + US(4500);
	not_readable = 1;
	supply_gone = last;
}

static void spm(void)
{
	uint8_t what = avr->data[SPMCSR] & 0x7F;

	if (avr->pc < LOADER) offend("SPM at %04X", avr->pc);
	if (avr->data[SREG] & 0x80) offend("SPM with interrupts on");
	if (avr->cycle - command_at > 4) offend("SPM too late");
	if (busy_until) offend("SPM while busy");
	switch (what) {
	case 0x01:
		buffer[z() & 0x7E] = avr->data[0];
		buffer[(z() & 0x7E) + 1] = avr->data[1];
		break;
	case 0x03: change_page(1); break;
	case 0x05: change_page(0); memset(buffer, 0xFF, PAGE); break;
	case 0x11: not_readable = 0; memset(buffer, 0xFF, PAGE); break;
	default: offend("SPMCSR %02X", what);
	}
	avr->data[SPMCSR] &= ~1;            /* so that simavr does nothing */
}

/* ---- The line ------------------------------------------------------------ */

static uint8_t to_loader[400];
static int queued, sent;
static avr_cycle_count_t line_free;
static uint8_t answer[100000];
static int answered;
static avr_cycle_count_t last_look, longest;    /* at the UART's flags */
static avr_irq_t *line;
static int bad_frames;              /* percent */
static avr_cycle_count_t sending_until;     /* the last answer's end */

static void on_send(struct avr_irq_t *irq, uint32_t value, void *param)
{
	(void)irq; (void)param;
	if (answered < (int)sizeof answer) answer[answered++] = value;
	sending_until = (sending_until > avr->cycle ? sending_until
			 : avr->cycle) + BYTE_TIME;
}

/* ---- Running ------------------------------------------------------------- */

static avr_cycle_count_t reset_at;
static int resets;
static int program_started;         /* the loader has gone to address 0 */
static avr_cycle_count_t started_at;
static int led_edges, was_listening;

static void look_at_pins(void)
{
	uint8_t *d = avr->data;
	if (d[DDRB] || d[DDRC] & ~0x08 || d[DDRD] & 0x80 || d[PORTB]
	    || d[PORTD] & 0x80)
		offend("a servo pin is no plain input (DDR %02X %02X %02X)",
		       d[DDRB], d[DDRC], d[DDRD]);
	if (d[UCSR0B]) {
		was_listening = 1;
		if (!(d[DDRD] & d[PORTD] & 4)) offend("radio not deselected");
		if (!(d[PORTD] & 1)) offend("no pull-up at RX");
	}
	if (d[SREG] & 0x80) offend("interrupts on");
}

/* What the loader has touched is as after a reset. */
static void look_at_start(void)
{
	uint8_t *d = avr->data;
	if (d[DDRB] | d[DDRC] | d[DDRD] | d[PORTB] | d[PORTC] | d[PORTD])
		offend("pins not as after a reset");
	if (d[UCSR0B] | d[UBRR0L] | d[TCCR0B] | d[TIMSK0] | (d[UCSR0A] & 2)
	    | (d[TIFR0] & 1))
		offend("UART or timer not as after a reset");
	/* WDE: the chip keeps it on while WDRF is set */
	if (d[WDTCSR] & (d[MCUSR] & WDRF ? 0x77 : 0x7F))
		offend("WDTCSR %02X, MCUSR %02X", d[WDTCSR], d[MCUSR]);
}

static void step(void)
{
	uint16_t op = avr->flash[avr->pc] | avr->flash[avr->pc + 1] << 8;
	uint16_t next = avr->flash[avr->pc + 2] | avr->flash[avr->pc + 3] << 8;
	avr_flashaddr_t at = avr->pc;
	int in_loader = at >= LOADER, led = avr->data[PORTC] & 8;
	int line_on = avr->data[UCSR0B];

	if (op == 0x95E8) spm();
	else if ((op & 0xFE0F) == 0xBE07) command_at = avr->cycle + 1;
	else if ((op == 0x95C8 || (op & 0xFE0E) == 0x9004) && not_readable
		 && z() < 0x7000)
		offend("LPM at %04X while busy", z());
	else if ((op & 0xFE0F) == 0x9000 && next == UCSR0A) {
		if (sent > 1 && avr->cycle - last_look > longest)
			longest = avr->cycle - last_look;
		last_look = avr->cycle;
	}
	if (busy_until && avr->cycle >= busy_until) {
		avr->data[SPMCSR] &= ~1;
		busy_until = 0;
	} else if (busy_until && op != 0x95E8) avr->data[SPMCSR] |= 1;

	avr_run(avr);
	if (avr->pc == LOADER && at != LOADER) {     /* a reset */
		resets++;
		avr->data[UCSR0B] = 0;
		reset_at = avr->cycle;
		busy_until = sending_until = line_on = 0;
	}
	if (line_on && !avr->data[UCSR0B] && avr->cycle < sending_until)
		offend("the answer is cut off");

	if (in_loader) {
		if (avr->pc < LOADER) {
			if (avr->pc) offend("jump to %04X", avr->pc);
			if (!program_started) started_at = avr->cycle - reset_at;
			program_started++;
			look_at_start();
		} else if (avr->pc != LOADER) look_at_pins();
		led_edges += led != (avr->data[PORTC] & 8);
	}
	if (sent < queued && avr->cycle >= line_free) {
		uint32_t value = to_loader[sent++];
		if (rand() % 100 < bad_frames) value |= UART_INPUT_FE;
		avr_raise_irq(line, value);
		line_free = avr->cycle + BYTE_TIME;
		if (sent == queued) sent = queued = 0;
	}
}

static void run(avr_cycle_count_t cycles)
{
	avr_cycle_count_t end = avr->cycle + cycles;
	while (avr->cycle < end && !supply_gone) step();
}

static int starts_within(avr_cycle_count_t limit)
{
	while (!program_started && !supply_gone && avr->cycle < limit) step();
	return program_started;
}

static void quiet(avr_t *a, const int level, const char *format, va_list ap)
{
	(void)a; (void)level; (void)format; (void)ap;
}

/* external levels of port C: channel 8, and nothing else */
static void channel_8(int low)
{
	avr_ioport_external_t e = { .name = 'C', .mask = 1, .value = !low };
	avr_ioctl(avr, AVR_IOCTL_IOPORT_SET_EXTERNAL('C'), &e);
	/* That only counts from the next change of the port on. */
	avr_raise_irq(avr_io_getirq(avr, AVR_IOCTL_IOPORT_GETIRQ('C'), 0),
		      !low);
}

/* The flash stays as it is. */
static void power_up(uint8_t causes, int jumper)
{
	static uint8_t kept[FLASH];
	uint32_t flags = 0;

	if (avr) {
		memcpy(kept, avr->flash, FLASH);
		avr_terminate(avr);
	} else memcpy(kept, combined, FLASH);
	avr = avr_make_mcu_by_name("atmega328p");
	if (!avr) exit(64);
	avr_init(avr);
	avr->frequency = FREQ;
	avr->log = 0;
	avr->run_cycle_limit = 1;             /* one instruction at a time */
	avr_eeprom_desc_t d = { .ee = eeprom, .offset = 0, .size = 1024 };
	avr_ioctl(avr, AVR_IOCTL_EEPROM_SET, &d);
	memcpy(avr->flash, kept, FLASH);
	avr->codeend = FLASH - 1;
	avr->reset_pc = LOADER;
	avr_reset(avr);
	avr->data[MCUSR] = causes;
	avr->data[UCSR0B] = 0;                /* simavr has it on */

	avr_ioctl(avr, AVR_IOCTL_UART_GET_FLAGS('0'), &flags);
	flags &= ~(AVR_UART_FLAG_STDIO | AVR_UART_FLAG_POLL_SLEEP);
	avr_ioctl(avr, AVR_IOCTL_UART_SET_FLAGS('0'), &flags);
	line = avr_io_getirq(avr, AVR_IOCTL_UART_GETIRQ('0'), UART_IRQ_INPUT);
	avr_irq_register_notify(
	    avr_io_getirq(avr, AVR_IOCTL_UART_GETIRQ('0'), UART_IRQ_OUTPUT),
	    on_send, NULL);
	channel_8(jumper);

	memset(buffer, 0xFF, PAGE);
	reset_at = avr->cycle;
	busy_until = command_at = line_free = sending_until = 0;
	not_readable = changes = change_limit = supply_gone = 0;
	queued = sent = answered = bad_frames = last_look = longest = 0;
	resets = program_started = led_edges = was_listening = 0;
}

static void insert(const uint8_t *image)
{
	memcpy(avr->flash, image, FLASH);
}

static void no_offence(const char *when)
{
	check(!offences, "%s: nothing forbidden%s%s", when,
	      offences ? ", but " : "", offences ? offence : "");
	offences = 0;
}

static int eeprom_as_before(void)
{
	static uint8_t now[1024];
	avr_eeprom_desc_t d = { .ee = now, .offset = 0, .size = 1024 };
	avr_ioctl(avr, AVR_IOCTL_EEPROM_GET, &d);
	return !memcmp(now, eeprom, 1024);
}

/* ---- The tools ----------------------------------------------------------- */

static void say(const uint8_t *data, int count)
{
	memcpy(to_loader + queued, data, count);
	queued += count;
}

/* Send, and wait for so many bytes. */
static int ask(const uint8_t *command, int count, int want, int ms)
{
	avr_cycle_count_t end = avr->cycle + MS(ms);
	answered = 0;
	say(command, count);
	while (answered < want && avr->cycle < end && !supply_gone) step();
	return answered >= want && answer[0] == 0x14
	       && answer[want - 1] == 0x10;
}
#define ASK(want, ...) ask((const uint8_t[]){ __VA_ARGS__ }, \
	sizeof (uint8_t[]){ __VA_ARGS__ }, want, 500)

static int set_address(int at)
{
	return ASK(2, 'U', at >> 1 & 255, at >> 9, ' ');
}

static int write_page(int at, const uint8_t *data)
{
	uint8_t c[4 + PAGE + 1] = { 'd', 0, PAGE, 'F' };
	memcpy(c + 4, data, PAGE);
	c[4 + PAGE] = ' ';
	return set_address(at) && ask(c, sizeof c, 2, 500);
}

static int same_page(int at, const uint8_t *data)
{
	return set_address(at) && ASK(PAGE + 2, 't', 0, PAGE, 'F', ' ')
	       && !memcmp(answer + 1, data, PAGE);
}

/* Synchronise as our programmer does, whose pauses come from the ESP's. */
static int synchronise(int seconds)
{
	avr_cycle_count_t end = avr->cycle + MS(1000) * seconds;
	while (avr->cycle < end && !supply_gone)
		if (ASK(2, '0', ' ')) return 1;
	return 0;
}

/* Page 0 first as one that jumps to itself, and at the end as it should be */
static int upload(const uint8_t *image, int length)
{
	uint8_t stay[PAGE];
	int ok;

	memset(stay, 0xFF, PAGE);
	stay[1] = 0xCF;
	ok = synchronise(3) && ASK(5, 'u', ' ') && answer[1] == 0x1E
	     && answer[2] == 0x95 && answer[3] == 0x0F && ASK(2, 'P', ' ')
	     && write_page(0, stay);
	for (int at = PAGE; ok && at < length; at += PAGE)
		ok = write_page(at, image + at);
	for (int at = PAGE; ok && at < length; at += PAGE)
		ok = same_page(at, image + at);
	return ok && same_page(0, stay) && write_page(0, image)
	       && same_page(0, image) && ASK(2, 'Q', ' ');
}

static int upload_like_avrdude(const uint8_t *image, int length)
{
	int ok = ASK(2, '0', ' ');
	run(MS(250));
	ok = ok && ASK(2, '0', ' ');
	run(MS(250));
	ok = ok && ASK(2, '0', ' ') && ASK(3, 'A', 0x81, ' ')
	     && ASK(3, 'A', 0x82, ' ')
	     && ASK(2, 'B', 0x86, 0, 0, 1, 1, 1, 1, 3, 255, 255, 255, 255, 0,
		    128, 4, 0, 0, 0, 128, 0, ' ')
	     && ASK(2, 'E', 4, 0xD7, 0xC2, 0, ' ') && ASK(2, 'P', ' ')
	     && ASK(5, 'u', ' ') && ASK(3, 'V', 0xAC, 0x80, 0, 0, ' ');
	for (int at = 0; ok && at < length; at += PAGE)
		ok = write_page(at, image + at);
	for (int at = 0; ok && at < length; at += PAGE)
		ok = same_page(at, image + at);
	return ok && ASK(2, 'Q', ' ');
}

static int holds(const uint8_t *image, int length)
{
	return !memcmp(avr->flash, image, length)
	       && !memcmp(avr->flash + LOADER, combined + LOADER,
			  FLASH - LOADER);
}

/* ---- Checks --------------------------------------------------------------- */

static double ms(avr_cycle_count_t c) { return c * 1000.0 / FREQ; }

static void check_starts(void)
{
	static const struct { const char *name; uint8_t causes; } kinds[] = {
		{ "power-on", PORF }, { "power-on with brown-out", PORF | BORF },
		{ "brown-out", BORF }, { "RESET pin", EXTRF },
		{ "watchdog", WDRF }, { "watchdog, then power-on", PORF | WDRF },
		{ "no cause at all", 0 },
	};
	for (unsigned k = 0; k < sizeof kinds / sizeof *kinds; k++)
		for (int jumper = 0; jumper < 2; jumper++) {
			int waits = jumper && kinds[k].causes & PORF
				    && !(kinds[k].causes & WDRF);
			insert(combined);
			power_up(kinds[k].causes, jumper);
			starts_within(MS(5000));
			double t = ms(started_at);
			check(program_started && !resets && !changes
			      && avr->data[MCUSR] == kinds[k].causes
			      && was_listening == waits
			      && (waits ? t > 2900 && t < 3100 : t < 0.1),
			      "%s, channel 8 %s: starts after %.3f ms",
			      kinds[k].name, jumper ? "at GND" : "free", t);
		}
	no_offence("starts");

	/* The pull-up takes its time with a long lead. */
	insert(combined);
	power_up(PORF, 1);
	run(US(1500));
	channel_8(0);
	starts_within(MS(5000));
	check(program_started && !was_listening && ms(started_at) < 1.6,
	      "channel 8 slow to rise: starts after %.3f ms", ms(started_at));
	power_up(PORF, 1);
	run(US(6000));
	check(was_listening, "listens 6 ms after power-on at the latest");

	for (unsigned k = 0; k < sizeof kinds / sizeof *kinds; k++) {
		insert(combined);
		avr->flash[MARK + 3] = 0xFF;
		power_up(kinds[k].causes, 0);
		run(MS(10000));
		check(!program_started && !resets && !changes && was_listening
		      && led_edges > 70 && led_edges < 80,
		      "%s, program not complete: waits, LED changes %.1f times "
		      "a second", kinds[k].name, led_edges / 10.0);
	}
	no_offence("waiting");
}

/* A real reset by the watchdog, from the firmware */
static void check_watchdog(int complete)
{
	avr_cycle_count_t end;

	insert(combined);
	power_up(PORF, 0);
	starts_within(MS(100));
	run(MS(1000));
	check(!resets, "the firmware runs");
	avr->flash[avr->pc] = 0xFF;                    /* RJMP to itself */
	avr->flash[avr->pc + 1] = 0xCF;
	avr->data[SREG] &= ~0x80;
	program_started = 0;
	end = avr->cycle + MS(1000);
	while (!resets && avr->cycle < end) step();
	insert(combined);
	if (!complete) avr->flash[MARK] = 0;
	if (complete) {
		starts_within(avr->cycle + MS(100));
		check(resets == 1 && program_started
		      && avr->data[MCUSR] & WDRF && !was_listening,
		      "the firmware hangs: started again %.3f ms after the "
		      "watchdog's reset", ms(started_at));
	} else {
		run(MS(3000));
		check(resets == 1 && !program_started && was_listening,
		      "without a complete program: waits, though the watchdog "
		      "was on");
		check(upload(update, update_length) && resets == 1,
		      "... and takes an upload");
		starts_within(avr->cycle + MS(100));
		run(MS(1000));
		check(program_started && holds(update, update_length)
		      && resets == 1,
		      "... which then runs");
	}
	no_offence("watchdog");
}

static void check_uploads(void)
{
	for (int kind = 0; kind < 4; kind++) {
		static const char *names[] = {
			"upload over the firmware", "the same as avrdude does it",
			"upload without a program there",
			"upload of the program that is there",
		};
		avr_cycle_count_t begin;
		int ok;

		insert(combined);
		if (kind == 2) memset(avr->flash, 0xFF, LOADER);
		if (kind == 3) memcpy(avr->flash, update, update_length);
		power_up(PORF, kind != 2);
		run(MS(1000));
		begin = avr->cycle;
		ok = (kind == 1 ? upload_like_avrdude : upload)(update,
								update_length);
		begin = avr->cycle - begin;
		starts_within(avr->cycle + MS(100));
		check(ok && program_started && holds(update, update_length)
		      && eeprom_as_before() && !resets,
		      "%s: %.1f s, flash, loader and EEPROM as they should be",
		      names[kind], ms(begin) / 1000);
		check(longest < BYTE_TIME / 2, "... looks for a byte every "
		      "%.0f us at least; one takes 87", ms(longest) * 1000);
		no_offence("...");
		run(MS(1000));
		check(program_started == 1 && !resets && avr->pc < LOADER,
		      "... the new program runs");
		power_up(PORF, 0);
		starts_within(MS(100));
		check(program_started && ms(started_at) < 0.1,
		      "... and starts at the next power-on, after %.3f ms",
		      ms(started_at));
	}
}

static void check_without_supply(void)
{
	int whole = 0, half = 0, wrong = 0, last = 0;

	for (int limit = 1;; limit++) {
		insert(combined);
		power_up(PORF, 1);
		change_limit = limit;
		upload(update, update_length);
		if (!supply_gone) break;
		last = limit;
		power_up(PORF, 0);
		if (!starts_within(MS(100))) half++;
		else if (holds(update, update_length)) whole++;
		else if (!memcmp(avr->flash, combined, MARK)) whole++;
		else wrong++;
		if (limit % 25 == 0) {
			int ok = upload(update, update_length);
			wrong += !ok || !holds(update, update_length);
		}
	}
	check(!wrong && half >= last - 1 && last > 2 * update_length / PAGE,
	      "supply gone during each of %d changes: %d times no program, "
	      "%d times a whole one, %d wrong", last, half, whole, wrong);
	no_offence("without supply");
}

static void check_noise(void)
{
	for (int kind = 0; kind < 4; kind++) {
		static const char *names[] = {
			"random bytes", "random bytes, half of them damaged",
			"a sensor's data", "a line that is low" };
		for (int there = 1; there >= 0; there--) {
			insert(combined);
			if (!there) avr->flash[MARK] = 0xFF;
			power_up(PORF, 1);
			bad_frames = kind == 1 ? 50 : kind == 3 ? 100 : 0;
			while (!program_started && avr->cycle < MS(8000)) {
				if (!queued) {
					static const uint8_t frame[] = {
						0x5E, 0x30, 0x20, 0x50, 0x5E,
						0x10, 0x20, 0x00, 0x5E };
					uint8_t any[9];
					for (int k = 0; k < 9; k++)
						any[k] = rand() >> 7;
					if (kind == 3) memset(any, 0, 9);
					say(kind == 2 ? frame : any, 9);
				}
				step();
			}
			check(program_started == there && !changes && !resets
			      && (!there || ms(started_at) < 3400),
			      "%s, %s program: %s after %.2f s", names[kind],
			      there ? "with a" : "without a",
			      there ? "starts" : "still waits",
			      (there ? ms(started_at) : ms(avr->cycle)) / 1000);
		}
	}
	no_offence("noise");
}

static void check_commands(void)
{
	uint8_t page[PAGE];
	int refused = 0;

	memset(page, 0, PAGE);
	insert(combined);
	power_up(PORF, 1);
	run(MS(10));
	check(synchronise(1) && !write_page(0, page) && answered == 2,
	      "no writing before the session is open");
	check(ASK(2, 'P', ' '), "session open");
	for (int at = MARK; at < FLASH; at += PAGE)
		refused += !write_page(at, page) && answered == 2
			   && answer[1] == 0x11;
	check(refused == 17, "no writing to the mark and the loader: %d of 17",
	      refused);
	refused = 0;
	for (int high = 0x40; high < 0x100; high++)
		refused += !ASK(2, 'U', 0, high, ' ') && answered == 2;
	check(refused == 192, "no address behind the flash: %d of 192", refused);
	set_address(0);
	check(ASK(3, 'V', 0xAC, 0xA0, 0, 0x62, ' ')
	      && ASK(3, 'V', 0xAC, 0xE0, 0, 0xC0, ' ')
	      && ASK(3, 'V', 0xAC, 0x80, 0, 0, ' '),
	      "fuses, lock bits, erase: answered");
	check(!ASK(2, 't', 0, 16, 'E', ' ') && answer[1] == 0x11,
	      "EEPROM: refused");
	check(!ASK(2, 'R', ' ') && !answered, "unknown command: no answer");
	check(!ASK(5, 'u', ' ') && !answered, "... and none after it");
	check(synchronise(1), "... until the next synchronisation");
	bad_frames = 100;
	check(!ASK(2, 'u', ' ') && !answered, "bytes with a wrong stop bit: "
	      "no answer");
	bad_frames = 0;
	check(!ASK(2, 'u', ' ') && !answered, "... and none after them");
	starts_within(avr->cycle + MS(4000));
	check(program_started && !changes && !resets
	      && !memcmp(avr->flash, combined, FLASH) && eeprom_as_before(),
	      "nothing changed, and the program starts");
	no_offence("commands");
}

/* ---- A real tool ---------------------------------------------------------- */

static double now(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec + t.tv_nsec / 1e9;
}

static void serve_pty(double wait)
{
	int fd = posix_openpt(O_RDWR | O_NOCTTY), other;
	struct termios mode;
	double begin;
	int from = 0;

	if (fd < 0 || grantpt(fd) || unlockpt(fd)) exit(64);
	other = open(ptsname(fd), O_RDWR | O_NOCTTY);   /* keeps it open */
	tcgetattr(other, &mode);
	cfmakeraw(&mode);
	tcsetattr(other, TCSANOW, &mode);
	fcntl(fd, F_SETFL, O_NONBLOCK);
	printf("%s\n", ptsname(fd));
	fflush(stdout);

	begin = now();
	while (now() - begin < wait) usleep(1000);
	tcflush(other, TCOFLUSH);
	for (uint8_t b[256]; read(fd, b, sizeof b) > 0;)
		;
	power_up(PORF, 1);
	begin = now();
	for (;;) {
		avr_cycle_count_t t = (now() - begin) * FREQ;
		if (avr->cycle < t) run(t - avr->cycle);
		else usleep(200);
		if (!queued) {
			int n = read(fd, to_loader, 200);
			if (n > 0) queued = n;
		}
		if (from < answered) {
			int n = write(fd, answer + from, answered - from);
			if (n > 0) from += n;
		}
		if (program_started && avr->cycle > reset_at + started_at
		    + MS(500)) break;
		if (now() - begin > 30) break;
	}
	check(program_started && holds(update, update_length)
	      && !resets && eeprom_as_before(),
	      "a real tool: the program has started after %.1f s, flash, "
	      "loader and EEPROM %s", ms(started_at) / 1000,
	      holds(update, update_length) ? "as they should be" : "WRONG");
	no_offence("a real tool");
}

/* ---- Files ---------------------------------------------------------------- */

static int load(const char *path, uint8_t *image)
{
	FILE *f = fopen(path, "r");
	char text[600];
	int end = 0;

	memset(image, 0xFF, FLASH);
	if (!f) return 0;
	while (fgets(text, sizeof text, f)) {
		unsigned count, at, kind, value;
		if (sscanf(text, ":%2x%4x%2x", &count, &at, &kind) != 3) continue;
		for (unsigned k = 0; !kind && k < count; k++) {
			if (sscanf(text + 9 + 2 * k, "%2x", &value) != 1
			    || at + k >= FLASH) { fclose(f); return 0; }
			image[at + k] = value;
			if ((int)(at + k) >= end) end = at + k + 1;
		}
	}
	fclose(f);
	return end;
}

int main(int argc, char **argv)
{
	double wait = -1;

	if (argc == 5 && !strcmp(argv[1], "--pty")) {
		wait = atof(argv[2]);
		argv += 2;
		argc -= 2;
	}
	if (argc != 3 || load(argv[1], combined) <= LOADER
	    || !(update_length = load(argv[2], update))
	    || update_length > MARK || update_length % PAGE) {
		fprintf(stderr, "usage: boot_harness [--pty <seconds>] "
			"<combined.hex> <update.hex>\n");
		return 64;
	}
	avr_global_logger_set(quiet);
	srand(801);
	for (int k = 0; k < 1024; k++) eeprom[k] = rand() >> 7;
	power_up(PORF, 0);
	if (wait >= 0) serve_pty(wait);
	else {
		check_starts();
		check_watchdog(1);
		check_watchdog(0);
		check_uploads();
		check_noise();
		check_commands();
		check_without_supply();
	}
	printf("%s\n", checks_failed ? "FAILED" : "all checks passed");
	return checks_failed != 0;
}
