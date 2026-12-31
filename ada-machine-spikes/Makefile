# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Makefile for ada-machine-spikes: (re-)builds every crate.
#
# Each crate directory carries its own alire.toml with [[pins]] to its
# sibling dependencies by relative path; `alr build` resolves those and
# selects/builds the toolchain automatically, so no manual PATH/gprbuild
# setup is needed here.
#
# Crates that target real hardware (rp2040_pac, rp2040_hal,
# atmega328p_pac, atmega328p_hal, esp32c3_pac, esp32c3_hal, stm32g474_pac,
# stm32g474_hal, esp8266_pac, esp8266_hal, spike1_pico, spike3_esp,
# spike4_g474, spike6_az_envy, spike7_avr_isp) have no cross
# toolchain in most environments -- see each crate's own alire.toml for
# that note. Building them here compiles/checks their sources against
# the *native host* GNAT as a stand-in (real target code generation is
# out of scope); host_test and tasking_test are the crates meant to actually
# run, which `make test` does (tasking_test under the Ravenscar profile,
# with real tasks). Each MCU's HAL also has a tests/conformance.gpr, which
# instantiates Machine's signatures against its real register bindings. It is
# not compiled here, but `make gnatprove` checks and proves it.
#
# Two compilers. Everything that runs on a target is built with GNAT-LLVM, by
# tools/gnat_llvm.py: `make cross`, `make cross-test`, and the crates by name.
# The .gpr files describe the program for it as they do for gprbuild. The
# compiler is a WebAssembly build run in Node (22 or later), the same on every
# host; the first build downloads it (14 MB, pinned by checksum) into
# ~/.cache/ada-machine. The GCC-based GNAT stays for
#   - what runs on this computer: `make all`, `make test`,
#   - GNATprove, which is built on GCC's front end,
#   - spike3_esp_board, which links in ESP-IDF's own build,
#   - assembler, libgcc and C library of the targets (gnat_avr_elf, ...).
# `make cross-gcc` builds the same targets with GCC, to compare. spike5_rx_f801
# is not among them: GCC's code for its software SPI takes twice as long, and
# the telemetry reply leaves 0.9 ms late (seen in simavr).
#
# spike2_avr, spike5_rx_f801, rx_f801_boot (the RX-F801's boot loader) and
# rx_f801_radio_test (a test of its radio chip, see its README) have no host
# stand-in (AVR inline assembler), so `make all` leaves them out; avrada_rts is
# their runtime, compiled along with them.
#
# ESP8266: `make cross-esp8266` builds both images of spike6_az_envy, the
# normal and the test-mode one (spike6_az_envy_board/bin/ and bin/test/, as ELF
# and as .bin for the flash), and that of spike7_avr_isp
# (spike7_avr_isp_board/bin/). `cross-esp8266-spike6` and `-spike7` build one
# of the two. Not part of `cross`: the GNAT-LLVM above has no Xtensa back end,
# so this takes the native one, gnat_llvm 16.1.8-dev, through Alire. The
# runtime comes from the branch rts of this repository, into
# esp8266_support/crates/. See spike6_az_envy/README.md.
#
# spike2_avr also has a BME280_BUS Alire config switch (alire.toml),
# defaulting to SPI; `make spike2_avr-i2c` builds the I2C variant
# (ATmega328P's TWI, TODO.md P0 #1) via `-X BME280_BUS=I2C` -- a plain GPR
# external in spike2_avr.gpr, not Alire's own config-value mechanism
# (which only offers a depending crate's [configuration.values], with no
# command-line override), so both variants stay reachable from one crate
# built directly, as here.
#
# spike5_rx_f801 has one too, Protocol (Auto, D8, D16 or LR12), and the GPR
# external RX_PROTOCOL overrides it: `make spike5_rx_f801-auto`, `-d8`, `-d16`
# and `-lr12` build one variant whatever is set in alire.toml. `make spike5_rx_f801-hang_test` builds
# an image that is not for use: it hangs on purpose, to show that the watchdog
# works. It lands in bin/hang_test/ as hang_test_not_for_use.
#
# The RX-F801's boot loader, rx_f801_boot, and the images with it (hex files,
# all in rx_f801_boot/bin/, made by tools/avr_image.py):
#   make rx_f801-combined  spike 5 (Auto) and the loader, for a programmer
#   make rx_f801-loader    the loader alone, for a programmer
#   make rx_f801-update    spike 5 (Auto) alone, for the loader
# The linker stops if the loader needs more than 2 KB, or spike 5 more than 30 KB
# less 128 bytes.
#
# `make gnatprove` runs `alr gnatprove` (SPARK flow analysis + proof) the
# same way, per crate. Generic-only crates (machine, machine_async,
# machine_blocking, machine_regmap, machine_tasking, time_rng_target) get
# flow/proof skipped for their own generic units -- GNATprove only
# analyzes a generic through an instantiation, and none of these
# instantiate anything themselves; spike3_esp, spike4_g474, host_test and
# tasking_test (Machine.Tasking.Bus_Claim) are where the deepest, real instantiated analysis happens (spike4_g474
# and host_test both instantiate Time_RNG_Target for real -- one over
# STM32G474's actual volatile registers, the other over host_test's
# scripted mocks -- and both must pass clean, unlike the "medium checks
# accepted" carve-out below). gnatprove's exit code (unlike a plain read
# of its output) only goes nonzero on genuine errors -- a crate that
# merely has unproved "medium" checks left (an accepted, documented
# residual for bme280's Bosch arithmetic and a few others, see prior
# session notes) still counts as OK here, same as `alr build`.
#
# avrada_rts/ada_target_properties (the AVR target description GNATprove
# reads) is written by a real build of avrada_rts only: avrada_rts.gpr
# skips its "-gnatet=" switch when GPR_TOOL is "gnatprove". Regenerating it
# inside GNATprove's own parallel (-j0) compile pass let other processes
# read a half-written file ("missing entry for Bits_BE"), which failed CI
# intermittently. The gnatprove targets that load avrada_rts therefore
# build it first when the file is missing.
#
# `make cross` builds the real cross-compiled targets, separately from `all`
# (Alire downloads the GNU toolchains and runtimes on first use):
#   spike4_g474_board  STM32G474, light_stm32g4xx -> ELF
#   spike1_pico_board  RP2040, light_rp2040 -> ELF (with boot2)
#   spike2_avr (SPI and I2C)  ATmega328P, avrada_rts -> ELF
#   spike5_rx_f801 (Auto, D8, D16, LR12)  ATmega328P, avrada_rts -> ELF
#   rx_f801_boot       ATmega328P, avrada_rts -> ELF, and the hex files above
#   rx_f801_radio_test ATmega328P, avrada_rts -> ELF
#   esp32c3_hal_check  esp32c3_pac/_hal compiled (NOT linked) for RISC-V.
#                      spike3_esp is not part of `cross`: it links on ESP-IDF,
#                      see `make cross-esp32c3` below
# The board crates reuse the host spike's sources (Source_Dirs) and only add
# the runtime wiring; the host crates stay the native stand-ins built by `all`.
#
# Test mode (TODO.md #15 Step 2): the BME280 spikes can be built so that they
# run a few measurement cycles, write `ADA-MACHINE-TEST: PASS` / `FAIL <code>`
# to the UART and halt, for simulator harnesses. The switch is the GPR external
# ADA_MACHINE_TEST_MODE (off|on, default off), declared once in
# test_support/test_mode.gpr -- not an Alire config variable, because the board
# crates compile the host crates' sources under other crate names (see that
# file). `make cross-test` builds spike1_pico_board and spike2_avr (both
# buses) in test mode; the ELFs land in bin/test/ (bin/{spi,i2c}/test/ for
# spike2_avr) next to the normal ones, with separate obj/ dirs. spike4_g474
# has no test mode (no UART in stm32g474_hal, no sensor). `make test` also
# runs the self-tests of tools/decode_log.py, avr_isp.py, avr_image.py and
# radio_report.py.
#
# ESP32-C3 (TODO.md #15 Step 1): spike3_esp_board is an ESP-IDF project whose Ada
# part (an Alire crate on espidf_gnat_runtime, Jorvik on FreeRTOS) is linked into
# the IDF image, so it needs an ESP-IDF 6.x environment (`. export.sh`, idf.py
# on PATH; the build was verified with v6.1) and gnat_riscv64_elf 16.x, which
# Alire fetches. `make cross-esp32c3` builds the normal image,
# `make cross-test-esp32c3` the test-mode one (ADA_MACHINE_TEST_MODE=on); both
# also produce the merged flash image (build/merged-binary.bin,
# build/test/merged-binary.bin) the Wokwi simulation loads. Not part of `cross`
# because of the IDF requirement; the CI cross-esp32c3 job runs it in
# Espressif's container. See spike3_esp_board/README.md.
#
# Simulators (TODO.md #15 Step 3): `make sim-avr` runs spike2_avr's test-mode
# ELFs (SPI and I2C, built by cross-test-avr) in simavr against a simulated
# BME280 -- good and wrong-chip-id sensor, and no sensor on I2C, five cases -- via sim/avr/. It
# needs simavr 1.7 (+ headers, libelf): `nix-shell` in sim/avr/, or a source
# build as in CI (Ubuntu's 1.6 package breaks the I2C cases). `make sim-avr-diag` is the same with two model
# behaviours relaxed (diagnostic, see sim/avr/Makefile).
#
# `make sim-rp2040` runs spike1_pico's test-mode ELF in Wokwi (the hosted RP2040
# simulator) against a custom BME280 chip (WASM, sim/rp2040/), good and
# wrong-chip-id sensor, two cases. It needs `wokwi-cli` on PATH (or WOKWI_CLI=)
# and a Wokwi CI token in the WOKWI_CLI_TOKEN environment variable (never put
# it in a file); without the token it fails at once with a message. The chip
# compiles and unit-tests without the token: `make -C sim/rp2040 chip test-chip`.
# `make sim-esp32c3` is the same for spike3_esp (ESP32-C3, BME280 over SPI with
# GDMA) via sim/esp32c3/, needing the same token and wokwi-cli, plus the IDF
# environment of cross-test-esp32c3.
#
# `make sim-rx` runs spike 5's receiver firmware in simavr against a simulated
# radio chip and transmitter (sim/avr/rx_harness.c), built for D8, D16 and LR12.
# It needs what sim-avr needs. `make sim-boot` runs the boot loader with that
# firmware (sim/avr/boot_harness.c): starts, uploads, broken uploads, noise.
#
# Usage:
#   make             build every crate, report a pass/fail summary
#   make cross       cross-build every board crate, spike2_avr, spike5_rx_f801
#   make cross-gcc   the same with GCC instead of GNAT-LLVM, without spike 5
#   make cross-test  cross-build the test-mode variants (see above)
#   make sim-avr     run spike2_avr's test-mode ELFs in simavr (5 cases)
#   make sim-rx      run spike5_rx_f801's firmware in simavr
#   make sim-boot    run the RX-F801's boot loader in simavr
#   make sim-rp2040  run spike1_pico's test-mode ELF in Wokwi (2 cases, token)
#   make cross-esp32c3       build spike3_esp's ESP-IDF image (needs IDF 6.x)
#   make cross-test-esp32c3  the test-mode image
#   make cross-esp8266       build the images of spikes 6 and 7 for the ESP8266
#   make sim-esp32c3 run spike3_esp's test-mode image in Wokwi (2 cases, token)
#   make <crate>     build just that one crate, e.g. `make bme280`
#   make gnatprove   run GNATprove on every crate, report a summary
#   make test        build and run host_test and tasking_test
#   make clean       remove every crate's build artifacts
#   make list        list the crates this Makefile knows about
#
# Optional variables:
#   ALR              command to invoke Alire (default: alr). Pass ALR="alr -n"
#                    for non-interactive operation (e.g. in CI).
#   RTS              for cross-esp8266: commit or branch of this repository
#                    that has the runtime (default: see fetch-runtime.sh there)

