#!/bin/sh
#  Builds the compiler that families/compiler.toml names, with the back ends the
#  runtimes need, and installs it.
#
#    build-compiler.sh PREFIX WORK
#    build-compiler.sh --llvm-key WORK     only fetches the sources, and prints
#                                          what identifies the LLVM they need
#
#  Needs GNAT 16.1 and gprbuild on PATH, cmake and ninja. LLVM takes one to two
#  hours, so it is kept in WORK/llvm; CI caches that directory under the key.
#  An LLVM with another key is not used. When gnat_llvm has a release with this
#  commit, a download can replace this script.
set -eu

prefix=$1
work=$2
here=$(cd "$(dirname "$0")" && pwd)
value () { sed -n "s/^$1 = \"\(.*\)\"/\1/p" "$here/../families/compiler.toml"; }
mkdir -p "$work"
work=$(cd "$work" && pwd)
targets="X86;ARM;RISCV;AVR"

src=$work/gnat-llvm
[ -d "$src" ] || git init -q "$src"
if [ "$(git -C "$src" rev-parse -q --verify HEAD || true)" != "$(value commit)" ]; then
  git -C "$src" fetch -q --depth 1 "$(value repository)" "$(value commit)"
  git -C "$src" checkout -q FETCH_HEAD
fi

#  LLVM depends on its patches, not only on this script
key=$( (echo "$targets"
        git -C "$src" ls-tree -r HEAD packaging/ci/build-llvm.sh packaging/ci/llvm-patches |
          grep -v 'README') | sha256sum | cut -c1-32)
if [ "$prefix" = --llvm-key ]; then
  echo "$key"
  exit
fi

mkdir -p "$prefix"
prefix=$(cd "$prefix" && pwd)

if [ "$(cat "$work/llvm/key" 2>/dev/null)" != "$key" ]; then
  if [ -e "$work/llvm" ] || [ -e "$work/llvm-work" ]; then
    echo "$work has another LLVM: remove llvm and llvm-work there" >&2
    exit 1
  fi
  TARGETS=$targets CC=gcc CXX=g++ WORK="$work/llvm-work" \
    "$src/packaging/ci/build-llvm.sh" "$work/llvm"
  echo "$key" > "$work/llvm/key"
fi

if [ ! -x "$prefix/bin/llvm-gnat1" ]; then
  export LLVM_PREFIX="$work/llvm"
  [ -d "$src/llvm-interface/gcc" ] || (cd "$src" && packaging/ci/build-toolchain.sh sources)
  (cd "$src" && packaging/ci/build-toolchain.sh compiler)
  VERSION=$(value crate_version | tr -d '^') "$src/packaging/alire/make-dist.sh" "$work/dist"
  cp -a "$work"/dist/stage/gnat_llvm-*/. "$prefix/"
fi
for tool in llvm-nm llvm-objdump llvm-objcopy llvm-readobj llvm-size; do
  [ -e "$prefix/bin/$tool" ] || cp -L "$work/llvm/bin/$tool" "$prefix/bin/"
done
"$prefix/bin/llvm-gcc" --version | head -1
