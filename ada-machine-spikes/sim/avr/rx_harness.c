/* SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception */
/* rx_harness.c -- run spike 5's receiver firmware (spike5_rx_f801) in simavr
 * against a simulated CC2500 and a simulated FrSky transmitter, and check
 * what the outside world sees: servo pulses, LED, EEPROM, telemetry.
 *
 *   rx_harness [-v] [-p PROTOCOL] [--sixteen] [--hang-test]
 *              [--bind-with <elf>] <elf>
 *
 * PROTOCOL is what the transmitter speaks: d8 (the default), D16 as lbt1,
 * lbt2, fcc1 or fcc2 (region and version), or lr12. The firmware has to be
 * built for that, or for all of them. --sixteen: D16 with 16 channels instead
 * of 8; both, and LR12's 12, are sent as an X-Lite was seen to do it
 * (d16_values). --hang-test is for the image that hangs on purpose.
 * --bind-with: another firmware does the binding, and the one under test
 * works with what that has stored.
 *
 * The firmware is the one that goes on the board; it has no test mode. The
 * phases, each a power-up of its own:
 *   bind      erased EEPROM, channel 8 shorted to GND, a transmitter binding,
 *             then in operation: what the LED tells
 *   fly       the EEPROM that phase left behind; transmitter off, on, with
 *             other values, off, on
 *   upper     D16, bound for channels 9 to 16, of which the transmitter has
 *             some, then none
 *   failsafe  D16, with settings for the failsafe in the transmitter: heard,
 *             stored, put out; then with what is stored: power-up, restart by
 *             the watchdog, other resets, a dead radio chip; binding anew
 *             LR12, with settings of the same transmitter's D16 in the EEPROM:
 *             not put out, and cleared by binding anew
 *   old       a binding as the firmware of before the record store kept it:
 *             used; damaged; replaced, with the power failing on the way
 *   worn      a byte of the EEPROM cannot be written
 *   unbound   erased EEPROM, no jumper
 *   no radio  another chip, or none, answers on the bus: with a binding,
 *             without one, and while binding
 *   watchdog  an endless loop put where the main program is, an interrupt
 *             switched off, resets of every kind with channel 8 at GND
 *
 * Wiring: spike5_rx_f801/src/rx_wiring.ads. A change there must be made in
 * the pin table below too.
 *
 * What the chip model does and does not do: it decodes SPI bit by bit, keeps
 * registers and FIFOs, and knows idle, receive, transmit and calibration with
 * their durations. It hears a packet if it was listening on the packet's
 * channel from the start (within the preamble), with the protocol's radio
 * settings, at a frequency offset the transmitter is audible at. There is no
 * RF, and noise only when the chip is set up for LR12: it is simulated chip
 * by chip then (those of the code), so it finds sync words where there are
 * none, and its FIFO overflows if it is not read in time.
 *
 * The D16 transmitter's times (when it listens for a reply) are those of the
 * open DIY-Multiprotocol-TX-Module; FrSky's own are not published.
 *
 * --bind-with: another image does the binding, the tested one the rest. If it
 * is one of before the record store, say --old-format too.
 *
 * Exit status: 0 all checks passed, 1 a check failed, 64 usage or set-up.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdarg.h>

#include "sim_avr.h"
#include "sim_elf.h"
#include "sim_irq.h"
#include "sim_interrupts.h"
#include "sim_cycle_timers.h"
#include "avr_ioport.h"
#include "avr_eeprom.h"

#define FREQ 16000000UL
#define US(n) ((avr_cycle_count_t)(n) * (FREQ / 1000000UL))
#define MS(n) US((avr_cycle_count_t)(n) * 1000)

/* ---- wiring ------------------------------------------------------------ */

typedef struct { char port; int bit; } pin_t;
static const pin_t SCK = {'D', 4}, MOSI = {'D', 5}, MISO = {'D', 6},
		   CSN = {'D', 2}, GDO0 = {'D', 3}, LED = {'C', 3},
		   HUB = {'D', 0}, JUMPER = {'C', 0};
static const pin_t SERVO[8] = {{'D', 7}, {'B', 0}, {'B', 1}, {'B', 2},
			       {'B', 3}, {'B', 4}, {'B', 5}, {'C', 0}};

static avr_t *avr;
static struct {
	unsigned resets;                        /* since power-up */
	avr_cycle_count_t at, served, longest;  /* last one; WDR instructions */
	avr_cycle_count_t first;                /* from the reset to the first */
} wd;
static int verbose, failures, sixteen;
static enum { D8, LBT1, LBT2, FCC1, FCC2, LR12 } kind = D8;
static const char *const KIND[] = {"d8", "lbt1", "lbt2", "fcc1", "fcc2", "lr12"};

static avr_irq_t *pin_irq(pin_t p)
{
	return avr_io_getirq(avr, AVR_IOCTL_IOPORT_GETIRQ(p.port), p.bit);
}

static int is_output(pin_t p)                       /* DDRB 24h, DDRC, DDRD */
{
	return (avr->data[0x24 + 3 * (p.port - 'B')] >> p.bit) & 1;
}

static void check(int ok, const char *fmt, ...)
{
	va_list ap;
	printf(ok ? "PASS  " : "FAIL  ");
	va_start(ap, fmt);
	vprintf(fmt, ap);
	va_end(ap);
	printf("\n");
	if (!ok) failures++;
}

static double ms(avr_cycle_count_t c) { return (double)c / (FREQ / 1000); }

/* ---- transmitter ------------------------------------------------------- */

enum { TX_OFF, TX_BIND, TX_SEND };
static const uint8_t ID[2] = {0xD7, 0x2D};
#define HEARD_FROM 20                      /* FSCTRL0 values it is heard at */
#define HEARD_TO 60
#define SLOT US(kind == LR12 ? 18000 : 9000)
#define AIR US(7200)
#define PREAMBLE US(500)
#define RX_NUMBER 7
#define SKIP 29
#define BURSTS 1075

/* D16: durations from the data rate; 4 bytes preamble, 4 bytes sync word. */
static int is_lbt(void) { return kind == LBT1 || kind == LBT2; }
static int is_v1(void) { return kind == LBT1 || kind == FCC1; }
static int d16_length(void) { return kind == LBT1 ? 32 : 29; }
static avr_cycle_count_t bytes(int n)
{
	double baud = is_lbt() ? 99975 : kind == FCC1 ? 70022 : 76965;
	return (avr_cycle_count_t)(8.0 * n / baud * FREQ);
}
static int chip_checksum(void) { return is_v1() ? 0 : 2; }
static avr_cycle_count_t packet_air(void) { return kind == D8 ? AIR : bytes(8 + 1 + d16_length() + chip_checksum()); }
static avr_cycle_count_t reply_air(void) { return kind == D8 ? AIR : US(90) + bytes(8 + 15 + chip_checksum()); }
static avr_cycle_count_t preamble(void) { return kind == D8 ? PREAMBLE : bytes(2); }
static avr_cycle_count_t listens_from(void) { return is_lbt() ? US(4000) : US(5200); }
static avr_cycle_count_t listens_to(void) { return is_lbt() ? US(8110) : US(8510); }

static struct {
	int mode, slot, pending;                /* pending: packet not sent yet */
	avr_cycle_count_t start;                /* of the slot */
	uint16_t raw[8];                        /* channel values, 2/3 us */
	unsigned sent, lost, replies, bad_replies, telemetry_slots;
	uint8_t reply[18], echo;
	uint8_t expected, own;                  /* D16: sequence numbers */
	/* D16: for each place, a bit or a value */
	unsigned uppers, was_upper;             /* upper channels that there are */
	uint16_t raw_upper[8], told[8];         /* told: the last lower values */
	/* D16, the failsafe: one setting per channel, raw (0: no pulses, 2047:
	 * hold), in as many packets in a row, then again after BURSTS packets */
	int has_failsafe, until_burst, in_burst;
	uint16_t failsafe[16];
	unsigned out_of_order, asked_again;
	int rssi, volts;                        /* D16: as last heard */
	avr_cycle_count_t earliest, latest;     /* D16: replies, after the packet */
	unsigned received;                      /* LR12: read to the last chip */
} tx;

static uint8_t hop(int i)
{
	if (kind != LBT2 && kind != FCC2)
		return (uint8_t)((i * 30 + (i == 3 || i == 23)) % 235);
	int id = ID[1] << 8 | ID[0], by = id % 46 + 1;
	if (by == 12 || by == 35) by++;
	int c = 5 * (by * i % 47) + id % 5;
	if (kind == LBT2) {
		static const uint8_t two[] = {0, 1, 43, 44, 87, 88, 129, 130, 173, 174};
		if (c >= 216 && c <= 218) return (uint8_t)(c + 3);
		if (memchr(two, c, sizeof two)) return (uint8_t)(c + 2);
	} else {
		static const uint8_t two[] = {3, 4, 46, 47, 90, 91, 133, 134, 176, 177, 220, 221};
		if (memchr(two, c, sizeof two)) return (uint8_t)(c + 2);
	}
	return (uint8_t)c;
}
static int tx_hop(void) { return kind == D8 ? tx.slot % 47 : tx.slot * SKIP % 47; }
static uint8_t tx_channel(void) { return tx.mode == TX_BIND ? 0 : hop(tx_hop()); }

static uint16_t checksum(const uint8_t *p, int n, uint16_t sum)
{
	while (n--) {
		uint16_t t = (uint16_t)(sum >> 8 ^ *p++);
		for (int i = 0; i < 8; i++) t = t & 1 ? t >> 1 ^ 0x8408 : t >> 1;
		sum = (uint16_t)(sum << 8 ^ t);
	}
	return sum;
}