SHELL := /bin/bash
ALR ?= alr
PYTHON ?= python3

# Builds the crate in the given directory: $(GNAT_LLVM) spike2_avr -X NAME=VALUE
GNAT_LLVM = ALR="$(ALR)" $(PYTHON) tools/gnat_llvm.py build

# Built for this computer by `make all`.
HOST_CRATES := \
	machine \
	machine_async \
	machine_blocking \
	machine_regmap \
	machine_tasking \
	bme280 \
	cc2500 \
	frsky \
	sht3x \
	mq2 \
	avr_isp \
	time_rng_target \
	rp2040_pac \
	rp2040_hal \
	atmega328p_pac \
	atmega328p_hal \
	esp32c3_pac \
	esp32c3_hal \
	stm32g474_pac \
	stm32g474_hal \
	esp8266_pac \
	esp8266_hal \
	host_test \
	tasking_test \
	spike1_pico \
	spike3_esp \
	spike4_g474 \
	spike6_az_envy \
	spike7_avr_isp

# AVR only.
AVR_CRATES := \
	spike2_avr \
	spike5_rx_f801 \
	rx_f801_boot \
	rx_f801_radio_test

CRATES := $(HOST_CRATES) avrada_rts $(AVR_CRATES)

# Board crates / checks built by `make cross` (not part of `all`).
BOARD_CRATES := \
	spike4_g474_board \
	spike1_pico_board \
	esp32c3_hal_check

