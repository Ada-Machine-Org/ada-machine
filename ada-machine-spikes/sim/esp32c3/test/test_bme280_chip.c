/* SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception */
/* Host unit test of bme280-chip.c (SPI): register logic and SPI framing, no
 * Wokwi needed. Includes the chip source directly (compiled from a copy in a
 * directory without the fetched wokwi-api.h, see the Makefile) against a stub
 * API, captures the spi_config_t and CS watch the chip registers, and plays
 * an SPI master + CS line the way Wokwi does: after spi_start the buffer
 * holds the byte the slave sends, the master overwrites it with the byte it
 * sent and calls done. Also checks the bytes against sim/avr's model constants
 * (calibration, raw sample, ids). That these raw values compensate to the
 * reference 25.08 degC / 1006.53 hPa / 20.78 %RH is the driver's business
 * (host_test); here only the raw bytes are compared.
 */
#include "bme280-chip.c"

static spi_config_t cfg;
static pin_watch_config_t watch;
static uint32_t attr_value = BME280_GOOD_CHIP_ID; /* what diagram.json says */
static int attr_name_ok;
static pin_t cs_pin = 100, sck_pin = 101, mosi_pin = 102, miso_pin = 103;
static int pins_ok;
static uint32_t cs_level = HIGH;

/* The armed transfer: set by spi_start, cleared by spi_stop / the master. */
static int armed;
static uint8_t *armed_buf;
static uint32_t armed_count, stops, starts;

pin_t pin_init(const char *name, uint32_t mode) {
  if (!strcmp(name, "CS") && mode == INPUT_PULLUP) { pins_ok |= 1; return cs_pin; }
  if (!strcmp(name, "SCK") && mode == INPUT) { pins_ok |= 2; return sck_pin; }
  if (!strcmp(name, "MOSI") && mode == INPUT) { pins_ok |= 4; return mosi_pin; }
  if (!strcmp(name, "MISO") && mode == INPUT) { pins_ok |= 8; return miso_pin; }
  return NO_PIN;
}
uint32_t pin_read(pin_t pin) { return pin == cs_pin ? cs_level : LOW; }
bool pin_watch(pin_t pin, const pin_watch_config_t *w) {
  if (pin != cs_pin) return false;
  watch = *w;
  return true;
}
uint32_t attr_init(const char *name, uint32_t def) {
  if (!strcmp(name, "chipId")) {
    attr_name_ok = def == BME280_GOOD_CHIP_ID;
    return 1;
  }
  return 2; /* "debug": reads as 0, tracing off */
}
uint32_t attr_read(uint32_t id) { return id == 1 ? attr_value : 0; }
spi_dev_t spi_init(const spi_config_t *c) { cfg = *c; return 7; }
void spi_start(const spi_dev_t spi, uint8_t *buffer, uint32_t count) {
  (void)spi;
  armed = 1; armed_buf = buffer; armed_count = count; starts++;
}
void spi_stop(const spi_dev_t spi) { (void)spi; armed = 0; stops++; }

static int failures, checks;
#define CHECK(cond, ...)                                                       \
  do {                                                                         \
    checks++;                                                                  \
    if (!(cond)) {                                                             \
      failures++;                                                              \
      printf("FAIL  %s:%d: ", __FILE__, __LINE__);                             \
      printf(__VA_ARGS__);                                                     \
      printf("\n");                                                            \
    }                                                                          \
  } while (0)

/* Master side. */
static void cs(uint32_t level) {
  cs_level = level;
  watch.pin_change(watch.user_data, cs_pin, level);
}
/* Exchange one byte: returns what the slave drove on MISO. */
static uint8_t xfer(uint8_t mosi) {
  uint8_t miso;
  CHECK(armed && armed_count == 1, "no transfer armed for byte 0x%02x", mosi);
  if (!armed) return 0;
  miso = armed_buf[0];
  armed_buf[0] = mosi;
  armed = 0;
  cfg.done(cfg.user_data, armed_buf, 1);
  return miso;
}
static void read_burst(uint8_t reg, uint8_t *out, int n) {
  cs(LOW);
  (void)xfer(0x80 | (reg & 0x7F));
  for (int i = 0; i < n; i++)
    out[i] = xfer(0x00);
  cs(HIGH);
}
static void write_reg_spi(uint8_t reg, uint8_t v) {
  cs(LOW);
  (void)xfer(reg & 0x7F);
  (void)xfer(v);
  cs(HIGH);
}
static uint8_t rd1(uint8_t r) { uint8_t v; read_burst(r, &v, 1); return v; }

static int16_t s16(const uint8_t *p) { return (int16_t)(p[0] | (p[1] << 8)); }
static uint16_t u16(const uint8_t *p) { return (uint16_t)(p[0] | (p[1] << 8)); }

static void test_with_id(uint32_t id) {
  attr_value = id;
  pins_ok = 0;
  chip_init();
  CHECK(attr_name_ok, "attr_init(\"chipId\", 0x60) not called as expected");
  CHECK(pins_ok == 15, "CS/SCK/MOSI/MISO pins not all initialised (%d)", pins_ok);
  CHECK(cfg.sck == sck_pin && cfg.mosi == mosi_pin && cfg.miso == miso_pin,
        "spi pins");
  CHECK(cfg.mode == 0, "spi mode %u", (unsigned)cfg.mode);
  CHECK(cfg.done != NULL && watch.pin_change != NULL, "callbacks");
  CHECK(watch.edge == BOTH, "CS watched on %u", (unsigned)watch.edge);
  CHECK(rd1(0xD0) == (uint8_t)id, "chip id 0x%02x, want 0x%02x", rd1(0xD0),
        (unsigned)id);
}