static uint16_t d16_checksum(const uint8_t *p, int n) { return checksum(p, n, 0); }

/* ---- CC2500 ------------------------------------------------------------ */

enum { ADDR = 0x09, CHANNR = 0x0A, FSCTRL0 = 0x0C, FSCAL1 = 0x25 };
enum { IDLE, RX, TX, CAL, OVERFLOWED };

static struct {
	uint8_t part, reg[0x2F];
	int state;
	avr_cycle_count_t since;
	uint8_t rx[64], txf[64];
	int rx_n, rx_at, tx_n;
	int selected, bits, have_header, index;
	uint8_t header, in, out;
	unsigned uncalibrated, resets, overruns;
	unsigned cut;                           /* replies ended by the receiver */
	avr_cycle_count_t packet_end, worst_hop;
	/* LR12: a stream of chips */
	avr_cycle_count_t next_chip;
	unsigned last_chips, n_chips, synced, in_byte;
	uint8_t ends[64];                       /* with this byte ends a packet */
	unsigned overflows, misread;
} cc;
static unsigned sent_in_lr12;        /* commands to send, bytes to be sent */

static void gdo0(void)
{
	int fill = cc.rx_n - cc.rx_at;
	avr_raise_irq(pin_irq(GDO0), cc.reg[2] ? fill > 0 : fill >= 4 * ((cc.reg[3] & 15) + 1));
}

static void enter(int state)
{
	cc.state = state;
	cc.since = avr->cycle;
	cc.synced = cc.n_chips = 0;
	cc.next_chip = avr->cycle + US(90);                 /* the synthesizer */
}

static uint8_t calibration_of(uint8_t channel) { return channel ^ 0x5A; }

/* ---- LR12, chip by chip ------------------------------------------------ */

#define CHIP US(8)
#define LR12_CHIPS (184 * 11)
static uint8_t lr12_air[LR12_CHIPS];                    /* the present packet */

static unsigned noise(void)
{
	static uint32_t seed = 4711;
	seed = (uint32_t)((uint64_t)seed * 48271 % 2147483647);
	return seed >> 9 & 1;
}

static int lr12_settings(void)
{
	static const uint8_t want[][2] = {
		{0x02, 0x00}, {0x03, 0x03}, {0x04, 0x6F}, {0x05, 0x12},
		{0x07, 0x00}, {0x08, 0x02}, {0x0B, 0x0A}, {0x0D, 0x5C},
		{0x0E, 0x76}, {0x0F, 0x27}, {0x10, 0x5C}, {0x11, 0x3B},
		{0x12, 0x01}, {0x13, 0x23}, {0x14, 0x7A}, {0x15, 0x47}};
	for (size_t i = 0; i < sizeof want / sizeof want[0]; i++)
		if (cc.reg[want[i][0]] != want[i][1]) return 0;
	return 1;
}

static void receive_chip(void)
{
	int offset = (int8_t)cc.reg[FSCTRL0], at = -1;
	unsigned chip;
	if (kind == LR12 && tx.mode != TX_OFF && cc.next_chip >= tx.start && tx.slot >= 0 &&
	    cc.reg[CHANNR] == tx_channel() && offset >= HEARD_FROM && offset <= HEARD_TO)
		at = (int)((cc.next_chip - tx.start) / CHIP);
	if (at >= LR12_CHIPS) at = -1;
	chip = at >= 0 ? lr12_air[at] : noise();
	cc.last_chips = (cc.last_chips << 1 | chip) & 0xFFFF;
	if (!cc.synced) {
		if (cc.n_chips < 16) cc.n_chips++;
		if (cc.n_chips == 16 && __builtin_popcount(cc.last_chips ^ 0x6F12) <= 1) {
			cc.synced = 1;
			cc.in_byte = 0;
			if (cc.reg[FSCAL1] != calibration_of(cc.reg[CHANNR])) cc.uncalibrated++;
		}
	} else if (++cc.in_byte == 8) {
		cc.in_byte = 0;
		if (cc.rx_at) {
			memmove(cc.rx, cc.rx + cc.rx_at, (size_t)(cc.rx_n - cc.rx_at));
			memmove(cc.ends, cc.ends + cc.rx_at, (size_t)(cc.rx_n - cc.rx_at));
			cc.rx_n -= cc.rx_at;
			cc.rx_at = 0;
		}
		if (cc.rx_n == 64) {
			cc.overflows++;
			cc.state = OVERFLOWED;
			return;
		}
		/* The packet's last chip is in this byte, or this byte's first one
		 * is the first behind it. */
		int gone = (int)((cc.next_chip - tx.start) / CHIP) - (LR12_CHIPS - 1);
		cc.ends[cc.rx_n] = kind == LR12 && tx.mode == TX_SEND && gone >= 0 && gone < 8;
		cc.rx[cc.rx_n++] = (uint8_t)cc.last_chips;
		gdo0();
	}
}

static void receive_chips(void)
{
	if (cc.state != RX || !lr12_settings()) return;
	while (cc.state == RX && cc.next_chip <= avr->cycle) {
		receive_chip();
		cc.next_chip += CHIP;
	}
}

static avr_cycle_count_t chip_clock(avr_t *a, avr_cycle_count_t when, void *param)
{
	(void)a; (void)param;
	receive_chips();
	return when + 4 * CHIP;
}

static void settle(void)                      /* transitions of its own accord */
{
	receive_chips();
	if (cc.state == TX && avr->cycle - cc.since >= reply_air()) cc.state = IDLE;
	if (cc.state == CAL && avr->cycle - cc.since >= US(721)) {
		cc.reg[FSCAL1] = calibration_of(cc.reg[CHANNR]);
		cc.state = IDLE;
	}
}

static int d16_settings(void)
{
	static const uint8_t want[][3] = {                    /* LBT, FCC */
		{0x02, 0x01, 0x01}, {0x07, 0x05, 0x05}, {0x0B, 0x08, 0x0A},
		{0x0D, 0x5C, 0x5C}, {0x0E, 0x80, 0x76}, {0x0F, 0x00, 0x27},
		{0x10, 0x7B, 0x7B}, {0x12, 0x03, 0x13}, {0x13, 0x23, 0x23},
		{0x14, 0x7A, 0x7A}, {0x15, 0x53, 0x51}};
	uint8_t control = cc.reg[0x08];
	for (size_t i = 0; i < sizeof want / sizeof want[0]; i++)
		if (cc.reg[want[i][0]] != want[i][is_lbt() ? 1 : 2]) return 0;
	if (cc.reg[0x11] != (is_lbt() ? 0xF8 : kind == FCC1 ? 0x61 : 0x84)) return 0;
	/* Without its own checksum the chip hears both versions. */
	return cc.reg[0x06] >= d16_length() &&
	       (control == 0x01 || (control == 0x05 && !is_v1()));
}

static int protocol_settings(void)
{
	if (kind != D8) return d16_settings();
	static const uint8_t want[][2] = {
		{0x02, 0x01}, {0x06, 0x19}, {0x07, 0x0D}, {0x08, 0x05},
		{0x0D, 0x5C}, {0x0E, 0x76}, {0x0F, 0x27}, {0x10, 0xAA},
		{0x11, 0x39}, {0x12, 0x11}, {0x13, 0x23}, {0x14, 0x7A},
		{0x15, 0x42}};
	for (size_t i = 0; i < sizeof want / sizeof want[0]; i++)
		if (cc.reg[want[i][0]] != want[i][1]) return 0;
	return 1;
}

/* Each place alternates between the banks by itself, but a lower value that
 * has changed goes first. 0 stands for a channel that there is not. */
static void d16_values(uint8_t *p)
{
	unsigned v[8];
	for (int i = 0; i < 8; i++) {
		unsigned lower = tx.raw[i] - 1226U, bit = 1U << i;
		if (tx.raw[i] != tx.told[i] || tx.was_upper & bit) {
			v[i] = lower;
			tx.told[i] = tx.raw[i];
			tx.was_upper &= ~bit;
		} else {
			v[i] = 0x800 | (tx.uppers & bit ? tx.raw_upper[i] - 1226U : 0);
			tx.was_upper |= bit;
		}
	}
	if (tx.has_failsafe && !tx.in_burst && --tx.until_burst <= 0) {
		tx.in_burst = 1;
		tx.until_burst = BURSTS;
	}
	if (tx.in_burst) {                     /* first the lower ones, then the upper */
		int n = tx.in_burst - 1;
		p[7] = (uint8_t)(0x10 + 2 * (n % 8));
		v[n % 8] = tx.failsafe[n] | (n < 8 ? 0 : 0x800);
		tx.in_burst = n + 1 == (tx.uppers ? 16 : 8) ? 0 : n + 2;
	}
	for (int i = 0; i < 4; i++) {
		p[9 + 3 * i] = (uint8_t)v[2 * i];
		p[10 + 3 * i] = (uint8_t)(v[2 * i] >> 8 | v[2 * i + 1] << 4);
		p[11 + 3 * i] = (uint8_t)(v[2 * i + 1] >> 4);
	}
}

