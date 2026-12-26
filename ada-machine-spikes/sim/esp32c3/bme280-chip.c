/* SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception */
/* bme280-chip.c -- a BME280 SPI slave as a Wokwi custom chip (WASM), for the
 * ESP32-C3 simulation of spike3_esp (TODO.md #15 Step 3).
 *
 * Register-for-register the same model as ../avr/bme280_model.c (see
 * ../avr/bme280_model.h) and ../rp2040/bme280-chip.c: all registers at
 * 0x80..0xFF, chip id register 0xD0, calibration blocks, one fixed raw sample
 * of host_test's Mock_Regmap that the repo's driver compensates to 25.08 degC,
 * 1006.53 hPa, 20.78 %RH; writes honoured only for ctrl_hum 0xF2 / ctrl_meas
 * 0xF4 / config 0xF5 (0xE0 reset is ignored: state is kept), status 0xF3
 * never "measuring". Only the bus framing differs, here SPI mode 0 with an
 * active-low CS pin, as in the AVR model:
 *
 *   byte 0     command: bit 7 = 1 read, 0 write; bits 6..0 = register address
 *              (register = 0x80 | address); MISO is 0xFF
 *   read       every following byte clocks out reg[ptr++] (auto-increment,
 *              wraps at 0xFF)
 *   write      (data, address, data, ...) pairs: byte 1 is the data of the
 *              first address, byte 2 the next address (bit 7 clear), ...
 *
 * Wokwi's SPI API has no CS pin: the chip watches CS itself (pin_watch) and
 * calls spi_start/spi_stop. It uses a one-byte buffer, because the MISO byte
 * of byte n+1 depends on byte n (the command), so each byte is handled in
 * the done callback before the next is clocked.
 *
 * The chip id register comes from the integer attribute "chipId"
 * (diagram.json: "attrs": { "chipId": "88" }; default 96 = 0x60, the BME280;
 * 88 = 0x58 is what a real BMP280 answers, the wrong-chip-id case).
 *
 * Build: `make chip` in this directory (wokwi-cli chip compile). The same
 * file is compiled for the host by test/test_bme280_chip.c, with a stub
 * wokwi-api.h, to unit-test the register logic and the SPI framing.
 */
#include "wokwi-api.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define BME280_GOOD_CHIP_ID 0x60

typedef struct {
  uint8_t regs[256];
  pin_t cs;
  spi_dev_t spi;
  uint8_t buf[1];   /* byte to send on MISO / byte received on MOSI */
  int first_byte;   /* next received byte is the command byte */
  int is_read;
  int expect_data;  /* write pairs: next byte is data (else address) */
  uint8_t ptr;
} chip_state_t;

static void le16(uint8_t *p, int v) {
  p[0] = (uint8_t)(v & 0xFF);
  p[1] = (uint8_t)((v >> 8) & 0xFF);
}

static void regs_init(chip_state_t *c, uint8_t chip_id) {
  /* dig_T1..T3, dig_P1..P9 (BMP280 datasheet 3.12 example values) */
  static const int tp[12] = {27504, 26435, -1000, 36477, -10685, 3024,
                             2855,  140,   -7,    15500, -14600, 6000};
  memset(c, 0, sizeof *c);
  c->regs[0xD0] = chip_id;
  for (int i = 0; i < 12; i++)
    le16(&c->regs[0x88 + 2 * i], tp[i]);
  c->regs[0xA1] = 75;               /* dig_H1 */
  le16(&c->regs[0xE1], 362);        /* dig_H2 */
  c->regs[0xE3] = 0;                /* dig_H3 */
  c->regs[0xE4] = 333 >> 4;         /* dig_H4 = E4<<4 | E5[3:0] */
  c->regs[0xE5] = 333 & 0x0F;       /* H5[3:0] (= 0) in E5[7:4] */
  c->regs[0xE6] = 0;                /* dig_H5 = E6<<4 | E5[7:4] */
  c->regs[0xE7] = 30;               /* dig_H6 */
  c->regs[0xF3] = 0x00;             /* status: never measuring */
  {
    /* adc_P (20 bit, <<4), adc_T (20 bit, <<4), adc_H (16 bit) */
    uint32_t p = 415148u << 4, t = 519888u << 4, h = 25000u;
    c->regs[0xF7] = (uint8_t)(p >> 16);
    c->regs[0xF8] = (uint8_t)(p >> 8);
    c->regs[0xF9] = (uint8_t)p;
    c->regs[0xFA] = (uint8_t)(t >> 16);
    c->regs[0xFB] = (uint8_t)(t >> 8);
    c->regs[0xFC] = (uint8_t)t;
    c->regs[0xFD] = (uint8_t)(h >> 8);
    c->regs[0xFE] = (uint8_t)h;
  }
}