# HALs with a tests/conformance.gpr.
CONFORMANCE_CRATES := rp2040_hal atmega328p_hal esp32c3_hal stm32g474_hal \
	esp8266_hal

# No -f: GNATprove reuses its why3 proof session under each crate's obj/ dir,
# re-proving only changed units. Establishing that cache cold is expensive
# (notably on Apple silicon), so we keep it incremental and never `make clean`
# between proof runs. Pass -f manually if you ever need a from-scratch re-proof.
GNATPROVE_FLAGS := -j0 --level=1 --output=oneline --output-header

# `alr gnatprove` does not write the config/ files the projects import; only a
# build does. This is one without the compiling, so that a proof needs no
# earlier build (`make all` leaves out the AVR crates).
WRITE_CONFIG = $(ALR) build --stop-after=generation

.PHONY: $(CONFORMANCE_CRATES:%=gnatprove-%-conformance) all cross cross-gcc cross-test cross-test-avr cross-test-rp2040 sim-avr sim-avr-diag sim-rx sim-boot sim-rp2040 check-wokwi-token \
        cross-esp32c3 cross-test-esp32c3 esp32c3-prepare sim-esp32c3 cross-esp8266 esp8266-prepare cross-esp8266-spike6 cross-esp8266-spike7 test-decoder test-avr-isp test-avr-image test-radio-report list test clean gnatprove spike2_avr-i2c gnatprove-spike2_avr-i2c \
        spike5_rx_f801-auto spike5_rx_f801-d8 spike5_rx_f801-d16 spike5_rx_f801-lr12 \
        rx_f801-combined rx_f801-loader rx_f801-update rx_f801-other_update \
        spike5_rx_f801-hang_test gnatprove-spike5_rx_f801-d8 gnatprove-spike5_rx_f801-d16 gnatprove-spike5_rx_f801-lr12 \
        $(BOARD_CRATES) \
        $(CRATES) $(addprefix clean-,$(CRATES)) $(addprefix gnatprove-,$(CRATES))

