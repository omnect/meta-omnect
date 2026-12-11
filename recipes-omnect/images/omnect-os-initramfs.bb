LICENSE = "MIT | Apache-2.0"

LIC_FILES_CHKSUM = "\
    file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302 \
    file://${COMMON_LICENSE_DIR}/Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10 \
"

do_rootfs_extra_depends = ""
do_rootfs_extra_depends:omnect_uboot = "virtual/bootloader:do_deploy"
do_rootfs[depends] += "${do_rootfs_extra_depends}"

inherit omnect_initramfs

# omnect-os-image merges these facts into its own file
DEPENDENCYTRACK_FACTS_DEPLOY = "0"

IMAGE_NAME = "${OMNECT_INITRAMFS_IMAGE_NAME}"

# This image is a cpio unpacked into RAM, not a read-write filesystem, so the default
# 1.3 free-space overhead is meaningless here - it only inflated the INITRAMFS_MAXSIZE
# check. Size the check to the real content; INITRAMFS_MAXSIZE stays as the RAM guard.
IMAGE_OVERHEAD_FACTOR = "1"

GRUB_SUPPORT_PACKAGES = " \
    grub-editenv \
    grub-env \
    util-linux-blkid \
"

UBOOT_SUPPORT_PACKAGES = " \
    libubootenv \
    libubootenv-bin \
"
FLASH_MODE_NETWORK_PACKAGES = "\
    base-passwd \
    dhcpcd \
"
FLASH_MODE_2_PACKAGES = "\
    dropbear \
"
# libcurl recommends ca-certificates, so the bundle is installed on every
# machine.
FLASH_MODE_3_PACKAGES = "\
    ca-certificates \
    curl \
"

RESIZE_DATA_PACKAGES = "\
    e2fsprogs-resize2fs \
    gptfdisk \
    parted \
"

# bash is only the debug shell, which a release image never starts.
PACKAGE_INSTALL = "\
    coreutils \
    dosfstools \
    e2fsprogs \
    e2fsprogs-e2fsck \
    e2fsprogs-mke2fs \
    e2fsprogs-tune2fs \
    omnect-os-init \
    util-linux-fsck \
    util-linux-sfdisk \
    ${ROOTFS_BOOTSTRAP_INSTALL} \
    ${VIRTUAL-RUNTIME_base-utils} \
    ${@bb.utils.contains('OMNECT_RELEASE_IMAGE', '1', '', 'bash', d)} \
    ${@bb.utils.contains_any('DISTRO_FEATURES', 'flash-mode-2 flash-mode-3', '${FLASH_MODE_NETWORK_PACKAGES}', '', d)} \
    ${@bb.utils.contains('DISTRO_FEATURES', 'flash-mode-2', '${FLASH_MODE_2_PACKAGES}', '', d)} \
    ${@bb.utils.contains('DISTRO_FEATURES', 'flash-mode-3', '${FLASH_MODE_3_PACKAGES}', '', d)} \
    ${@bb.utils.contains('DISTRO_FEATURES', 'resize-data', '${RESIZE_DATA_PACKAGES}', '', d)} \
    ${@bb.utils.contains('MACHINE_FEATURES', 'efi', 'efibootmgr', '', d)} \
"

PACKAGE_INSTALL:append:omnect_grub = " ${GRUB_SUPPORT_PACKAGES}"
PACKAGE_INSTALL:append:omnect_uboot = " ${UBOOT_SUPPORT_PACKAGES}"

ROOTFS_POSTPROCESS_COMMAND:append:omnect_uboot = " add_uboot_env;"
add_uboot_env() {
    install -m 644 -D ${DEPLOY_DIR_IMAGE}/uboot-env.bin $D/${sysconfdir}/omnect/uboot-env.bin
}


IMAGE_PREPROCESS_COMMAND:append = "add_fsck_vfat_support;"
# fsck looks for its helpers in /sbin. On a merged-/usr image /sbin is
# /usr/sbin already, and the links would replace fsck.fat with a link to itself.
add_fsck_vfat_support() {
    if [ ! -L ${IMAGE_ROOTFS}/sbin ]; then
        ln -sf /usr/sbin/fsck.fat ${IMAGE_ROOTFS}/sbin/
        ln -sf /usr/sbin/fsck.vfat ${IMAGE_ROOTFS}/sbin/
    fi
}

# After add_fsck_vfat_support, so the check sees the final fsck helper links.
inherit omnect_os_init_features
IMAGE_PREPROCESS_COMMAND:append = " omnect_os_init_check_runtime_deps;"

inherit ${@bb.utils.contains('DISTRO_FEATURES', 'flash-mode-2', 'omnect_user', '', d)}
inherit ${@bb.utils.contains('DISTRO_FEATURES', 'efi-secure-boot', 'user-key-store', '', d)}
inherit omnect-initramfs-sign