static void d16_reply(void)
{
	avr_cycle_count_t begins = avr->cycle + US(90);     /* the synthesizer */
	avr_cycle_count_t after = avr->cycle - (tx.start + packet_air());
	uint8_t *r = cc.txf;
	uint16_t sum = d16_checksum(r + 3, 10);
	if (tx.mode == TX_SEND && begins + bytes(2) >= tx.start + listens_from() &&
	    begins + bytes(8 + 15 + chip_checksum()) <= tx.start + listens_to() &&
	    cc.reg[CHANNR] == tx_channel() && cc.tx_n == 15 && d16_settings() &&
	    (cc.reg[0x08] == 0x05) == !is_v1() &&
	    r[0] == 14 && r[1] == ID[0] && r[2] == ID[1] && r[3] == 2 &&
	    r[13] == sum >> 8 && r[14] == (sum & 0xFF)) {
		tx.replies++;
		if (r[4] & 0x80) tx.rssi = r[4] & 0x7F; else tx.volts = r[4];
		if (after < tx.earliest || !tx.earliest) tx.earliest = after;
		if (after > tx.latest) tx.latest = after;
		if (r[5] & 0x08) tx.expected = 8;
		else if ((r[5] & 3) == (tx.expected & 3)) tx.expected = (tx.expected + 1) & 3;
		else tx.out_of_order++;
		if (r[5] & 0x80) tx.own = 0;
		else if ((r[5] >> 4 & 7) == ((tx.own + 1) & 3)) tx.own = (tx.own + 1) & 3;
		else tx.asked_again++;
	} else {
		tx.bad_replies++;
	}
	if (cc.reg[FSCAL1] != calibration_of(cc.reg[CHANNR])) cc.uncalibrated++;
	cc.tx_n = 0;
	enter(TX);
}

static void send_reply(void)
{
	if (lr12_settings()) {                              /* never wanted */
		sent_in_lr12++;
		enter(TX);
		return;
	}
	if (kind != D8) { d16_reply(); return; }
	/* For the telemetry slot that begins about now: it must not start on
	 * the transmitter's own packet, nor after it has begun to listen. */
	int next = tx.slot % 4 != 3;
	int slot = next ? (tx.slot + 1) % 188 : tx.slot;
	avr_cycle_count_t begins = tx.start + (next ? SLOT : 0);
	if (tx.mode == TX_SEND && slot % 4 == 3 && avr->cycle + US(600) >= begins &&
	    avr->cycle <= begins + PREAMBLE && cc.reg[CHANNR] == hop(slot % 47) &&
	    cc.tx_n == 18 && protocol_settings()) {
		tx.replies++;
		memcpy(tx.reply, cc.txf, 18);
	} else {
		tx.bad_replies++;
	}
	if (cc.reg[FSCAL1] != calibration_of(cc.reg[CHANNR])) cc.uncalibrated++;
	cc.tx_n = 0;
	enter(TX);
}

static void strobe(uint8_t s)
{
	if (cc.state == TX && s != 0x3D) cc.cut++;                 /* not SNOP */
	switch (s) {
	case 0x30:
		memset(cc.reg, 0, sizeof cc.reg);
		cc.rx_n = cc.rx_at = cc.tx_n = 0;
		cc.resets++;
		enter(IDLE);
		break;
	case 0x33: enter(CAL); break;
	case 0x34:
		if (cc.state == OVERFLOWED) break;
		enter(RX);
		if (cc.packet_end) {
			avr_cycle_count_t t = avr->cycle - cc.packet_end;
			if (t > cc.worst_hop) cc.worst_hop = t;
			cc.packet_end = 0;
		}
		break;
	case 0x35: send_reply(); cc.packet_end = 0; break;   /* no hop to measure */
	case 0x36: if (cc.state != OVERFLOWED) enter(IDLE); break;
	case 0x3A:
		cc.rx_n = cc.rx_at = 0;
		if (cc.state == OVERFLOWED) enter(IDLE);
		break;
	case 0x3B: cc.tx_n = 0; break;
	}
	gdo0();
}

static int is_strobe(uint8_t h) { return (h & 0x3F) >= 0x30 && (h & 0x3F) <= 0x3D && (h & 0xC0) != 0xC0; }

static uint8_t next_out(void)            /* what the next data byte will return */
{
	uint8_t a = cc.header & 0x3F;
	if (!(cc.header & 0x80)) return 0;
	if (a == 0x3F) return cc.rx_at < cc.rx_n ? cc.rx[cc.rx_at] : 0;
	if (a >= 0x30) return a == 0x30 ? cc.part : a == 0x34 ? 0xE0 : 0;
	return a < 0x2F ? cc.reg[a] : 0;
}

static void byte_done(uint8_t v)
{
	uint8_t a = cc.header & 0x3F;
	if (!cc.have_header) {
		cc.header = v;
		cc.have_header = !is_strobe(v);
		if (is_strobe(v)) { strobe(v & 0x3F); cc.out = 0; return; }
		cc.out = next_out();
		return;
	}
	if (a == 0x3F && (cc.header & 0x80)) {
		/* While it receives, the last byte may come out wrong (errata). */
		if (lr12_settings()) {
			if (cc.rx_n - cc.rx_at < (cc.state == RX ? 2 : 1)) cc.misread++;
			else tx.received += cc.ends[cc.rx_at];
		}
		if (cc.rx_at < cc.rx_n && ++cc.rx_at == cc.rx_n) cc.rx_at = cc.rx_n = 0;
		gdo0();
	} else if (a == 0x3F) {
		sent_in_lr12 += (unsigned)lr12_settings();
		if (cc.tx_n < 64) cc.txf[cc.tx_n++] = v; else cc.overruns++;
	} else if (a < 0x2F && !(cc.header & 0x80)) {
		cc.reg[a] = v;
		if (a == CHANNR || a == FSCTRL0) cc.since = avr->cycle;
	}
	if (!(cc.header & 0x40)) cc.have_header = 0;
	cc.out = next_out();
}

static void miso(void) { avr_raise_irq(pin_irq(MISO), cc.out >> 7); }

static void on_cs(avr_irq_t *irq, uint32_t value, void *param)
{
	(void)irq; (void)param;
	cc.selected = !value && is_output(CSN);
	cc.bits = cc.have_header = cc.out = 0;
	if (cc.selected) miso();
}

static void on_sck(avr_irq_t *irq, uint32_t value, void *param)
{
	(void)irq; (void)param;
	if (!cc.selected) return;
	settle();
	if (value) {
		cc.in = (uint8_t)(cc.in << 1 | (pin_irq(MOSI)->value & 1));
		if (++cc.bits == 8) byte_done(cc.in);
	} else {
		if (cc.bits == 8) cc.bits = 0;          /* byte_done has set out */
		else cc.out = (uint8_t)(cc.out << 1);
		miso();
	}
}

/* ---- on air ------------------------------------------------------------ */

/* LR12: 6 bytes preamble and the packet, lowest bit first, each bit as eleven
 * chips. Six places, each for a channel or the sixth after it. */
static void lr12_packet(void)
{
	static const char code[] = "11100010010";
	uint8_t p[23], *q = p + 6;
	uint16_t sum;
	memset(p, 0xAA, 6);
	memset(q, 0, 17);
	q[0] = 0x4E;
	if (tx.mode == TX_BIND) {
		q[4] = ID[0]; q[5] = ID[1];
		q[6] = (uint8_t)(5 * tx.slot);
		for (int i = 0; i < 5; i++) q[7 + i] = q[6] + i < 47 ? hop(q[6] + i) : 0;
		q[12] = 2; q[13] = RX_NUMBER;
	} else {
		unsigned v[6];
		q[1] = ID[0]; q[2] = ID[1]; q[3] = 2;
		q[4] = (uint8_t)((SKIP & 3) << 6 | tx_hop());
		q[5] = SKIP >> 2;
		for (int i = 0; i < 6; i++) {
			unsigned bit = 1U << i;
			if (tx.raw[i] != tx.told[i] || tx.was_upper & bit) {
				v[i] = tx.raw[i] - 1226U;
				tx.told[i] = tx.raw[i];
				tx.was_upper &= ~bit;
			} else {
				v[i] = 0x800 | (i < 2 ? tx.raw[6 + i] - 1226U : 1024);
				tx.was_upper |= bit;
			}
		}
		for (int i = 0; i < 3; i++) {
			q[6 + 3 * i] = (uint8_t)v[2 * i];
			q[7 + 3 * i] = (uint8_t)(v[2 * i] >> 8 | v[2 * i + 1] << 4);
			q[8 + 3 * i] = (uint8_t)(v[2 * i + 1] >> 4);
		}
		tx.sent++;
	}
	sum = checksum(q + 1, 14, tx.mode == TX_SEND ? RX_NUMBER : 0);
	q[15] = (uint8_t)(sum >> 8);
	q[16] = (uint8_t)sum;
	for (int bit = 0; bit < 184; bit++)
		for (int i = 0; i < 11; i++)
			lr12_air[11 * bit + i] = (code[i] == '1') == (p[bit / 8] >> bit % 8 & 1);
}