all:
	@set -e; \
	failed=""; \
	for c in $(HOST_CRATES); do \
		echo "==> $$c"; \
		if ( cd "$$c" && $(ALR) build ); then \
			echo "==> $$c: OK"; \
		else \
			echo "==> $$c: FAILED"; \
			failed="$$failed $$c"; \
		fi; \
		echo; \
	done; \
	if [ -n "$$failed" ]; then \
		echo "Failed:$$failed"; \
		exit 1; \
	fi; \
	echo "All $(words $(HOST_CRATES)) host crates built."

cross:
	@set -e; \
	failed=""; \
	for c in $(BOARD_CRATES) $(AVR_CRATES) spike2_avr-i2c spike5_rx_f801-d8 spike5_rx_f801-d16 spike5_rx_f801-lr12 \
	    spike5_rx_f801-hang_test rx_f801-combined rx_f801-loader rx_f801-update \
	    rx_f801-other_update; do \
		echo "==> $$c"; \
		if $(MAKE) --no-print-directory ALR="$(ALR)" $$c; then \
			echo "==> $$c: OK"; \
		else \
			echo "==> $$c: FAILED"; \
			failed="$$failed $$c"; \
		fi; \
		echo; \
	done; \
	if [ -n "$$failed" ]; then \
		echo "Failed:$$failed"; \
		exit 1; \
	fi; \
	echo "All cross targets built ($(words $(BOARD_CRATES)) board/check crates, $(AVR_CRATES), spike2_avr's I2C and spike5_rx_f801's D8, D16 and LR12 variants, its hang test, the RX-F801's images with the boot loader)."

