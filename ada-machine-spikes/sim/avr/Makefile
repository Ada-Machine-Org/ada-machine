# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# simavr harnesses for spike2_avr's test-mode ELFs (TODO.md #15 Step 3) and
# for spike 5's receiver firmware.
#
#   make            build avr_harness, rx_harness and boot_harness
#   make run-diag   the same cases with two model behaviours relaxed (see below)
#   make run        run the five cases (SPI/I2C x good/wrong-chip-id sensor,
#                   and I2C without a sensor) against the test-mode ELFs and
#                   print a pass/fail summary
#   make run-boot   run the RX-F801's boot loader with the receiver firmware
#                   behind it (boot_harness.c)
#   make run-rx     run the receiver firmware against a simulated CC2500 and
#                   transmitter (rx_harness.c): the build that detects the
#                   protocol, with every transmitter there is; the ones for D8,
#                   D16 and LR12 alone with theirs. Several runs at a time
#   make clean      remove the harness binaries and captured logs
#
# Variables:
#   ELF_DIR         directory holding {spi,i2c}/test/spike2_avr (default: the
#                   crate's own bin/, i.e. what `make cross-test` builds; CI
#                   points it at the downloaded artifact)
#   RX_ELF          the receiver firmware (default: what `make cross` builds);
#                   those for one protocol, RX_D8_ELF, RX_D16_ELF and
#                   RX_LR12_ELF, are in d8/, d16/ and lr12/ beside it, and the
#                   one that hangs on purpose in hang_test/
#   BOOT_HEX        the image with the boot loader, and UPDATE_HEX the one that
#                   it is given: `make sim-boot` one directory up makes both
#   RX_JOBS         how many runs of run-rx go on at the same time (default:
#                   half as many as there are processors)
#   OUT_DIR         where captured USART0 bytes and decoded logs go (logs/)
#   SIMAVR_PREFIX   install prefix of simavr (include/simavr, lib/libsimavr.a,
#                   linked statically); if unset, pkg-config is used. Set by
#                   `nix-shell` here (nixpkgs' simavr.pc has an empty prefix)
#                   and by CI's source build.
#
# Needs simavr 1.7: nixpkgs (shell.nix) locally, the v1.7 tag built from
# source in CI. Ubuntu (24.04 through 26.04) packages only 1.6, whose TWI
# model breaks the I2C cases.

CC      ?= cc
ELF_DIR ?= ../../spike2_avr/bin
RX_ELF  ?= ../../spike5_rx_f801/bin/spike5_rx_f801
RX_D8_ELF  ?= $(dir $(RX_ELF))d8/$(notdir $(RX_ELF))
RX_D16_ELF ?= $(dir $(RX_ELF))d16/$(notdir $(RX_ELF))
RX_LR12_ELF ?= $(dir $(RX_ELF))lr12/$(notdir $(RX_ELF))
RX_HANG_ELF ?= $(dir $(RX_ELF))hang_test/hang_test_not_for_use
BOOT_HEX ?= ../../rx_f801_boot/bin/firmware_and_boot_loader.hex
UPDATE_HEX ?= ../../rx_f801_boot/bin/other_firmware_update.hex
OUT_DIR ?= logs
DECODE  := ../../tools/decode_log.py
PYTHON  ?= python3

ifdef SIMAVR_PREFIX
SIM_CFLAGS := -I$(SIMAVR_PREFIX)/include/simavr
SIM_LIBS   := $(SIMAVR_PREFIX)/lib/libsimavr.a -lelf -lm -lpthread  # static: no runtime lib path needed
else
SIM_CFLAGS := $(shell pkg-config --cflags simavr)
SIM_LIBS   := $(shell pkg-config --libs simavr) -lelf -lm -lpthread
endif

CFLAGS ?= -O2
CFLAGS += -Wall -Wextra -std=gnu11 $(SIM_CFLAGS)

SHELL := /bin/bash