/* A D16 packet with its two status bytes; its size. */
static int d16_packet(uint8_t *p)
{
	int n = d16_length() + 1;
	memset(p, 0, (size_t)n + 2);
	p[0] = (uint8_t)(n - 1);
	if (tx.mode == TX_BIND) {
		p[1] = 3; p[2] = 1; p[3] = ID[0]; p[4] = ID[1];
		if (is_v1()) {
			p[5] = (uint8_t)(5 * tx.slot);
			for (int i = 0; i < 5; i++)
				p[6 + i] = p[5] + i < 47 ? hop(p[5] + i) : 0;
			p[11] = 2; p[12] = RX_NUMBER;
		} else {
			static const uint8_t seen[] = {
				0x00, 0x32, 0x0B, 0x00, 0x00, 0xA8, 0x26, 0x28, 0x01, 0xA1,
				0x00, 0x00, 0x00, 0x3E, 0xF6, 0x87, 0xC7};
			p[5] = 2; p[6] = RX_NUMBER;
			memcpy(p + 7, seen, sizeof seen);
			for (int i = 3; i < n - 2; i++) p[i] ^= 0xA7;
		}
	} else {
		p[1] = ID[0]; p[2] = ID[1]; p[3] = 2;
		p[4] = (uint8_t)((SKIP & 3) << 6 | tx_hop());
		p[5] = SKIP >> 2;
		p[6] = RX_NUMBER;
		d16_values(p);
		p[21] = (uint8_t)(tx.expected << 4 | tx.own);
	}
	uint16_t sum = d16_checksum(p + 3, n - 5);
	p[n - 2] = (uint8_t)(sum >> 8);
	p[n - 1] = (uint8_t)sum;
	return n + 2;
}

static avr_cycle_count_t packet_end(avr_t *a, avr_cycle_count_t when, void *param)
{
	uint8_t p[40] = {17};
	int size = 20, offset = (int8_t)cc.reg[FSCTRL0];
	(void)a; (void)when; (void)param;
	tx.pending = 0;
	if (tx.mode == TX_OFF) return 0;
	settle();
	if (kind != D8) {
		size = d16_packet(p);
		tx.sent += tx.mode == TX_SEND;
	} else if (tx.mode == TX_BIND) {
		p[1] = 3; p[2] = 1; p[3] = ID[0]; p[4] = ID[1];
		p[5] = (uint8_t)(5 * tx.slot);
		for (int i = 0; i < 5; i++)
			p[6 + i] = p[5] + i < 47 ? hop(p[5] + i) : 0;
		p[17] = 1;
	} else {
		tx.sent++;
		p[1] = ID[0]; p[2] = ID[1]; p[3] = (uint8_t)tx.slot;
		p[4] = tx.echo = (uint8_t)(tx.slot / 4);
		p[5] = 1;
		for (int i = 0; i < 4; i++) {
			p[6 + i] = (uint8_t)tx.raw[i];
			p[12 + i] = (uint8_t)tx.raw[4 + i];
		}
		p[10] = (uint8_t)(tx.raw[0] >> 8 | tx.raw[1] >> 8 << 4);
		p[11] = (uint8_t)(tx.raw[2] >> 8 | tx.raw[3] >> 8 << 4);
		p[16] = (uint8_t)(tx.raw[4] >> 8 | tx.raw[5] >> 8 << 4);
		p[17] = (uint8_t)(tx.raw[6] >> 8 | tx.raw[7] >> 8 << 4);
	}
	p[size - 2] = 0xE0;                              /* -88 dBm */
	p[size - 1] = 0xB0;                                    /* CRC ok */
	if (cc.state == RX && cc.since <= tx.start + preamble() &&
	    cc.reg[CHANNR] == tx_channel() && protocol_settings() &&
	    offset >= HEARD_FROM && offset <= HEARD_TO && cc.reg[ADDR] == p[1] &&
	    cc.rx_n + size <= 64) {
		if (cc.reg[FSCAL1] != calibration_of(cc.reg[CHANNR])) cc.uncalibrated++;
		memcpy(cc.rx + cc.rx_n, p, (size_t)size);
		cc.rx_n += size;
		cc.packet_end = avr->cycle;
		gdo0();
	} else if (tx.mode == TX_SEND) {
		tx.lost++;
	}
	return 0;
}

static avr_cycle_count_t slot_start(avr_t *a, avr_cycle_count_t when, void *param)
{
	(void)param;
	if (tx.mode == TX_OFF) return 0;
	tx.start = when;
	tx.slot = (tx.slot + 1) % (tx.mode == TX_BIND ? 10 : 188);
	if (kind == LR12)
		lr12_packet();
	else if (kind != D8 || tx.mode == TX_BIND || tx.slot % 4 != 3) {
		tx.pending = 1;
		avr_cycle_timer_register(a, packet_air() - (a->cycle - when), packet_end, NULL);
	} else
		tx.telemetry_slots++;
	return when + SLOT;
}

static void transmit(int mode)
{
	avr_cycle_timer_cancel(avr, slot_start, NULL);
	avr_cycle_timer_cancel(avr, packet_end, NULL);
	tx.mode = mode;
	tx.slot = -1;
	tx.expected = 0;
	tx.own = 8;
	tx.was_upper = 0x0B;                   /* out of step with each other */
	memcpy(tx.told, tx.raw, sizeof tx.told);
	if (mode != TX_OFF) avr_cycle_timer_register(avr, US(100), slot_start, NULL);
}

static void reset_counts(void)
{
	tx.received = 0;
	tx.sent = tx.lost = tx.replies = tx.bad_replies = tx.telemetry_slots = 0;
	tx.out_of_order = tx.asked_again = 0;
	tx.earliest = tx.latest = 0;
	cc.uncalibrated = 0;
	cc.cut = 0;
	cc.worst_hop = 0;
}

/* ---- outputs ----------------------------------------------------------- */

static struct {
	int high;
	avr_cycle_count_t rose, fell;
	unsigned count;
	double shortest, longest;                        /* us */
	double shortest_frame, longest_frame;            /* ms, rise to rise */
} servo[8];
static int overlaps, driven_inputs;
static struct { int on; unsigned changes; avr_cycle_count_t last; } led;

static void reset_pulses(void)
{
	overlaps = 0;
	for (int i = 0; i < 8; i++) {
		servo[i].count = 0;
		servo[i].shortest = servo[i].shortest_frame = 1e9;
		servo[i].longest = servo[i].longest_frame = 0;
		servo[i].rose = 0;
	}
}

static unsigned pulses(void)
{
	unsigned n = 0;
	for (int i = 0; i < 8; i++) n += servo[i].count + (unsigned)servo[i].high;
	return n;
}

static void on_servo(avr_irq_t *irq, uint32_t value, void *param)
{
	int i = (int)(intptr_t)param;
	int high = value && is_output(SERVO[i]);  /* not the pull-up at power-up */
	(void)irq;
	if (high == servo[i].high) return;
	servo[i].high = high;
	if (high) {
		if (servo[i].rose) {
			double f = ms(avr->cycle - servo[i].rose);
			if (f < servo[i].shortest_frame) servo[i].shortest_frame = f;
			if (f > servo[i].longest_frame) servo[i].longest_frame = f;
		}
		servo[i].rose = avr->cycle;
		for (int k = 0; k < 8; k++)
			if (k != i && servo[k].high) overlaps++;
	} else {
		servo[i].fell = avr->cycle;
		if (servo[i].rose) {
			double w = 1000 * ms(avr->cycle - servo[i].rose);
			if (w < servo[i].shortest) servo[i].shortest = w;
			if (w > servo[i].longest) servo[i].longest = w;
			servo[i].count++;
		}
	}
}

static void on_led(avr_irq_t *irq, uint32_t value, void *param)
{
	(void)irq; (void)param;
	if ((int)value != led.on) {
		led.on = (int)value;
		led.changes++;
		led.last = avr->cycle;
	}
}

static void check_pulses(const char *when)
{
	double worst = 0, frame = 0;
	unsigned least = ~0U;
	for (int i = 0; i < 8; i++) {
		double want = tx.raw[i] * 2.0 / 3.0;
		double lo = want - servo[i].shortest, hi = servo[i].longest - want;
		if (lo > worst) worst = lo;
		if (hi > worst) worst = hi;
		if (servo[i].count < least) least = servo[i].count;
		if (20 - servo[i].shortest_frame > frame) frame = 20 - servo[i].shortest_frame;
		if (servo[i].longest_frame - 20 > frame) frame = servo[i].longest_frame - 20;
	}
	check(least >= 45 && worst < 10,
	      "%s: every channel's pulses as sent, worst error %.1f us (at least %u per channel)",
	      when, worst, least);
	check(frame < 0.02 && !overlaps,
	      "%s: one after the other, every 20 ms (worst %.1f us off)", when, 1000 * frame);
}

/* ---- running ----------------------------------------------------------- */

static elf_firmware_t fw;

static void no_sleep(avr_t *a, avr_cycle_count_t t) { (void)a; (void)t; }

static void short_channel_8(int on)
{
	avr_ioport_external_t e = {.name = JUMPER.port, .mask = on ? 1U << JUMPER.bit : 0, .value = 0};
	avr_ioctl(avr, AVR_IOCTL_IOPORT_SET_EXTERNAL(JUMPER.port), &e);
	/* simavr looks at this only when the firmware writes to the port. */
	if (avr->cycle && !is_output(JUMPER)) avr_raise_irq(pin_irq(JUMPER), !on);
}