cross-gcc:
	@set -e; for c in $(BOARD_CRATES) spike2_avr; do \
		echo "==> $$c (GCC)"; ( cd $$c && $(ALR) build ); \
	done
	cd spike2_avr && $(ALR) build -- -XBME280_BUS=I2C

# Test-mode cross builds: only the BME280 spikes that have a real target
# build (spike3_esp is not linked yet, spike4_g474 has no test mode).
TEST_MODE_X := -X ADA_MACHINE_TEST_MODE=on

cross-test: cross-test-avr cross-test-rp2040
	@echo "Test-mode ELFs built: spike1_pico_board/bin/test, spike2_avr/bin/{spi,i2c}/test"

cross-test-rp2040:
	$(GNAT_LLVM) spike1_pico_board $(TEST_MODE_X)

cross-test-avr:
	$(GNAT_LLVM) spike2_avr $(TEST_MODE_X)
	$(GNAT_LLVM) spike2_avr -X BME280_BUS=I2C $(TEST_MODE_X)

# simavr runs of the spike2_avr test-mode ELFs (needs simavr, see header).
sim-avr: cross-test-avr
	$(MAKE) -C sim/avr run

sim-avr-diag: cross-test-avr
	$(MAKE) -C sim/avr run-diag

# Spike 5's firmware against a simulated radio and transmitter.
sim-rx: spike5_rx_f801-auto spike5_rx_f801-d8 spike5_rx_f801-d16 spike5_rx_f801-lr12 spike5_rx_f801-hang_test
	$(MAKE) -C sim/avr run-rx

# Its boot loader.
sim-boot: rx_f801-combined rx_f801-other_update
	$(MAKE) -C sim/avr run-boot

# Wokwi runs of the spike1_pico test-mode ELF (needs wokwi-cli and the token,
# see header). The token check comes first so a missing token fails before the
# build; sim/rp2040/Makefile checks it again for direct use.
check-wokwi-token:
	@if [ -z "$$WOKWI_CLI_TOKEN" ]; then \
		echo "WOKWI_CLI_TOKEN is not set (create one at https://wokwi.com/dashboard/ci and export it)"; \
		exit 1; \
	fi

sim-rp2040: check-wokwi-token cross-test-rp2040
	$(MAKE) -C sim/rp2040 run

# ESP32-C3 / ESP-IDF build of spike3_esp (see the header). IDF_PY is the idf.py
# command; the IDF environment must be active. fetch-crates.sh fetches the
# pinned runtime sources, a0b-runtime (the runtime generator) is built once.
IDF_PY ?= idf.py

esp32c3-prepare:
	@command -v $(IDF_PY) >/dev/null || { echo "esp32c3: $(IDF_PY) not found: activate ESP-IDF 6.x first (. \$$IDF_PATH/export.sh)"; exit 1; }
	cd spike3_esp_board && ./fetch-crates.sh
	$(ALR) -C spike3_esp_board/crates/a0b-tools build

cross-esp32c3: esp32c3-prepare
	cd spike3_esp_board && ALR="$(ALR)" $(IDF_PY) -DIDF_TARGET=esp32c3 build merge-bin

cross-test-esp32c3: esp32c3-prepare
	cd spike3_esp_board && ALR="$(ALR)" $(IDF_PY) -B build/test -DIDF_TARGET=esp32c3 -DADA_MACHINE_TEST_MODE=on build merge-bin

sim-esp32c3: check-wokwi-token cross-test-esp32c3
	$(MAKE) -C sim/esp32c3 run

# ESP8266 images of spikes 6 and 7 (see the header).
ESP8266_BUILD = $(ALR) build
ESP8266_IMAGE = $(PYTHON) ../esp8266_support/crates/runtimes/tools/esp_image.py --chip esp8266

cross-esp8266: cross-esp8266-spike6 cross-esp8266-spike7

esp8266-prepare:
	ALR="$(ALR)" esp8266_support/fetch-runtime.sh $(RTS)