# Wrong chip id: 0x58 is what a real BMP280 answers.
BAD_ID := 0x58

all: avr_harness rx_harness boot_harness

avr_harness: avr_harness.c bme280_model.c bme280_model.h
	$(CC) $(CFLAGS) -o $@ avr_harness.c bme280_model.c $(SIM_LIBS)

rx_harness: rx_harness.c
	$(CC) $(CFLAGS) -o $@ rx_harness.c $(SIM_LIBS)

boot_harness: boot_harness.c
	$(CC) $(CFLAGS) -o $@ boot_harness.c $(SIM_LIBS)

# Cases: name bus chip-id expected-verdict expected-exit-status [harness flags]
WRONG := FAIL INIT-WRONG_CHIP_ID

# Shell function shared by `run` and `run-diag`.
define RUNCASE
runcase() { \
	name="$$1"; bus="$$2"; id="$$3"; want="$$4"; rc="$$5"; shift 5; \
	total=$$((total+1)); \
	echo "==> $$name (bus=$$bus chip-id=$$id, expect '$$want') $$*"; \
	./avr_harness --bus $$bus --chip-id $$id --out $(OUT_DIR)/$$name.bin "$$@" \
		$(ELF_DIR)/$$bus/test/spike2_avr \
		> $(OUT_DIR)/$$name.stdout 2> $(OUT_DIR)/$$name.stderr; \
	status=$$?; \
	got=$$(sed -n 's/^VERDICT: //p' $(OUT_DIR)/$$name.stdout); \
	cat $(OUT_DIR)/$$name.stderr; \
	$(PYTHON) $(DECODE) $(OUT_DIR)/$$name.bin > $(OUT_DIR)/$$name.txt || true; \
	cat $(OUT_DIR)/$$name.txt; \
	temps=$$(grep -c 'temperature=25.08 degC' $(OUT_DIR)/$$name.txt || true); \
	if [ "$$want" = "PASS" ] && [ "$$temps" != "3" ]; then \
		got="$$got, but $$temps/3 'temperature=25.08 degC' events"; \
	fi; \
	if [ "$$got" = "$$want" ] && [ "$$status" = "$$rc" ]; then \
		echo "==> $$name: OK (verdict '$$got', exit $$status)"; \
	else \
		echo "==> $$name: FAILED (verdict '$$got' exit $$status; want '$$want' exit $$rc)"; \
		failed="$$failed $$name"; \
	fi; \
	echo; \
}
endef

.PHONY: all run run-diag run-rx run-boot clean

# The real check: hardware-faithful SPIF/TWINT behaviour, no diagnostics.
run: avr_harness
	@mkdir -p $(OUT_DIR); failed=""; total=0; \
	$(RUNCASE); \
	runcase spi-good spi 0x60 "PASS" 0; \
	runcase spi-bad  spi $(BAD_ID) "$(WRONG)" 1; \
	runcase i2c-good i2c 0x60 "PASS" 0; \
	runcase i2c-bad  i2c $(BAD_ID) "$(WRONG)" 1; \
	runcase i2c-absent i2c 0x60 "FAIL INIT-BUS_FAULT" 1 --absent; \
	if [ -n "$$failed" ]; then echo "sim-avr failed:$$failed"; exit 1; fi; \
	echo "sim-avr: all $$total cases passed."

# DIAGNOSTIC (not a test of the target as written): the same four cases with
# the two hardware behaviours the HAL currently trips over switched off in the
# model (see TODO.md #15 findings): SPIF visible inside the SPI ISR, TWINT set
# after a STOP. Shows that the harness and BME280 model themselves are sound.
run-diag: avr_harness
	@mkdir -p $(OUT_DIR); failed=""; total=0; \
	$(RUNCASE); \
	runcase diag-spi-good spi 0x60 "PASS" 0 --diag-spif-in-isr; \
	runcase diag-spi-bad  spi $(BAD_ID) "$(WRONG)" 1 --diag-spif-in-isr; \
	runcase diag-i2c-good i2c 0x60 "PASS" 0 --diag-twint-after-stop; \
	runcase diag-i2c-bad  i2c $(BAD_ID) "$(WRONG)" 1 --diag-twint-after-stop; \
	if [ -n "$$failed" ]; then echo "sim-avr diagnostics failed:$$failed"; exit 1; fi; \
	echo "sim-avr diagnostics: all $$total cases passed."