static void power_up(const char *name, uint8_t *eeprom, int jumper, uint8_t part)
{
	printf("-- %s\n", name);
	avr = avr_make_mcu_by_name("atmega328p");
	if (!avr) exit(64);
	avr_init(avr);
	avr_load_firmware(avr, &fw);
	avr->frequency = FREQ;
	avr->vcc = avr->avcc = avr->aref = 3300;
	avr->log = verbose ? LOG_TRACE : LOG_ERROR;
	avr->sleep = no_sleep;
	avr_eeprom_desc_t d = {.ee = eeprom, .offset = 0, .size = 1024};
	avr_ioctl(avr, AVR_IOCTL_EEPROM_SET, &d);

	memset(&wd, 0, sizeof wd);
	memset(&cc, 0, sizeof cc);
	cc.part = part;
	memset(&tx, 0, sizeof tx);
	tx.uppers = sixteen ? 0xFF : 0;
	memset(servo, 0, sizeof servo);
	memset(&led, 0, sizeof led);
	reset_pulses();
	if (jumper) short_channel_8(1);
	avr_irq_register_notify(pin_irq(CSN), on_cs, NULL);
	avr_irq_register_notify(pin_irq(SCK), on_sck, NULL);
	avr_irq_register_notify(pin_irq(LED), on_led, NULL);
	for (int i = 0; i < 8; i++)
		avr_irq_register_notify(pin_irq(SERVO[i]), on_servo, (void *)(intptr_t)i);
	avr_cycle_timer_register(avr, 4 * CHIP, chip_clock, NULL);
}

/* The processor was reset: its pins are inputs now, without simavr telling
 * so. simavr has dropped all timers, those of the transmitter among them. */
static void after_reset(void)
{
	wd.resets++;
	wd.at = wd.served = avr->cycle;
	wd.first = 0;
	for (int i = 0; i < 8; i++) {
		if (servo[i].high) servo[i].fell = avr->cycle;
		servo[i].high = 0;
		pin_irq(SERVO[i])->value = 0;
	}
	if (led.on) { led.on = 0; led.changes++; led.last = avr->cycle; }
	pin_irq(LED)->value = 0;
	avr_cycle_timer_register(avr, 4 * CHIP, chip_clock, NULL);
	if (tx.mode == TX_OFF) return;
	if (tx.pending)
		avr_cycle_timer_register(avr, tx.start + packet_air() - avr->cycle, packet_end, NULL);
	avr_cycle_timer_register(avr, tx.start + SLOT - avr->cycle, slot_start, NULL);
}

/* simavr writes a byte of the EEPROM at once. The chip takes 3.4 ms (typical). */
static void eeprom_busy(int begins)
{
	static avr_cycle_count_t until;
	if (begins) until = avr->cycle + US(3400);
	if (!until) return;
	if (avr->cycle < until) avr->data[0x3F] |= 1 << 1;                /* EEPE */
	else { avr->data[0x3F] &= (uint8_t)~(1 << 1); until = 0; }
}

/* simavr 1.7 can lose an interrupt when two become pending while interrupts
 * are off: avr_service_interrupts() overwrites the second with the first (an
 * index and the read that changes it, in one expression; the C compiler decides
 * which comes first). The chip keeps the flag, and serves it. So raise it anew. */
static void restore_lost_interrupts(void)
{
	if (!avr->sreg[S_I] || avr->interrupt_state) return;
	for (int bit = 0; bit < 2; bit++)                    /* TIFR1: TOV1, OCF1A */
		if (avr->data[0x36] & avr->data[0x6F] & 1 << bit)
			for (int i = 0; i < avr->interrupts.vector_count; i++) {
				avr_int_vector_t *v = avr->interrupts.vector[i];
				if (v->vector != (bit ? 11 : 13)) continue;
				v->pending = 0;
				avr_raise_interrupt(avr, v);
			}
}

static unsigned eeprom_writes;
static int worn = -1;                  /* this byte of the EEPROM stays 0xFF */

static void run(avr_cycle_count_t cycles)
{
	avr_cycle_count_t end = avr->cycle + cycles;
	while (avr->cycle < end) {
		uint32_t was = avr->pc;
		if (avr->flash[was] == 0xA8 && avr->flash[was + 1] == 0x95) {       /* WDR */
			if (avr->cycle - wd.served > wd.longest) wd.longest = avr->cycle - wd.served;
			if (!wd.first) wd.first = avr->cycle - wd.at;
			wd.served = avr->cycle;
		}
		int writes = avr->flash[was] == 0xF9 && avr->flash[was + 1] == 0x9A; /* sbi EECR, EEPE */
		int s = avr_run(avr);
		if (avr->pc == 0 && was != 0) after_reset();
		eeprom_busy(writes);
		eeprom_writes += (unsigned)writes;
		if (writes && worn >= 0) {
			uint8_t erased = 0xFF;
			avr_eeprom_desc_t d = {.ee = &erased, .offset = (uint32_t)worn, .size = 1};
			avr_ioctl(avr, AVR_IOCTL_EEPROM_SET, &d);
		}
		restore_lost_interrupts();
		if (is_output(MISO) || is_output(GDO0) || is_output(HUB)) driven_inputs++;
		if (s == cpu_Done || s == cpu_Crashed) {
			check(0, "the CPU stopped at %.1f ms, pc 0x%x", ms(avr->cycle), (unsigned)avr->pc);
			exit(1);
		}
	}
}

static void blinks(const char *why, unsigned per_second)
{
	run(MS(200));                                 /* the radio's reset */
	led.changes = 0;
	run(MS(2000));
	unsigned flashes = (led.changes + 1) / 2;
	check(flashes + 1 >= 2 * per_second && flashes <= 2 * per_second + 1 && pulses() == 0,
	      "%s: %u flashes in 2 s, no pulses", why, flashes);
}

static const uint16_t first[8] = {1500, 3000, 2250, 1650, 1200, 3300, 2249, 2047};

static void set_values(const uint16_t *v)         /* D16's range is smaller */
{
	for (int i = 0; i < 8; i++) {
		tx.raw[i] = kind == D8 ? v[i] : v[i] < 1227 ? 1227 : v[i] > 3272 ? 3272 : v[i];
		tx.raw_upper[i] = (uint16_t)(1227 + 3272 - tx.raw[i]);
	}
}

/* The pulses so far, however few: as wide as sent, and none where the bit of
 * the channel is 0. */
static int as_sent(const uint16_t *want, unsigned channels)
{
	int ok = 1;
	for (int i = 0; i < 8; i++) {
		double w = want[i] * 2.0 / 3.0;
		if (channels >> i & 1)
			ok = ok && servo[i].count && servo[i].shortest > w - 10 && servo[i].longest < w + 10;
		else
			ok = ok && !servo[i].count && !servo[i].high;
	}
	return ok;
}

/* The EEPROM as Machine.Blocking.Record_Store leaves it: two places from 0x40
 * on, each with turn, format, image and a CRC. The image is the binding: tag,
 * id, offset, hop table, details. Before there was that store, the binding was
 * at 0: the image, without the details if it was D8's, and a sum. */
enum { PLACE = 0x40, IMAGE = 53, PLACE_SIZE = IMAGE + 4, DETAILS = 51 };

static uint16_t crc(const uint8_t *b, int count)
{
	uint16_t c = 0xFFFF;
	while (count--) {
		c ^= (uint16_t)(*b++ << 8);
		for (int i = 0; i < 8; i++) c = (uint16_t)(c << 1 ^ (c & 0x8000 ? 0x1021 : 0));
	}
	return c;
}

static int old_size(void) { return kind == D8 ? DETAILS : IMAGE; }

static uint8_t old_sum(const uint8_t *b)
{
	uint8_t sum = 0x55;
	for (int i = 0; i < old_size(); i++) sum = (uint8_t)(sum + b[i]);
	return sum;
}

static int is_erased(const uint8_t *b, int from, int to)
{
	while (from < to && b[from] == 0xFF) from++;
	return from == to;
}

static int is_record(const uint8_t *p, uint8_t turn)
{
	return p[0] == turn && p[1] == 0xB1
		&& crc(p, PLACE_SIZE - 2) == (p[PLACE_SIZE - 2] << 8 | p[PLACE_SIZE - 1]);
}

/* The same binding as the firmware of before the store kept it. */
static void to_old_format(uint8_t *old, const uint8_t *eeprom)
{
	memset(old, 0xFF, 1024);
	memcpy(old, eeprom + PLACE + 2, (size_t)old_size());
	old[old_size()] = old_sum(old);
}

static void read_eeprom(uint8_t *to)
{
	avr_eeprom_desc_t d = {.ee = to, .offset = 0, .size = 1024};
	avr_ioctl(avr, AVR_IOCTL_EEPROM_GET, &d);
}

/* What the receiver has to have stored in an EEPROM that was erased. */
static void check_binding(const uint8_t *eeprom, int old)
{
	static const uint8_t details[][2] = {    /* D16: region, version, telemetry on */
		{0, 0}, {8, RX_NUMBER}, {10, RX_NUMBER}, {9, RX_NUMBER}, {11, RX_NUMBER},
		{RX_NUMBER, 0}};
	const uint8_t *b = old ? eeprom : eeprom + PLACE + 2;
	int table = b[1] == ID[0] && b[2] == ID[1];
	for (int i = 0; i < 47; i++) table = table && b[4 + i] == hop(i);
	check(table, "EEPROM: the transmitter's id and hop table");
	check(b[0] == (kind == D8 ? 0xD8 : kind == LR12 ? 0x12 : 0x16), "EEPROM: the protocol's tag");
	if (old)
		check(b[old_size()] == old_sum(b) && is_erased(eeprom, old_size() + 1, 1024),
		      "EEPROM: the old format, and nothing else");
	else
		check(is_record(eeprom + PLACE, 1) && is_erased(eeprom, 0, PLACE)
		      && is_erased(eeprom, PLACE + PLACE_SIZE, 1024),
		      "EEPROM: one intact record, and nothing else");
	if (kind != D8 || !old)
		check(!memcmp(b + DETAILS, details[kind], 2),
		      "EEPROM: the protocol's own part (%u, %u)", b[DETAILS], b[DETAILS + 1]);
	/* LR12 is searched for in steps of 16, the others in steps of 4. */
	int off = kind == LR12 ? 8 : 3;
	check((int8_t)b[3] >= 40 - off && (int8_t)b[3] <= 40 + off,
	      "EEPROM: frequency offset %d, the middle is 40", (int8_t)b[3]);
}