cross-esp8266-spike6: esp8266-prepare
	cd spike6_az_envy_board && $(ESP8266_BUILD) -- -XADA_MACHINE_TEST_MODE=off \
		&& $(ESP8266_IMAGE) bin/spike6_az_envy.elf bin/spike6_az_envy.bin
	cd spike6_az_envy_board && $(ESP8266_BUILD) -- -XADA_MACHINE_TEST_MODE=on \
		&& $(ESP8266_IMAGE) bin/test/spike6_az_envy.elf bin/test/spike6_az_envy.bin

cross-esp8266-spike7: esp8266-prepare
	cd spike7_avr_isp_board && $(ESP8266_BUILD) \
		&& $(ESP8266_IMAGE) bin/spike7_avr_isp.elf bin/spike7_avr_isp.bin

list:
	@for c in $(CRATES); do echo "$$c"; done

# GNATprove only reads avrada_rts/ada_target_properties (see the header).
avrada_rts/ada_target_properties:
	cd avrada_rts && $(ALR) build

gnatprove gnatprove-avrada_rts gnatprove-spike2_avr gnatprove-spike2_avr-i2c gnatprove-spike5_rx_f801 gnatprove-spike5_rx_f801-d8 gnatprove-spike5_rx_f801-d16 gnatprove-spike5_rx_f801-lr12 gnatprove-rx_f801_boot gnatprove-rx_f801_radio_test: \
  avrada_rts/ada_target_properties

gnatprove:
	@set -e; \
	failed=""; \
	for c in $(CRATES); do \
		echo "==> $$c"; \
		if ( cd "$$c" && $(WRITE_CONFIG) && $(ALR) gnatprove $(GNATPROVE_FLAGS) ); then \
			echo "==> $$c: OK"; \
		else \
			echo "==> $$c: FAILED"; \
			failed="$$failed $$c"; \
		fi; \
		echo; \
	done; \
	echo "==> spike2_avr-i2c"; \
	if $(MAKE) gnatprove-spike2_avr-i2c; then \
		echo "==> spike2_avr-i2c: OK"; \
	else \
		echo "==> spike2_avr-i2c: FAILED"; \
		failed="$$failed spike2_avr-i2c"; \
	fi; \
	for v in d8 d16 lr12; do \
		echo "==> spike5_rx_f801-$$v"; \
		if $(MAKE) gnatprove-spike5_rx_f801-$$v; then \
			echo "==> spike5_rx_f801-$$v: OK"; \
		else \
			echo "==> spike5_rx_f801-$$v: FAILED"; \
			failed="$$failed spike5_rx_f801-$$v"; \
		fi; \
	done; \
	echo; \
	for c in $(CONFORMANCE_CRATES); do \
		echo "==> $$c conformance"; \
		if $(MAKE) gnatprove-$$c-conformance; then \
			echo "==> $$c conformance: OK"; \
		else \
			echo "==> $$c conformance: FAILED"; \
			failed="$$failed $$c-conformance"; \
		fi; \
	done; \
	echo; \
	if [ -n "$$failed" ]; then \
		echo "Failed:$$failed"; \
		exit 1; \
	fi; \
	echo "GNATprove ran clean (errors only -- see above for any unproved checks) on $(words $(CRATES)) crates (+ spike2_avr's I2C variant, spike5_rx_f801's D8, D16 and LR12 variants, the conformance units of $(words $(CONFORMANCE_CRATES)) HALs)."

# Per-crate GNATprove targets, e.g. `make gnatprove-bme280`.
$(addprefix gnatprove-,$(CRATES)):
	cd $(patsubst gnatprove-%,%,$@) && $(WRITE_CONFIG) && $(ALR) gnatprove $(GNATPROVE_FLAGS)

gnatprove-spike2_avr-i2c:
	cd spike2_avr && $(WRITE_CONFIG) && $(ALR) gnatprove $(GNATPROVE_FLAGS) -XBME280_BUS=I2C

gnatprove-spike5_rx_f801-d8 gnatprove-spike5_rx_f801-d16:
	cd spike5_rx_f801 && $(WRITE_CONFIG) && $(ALR) gnatprove $(GNATPROVE_FLAGS) \
	    -XRX_PROTOCOL=$(patsubst gnatprove-spike5_rx_f801-d%,D%,$@)

