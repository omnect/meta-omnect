require conf/machine/include/phytec-imx8mm_bootloader_embedded_version.inc

PREFERRED_PROVIDER_virtual/kernel:mx8-nxp-bsp = "linux-phytec-imx"

# WIC config
WKS_FILE = "omnect-os.phytec.wks.in"
WKS_FILES:${MACHINE} = "${WKS_FILE}"
# don't use class wic-helper from meta-phytec
IMAGE_CLASSES:remove = " wic-helper wic-imx8-helper"

# don't install imx-m4-demos
MACHINE_EXTRA_RRECOMMENDS:remove = "imx-m4-demos"

# install kernel-devicetree to 'root' partition instead of 'boot' and only install boot scripts to boot
IMAGE_BOOT_FILES:remove:pn-omnect-os-image = " \
    ${KERNEL_DEVICETREE_FN} \
    boot.scr.uimg \
    fitImage  \
    oftree \
    bootenv.txt \
    overlays.txt \
"

IMAGE_INSTALL:append:pn-omnect-os-image = " kernel-devicetree"

# the imx BSP installs the cryptodev module; restrict its device node to root
IMAGE_INSTALL:append:pn-omnect-os-image = " cryptodev-udev"

# initramfs type
OMNECT_INITRAMFS_FSTYPE = "cpio.gz.u-boot"

# Set Serial console
SERIAL_CONSOLES = "${@bb.utils.contains('OMNECT_RELEASE_IMAGE', '1', '', '115200;ttymxc2', d)}"
#bootargs console is not part of the devictree, so we have to append it to kernel commandline
APPEND += "console=ttymxc2,115200"

# https://github.com/phytec/meta-phytec/commit/6d71e11b4fc1ee8196e579e4de73ed3197e0e4be
APPEND += "clk-imx8mm.mcore_booted"

# next APPEND options are only needed for reboot reason support
APPEND:append:omnect_pstore = " ramoops.dump_oops=1 printk.always_kmsg_dump=Y crash_kexec_post_notifiers=Y"

# u-boot boot.scr config
KERNEL_BOOTCMD = "booti"
UBOOT_ARCH = "arm64"
UBOOT_FDT_ADDR = "fdt_addr"
UBOOT_FDT_LOAD = "1"
PREFERRED_PROVIDER_u-boot-mkenvimage-native = "u-boot-imx-tools-native"

# redundant u-boot env
# This is currently preset by meta-phytec, because we use u-boot-imx instead
# of our patched u-boot here.
OMNECT_PART_OFFSET_UBOOT_ENV1 = "3840"
OMNECT_PART_OFFSET_UBOOT_ENV2 = "3968"
OMNECT_PART_SIZE_UBOOT_ENV = "64"
# for flash-mode and wic image
OMNECT_PART_OFFSET_BOOT = "4096"

# mask fw_env.config configuration of meta-phytec, we generate that ourselves
BBMASK:append = " meta-phytec/recipes-bsp/u-boot/libubootenv_%.bbappend"

# mask phytecs CVE bbappend handling, which interferes with ours (u-boot-scr matches as well)
BBMASK:append = " meta-phytec/recipes-bsp/u-boot/u-boot-%.bbappend"

# don't let meta-imx-bsp openssl recipe override the one from oecore
BBMASK:append = " \
    meta-imx/meta-imx-bsp/recipes-connectivity/openssl/openssl_3.2.6.bb \
    meta-imx/meta-imx-bsp/recipes-connectivity/openssl/openssl_3.2.%.bbappend \
"

# don't let meta-imx-bsp's qemu fork override the one from oecore: it is meant
# for mx95 only and its ui/sdl2.c assigns qemu_egl_display outside of any
# CONFIG_OPENGL guard, so nativesdk-qemu fails to compile for meta-toolchain.
BBMASK:append = " meta-imx/meta-imx-bsp/recipes-devtools/qemu/"

# oe-core already applies the eMudhra distrust patch of ca-certificates; the
# meta-imx-bsp backport adds the same file to SRC_URI a second time.
BBMASK:append = " meta-imx/meta-imx-bsp/recipes-support/ca-certificates/"

# meta-phytec pins QEMUVERSION to "8.2%", which no longer resolves and thereby
# defeats meta-imx's pin to oecore's qemu; with the fork masked above there is
# only one qemu left to choose, so drop the dangling preferred-version pins.
QEMUVERSION = ""

# mask phytec's Cortex-M demo bbappend: its base recipe lives in the dropped
# meta-imx-sdk, so it would dangle; we don't want the demos anyway.
BBMASK:append = " meta-phytec/dynamic-layers/fsl-bsp-release/recipes-fsl/mcore-demos/"

# u-boot-master.bb tracks u-boot master via AUTOREV, doing a git ls-remote at
# parse time; we don't use it and the remote fetch breaks parsing when
# source.denx.de is unreachable.
BBMASK:append = " meta-phytec/recipes-bsp/u-boot/u-boot-master.bb"

# fix search path
FILESEXTRAPATHS:prepend:pn-imx-boot-phytec := "${LAYERDIR_freescale-layer}/recipes-bsp/imx-mkimage/files:"
FILESEXTRAPATHS:prepend:pn-optee-client := "${LAYERDIR_arm}/recipes-security/optee/optee-client:"

# configure hardware watchdog
# the maximum watchdog deadline depends on the hardware capabilities
SYSTEMD_RuntimeWatchdogSec  = "60"
SYSTEMD_RebootWatchdogSec   = "60"

# this machine uses uboot and pstore feature
MACHINEOVERRIDES:prepend = "omnect_uboot:omnect_pstore:"
MACHINEOVERRIDES:append = ":phytec-imx8mm"

# imx_sdma is a module; load it in the initramfs, so SPI and UART drivers do
# not wait for udev to load it.
OMNECT_EARLY_MODULES ?= "imx_sdma"

# For now remove optee from MACHINE_FEATURES. We don't support secure boot at
# the moment and tee-supplicant will fail, because we don't boot with the
# appropriate device-tree.
# Furthermore we remove feature nxp8987 (set by meta-imx), because
# tauri-l and polis don't have this chip.
MACHINE_FEATURES:remove = " \
    nxp8987 \
    optee \
"
MACHINE_FEATURES:append = " \
    pstore \
"

OMNECT_BOOTLOADER_RECIPE_PATH = "${LAYERDIR_phytec}/recipes-bsp/u-boot/u-boot-phytec-imx_2024.04-2.2.0-phy25.bb"

# force bootloader version checksum to be old, when sure it's 100% binary compatible
# OMNECT_BOOTLOADER_CHECKSUM_COMPATIBLE:pn-bootloader-versioned = "<newchecksum> <oldchecksum>"
# e.g.:
# OMNECT_BOOTLOADER_CHECKSUM_COMPATIBLE:pn-bootloader-versioned = "2cf3dd5f692d9ed563f06ecf80d0cb566ddc165fa01a37b4eba663dc7b7b9087 ebe0e595a3efb112b7495a14f9562d89d00041390f26a9ad4985435687bf2311"
#
# OMNECT_BOOTLOADER_CHECKSUM_EXPTECTED:pn-bootloader-versioned - build will fail, if the
# computed checksum is different to this; set to <oldchecksum> when
# OMNECT_BOOTLOADER_CHECKSUM_COMPATIBLE:pn-bootloader-versioned is set
OMNECT_BOOTLOADER_CHECKSUM_EXPECTED:pn-bootloader-versioned = "9cde30ce0ce9f0f96f06638871ed874f060c27365fbc64696c8eefbb33be7362"
