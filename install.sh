#!/bin/bash
# Build and install the open GPU kernel modules from this tree through DKMS, then install
# the matching userspace driver without kernel modules.
#
# Remove the old driver first; follow NVIDIA's guide:
# https://docs.nvidia.com/datacenter/tesla/driver-installation-guide/latest/removing-the-driver.html
#
# VERSION defaults to NVIDIA_VERSION from version.mk; override it with
#   VERSION=<version> ./install.sh
set -e

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
VERSION="${VERSION:-$(sed -n 's/^NVIDIA_VERSION *= *//p' "$SRC_DIR/version.mk")}"
KVER="$(uname -r)"
DKMS_SRC="/usr/src/nvidia-${VERSION}"
RUN_FILE="NVIDIA-Linux-x86_64-${VERSION}.run"
RUN_URL="https://download.nvidia.com/XFree86/Linux-x86_64/${VERSION}/${RUN_FILE}"

# Replace any earlier DKMS registration of this version.
if dkms status -m nvidia -v "$VERSION" 2>/dev/null | grep -q .; then
    sudo dkms remove -m nvidia -v "$VERSION" --all
fi

# Copy the source tree to /usr/src, the same layout nvidia-dkms-open uses.
sudo rm -rf "$DKMS_SRC"
sudo mkdir -p "$DKMS_SRC"
tar -C "$SRC_DIR" --exclude=.git --exclude='*.run' -cf - . | sudo tar -C "$DKMS_SRC" -xf -

# dkms.conf: same fields as the apt nvidia-dkms-open package, plus BUILT_MODULE_LOCATION
# because this tree keeps the kernel modules under kernel-open/.
sudo tee "$DKMS_SRC/dkms.conf" > /dev/null <<'CONF'
PACKAGE_NAME="nvidia"
PACKAGE_VERSION="@VERSION@"
MAKE[0]="'make' -j$(nproc) KERNEL_UNAME=${kernelver} IGNORE_CC_MISMATCH=1 SYSSRC=$kernel_source_dir LD=/usr/bin/ld.bfd CONFIG_X86_KERNEL_IBT="" IGNORE_PREEMPT_RT_PRESENCE=1 IGNORE_XEN_PRESENCE=1 modules"
AUTOINSTALL="yes"

BUILT_MODULE_NAME[0]="nvidia"
BUILT_MODULE_LOCATION[0]="kernel-open"
DEST_MODULE_LOCATION[0]="/kernel/drivers/char/drm"
BUILT_MODULE_NAME[1]="nvidia-modeset"
BUILT_MODULE_LOCATION[1]="kernel-open"
DEST_MODULE_LOCATION[1]="/kernel/drivers/char/drm"
BUILT_MODULE_NAME[2]="nvidia-drm"
BUILT_MODULE_LOCATION[2]="kernel-open"
DEST_MODULE_LOCATION[2]="/kernel/drivers/char/drm"
BUILT_MODULE_NAME[3]="nvidia-uvm"
BUILT_MODULE_LOCATION[3]="kernel-open"
DEST_MODULE_LOCATION[3]="/kernel/drivers/char/drm"
BUILT_MODULE_NAME[4]="nvidia-peermem"
BUILT_MODULE_LOCATION[4]="kernel-open"
DEST_MODULE_LOCATION[4]="/kernel/drivers/char/drm"
CONF
sudo sed -i "s/@VERSION@/${VERSION}/" "$DKMS_SRC/dkms.conf"

sudo dkms add -m nvidia -v "$VERSION"
sudo dkms build -m nvidia -v "$VERSION" -k "$KVER"
sudo dkms install -m nvidia -v "$VERSION" -k "$KVER" --force

# Remove copies left in kernel/drivers/video by older install steps so only the DKMS copy is used.
for m in nvidia nvidia-modeset nvidia-drm nvidia-uvm nvidia-peermem; do
    sudo rm -f "/lib/modules/${KVER}/kernel/drivers/video/${m}.ko"
done
sudo depmod -a "$KVER"

if [ ! -f "$RUN_FILE" ]; then
    curl -fL -O "$RUN_URL"
fi

sudo sh "./$RUN_FILE" --no-kernel-modules --silent

echo "Installation finished. Reboot the system to load the new kernel modules."
