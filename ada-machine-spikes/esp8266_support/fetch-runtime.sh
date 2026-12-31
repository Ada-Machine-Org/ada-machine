#!/bin/sh
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Puts the runtime light_esp8266 into crates/, where the board crates for the
# ESP8266 pin it. It is developed on the branch rts of this repository; this takes it out of the
# commit below, so that nobody has to switch branches or keep a second
# checkout. crates/ is gitignored. Needs no network if the commit is there.
#
#   fetch-runtime.sh [COMMIT]     another commit or branch, to try a runtime
set -eu
cd "$(dirname "$0")"
want=${1:-a9efa0113097f9ea3c0a16a5b03c89e0369ce9c5}
fail () { echo "fetch-runtime.sh: $1" >&2; exit 1; }

top=$(git rev-parse --show-toplevel)
commit=$(git rev-parse -q --verify "$want^{commit}") ||
	fail "this repository has no commit $want: fetch the branch rts first (git fetch REMOTE rts)"
if ${ALR:-alr} -n show 'gnat_llvm^16.1.8-dev' 2>&1 | grep -q '^Not found'; then
	fail "Alire does not know the compiler gnat_llvm 16.1.8-dev, see ../spike6_az_envy/README.md"
fi

if [ ! -d "crates/$commit" ]; then
	mkdir -p "crates/$commit.part"
	git -C "$top" archive "$commit" runtimes/leaves/light_esp8266 \
		'runtimes/rts_*' runtimes/tools | tar -x -C "crates/$commit.part"
	[ -f "crates/$commit.part/runtimes/leaves/light_esp8266/alire.toml" ] ||
		fail "$want has no runtime light_esp8266"
	mv "crates/$commit.part" "crates/$commit"
	echo "runtime: $commit"
fi
ln -sfn "$commit/runtimes" crates/runtimes