int main(void) {
  uint8_t b[32];

  /* Good chip. */
  test_with_id(0x60);

  /* The command byte clocks out 0xFF, CS rising stops the transfer. */
  cs(LOW);
  CHECK(armed && armed_count == 1 && armed_buf[0] == 0xFF,
        "MISO of the command byte");
  {
    uint32_t before = stops;
    cs(HIGH);
    CHECK(stops == before + 1 && !armed, "CS high must spi_stop");
    /* a done(count = 0) after the stop (partial byte) must not re-arm */
    cfg.done(cfg.user_data, armed_buf, 0);
    CHECK(!armed, "count 0 re-armed the transfer");
  }

  /* Calibration block 0x88..0xA1: dig_T1..T3, dig_P1..P9, (0xA0 unused), H1 */
  read_burst(0x88, b, 26);
  CHECK(u16(&b[0]) == 27504, "dig_T1 %u", u16(&b[0]));
  CHECK(s16(&b[2]) == 26435, "dig_T2 %d", s16(&b[2]));
  CHECK(s16(&b[4]) == -1000, "dig_T3 %d", s16(&b[4]));
  CHECK(u16(&b[6]) == 36477, "dig_P1 %u", u16(&b[6]));
  CHECK(s16(&b[8]) == -10685, "dig_P2 %d", s16(&b[8]));
  CHECK(s16(&b[10]) == 3024, "dig_P3 %d", s16(&b[10]));
  CHECK(s16(&b[12]) == 2855, "dig_P4 %d", s16(&b[12]));
  CHECK(s16(&b[14]) == 140, "dig_P5 %d", s16(&b[14]));
  CHECK(s16(&b[16]) == -7, "dig_P6 %d", s16(&b[16]));
  CHECK(s16(&b[18]) == 15500, "dig_P7 %d", s16(&b[18]));
  CHECK(s16(&b[20]) == -14600, "dig_P8 %d", s16(&b[20]));
  CHECK(s16(&b[22]) == 6000, "dig_P9 %d", s16(&b[22]));
  CHECK(b[24] == 0 && b[25] == 75, "0xA0 %u, dig_H1 %u", b[24], b[25]);

  /* Humidity calibration 0xE1..0xE7 */
  read_burst(0xE1, b, 7);
  CHECK(s16(&b[0]) == 362, "dig_H2 %d", s16(&b[0]));
  CHECK(b[2] == 0, "dig_H3 %u", b[2]);
  CHECK((int)((b[3] << 4) | (b[4] & 0x0F)) == 333, "dig_H4");
  CHECK((int)((b[5] << 4) | (b[4] >> 4)) == 0, "dig_H5");
  CHECK(b[6] == 30, "dig_H6 %u", b[6]);

  /* Data block 0xF7..0xFE in one burst: adc_P, adc_T (20 bit, <<4), adc_H */
  read_burst(0xF7, b, 8);
  CHECK((((uint32_t)b[0] << 12) | (b[1] << 4) | (b[2] >> 4)) == 415148,
        "adc_P");
  CHECK((((uint32_t)b[3] << 12) | (b[4] << 4) | (b[5] >> 4)) == 519888,
        "adc_T");
  CHECK((unsigned)((b[6] << 8) | b[7]) == 25000, "adc_H");

  /* Status never busy, also directly after a forced-mode write. */
  CHECK(rd1(0xF3) == 0x00, "status before");
  write_reg_spi(0xF2, 0x01);
  write_reg_spi(0xF5, 0xA0);
  write_reg_spi(0xF4, 0x25);
  CHECK(rd1(0xF2) == 0x01 && rd1(0xF5) == 0xA0 && rd1(0xF4) == 0x25,
        "ctrl writes not stored");
  CHECK(rd1(0xF3) == 0x00, "status after forced write");

  /* Reset (0xE0) is accepted; state is kept. */
  write_reg_spi(0xE0, 0xB6);
  CHECK(rd1(0xD0) == 0x60 && rd1(0xF4) == 0x25, "state after reset");
  /* Read-only registers and reserved space ignore writes. */
  write_reg_spi(0xD0, 0x12);
  write_reg_spi(0xF7, 0x12);
  write_reg_spi(0x88, 0x12);
  CHECK(rd1(0xD0) == 0x60 && rd1(0xF7) == 0x65 && rd1(0x88) == (27504 & 0xFF),
        "read-only register changed");

  /* Write pairs in one transaction: addr, data, addr, data. */
  cs(LOW);
  (void)xfer(0x72);  /* 0xF2 & 0x7F */
  (void)xfer(0x03);
  (void)xfer(0x75);  /* 0xF5 & 0x7F */
  (void)xfer(0x10);
  cs(HIGH);
  CHECK(rd1(0xF2) == 0x03 && rd1(0xF5) == 0x10, "write pairs");

  /* Auto-increment wraps at 0xFF. */
  read_burst(0xFE, b, 3);
  CHECK(b[0] == (25000 & 0xFF) && b[1] == 0x00 && b[2] == 0x00,
        "wrap: %02x %02x %02x", b[0], b[1], b[2]);

  /* A second transaction starts clean: the command byte phase again. */
  cs(LOW);
  CHECK(armed_buf[0] == 0xFF, "second transaction, MISO of the command byte");
  (void)xfer(0xD0);                       /* read chip id */
  CHECK(xfer(0x00) == 0x60, "chip id in a second transaction");
  cs(HIGH);

  /* Wrong-chip-id variant: attribute 88 = 0x58 (a BMP280). */
  test_with_id(0x58);
  read_burst(0x88, b, 2);
  CHECK(u16(&b[0]) == 27504, "calibration with wrong id still served");

  printf("%s: %d checks, %d failed\n", failures ? "FAIL" : "PASS", checks,
         failures);
  return failures != 0;
}
