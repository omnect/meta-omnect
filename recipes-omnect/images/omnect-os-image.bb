SUMMARY = "omnect-os image"

LICENSE = "MIT | Apache-2.0"

LIC_FILES_CHKSUM = "\
    file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302 \
    file://${COMMON_LICENSE_DIR}/Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10 \
"
# we need the bootloader version in the *testdata.json artifact
def omnect_create_bootloader_version(d):
    path = d.getVar('DEPLOY_DIR_IMAGE') + '/omnect_bootloader_version'
    str = ""
    try:
        str = open(path, 'r').read().split()[0]
    except:
        pass
    return str

BOOTLOADER_VERSION = "${@omnect_create_bootloader_version(d)}"

inherit core-image

DEPENDS:append = " libcap-native"

# we need the initramfs bundled kernel before rootfs postprocessing
do_rootfs[depends] += "virtual/kernel:do_deploy"
do_rootfs[depends] += "omnect-os-initramfs:do_image_complete"

DEPENDENCYTRACK_FACTS_MERGE = "omnect-os-initramfs"
DEPENDENCYTRACK_BOOT_ARGS_FILES = "omnect-base-files:omnect_extra_bootargs_omnect"
DEPENDENCYTRACK_BOOT_ARGS_FILES:append:omnect_uboot = " u-boot-default-script:boot.scr"
# boot.scr takes /chosen/bootargs of the device tree: the one fdt-load.scr loads,
# else the one the firmware picks from the board device trees of the kernel;
# files below overlays/ are overlay tables of the firmware
OMNECT_BOOT_DEVICETREES = "${@d.getVar('KERNEL_DEVICETREE_FN') if d.getVar('UBOOT_FDT_LOAD') == '1' else ' '.join(os.path.basename(dt) for dt in (d.getVar('KERNEL_DEVICETREE') or '').split() if dt.endswith('.dtb') and not dt.startswith('overlays/'))}"
DEPENDENCYTRACK_BOOT_ARGS_FILES:append:omnect_uboot = " ${@' '.join('virtual/kernel:' + dt for dt in d.getVar('OMNECT_BOOT_DEVICETREES').split())}"
DEPENDENCYTRACK_BOOT_ARGS_FILES:append:rpi = " rpi-cmdline:${BOOTFILES_DIR_NAME}/cmdline.txt"
DEPENDENCYTRACK_BOOT_ARGS_FILES:append:omnect_grub = " grub-efi:boot-menu.inc"

IMAGE_BOOT_FILES:append:omnect_uboot = " boot.scr"
IMAGE_BOOT_FILES:append = "${@bb.utils.contains('UBOOT_FDT_LOAD', '1', ' fdt-load.scr', '', d)}"

do_image_wic[depends] += "virtual/bootloader:do_deploy"
do_image_wic_extra_depends = ""
do_image_wic_extra_depends:omnect_grub = "bootloader-versioned:do_deploy efitools:do_deploy seloader:do_deploy shim:do_deploy"
# we add boot.scr to the image on condition
do_image_wic_extra_depends:omnect_uboot = "u-boot-scr:do_deploy bootloader-versioned:do_deploy"
do_image_wic_extra_depends:rpi = "u-boot-scr:do_deploy bootloader-versioned:do_deploy rpi-bootfiles:do_deploy rpi-config:do_deploy rpi-cmdline:do_deploy"
do_image_wic[depends] += "${do_image_wic_extra_depends}"

# native openssl tool required
do_rootfs[depends] += "openssl-native:do_populate_sysroot"

IMAGE_LINGUAS = "en-us"

IMAGE_BASENAME = "omnect-os"

IMAGE_LINK_NAME = "${IMAGE_BASENAME}${IMAGE_MACHINE_SUFFIX}"

IMAGE_NAME = "${DISTRO_NAME}_${DISTRO_VERSION}_${MACHINE}"

EXTRA_PACKAGES_CELLULAR = "\
    libqmi \
    libmbim \
    mobile-broadband-provider-info \
    networkmanager networkmanager-wwan \
    modemmanager \
    usb-modeswitch usb-modeswitch-data \
"

