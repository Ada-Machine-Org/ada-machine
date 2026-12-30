#!/bin/sh
#  Builds the compiler that families/compiler.toml names, with the back ends the
#  runtimes need, and installs it.
#
#    build-compiler.sh PREFIX WORK
#
#  Needs GNAT 16.1 and gprbuild on PATH, cmake and ninja. LLVM takes one to two
#  hours, so it is kept in WORK/llvm; CI caches that directory. When gnat_llvm
#  has a release with this commit, a download can replace this script.
set -eu

prefix=$1
work=$2
here=$(cd "$(dirname "$0")" && pwd)
value () { sed -n "s/^$1 = \"\(.*\)\"/\1/p" "$here/../families/compiler.toml"; }
mkdir -p "$prefix" "$work"
prefix=$(cd "$prefix" && pwd)
work=$(cd "$work" && pwd)

src=$work/gnat-llvm
if [ ! -d "$src" ]; then
  git init -q "$src"
  git -C "$src" fetch -q --depth 1 "$(value repository)" "$(value commit)"
  git -C "$src" checkout -q FETCH_HEAD
fi

if [ ! -x "$work/llvm/bin/clang" ]; then
  TARGETS="X86;ARM;RISCV;AVR" CC=gcc CXX=g++ WORK="$work/llvm-work" \
    "$src/packaging/ci/build-llvm.sh" "$work/llvm"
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