gnatprove-spike5_rx_f801-lr12:
	cd spike5_rx_f801 && $(WRITE_CONFIG) && $(ALR) gnatprove $(GNATPROVE_FLAGS) \
	    -XRX_PROTOCOL=LR12

# The HALs' conformance units: their signature instantiations, and for
# atmega328p_hal the proved Tier A interface switch of USART0 (UART -> MSPIM,
# README §8.6).
$(CONFORMANCE_CRATES:%=gnatprove-%-conformance): gnatprove-%-conformance:
	cd $* && $(WRITE_CONFIG) && $(ALR) exec -- gnatprove -P tests/conformance.gpr $(GNATPROVE_FLAGS)

# Per-crate targets, e.g. `make bme280`, `make host_test`, `make spike2_avr`.
$(HOST_CRATES) avrada_rts:
	cd $@ && $(ALR) build

$(BOARD_CRATES) $(AVR_CRATES):
	$(GNAT_LLVM) $@

spike2_avr-i2c:
	$(GNAT_LLVM) spike2_avr -X BME280_BUS=I2C

spike5_rx_f801-auto:
	$(GNAT_LLVM) spike5_rx_f801 -X RX_PROTOCOL=Auto

spike5_rx_f801-d8 spike5_rx_f801-d16:
	$(GNAT_LLVM) spike5_rx_f801 -X RX_PROTOCOL=$(patsubst spike5_rx_f801-d%,D%,$@)

spike5_rx_f801-lr12:
	$(GNAT_LLVM) spike5_rx_f801 -X RX_PROTOCOL=LR12

spike5_rx_f801-hang_test:
	$(GNAT_LLVM) spike5_rx_f801 -X RX_PROTOCOL=Auto -X RX_HANG_TEST=on

rx_f801-combined: spike5_rx_f801-auto rx_f801_boot
	$(PYTHON) tools/avr_image.py combined spike5_rx_f801/bin/spike5_rx_f801 \
	    rx_f801_boot/bin/rx_f801_boot rx_f801_boot/bin/firmware_and_boot_loader.hex

rx_f801-loader: rx_f801_boot
	$(PYTHON) tools/avr_image.py loader rx_f801_boot/bin/rx_f801_boot \
	    rx_f801_boot/bin/boot_loader.hex

rx_f801-update: spike5_rx_f801-auto
	mkdir -p rx_f801_boot/bin
	$(PYTHON) tools/avr_image.py update spike5_rx_f801/bin/spike5_rx_f801 \
	    rx_f801_boot/bin/firmware_update.hex

# For the simulator, which uploads another program than the one there: D8's.
rx_f801-other_update: spike5_rx_f801-d8
	mkdir -p rx_f801_boot/bin
	$(PYTHON) tools/avr_image.py update spike5_rx_f801/bin/d8/spike5_rx_f801 \
	    rx_f801_boot/bin/other_firmware_update.hex

test: host_test tasking_test test-decoder test-avr-isp test-avr-image test-radio-report
	./host_test/bin/host_test
	./tasking_test/bin/tasking_test

# Log-decoder self-test: real bytes from Ada (the Log_Sink over a mock UART,
# plus the test-mode runner's verdict) decoded by tools/decode_log.py.
test-decoder: host_test
	python3 tools/test_decode_log.py ./host_test/bin/dump_log_stream

# tools/avr_isp.py against spike 7's firmware on a simulated ATmega328P,
# through a pseudo-terminal.
test-avr-isp: host_test
	python3 tools/test_avr_isp.py ./host_test/bin/isp_over_pipe

# tools/avr_image.py on ELF files that the test makes.
test-avr-image:
	$(PYTHON) tools/test_avr_image.py

# tools/radio_report.py on what rx_f801_radio_test stores for simulated chips.
test-radio-report: host_test
	python3 tools/test_radio_report.py ./host_test/bin/dump_radio_reports

clean:
	@for c in $(CRATES); do \
		rm -rf "$$c"/obj "$$c"/bin "$$c"/lib; \
	done

$(addprefix clean-,$(CRATES)):
	rm -rf "$(patsubst clean-%,%,$@)"/obj "$(patsubst clean-%,%,$@)"/bin "$(patsubst clean-%,%,$@)"/lib
