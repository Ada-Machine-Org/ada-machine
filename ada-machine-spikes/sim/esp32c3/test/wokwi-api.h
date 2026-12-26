/* SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception */
/* Host-side stub of the parts of Wokwi's wokwi-api.h that bme280-chip.c uses,
 * for test_bme280_chip.c. spi_init, pin_watch and attr_init record what the
 * chip registers; the test then drives the callbacks like Wokwi's SPI master
 * and a CS line. Same layouts as the real header (spi_config_t,
 * pin_watch_config_t). */
#ifndef STUB_WOKWI_API_H
#define STUB_WOKWI_API_H
#include <stdbool.h>
#include <stdint.h>

enum pin_value { LOW = 0, HIGH = 1 };
enum pin_mode { INPUT = 0, OUTPUT = 1, INPUT_PULLUP = 2 };
enum edge { RISING = 1, FALLING = 2, BOTH = 3 };

typedef int32_t pin_t;
#define NO_PIN ((pin_t)-1)

typedef struct {
  void *user_data;
  uint32_t edge;
  void (*pin_change)(void *user_data, pin_t pin, uint32_t value);
} pin_watch_config_t;

typedef struct {
  void *user_data;
  pin_t sck;
  pin_t mosi;
  pin_t miso;
  uint32_t mode;
  void (*done)(void *user_data, uint8_t *buffer, uint32_t count);
  uint32_t reserved[8];
} spi_config_t;
typedef uint32_t spi_dev_t;

pin_t pin_init(const char *name, uint32_t mode);
uint32_t pin_read(pin_t pin);
bool pin_watch(pin_t pin, const pin_watch_config_t *config);
uint32_t attr_init(const char *name, uint32_t default_value);
uint32_t attr_read(uint32_t attr_id);
spi_dev_t spi_init(const spi_config_t *config);
void spi_start(const spi_dev_t spi, uint8_t *buffer, uint32_t count);
void spi_stop(const spi_dev_t spi);
void chip_init(void);
#endif