OMNECT_MAC_USERSPACE = "\
    apparmor \
"

IMAGE_INSTALL = "\
    ${@bb.utils.contains('MACHINE_FEATURES', '3g', '${EXTRA_PACKAGES_CELLULAR}', '', d)} \
    ${@bb.utils.contains('DISTRO_FEATURES', 'efi-secure-boot', ' mokutil', '', d)} \
    ${@bb.utils.contains('DISTRO_FEATURES', 'iotedge', ' aziot-edged iotedge kernel-modules', '', d)} \
    ${@bb.utils.contains('DISTRO_FEATURES', 'systemd', ' systemd-bash-completion', '', d)} \
    ${@bb.utils.contains('DISTRO_FEATURES', 'tpm2', ' tpm2-tools', '', d)} \
    ${@bb.utils.contains('DISTRO_FEATURES', 'wifi', ' wifi-commissioning-service omnect-wifi-commissioning', '', d)} \
    ${CORE_IMAGE_BASE_INSTALL} \
    ${OMNECT_MAC_USERSPACE} \
    bootloader-env \
    bootloader-versioned \
    coreutils \
    e2fsprogs-tune2fs \
    iot-hub-device-update \
    iproute2-ip \
    iptables \
    jq \
    kernel-image \
    kmod \
    omnect-base-files \
    omnect-first-boot \
    packagegroup-core-ssh-openssh \
    procps \
    sudo \
    systemd-analyze \
    ${@oe.utils.conditional('OMNECT_RELEASE_IMAGE', '1', '', '${OMNECT_DEVEL_TOOLS}', d)} \
    ${@'omnect-os-init-early-modules' if d.getVar('OMNECT_EARLY_MODULES') else ''} \
"

# An enabled capability or DISTRO_FEATURE needs the MACHINE_FEATURES entry of
# the same name, which brings the driver and firmware from the BSP. For 3g and
# tpm2 the capability check only keeps the JSON and MACHINE_FEATURES consistent.
python __anonymous() {
    machine = d.getVar('MACHINE')
    for cap in omnect.device_caps.KNOWN_CAPS:
        value = omnect.device_caps.get_cap(d, cap)
        in_distro = bb.utils.contains('DISTRO_FEATURES', cap, True, False, d)
        if bb.utils.contains('MACHINE_FEATURES', cap, True, False, d):
            # For 3g and tpm2 DISTRO_FEATURES follow MACHINE_FEATURES, so only
            # wifi and bluetooth can contradict the value.
            if cap in ('wifi', 'bluetooth'):
                if value == 'no' and in_distro:
                    bb.fatal("%s: device_caps.json sets '%s' to 'no' but DISTRO_FEATURES "
                             "contains it. Look for a DISTRO_FEATURES:append in a "
                             "layer or in local.conf."
                             % (machine, cap))
                if omnect.device_caps.is_enabled(value) and not in_distro:
                    bb.fatal("%s: device_caps.json enables '%s' but DISTRO_FEATURES lacks it. "
                             "Look for a DISTRO_FEATURES:remove in a layer or in local.conf."
                             % (machine, cap))
            continue
        if omnect.device_caps.is_enabled(value):
            bb.fatal("%s: device_caps.json enables '%s' but MACHINE_FEATURES lacks it, "
                     "so there is no kernel driver/firmware. Add MACHINE_FEATURES '%s' "
                     "for this machine or set device_caps '%s' to 'no'."
                     % (machine, cap, cap, cap))
        if in_distro:
            bb.fatal("%s: DISTRO_FEATURES contains '%s' but MACHINE_FEATURES lacks it, "
                     "so there is no kernel driver/firmware. Look for a "
                     "DISTRO_FEATURES:append in a layer or in local.conf."
                     % (machine, cap))
}

# journalling on read-only files ystems doesn't make sense
# NOTE: this also avoids orphan warnings during mount
EXTRA_IMAGECMD:ext4 = "-i 4096 -O ^has_journal,^orphan_file"

