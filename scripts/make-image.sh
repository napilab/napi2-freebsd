#!/bin/sh
# Build a bootable FreeBSD image for NAPI2. Runs on FreeBSD as root
# (any arch: only makefs/mkimg/pw are used on the target tree).
#
# Usage: make-image.sh -k kernel -d dtb [-u u-boot.bin] [-o out.img]
#   -k  patched kernel (scripts/build-kernel.sh)
#   -d  rk3568-napi2.dtb
#   -u  optional raw U-Boot area (sectors 64..32767 of the boot device),
#       written into the image so it is bootable on its own
#
# Layout (U-Boot keeps the first 16 MB, as on Rockchip boards):
#   0-16M  GPT + [U-Boot]   16M  ESP FAT32 128M   then UFS root "rootfs"
set -eu

REL=15.1-RELEASE
HERE=$(cd "$(dirname "$0")" && pwd)
URL=https://download.freebsd.org/releases/arm64/aarch64/$REL
OUT=napi2-freebsd-15.1.img
UBOOT=
while getopts k:d:u:o: o; do
	case $o in
	k) KERNEL=$(realpath "$OPTARG") ;;
	d) DTB=$(realpath "$OPTARG") ;;
	u) UBOOT=$(realpath "$OPTARG") ;;
	o) OUT=$OPTARG ;;
	*) exit 2 ;;
	esac
done
: "${KERNEL:?-k kernel required}" "${DTB:?-d dtb required}"
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }

WRK=$(mktemp -d /var/tmp/napi2img.XXXXXX)
trap 'chflags -R noschg "$WRK" 2>/dev/null; rm -rf "$WRK"' EXIT
cd "$WRK"

fetch "$URL/MANIFEST" "$URL/base.txz" "$URL/kernel.txz"
for f in base.txz kernel.txz; do
	[ "$(sha256 -q $f)" = "$(awk -v f=$f '$1==f{print $2}' MANIFEST)" ] ||
	    { echo "$f: sha256 mismatch" >&2; exit 1; }
done

R=$WRK/root
mkdir -p "$R"
tar -xpf base.txz -C "$R"
tar -xpf kernel.txz -C "$R"
rm -f base.txz kernel.txz

# Patched kernel; the stock one stays in /boot/kernel.old.
mkdir -p "$R/boot/kernel.old"
mv "$R/boot/kernel/kernel" "$R/boot/kernel.old/kernel"
install -m 555 "$KERNEL" "$R/boot/kernel/kernel"

cat > "$R/etc/fstab" <<EOF
# Device	Mountpoint	FStype	Options	Dump	Pass#
/dev/gpt/rootfs	/		ufs	rw	1	1
/dev/gpt/efi	/boot/efi	msdosfs	rw	2	2
tmpfs		/tmp		tmpfs	rw,mode=1777	0	0
EOF
mkdir -p "$R/boot/efi"
cat > "$R/etc/rc.conf" <<EOF
hostname="napi2"
ifconfig_DEFAULT="DHCP"
sshd_enable="YES"
ntpd_enable="YES"
ntpd_sync_on_start="YES"
growfs_enable="YES"
growfs_swap_size="0"
dumpdev="NO"
EOF
# The battery-backed DS1338 RTC is a module; load it before the kernel
# reads the time (see patch 0011).
cat > "$R/boot/loader.conf" <<EOF
ds13rtc_load="YES"
EOF
touch "$R/firstboot"
mkdir -p "$R/usr/local/sbin"
install -m 755 "$HERE/install-emmc.sh" "$R/usr/local/sbin/napi2-install-emmc"
# Same default accounts as the official FreeBSD arm images.
echo root | pw -R "$R" usermod root -h 0
echo freebsd | pw -R "$R" useradd freebsd -m -G wheel -s /bin/sh -c FreeBSD -h 0

# ESP: loader + device tree (U-Boot loads dtb/rockchip/<fdtfile> from here).
E=$WRK/esp
mkdir -p "$E/EFI/BOOT" "$E/dtb/rockchip"
cp "$R/boot/loader.efi" "$E/EFI/BOOT/BOOTAA64.EFI"
cp "$DTB" "$E/dtb/rockchip/rk3568-napi2.dtb"

makefs -t msdos -o fat_type=32 -o sectors_per_cluster=1 \
    -o volume_label=EFI -s 128m esp.img "$E"
makefs -t ffs -B little -o label=rootfs -o version=2 -o softupdates=1 \
    -b 15% -f 15% ufs.img "$R"
chflags -R noschg "$R"
rm -rf "$R"

cd - >/dev/null
mkimg -s gpt -f raw \
    -p efi/efi:=$WRK/esp.img:16m \
    -p freebsd-ufs/rootfs:=$WRK/ufs.img \
    -o "$OUT"
if [ -n "$UBOOT" ]; then
	# Must fit between the GPT (sectors 0-33) and the ESP at 16 MB.
	[ "$(stat -f %z "$UBOOT")" -le $(( (32768 - 64) * 512 )) ] ||
	    { echo "U-Boot blob too large" >&2; exit 1; }
	dd if="$UBOOT" of="$OUT" bs=512 seek=64 conv=notrunc status=none
fi
md=$(mdconfig -a -f "$OUT")
gpart show -l "$md" || true
mdconfig -d -u "$md"
ls -l "$OUT"
sha256 "$OUT"