static void write_reg(chip_state_t *c, uint8_t a, uint8_t v) {
  switch (a) {
  case 0xF2: case 0xF4: case 0xF5:
    c->regs[a] = v;
    return;
  default: /* 0xE0 reset (state kept), read-only and reserved: ignored */
    return;
  }
}

/* Trace of every bus event, on when the diagram sets attrs.debug = "1".
   Goes to wokwi-cli's own output, not the serial capture. */
static uint32_t debug;

/* One SPI byte finished: c->buf[0] holds what the master sent. Decide the
 * byte the master will receive while it sends the next one, and re-arm the
 * transfer if CS is still low. */
static void on_spi_done(void *user_data, uint8_t *buffer, uint32_t count) {
  chip_state_t *c = user_data;
  uint8_t mosi, miso = 0xFF;
  if (count == 0)           /* spi_stop before a full byte: CS went high */
    return;
  mosi = buffer[0];
  if (debug)
    printf("spi byte 0x%02x\n", mosi);
  if (c->first_byte) {
    c->first_byte = 0;
    c->is_read = (mosi & 0x80) != 0;
    c->ptr = (uint8_t)(0x80 | (mosi & 0x7F));
    c->expect_data = 1;                 /* write: data follows its address */
    if (c->is_read)
      miso = c->regs[c->ptr++];
  } else if (c->is_read) {
    miso = c->regs[c->ptr++];
  } else {
    if (c->expect_data) {
      write_reg(c, c->ptr, mosi);
      c->expect_data = 0;
    } else {                            /* next pair: new address, bit 7 clear */
      c->ptr = (uint8_t)(0x80 | (mosi & 0x7F));
      c->expect_data = 1;
    }
  }
  if (pin_read(c->cs) == LOW) {
    buffer[0] = miso;
    spi_start(c->spi, buffer, 1);
  }
}

static void on_cs_change(void *user_data, pin_t pin, uint32_t value) {
  chip_state_t *c = user_data;
  (void)pin;
  if (debug)
    printf("cs %s\n", value == LOW ? "low" : "high");
  if (value == LOW) {
    c->first_byte = 1;
    c->expect_data = 0;
    c->buf[0] = 0xFF;                   /* MISO during the command byte */
    spi_start(c->spi, c->buf, 1);
  } else {
    spi_stop(c->spi);
  }
}

void chip_init(void) {
  chip_state_t *c = malloc(sizeof(chip_state_t));
  uint32_t id_attr = attr_init("chipId", BME280_GOOD_CHIP_ID);
  uint8_t chip_id = (uint8_t)attr_read(id_attr);
  debug = attr_read(attr_init("debug", 0));
  regs_init(c, chip_id);

  c->cs = pin_init("CS", INPUT_PULLUP);
  static spi_config_t spi;
  spi = (spi_config_t){
      .sck = pin_init("SCK", INPUT),
      .mosi = pin_init("MOSI", INPUT),
      .miso = pin_init("MISO", INPUT),
      .mode = 0,
      .done = on_spi_done,
      .user_data = c,
  };
  c->spi = spi_init(&spi);

  pin_watch_config_t watch = {
      .edge = BOTH,
      .pin_change = on_cs_change,
      .user_data = c,
  };
  pin_watch(c->cs, &watch);
  printf("BME280 SPI model ready, chip id 0x%02x\n", chip_id);
}