static void check_d8_link(void)
{
	check(tx.lost == 0 && tx.sent > 400, "5 s: %u packets sent, %u lost", tx.sent, tx.lost);
	check(cc.worst_hop < US(1800), "slowest hop %.2f ms after a packet's end (1.80 allowed)", ms(cc.worst_hop));
	check(tx.bad_replies == 0 && tx.replies + 1 >= tx.telemetry_slots && tx.replies > 130,
	      "telemetry: %u replies in %u slots, %u at a wrong time or on a wrong channel",
	      tx.replies, tx.telemetry_slots, tx.bad_replies);
	check(tx.reply[0] == 17 && tx.reply[1] == ID[0] && tx.reply[2] == ID[1] && tx.reply[5] == 44,
	      "telemetry: id and signal strength (%d)", tx.reply[5]);
}

static void check_d16_link(void)
{
	check(tx.lost == 0 && tx.sent > 550, "5 s: %u packets sent, %u lost", tx.sent, tx.lost);
	check(tx.bad_replies == 0 && tx.replies + 1 >= tx.sent,
	      "telemetry: %u replies, %u at a wrong time, on a wrong channel or damaged",
	      tx.replies, tx.bad_replies);
	check(tx.latest - tx.earliest < US(80),
	      "telemetry: sent %.2f to %.2f ms after a packet's end", ms(tx.earliest), ms(tx.latest));
	check(tx.rssi == 44, "telemetry: signal strength %d", tx.rssi);
	check(tx.volts == 32,
	      "telemetry: %.2f V, with a supply of 3.30 V", tx.volts * 26.4 / 255);
	check(!tx.out_of_order && !tx.asked_again,
	      "telemetry: %u out of sequence, %u requests to repeat", tx.out_of_order, tx.asked_again);
}

static void check_lr12_link(void)
{
	check(tx.sent >= 277 && tx.received + 1 >= tx.sent,
	      "5 s: %u packets sent, %u read to the end", tx.sent, tx.received);
	check(!cc.overflows && !cc.misread,
	      "the FIFO overflowed %u times, and was read too early %u times", cc.overflows, cc.misread);
}

/* An endless loop where the main program is now; interrupts go on. */
static uint8_t was_there[2];
static uint32_t hang(int in_radio_driver)
{
	while (!avr->sreg[S_I] || (in_radio_driver && !cc.selected)) run(1);
	uint32_t at = avr->pc;
	was_there[0] = avr->flash[at];
	was_there[1] = avr->flash[at + 1];
	avr->flash[at] = 0xFF;                                  /* rjmp .-2 */
	avr->flash[at + 1] = 0xCF;
	return at;
}
static void heal(uint32_t at) { memcpy(avr->flash + at, was_there, 2); }

static unsigned served(avr_cycle_count_t t)     /* a reset after t, how late? */
{
	return (unsigned)(ms(wd.at - t) + 0.5);
}

/* Fly, then break something. The transmitter goes on all the time. */
static void check_restart(const char *what, uint8_t *bound, int in_driver, int timer_mask)
{
	uint32_t at = 0;
	uint8_t after[1024];

	power_up(what, bound, 0, 0x80);
	set_values(first);
	transmit(TX_SEND);
	for (int i = 0; i < 300 && !led.on; i++) run(MS(10));
	run(MS(1500));
	unsigned before = led.changes;
	check(led.on && wd.resets == 0 && before == 1, "in operation, LED steadily on");
	avr_cycle_count_t t = avr->cycle;
	/* From now on until long after the restart, something pulls channel 8 low. */
	short_channel_8(1);
	if (timer_mask) avr->data[0x6F] &= (uint8_t)~timer_mask;          /* TIMSK1 */
	else at = hang(in_driver);
	while (!wd.resets && avr->cycle < t + MS(1000)) run(MS(1));
	if (at) heal(at);
	check(wd.resets == 1 && served(t) >= 150 && served(t) <= 300,
	      "the watchdog resets the processor after %u ms", served(t));
	reset_pulses();
	run(MS(50));
	check(pulses() == 0 && !led.on, "... no pulses and no binding, although channel 8 is at GND");
	short_channel_8(0);
	for (int i = 0; i < 300 && !led.on; i++) run(MS(10));
	t = avr->cycle;
	check(led.on, "... the transmitter is found %.0f ms after the reset", ms(t - wd.at));
	run(MS(100));
	reset_pulses();
	led.changes = 0;
	run(MS(4200));
	check_pulses("... afterwards");
	check(led.changes >= 7 && led.changes <= 9, "... and the LED tells of it: %u gaps in 4.2 s", led.changes / 2);
	check(wd.resets == 1 && wd.first < MS(2),
	      "... no other reset: %.2f of the 16 ms were used", ms(wd.first));
	read_eeprom(after);
	check(!memcmp(after, bound, sizeof after), "... and the EEPROM as before");
}

/* A reset of the processor in flight, by something else, with channel 8 at
 * GND. The flags are what is left in MCUSR for the firmware to see: none, if
 * a boot loader has cleared them. */
static void check_reset(const char *what, uint8_t *bound, uint8_t flags, int binds)
{
	power_up(what, bound, 0, 0x80);
	set_values(first);
	transmit(TX_SEND);
	run(MS(2000));
	short_channel_8(1);
	avr_reset(avr);
	after_reset();
	avr->data[0x54] = flags;
	run(MS(2000));
	int channel_8 = is_output(JUMPER);
	check(led.on && (servo[0].high || servo[0].fell > wd.at) != binds && !channel_8,
	      "%s", binds ? "binding" : "no binding; works, but does not drive channel 8 against GND");
}

/* Two groups of flashes, wherever in a group this begins. */
static void check_flashes(const char *when, unsigned flashes)
{
	led.changes = 0;
	run((avr_cycle_count_t)2 << 26);            /* 2 * 2^23 ticks of 0.5 us */
	check((led.changes + 1) / 2 == 2 * flashes && pulses() == 0 && !is_output(JUMPER),
	      "%s: %.1f flashes every 4.2 s, no pulses", when, led.changes / 4.0);
}

/* Bound for channels 9 to 16, of which the transmitter has some, then none. */
static void check_upper(const uint8_t *bound)
{
	uint8_t image[1024];
	const unsigned some = 0xB4;                     /* not the first */

	memcpy(image, bound, sizeof image);
	uint8_t *p = image + PLACE;
	if (p[0] == 0xFF) p = NULL;                                   /* old format */
	if (p) {
		p[2 + DETAILS] |= 4;                    /* the bank, in the details */
		uint16_t c = crc(p, PLACE_SIZE - 2);
		p[PLACE_SIZE - 2] = (uint8_t)(c >> 8);
		p[PLACE_SIZE - 1] = (uint8_t)c;
	} else {
		image[DETAILS] |= 4;
		image[IMAGE] = old_sum(image);
	}
	power_up("bound for channels 9 to 16", image, 0, 0x80);
	set_values(first);
	tx.uppers = some;
	transmit(TX_SEND);
	for (int i = 0; i < 300 && !led.on; i++) run(MS(10));
	run(MS(1000));
	double shortest = 1e9, longest = 0;
	for (int i = 0; i < 8; i++) {
		if (servo[i].shortest_frame < shortest) shortest = servo[i].shortest_frame;
		if (servo[i].longest_frame > longest) longest = servo[i].longest_frame;
	}
	check(led.on && as_sent(tx.raw_upper, some) && !overlaps,
	      "four of them are sent: these have pulses, the others none");
	check(shortest > 19.98 && longest < 20.02, "... every 20 ms (%.3f to %.3f)", shortest, longest);
	tx.uppers = 0;
	avr_cycle_count_t t = avr->cycle, last = 0;
	run(MS(2000));
	for (int i = 0; i < 8; i++) if (servo[i].fell > last) last = servo[i].fell;
	check(!led.on && last - t > MS(960) && last - t < MS(1040),
	      "the transmitter is set to 8 channels: pulses end after %.0f ms", ms(last - t));
	reset_pulses();
	run(MS(2000));
	check(pulses() == 0 && !led.on && tx.replies > 300, "... and stay away; the telemetry goes on");
}

/* An EEPROM with a binding: the transmitter is found, and nothing written. */
static int works_with(const char *what, uint8_t *eeprom)
{
	uint8_t after[1024];
	power_up(what, eeprom, 0, 0x80);
	set_values(first);
	transmit(TX_SEND);
	for (int i = 0; i < 300 && !led.on; i++) run(MS(10));
	run(MS(200));
	read_eeprom(after);
	return led.on && as_sent(tx.raw, 0xFF) && !memcmp(after, eeprom, sizeof after);
}

/* A receiver that was updated: its binding is in the old format. Then it is
 * bound anew, and the power fails while that is stored. */
