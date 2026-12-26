#!/bin/sh
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Fetch the three upstream sources the ESP32-C3 build needs into crates/, each
# at the commit godunko/esp32c3_template pins as a submodule (the combination
# its CI builds against ESP-IDF 6.x). Idempotent; needs git and network only
# the first time. crates/ is gitignored, alire.toml pins the two Alire crates
# by path into it, and the pre-build action hands bb-runtimes to a0b-runtime.
#
#   a0b-tools            runtime generator (crate a0b_tools, built by Alire)
#   espidf_gnat_runtime  the Jorvik-on-ESP-IDF/FreeRTOS runtime description
#   bb-runtimes          AdaCore's runtime sources (alire-project fork,
#                        branch gnat-fsf-16), input of a0b-runtime
set -eu
cd "$(dirname "$0")"
mkdir -p crates

fetch () {   # name url commit
	dir="crates/$1"
	if [ -d "$dir/.git" ] && [ "$(git -C "$dir" rev-parse HEAD)" = "$3" ]; then
		return
	fi
	rm -rf "$dir"
	git init -q "$dir"
	git -C "$dir" remote add origin "$2"
	git -C "$dir" fetch -q --depth 1 origin "$3"
	git -C "$dir" checkout -q FETCH_HEAD
	test "$(git -C "$dir" rev-parse HEAD)" = "$3"
	echo "fetched $1 at $3"
}

fetch a0b-tools           https://github.com/godunko/a0b-tools.git                e6716d68a2301e527a2b91dad4dd5826295a3f21
fetch espidf_gnat_runtime https://github.com/godunko/espidf_gnat_runtime.git      bcdb6dab5aa7f7fe77f572bbc69a0cd46aebac58
fetch bb-runtimes         https://github.com/alire-project/bb-runtimes.git        d7ab8dfeb959aa572f649c7e9835a5d940994cbb

# Local fix to bb-runtimes' Ada.Real_Time.Clock (runtime-src/a-reatim-clock.patch):
# espidf_gnat_runtime's Monotonic_Clock returns a Duration, bb-runtimes' a-reatim
# expects an OSI.Time and converts it with a plain type conversion, so
# Ada.Real_Time.Clock counted whole seconds in units of microseconds. Applied
# idempotently (a reverse dry run succeeds when the patch is already in).
patch="$PWD/runtime-src/a-reatim-clock.patch"
if git -C crates/bb-runtimes apply --reverse --check "$patch" 2>/dev/null; then
	:
else
	git -C crates/bb-runtimes apply "$patch"
	echo "patched bb-runtimes: a-reatim.adb Clock"
fi