# We don't want to add initramfs to
# IMAGE_BOOT_FILES to get it into rootfs, so we do it via post.
# If we add it to IMAGE_BOOT_FILES, wic would move it to the boot
# partition.
# By this postprocess handling it gets installed to rootA and is therefore
# updatable via swupdate.
ROOTFS_POSTPROCESS_COMMAND:append = " add_kernel_and_initramfs;"
add_kernel_and_initramfs() {
    # delete everything in boot dir except device tree files
    find $D/boot \! \( -name '*.dtb' -o -name '*.dtbo' \) \! -type d -delete

    initramfs=$(readlink -f ${DEPLOY_DIR_IMAGE}/${OMNECT_INITRAMFS_IMAGE_NAME}.${OMNECT_INITRAMFS_FSTYPE})
    kernel=$(readlink -f ${DEPLOY_DIR_IMAGE}/${KERNEL_IMAGETYPE})
    install -m 0644 ${initramfs} $D/boot/initramfs.${OMNECT_INITRAMFS_FSTYPE}
    install -m 0644 ${kernel} $D/boot/${KERNEL_IMAGETYPE}
    ln -sf ${KERNEL_IMAGETYPE} $D/boot/${KERNEL_IMAGETYPE}.bin
    if [ "${KERNEL_IMAGETYPE}" != "Image"  ]; then
        # we uniformly want kernel image named Image
        ln -sf ${KERNEL_IMAGETYPE} $D/boot/Image
        # do that also for post processing working on DEPLOY_DIR_IMAGE
        ln -sf ${KERNEL_IMAGETYPE} ${DEPLOY_DIR_IMAGE}/Image


        if [ -n "${SB_FILE_EXT}" ]; then
            ln -sf ${KERNEL_IMAGETYPE}${SB_FILE_EXT} $D/boot/Image${SB_FILE_EXT}
            ln -sf ${KERNEL_IMAGETYPE}${SB_FILE_EXT} ${DEPLOY_DIR_IMAGE}/Image${SB_FILE_EXT}
        fi
    fi

    if [ -n "${SB_FILE_EXT}" ]; then
        install -m 0644 ${initramfs}${SB_FILE_EXT} $D/boot/initramfs.${OMNECT_INITRAMFS_FSTYPE}${SB_FILE_EXT}
        install -m 0644 ${kernel}${SB_FILE_EXT} $D/boot/${KERNEL_IMAGETYPE}${SB_FILE_EXT}
    fi
}

# setup omnect specific sysctl configuration (see systemd-sysctl.service)
ROOTFS_POSTPROCESS_COMMAND:append = " omnect_setup_sysctl_config;"
omnect_setup_sysctl_config() {
    echo "vm.panic_on_oom = ${OMNECT_VM_PANIC_ON_OOM}" >${IMAGE_ROOTFS}${sysconfdir}/sysctl.d/omnect.conf
}

# adu-shell needs cap_sys_boot to reboot the device as user adu
ROOTFS_POSTPROCESS_COMMAND:append = " adu_shell_cap;"
fakeroot adu_shell_cap() {
    ${STAGING_DIR_NATIVE}/usr/sbin/setcap cap_sys_boot+ep ${IMAGE_ROOTFS}${bindir}/adu-shell
}

# the version file of swupdate; written here and not by the swupdate recipe,
# because SOFTWARE_VERSION has the build number and would change the swupdate
# package with every build
ROOTFS_POSTPROCESS_COMMAND:append = " omnect_sw_versions;"
omnect_sw_versions() {
    if [ -z "${SOFTWARE_NAME}" ] || [ -z "${SOFTWARE_VERSION}" ]; then
        bbfatal "SOFTWARE_NAME or SOFTWARE_VERSION not set"
    fi
    echo "${SOFTWARE_NAME} ${SOFTWARE_VERSION}" >${IMAGE_ROOTFS}${sysconfdir}/sw-versions
}