static void check_old_format(const uint8_t *bound)
{
	uint8_t old[1024], cut[1024], after[1024], none[1024];

	to_old_format(old, bound);
	check(works_with("binding in the old format", old), "works, and leaves the EEPROM as it is");
	memset(none, 0xFF, sizeof none);
	old[7] ^= 0x20;
	power_up("damaged binding in the old format", old, 0, 0x80);
	blinks("not bound", 2);
	old[7] ^= 0x20;

	power_up("bind, with a binding in the old format", old, 1, 0x80);
	run(MS(200));
	transmit(TX_BIND);
	eeprom_writes = 0;
	for (int i = 0; i < 120000 && eeprom_writes < 30; i++) run(US(100));
	read_eeprom(cut);
	for (int i = 0; i < 1000 && led.on; i++) run(MS(1));
	read_eeprom(after);
	check(!led.on && is_record(after + PLACE, 1) && !memcmp(after, old, PLACE)
	      && is_erased(after, PLACE + PLACE_SIZE, 1024),
	      "bound: a record in the present format, and the old one as it was");
	check(cut[PLACE] == 0 && cut[PLACE + 1] == 0xB1 && !is_erased(cut, PLACE + 20, PLACE + PLACE_SIZE)
	      && is_erased(cut, PLACE + 40, 1024), "half of it was written when the power failed");
	check(works_with("... with what was there then", cut), "works, with the old binding");
	memcpy(after, none, PLACE);
	check(works_with("... with the new record alone", after), "works");
}

/* Settings for the failsafe: from the transmitter over the EEPROM to the
 * pulses. They are stored behind the binding, in two places in turn: turn,
 * format, whose they are (tag, id, details), two bytes for each of the 16
 * channels, a CRC. */
enum { FS_PLACE = 0xC0, FS_OWNER = 5, FS_SIZE = 2 + FS_OWNER + 32 + 2 };

static const uint16_t FAILSAFE[2][16] = {
	{1, 0, 2047, 1024, 2046, 300, 1700, 2047, 0, 2047, 10, 20, 30, 40, 50, 60},
	{2047, 1500, 0, 2047, 100, 200, 400, 800, 7, 6, 5, 4, 3, 2, 1, 0}};

static void set_failsafe(const uint16_t *s, int first_after)
{
	memcpy(tx.failsafe, s, sizeof tx.failsafe);
	tx.has_failsafe = 1;
	tx.in_burst = 0;
	tx.until_burst = first_after;
}

static int is_stored(const uint8_t *eeprom, int place, uint8_t turn, const uint16_t *s)
{
	const uint8_t *p = eeprom + FS_PLACE + place * FS_SIZE, *b = eeprom + PLACE + 2;
	int ok = p[0] == turn && p[1] == 0xF5 && p[2] == b[0] && p[3] == b[1] && p[4] == b[2]
		&& p[5] == b[DETAILS] && p[6] == b[DETAILS + 1]
		&& crc(p, FS_SIZE - 2) == (p[FS_SIZE - 2] << 8 | p[FS_SIZE - 1]);
	for (int i = 0; i < 16; i++) {
		int raw = i < 8 || sixteen ? s[i] : 0;
		ok = ok && (p[7 + 2 * i] << 8 | p[8 + 2 * i]) == (raw == 0 ? 0 : raw == 2047 ? 1 : raw + 1226);
	}
	return ok;
}

/* The pulses since reset_pulses: what is set, and nothing on the channels that
 * are off, or have nothing to hold. */
static int as_set(const uint16_t *s, int something_to_hold)
{
	uint16_t want[8];
	unsigned channels = 0;
	for (int i = 0; i < 8; i++) {
		want[i] = s[i] == 2047 ? tx.raw[i] : (uint16_t)(s[i] + 1226);
		if (s[i] && (s[i] != 2047 || something_to_hold)) channels |= 1U << i;
	}
	return as_sent(want, channels);
}

static int lost(void)               /* the transmitter goes; a second later */
{
	transmit(TX_OFF);
	run(MS(1060));
	reset_pulses();
	run(MS(1000));
	return !led.on;
}

static void found(void)
{
	transmit(TX_SEND);
	for (int i = 0; i < 300 && !led.on; i++) run(MS(10));
}

static void check_failsafe(const uint8_t *bound)
{
	uint8_t image[1024], after[1024];

	memcpy(image, bound, sizeof image);
	power_up("failsafe: set in the transmitter", image, 0, 0x80);
	set_values(first);
	set_failsafe(FAILSAFE[0], 100);
	found();
	run(MS(100));
	reset_pulses();
	reset_counts();
	run(MS(2500));
	check(as_sent(tx.raw, 0xFF), "the settings themselves are not put out");
	check(tx.lost == 0 && tx.bad_replies == 0 && tx.replies + 1 >= tx.sent && cc.cut == 0
	      && tx.latest - tx.earliest < US(80),
	      "while they are stored: %u packets, %u lost, %u replies, sent %.2f to %.2f ms after the packet",
	      tx.sent, tx.lost, tx.replies, ms(tx.earliest), ms(tx.latest));
	read_eeprom(after);
	check(is_stored(after, 0, 1, FAILSAFE[0]) && !memcmp(after, image, FS_PLACE)
	      && is_erased(after, FS_PLACE + FS_SIZE, 1024),
	      "EEPROM: the settings in one record, and nothing else has changed");
	avr_cycle_count_t t = avr->cycle;
	transmit(TX_OFF);
	while (!as_set(FAILSAFE[0], 1) && avr->cycle < t + MS(2000)) { reset_pulses(); run(MS(45)); }
	check(avr->cycle - t > MS(950) && avr->cycle - t < MS(1130),
	      "transmitter off: put out after %.0f ms", ms(avr->cycle - t));
	reset_pulses();
	run(MS(20000));
	check(as_set(FAILSAFE[0], 1) && wd.resets == 0 && !led.on, "... and still after 20 s; LED off");
	memcpy(image, after, sizeof image);

	/* In use at once, but not written so soon again. */
	set_failsafe(FAILSAFE[1], 50);
	found();
	run(MS(2500));
	reset_pulses();
	run(MS(500));
	check(as_sent(tx.raw, 0xFF), "transmitter back, with other settings: its values");
	check(lost() && as_set(FAILSAFE[1], 1), "off again: the other settings");
	read_eeprom(after);
	check(!memcmp(after, image, sizeof after), "... which are not stored yet");

	power_up("failsafe: stored, switched on without a transmitter", image, 0, 0x80);
	run(MS(4000));
	check(pulses() == 0, "no pulses");
	set_values(first);
	found();
	run(MS(300));
	check(lost() && as_set(FAILSAFE[0], 1), "heard for a moment, without a word about it: put out as stored");
	read_eeprom(after);
	check(!memcmp(after, image, sizeof after), "... nothing was written");

	power_up("failsafe: stored, the main loop hangs, the transmitter has gone", image, 0, 0x80);
	set_values(first);
	found();
	run(MS(500));
	transmit(TX_OFF);
	uint32_t at = hang(0);
	while (!wd.resets && avr->cycle < MS(6000)) run(MS(1));
	heal(at);
	reset_pulses();
	run(MS(950));
	check(wd.resets == 1 && pulses() == 0, "restarted by the watchdog: no pulses at first");
	run(MS(200));
	reset_pulses();
	run(MS(5000));
	check(wd.resets == 1 && as_set(FAILSAFE[0], 0), "... then the settings, and none where there is nothing to hold");

	power_up("failsafe: stored, the main loop hangs, the radio chip is dead then", image, 0, 0x80);
	set_values(first);
	found();
	run(MS(500));
	at = hang(0);
	while (!wd.resets && avr->cycle < MS(6000)) run(MS(1));
	cc.part = 0;
	heal(at);
	run(MS(500));
	reset_pulses();
	run(MS(3000));
	check(wd.resets == 1 && as_set(FAILSAFE[0], 0), "restarted by the watchdog: the settings");

	power_up("failsafe: stored, brown-out, the transmitter has gone", image, 0, 0x80);
	set_values(first);
	found();
	run(MS(500));
	transmit(TX_OFF);
	avr_reset(avr);
	after_reset();
	avr->data[0x54] = 4;
	reset_pulses();
	run(MS(3000));
	check(pulses() == 0, "no pulses, as after switching on");

	power_up("failsafe: stored, the radio chip dies", image, 0, 0x80);
	set_values(first);
	found();
	run(MS(500));
	cc.part = 0;
	transmit(TX_OFF);
	run(MS(14000));
	reset_pulses();
	led.changes = 0;
	run(MS(3000));
	check(led.changes > 40 && as_set(FAILSAFE[0], 1) && wd.resets == 0,
	      "ten flashes a second, and the settings go on being put out");

	power_up("failsafe: stored, bound anew", image, 1, 0x80);
	run(MS(200));
	transmit(TX_BIND);
	for (int i = 0; i < 12000 && led.changes < 2; i++) run(MS(1));
	read_eeprom(after);
	int zeros = 1;
	for (int i = 2; i < FS_SIZE - 2; i++) zeros = zeros && !after[FS_PLACE + FS_SIZE + i];
	check(!led.on && zeros && after[FS_PLACE + FS_SIZE] == 2, "the settings are cleared");
	memcpy(image, after, sizeof image);
	power_up("... then flown", image, 0, 0x80);
	set_values(first);
	found();
	run(MS(500));
	check(lost() && pulses() == 0, "transmitter lost: no pulses");
}