# The receiver's runs, each with its name and what the harness is told. They
# do not depend on each other, so several go on at the same time: half as many
# as there are processors, or RX_JOBS. What a run prints is in $(OUT_DIR), one
# file each; here one line, or all of it if a check has failed. The other runs
# still go on to their end then.
RX_both-d8       = -p d8 $(RX_ELF)
RX_both-lbt1     = -p lbt1 $(RX_ELF)
RX_both-lbt2     = -p lbt2 $(RX_ELF)
RX_both-fcc1     = -p fcc1 $(RX_ELF)
RX_both-fcc2     = -p fcc2 $(RX_ELF)
RX_both-lbt1-16  = -p lbt1 --sixteen $(RX_ELF)
RX_both-fcc2-16  = -p fcc2 --sixteen $(RX_ELF)
RX_both-lr12     = -p lr12 $(RX_ELF)
RX_hang-test     = --hang-test $(RX_HANG_ELF)
RX_bound-by-d8   = --bind-with $(RX_D8_ELF) $(RX_ELF)
RX_bound-by-d16  = -p lbt1 --bind-with $(RX_D16_ELF) $(RX_ELF)
RX_d16-bound-by-both = -p lbt1 --bind-with $(RX_ELF) $(RX_D16_ELF)
RX_bound-by-lr12 = -p lr12 --bind-with $(RX_LR12_ELF) $(RX_ELF)
RX_lr12-bound-by-both = -p lr12 --bind-with $(RX_ELF) $(RX_LR12_ELF)
RX_d8            = $(RX_D8_ELF)
RX_d16-lbt1      = -p lbt1 $(RX_D16_ELF)
RX_d16-lbt2      = -p lbt2 $(RX_D16_ELF)
RX_d16-fcc1      = -p fcc1 $(RX_D16_ELF)
RX_d16-fcc2      = -p fcc2 $(RX_D16_ELF)
RX_lr12          = -p lr12 $(RX_LR12_ELF)
RX_RUNS := both-d8 both-lbt1 both-lbt2 both-fcc1 both-fcc2 both-lbt1-16 \
	both-fcc2-16 hang-test bound-by-d8 bound-by-d16 d16-bound-by-both d8 \
	d16-lbt1 d16-lbt2 d16-fcc1 d16-fcc2 both-lr12 bound-by-lr12 \
	lr12-bound-by-both lr12
RX_JOBS ?= $(shell n=`getconf _NPROCESSORS_ONLN`; expr $$n / 2 \| 1)

run-rx: rx_harness
	@mkdir -p $(OUT_DIR)
	@$(MAKE) --no-print-directory -k -j$(RX_JOBS) $(RX_RUNS:%=rx-%)
	@echo "sim-rx: all $(words $(RX_RUNS)) runs passed."

.PHONY: $(RX_RUNS:%=rx-%)
$(RX_RUNS:%=rx-%): rx-%: rx_harness
	@out=$(OUT_DIR)/rx-$*.txt; \
	if ./rx_harness $(RX_$*) > $$out 2>&1; then \
		echo "==> $*: OK, `grep -c '^PASS' $$out` checks"; \
	else \
		echo "==> $*: FAILED"; cat $$out; exit 1; \
	fi

run-boot: boot_harness
	./boot_harness $(BOOT_HEX) $(UPDATE_HEX)

clean:
	rm -rf avr_harness avr_harness.dSYM rx_harness rx_harness.dSYM \
	    boot_harness boot_harness.dSYM $(OUT_DIR)
