#!/usr/bin/env bash

set -euo pipefail

here=$(dirname "$(realpath "$0")")
mkdir -p /out

read -r version release arch < <(rpm -q --qf '%{VERSION} %{RELEASE} %{ARCH}\n' kernel-core | tail -1)
kver="$version-$release.$arch"

dnf -y install gcc make git-core \
    "https://kojipkgs.fedoraproject.org/packages/kernel/$version/$release/$arch/kernel-devel-$kver.rpm"

tag="v${version%.0}"
src=/tmp/linux
git clone --quiet --depth 1 --filter=blob:none --sparse --branch "$tag" \
    https://github.com/gregkh/linux "$src"
git -C "$src" sparse-checkout set --no-cone \
    /sound/hda/codecs/side-codecs/ \
    /sound/hda/codecs/generic.h \
    /sound/hda/common/ \
    /sound/soc/codecs/cs-amp-lib.c

# build_module <dir> <kbuild file> <module name>
build_module() {
    cp "$here/$2" "$1/Kbuild"
    make -C "/usr/src/kernels/$kver" M="$1" -j"$(nproc)" modules
    strip --strip-debug "$1/$3.ko"
    install -Dm644 "$1/$3.ko" "/out/usr/lib/modules/$kver/updates/$3.ko"
}

# 1. Amp driver: add the 103C8E60 config so the amps probe.
moddir="$src/sound/hda/codecs/side-codecs"
if grep -q '"103C8E60"' "$moddir/cs35l41_hda_property.c"; then
    echo "$tag already has the 103C8E60 quirk; skipping snd-hda-scodec-cs35l41"
else
    git -C "$src" apply "$here/omnibook-x16-speaker.patch"
    build_module "$moddir" Kbuild snd-hda-scodec-cs35l41
fi

# 2. Calibration library: fall back past HP's corrupt EFI calibration variable.
libdir="$src/sound/soc/codecs"
if grep -q 'cs_amp_read_cal_efivar' "$libdir/cs-amp-lib.c"; then
    echo "$tag already has the EFI calibration fallback; skipping snd-soc-cs-amp-lib"
else
    git -C "$src" apply "$here/cs-amp-lib-efi-fallback.patch"
    build_module "$libdir" Kbuild.cs-amp-lib snd-soc-cs-amp-lib
fi
