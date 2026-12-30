#!/bin/sh
#  build-qemu.sh DIR [WORK]: builds QEMU with a machine for the ESP8266 and
#  installs it in DIR
#
#  It is the QEMU of Espressif with qemu-esp8266.patch, which adds the machine.
#  The boot ROM of the chip comes from the repository of the model for QEMU 2.1.
#  Espressif publishes the ROMs of its newer chips under a free licence, but not
#  this one, so it is not in our repository.
#
#  Needs a C compiler, ninja, python3 with venv, flex, bison, pkg-config and the
#  development files of glib, pixman, libgcrypt and libslirp.
set -eu

source=https://github.com/espressif/qemu
tag=esp-develop-9.2.2-20260417
commit=40edccac415693c5130f91c01d84176ae6008566
rom=https://raw.githubusercontent.com/OSLL/qemu-xtensa/eed6eaf5e92aa88d0c6c43339702be89647fb442/pc-bios/esp8266.rom
rom_sha=32f199bf10da9a08c6c4e1b556b29c7606656b8a6d04e4f17d5afa74e5d98c68

here=$(cd "$(dirname "$0")" && pwd)
dir=$1
work=${2:-$(mktemp -d)}
mkdir -p "$dir/bin" "$dir/share/qemu" "$work"
dir=$(cd "$dir" && pwd)
work=$(cd "$work" && pwd)

git clone -q --depth 1 --branch $tag $source "$work/qemu"
[ "$(git -C "$work/qemu" rev-parse HEAD)" = $commit ]
git -C "$work/qemu" apply "$here/qemu-esp8266.patch"

mkdir "$work/build"
cd "$work/build"
"$work/qemu/configure" --target-list=xtensa-softmmu --enable-gcrypt \
  --disable-docs --disable-werror --disable-tools --disable-guest-agent \
  --disable-gtk --disable-sdl --disable-vnc --enable-slirp
ninja qemu-system-xtensa
strip -o "$dir/bin/qemu-system-xtensa" qemu-system-xtensa

curl -sSfL --retry 3 -o "$work/esp8266.rom" "$rom"
echo "$rom_sha  $work/esp8266.rom" | sha256sum -c -
cp "$work/esp8266.rom" "$work"/qemu/pc-bios/esp32*.bin "$dir/share/qemu/"