/* LR12 has no settings, and those of the same transmitter's D16 are not its. */
static void check_no_failsafe(const uint8_t *bound)
{
	uint8_t image[1024], after[1024], *p = image + FS_PLACE;

	memcpy(image, bound, sizeof image);
	p[0] = 1; p[1] = 0xF5;
	p[2] = 0x16; p[3] = ID[0]; p[4] = ID[1]; p[5] = 8; p[6] = RX_NUMBER;
	for (int i = 0; i < 16; i++) { p[7 + 2 * i] = 2250 >> 8; p[8 + 2 * i] = 2250 & 0xFF; }
	uint16_t c = crc(p, FS_SIZE - 2);
	p[FS_SIZE - 2] = (uint8_t)(c >> 8);
	p[FS_SIZE - 1] = (uint8_t)c;
	power_up("failsafe: stored for D16, bound with LR12", image, 0, 0x80);
	set_values(first);
	found();
	run(MS(500));
	check(led.on && as_sent(tx.raw, 0xFF), "works");
	check(lost() && pulses() == 0, "transmitter lost: no pulses");
	read_eeprom(after);
	check(!memcmp(after, image, sizeof after), "... nothing was written");

	power_up("failsafe: stored for D16, bound anew with LR12", image, 1, 0x80);
	run(MS(200));
	transmit(TX_BIND);
	for (int i = 0; i < 12000 && led.changes < 2; i++) run(MS(1));
	read_eeprom(after);
	int zeros = 1;
	for (int i = 2; i < FS_SIZE - 2; i++) zeros = zeros && !after[FS_PLACE + FS_SIZE + i];
	check(!led.on && zeros && after[FS_PLACE + FS_SIZE] == 2, "the settings are cleared");
}

static void check_worn(uint8_t *erased)
{
	uint8_t after[1024];
	power_up("bind, with a byte of the EEPROM worn out", erased, 1, 0x80);
	worn = PLACE + 10;
	run(MS(200));
	transmit(TX_BIND);
	for (int i = 0; i < 12000 && led.changes < 2; i++) run(MS(1));
	run(MS(1000));
	read_eeprom(after);
	check(led.changes == 5 && led.on && !is_record(after + PLACE, 1),
	      "not stored: two short flashes, and binding again");
	worn = -1;
}

static int hang_test(uint8_t *bound)
{
	power_up("the image that hangs on purpose", bound, 0, 0x80);
	set_values(first);
	transmit(TX_SEND);
	for (int round = 1; round <= 2; round++) {
		for (int i = 0; i < 300 && !led.on; i++) run(MS(10));
		avr_cycle_count_t t = avr->cycle, last = 0;
		while (wd.resets < (unsigned)round && avr->cycle < t + MS(15000)) run(MS(1));
		for (int i = 0; i < 8; i++) if (servo[i].fell > last) last = servo[i].fell;
		check(wd.resets == (unsigned)round && wd.at - t > MS(10100) && wd.at - t < MS(10350),
		      "round %d: restarted %.2f s after the first packet", round, ms(wd.at - t) / 1000);
		check(wd.at - last < MS(20), "... with pulses until then");
	}
	return failures != 0;
}

int main(int argc, char **argv)
{
	const char *elf = NULL, *binder = NULL;
	elf_firmware_t tested;
	int hangs = 0, old = 0;
	uint8_t erased[1024], bound[1024];
	static const uint16_t second[8] = {3300, 1200, 1800, 2700, 2251, 2250, 2100, 2400};

	for (int i = 1; i < argc; i++)
		if (!strcmp(argv[i], "-v")) verbose = 1;
		else if (!strcmp(argv[i], "--hang-test")) hangs = 1;
		else if (!strcmp(argv[i], "--sixteen")) sixteen = 1;
		else if (!strcmp(argv[i], "--old-format")) old = 1;
		else if (!strcmp(argv[i], "--bind-with") && i + 1 < argc) binder = argv[++i];
		else if (!strcmp(argv[i], "-p") && i + 1 < argc) {
			int k = 0;
			i++;
			while (k <= LR12 && strcmp(argv[i], KIND[k])) k++;
			if (k > LR12) { elf = NULL; break; }
			kind = k;
		}
		else elf = argv[i];
	if (!elf || elf_read_firmware(elf, &tested) ||
	    (binder && elf_read_firmware(binder, &fw))) {
		fprintf(stderr, "usage: rx_harness [-v] [-p d8|lbt1|lbt2|fcc1|fcc2|lr12] [--sixteen] [--hang-test] [--bind-with <elf> [--old-format]] <elf>\n");
		return 64;
	}
	if (!binder) fw = tested;
	setvbuf(stdout, NULL, _IOLBF, 0);
	memset(erased, 0xFF, sizeof erased);

	power_up("bind", erased, 1, 0x80);
	run(MS(200));
	check(led.on, "LED on while binding");
	transmit(TX_BIND);
	for (int i = 0; i < 12000 && led.changes < 2; i++) run(MS(1));
	check(led.changes == 2 && !led.on, "LED off when bound, after %.1f s", ms(led.last) / 1000);
	check(pulses() == 0 && !is_output(JUMPER), "channel 8 never driven against the jumper");
	read_eeprom(bound);
	check_binding(bound, old);
	if (binder) fw = tested;

	if (!hangs) {
		run(MS(100));
		check_flashes("transmitter still binding", kind == D8 ? 1 : kind == LR12 ? 4 : 2);
		set_values(first);
		transmit(TX_SEND);
		run(MS(3000));
		check_flashes("transmitter in operation", kind == D8 ? 1 : kind == LR12 ? 4 : sixteen ? 3 : 2);
		if (kind != LR12)
			check(tx.replies > 100, "... and answered already: %u replies", tx.replies);
	}

	avr_cycle_count_t unserved = wd.longest;
	if (hangs) return hang_test(bound);

	power_up("fly", bound, 0, 0x80);
	run(MS(500));
	check(pulses() == 0 && !led.on, "transmitter off: no pulses");
	set_values(first);
	reset_pulses();
	avr_cycle_count_t t = avr->cycle;
	transmit(TX_SEND);
	for (int i = 0; i < 300 && !led.on; i++) run(MS(10));
	check(led.on, "transmitter on: found after %.0f ms", ms(avr->cycle - t));
	run(MS(100));
	check(as_sent(tx.raw, 0xFF), "no pulse that was not sent, from the first one on");
	reset_pulses();
	reset_counts();
	run(MS(5000));
	if (kind == D8) check_d8_link(); else if (kind == LR12) check_lr12_link(); else check_d16_link();
	if (kind != LR12) check(cc.cut == 0, "telemetry: %u replies cut short by the receiver", cc.cut);
	check(cc.uncalibrated == 0, "every channel used with its own calibration");
	check_pulses("first values");
	set_values(second);
	run(MS(100));
	reset_pulses();
	run(MS(1000));
	check_pulses("other values");

	transmit(TX_OFF);
	t = avr->cycle;
	run(MS(2000));
	avr_cycle_count_t last = 0;
	for (int i = 0; i < 8; i++) if (servo[i].fell > last) last = servo[i].fell;
	check(!led.on && last > t && last - t > MS(960) && last - t < MS(1040),
	      "transmitter off: pulses end after %.0f ms", ms(last - t));
	reset_pulses();
	run(MS(500));
	check(pulses() == 0, "... and stay away");
	transmit(TX_SEND);
	for (int i = 0; i < 300 && !led.on; i++) run(MS(10));
	run(MS(100));
	reset_pulses();
	run(MS(1000));
	check_pulses("transmitter back");

	if (wd.longest > unserved) unserved = wd.longest;
	check(wd.resets == 0 && unserved < MS(125),
	      "watchdog: served every %.0f ms at the latest, binding included (time-out 250, nominal)",
	      ms(unserved));

	if (kind != D8 && kind != LR12) check_upper(bound);
	if (kind != D8 && kind != LR12 && !old) check_failsafe(bound);
	if (kind == LR12) check_no_failsafe(bound);
	if (!old && kind != LR12) check_old_format(bound);
	if (!binder && !sixteen) check_worn(erased);
	check_restart("watchdog: the radio driver hangs", bound, 1, 0);
	check_restart("watchdog: the main loop hangs", bound, 0, 0);
	check_restart("watchdog: the pulse interrupt stops", bound, 0, 1 << 1);
	check_restart("watchdog: the clock's interrupt stops", bound, 0, 1 << 0);
	check_reset("reset by the RESET pin, channel 8 at GND", bound, 2, 0);
	check_reset("brown-out reset, channel 8 at GND", bound, 4, 0);
	check_reset("reset with all flags cleared, channel 8 at GND", bound, 0, 0);
	check_reset("power-up, channel 8 at GND", bound, 1, 1);

	power_up("watchdog: hangs while binding", erased, 1, 0x80);
	run(MS(300));
	uint32_t at = hang(1);
	while (!wd.resets && avr->cycle < MS(1000)) run(MS(1));
	heal(at);
	blinks("... restarted, without binding", 2);
	check(!is_output(JUMPER), "... and channel 8 not driven against the jumper");

	power_up("unbound", erased, 0, 0x80);
	blinks("no binding stored", 2);
	power_up("no radio", bound, 0, 0x00);
	blinks("radio does not answer", 10);
	power_up("no radio, unbound", erased, 0, 0x00);
	blinks("radio does not answer, nothing bound", 10);
	power_up("no radio, binding", erased, 1, 0x00);
	blinks("radio does not answer, jumper set", 10);

	check(sent_in_lr12 == 0, "it never sends when set up for LR12");
	check(driven_inputs == 0, "the radio's outputs are never driven by the MCU");
	printf("sim-rx: ");
	if (failures) printf("%d checks FAILED (%s)\n", failures, KIND[kind]);
	else printf("all checks passed (%s%s)\n", KIND[kind], sixteen ? ", 16 channels" : "");
	return failures != 0;
}