# systemd getty terminals get enabled after do_rootfs and/or at runtime if not explicitly masked;
# for a release image we explicitly disable them by masking
IMAGE_PREPROCESS_COMMAND:append = "${@bb.utils.contains('OMNECT_RELEASE_IMAGE', '1', 'disable_getty;', '', d)}"
disable_getty() {
    for i in ${IMAGE_ROOTFS}${sysconfdir}/systemd/system/getty.target.wants/getty@*.service; do
        rm ${i}
        ln -sf /dev/null ${IMAGE_ROOTFS}${sysconfdir}/systemd/system/$(basename ${i})
    done
    ln -sf /dev/null ${IMAGE_ROOTFS}${sysconfdir}/systemd/system/serial-getty@.service
}

# Poky checks at creation time of rootfs and even later when creating the
# image that '/etc/machine-id' is available when using systemd. The idea
# behind seems to be that they can bind mount a volatile machine-id on
# systems with readonly rootfs.
# Unfortunately this breaks systemds "ConditionFirstBoot" check, were a
# precondition is, that '/etc/machine-id' does not exists.
# (https://github.com/systemd/systemd/issues/8268)
#
# Since we have a writeable 'etc' overlay before systemd starts we don't
# need a preexisting empty '/etc/machine-id' and thus delete it as late
# as possible:
# also we delete fstab, since mounting filesystems is handled in initramfs
IMAGE_PREPROCESS_COMMAND:append = " remove_unwanted_files; adapt_cert_store; default_shell_bash; reproducible_final_image_task;"
remove_unwanted_files() {
    rm -f ${IMAGE_ROOTFS}${sysconfdir}/machine-id
    rm -f ${IMAGE_ROOTFS}${sysconfdir}/fstab
}
adapt_cert_store() {
    sed -i 's#^LOCALCERTSDIR=\(.*\)$#LOCALCERTSDIR=/mnt/cert/ca#' ${IMAGE_ROOTFS}${sbindir}/update-ca-certificates
}
# to enable bash-completion when using `sudo su`
default_shell_bash() {
    sed -i 's#/bin/sh$#/bin/bash#g' ${IMAGE_ROOTFS}${sysconfdir}/passwd
}

# warn if debugfs gets generated and IMAGE_INSTALL doesn't include gdbserver
python () {
    debugfs = d.getVar('IMAGE_GEN_DEBUGFS') == "1"
    if debugfs and 'gdbserver' not in d.getVar('IMAGE_INSTALL').split():
        bb.warn("debugfs gets generated but the image doesn't contain the gdb server")
}

inherit omnect_user

# positive test for packages, i.e. check if installed
check_installed_packages() {
    local manifest="$1"
    local pkglist="$2"
    local error_not_installed="$3"
    local ret=0
    for p in $pkglist; do
        if ! grep -q "^$p " "$manifest"; then
            [ "$error_not_installed" = 1 ] \
               && bberror "Required TOOL not installed in image: $p"
            ret=1
         fi
    done
    return $ret
}

# post processing function checking for default tools
verify_image_tools() {
    local ret=0
    local manifest="${IMAGE_MANIFEST}"
    local release="${OMNECT_RELEASE_IMAGE}"
    local tools="${OMNECT_DEVEL_TOOLS}"
    local relhint=""

    # something to be checked at all?
    [ "$tools" ] || return 0

    [ "$release" = 1 ] && relhint="release "
    bbnote "NOTE: checking for OMNECT_DEVEL_TOOLS in ${relhint}image ..."
    bbnote "[$tools]"

    set -- ${tools}
    if [ $# -gt 0 ]; then
        if [ "$release" = 1 ]; then
            if check_installed_packages "$manifest" "$tools" 0; then
                bbwarn 'OMNECT_DEVEL_TOOLS are contained in image!'
                bbwarn "[$tools]"
                ret=1
            fi
        else
            if ! check_installed_packages "$manifest" "$tools" 1; then
                bbwarn 'OMNECT_DEVEL_TOOLS are missing in image!'
                bbwarn "[$tools]"
                ret=1
            fi
        fi
    fi
    if [ $ret != 0 ]; then
        bberror 'TOOLS check failed!'
    fi
    return $ret
}

IMAGE_POSTPROCESS_COMMAND:append = ";verify_image_tools"
