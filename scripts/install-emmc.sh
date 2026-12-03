#!/bin/sh
# Copy the running FreeBSD (booted from the SD card image) to the NAPI2 eMMC.
# The first 16 MB of the eMMC (U-Boot) are kept. EVERYTHING ELSE IS ERASED.
#
# Usage: install-emmc.sh [-y] [mmcsdN]
set -eu

[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }
YES=
[ "${1:-}" = -y ] && { YES=1; shift; }

# The eMMC is the mmcsd disk behind the sdhci_rockchip (dwcmshc) controller.
DEV=${1:-}
if [ -z "$DEV" ]; then
	for d in $(sysctl -N dev.mmcsd 2>/dev/null | sed -n 's/^dev\.mmcsd\.\([0-9]*\)\.%parent$/\1/p'); do
		bus=$(sysctl -n dev.mmcsd.$d.%parent)
		case $(sysctl -n dev.${bus%%[0-9]*}.${bus##*[a-z]}.%parent) in
		sdhci_rockchip*) DEV=mmcsd$d ;;
		esac
	done
fi
[ -n "$DEV" ] && [ -c /dev/$DEV ] || { echo "eMMC not found" >&2; exit 1; }
case $(mount -p | awk '$2=="/"{print $1}') in
*$DEV*) echo "/ is on $DEV already" >&2; exit 1 ;;
esac

echo "Target: /dev/$DEV ($(diskinfo /dev/$DEV | awk '{print $3}') bytes)"
gpart show -l $DEV 2>/dev/null || true
if [ -z "$YES" ]; then
	printf "Erase /dev/%s (keeping U-Boot in the first 16 MB)? [y/N] " $DEV
	read a
	[ "$a" = y ] || exit 1
fi

before=$(dd if=/dev/$DEV bs=512 skip=64 count=32704 2>/dev/null | sha256 -q)
gpart destroy -F $DEV >/dev/null 2>&1 || true
gpart create -s gpt $DEV
gpart add -t efi -b 32768 -s 128m -l emmcefi $DEV
gpart add -t freebsd-ufs -a 1m -l emmcroot $DEV
after=$(dd if=/dev/$DEV bs=512 skip=64 count=32704 2>/dev/null | sha256 -q)
[ "$before" = "$after" ] || { echo "U-Boot area changed!" >&2; exit 1; }

newfs_msdos -F 32 -c 1 -L EFI /dev/gpt/emmcefi >/dev/null
newfs -U -L emmcroot /dev/gpt/emmcroot >/dev/null

T=$(mktemp -d /tmp/emmc.XXXXXX)
mount /dev/gpt/emmcroot "$T"
echo "copying / ..."
# dump -L takes a snapshot of the live root; it needs /.snap.
[ -d /.snap ] || install -d -g operator -m 775 /.snap
dump -0 -L -a -f - / | (cd "$T" && restore -r -f - && rm -f restoresymtable)
cat > "$T/etc/fstab" <<EOF
# Device		Mountpoint	FStype	Options	Dump	Pass#
/dev/gpt/emmcroot	/		ufs	rw	1	1
/dev/gpt/emmcefi	/boot/efi	msdosfs	rw	2	2
tmpfs			/tmp		tmpfs	rw,mode=1777	0	0
EOF
mkdir -p "$T/boot/efi"
mount -t msdosfs /dev/gpt/emmcefi "$T/boot/efi"
cp -R /boot/efi/ "$T/boot/efi/"
umount "$T/boot/efi"
umount "$T"
rmdir "$T"
echo "Done. Remove the SD card (or rename EFI/BOOT/BOOTAA64.EFI on it) and reboot."
