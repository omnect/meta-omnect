# The generated .bb sets S = "${WORKDIR}/git", which do_qa_unpack rejects.
# Restore the oe-core default; this .inc is included after that assignment.
S = "${UNPACKDIR}/${BP}"

LICENSE = "MIT | Apache-2.0"

LIC_FILES_CHKSUM = "\
    file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302 \
    file://${COMMON_LICENSE_DIR}/Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10 \
"
INSANE_SKIP:${PN} += "already-stripped"

# The features and build.rs read machine settings.
PACKAGE_ARCH = "${MACHINE_ARCH}"

inherit omnect_os_init_features
CARGO_FEATURES:append = "${@','.join(d.getVar('OMNECT_OS_INIT_FEATURES').split())}"
CARGO_BUILD_FLAGS += "--features ${CARGO_FEATURES}"

# Read by build.rs for flash mode 1; a variable a machine does not set is not
# exported and becomes None in the build.
export OMNECT_PART_OFFSET_UBOOT_ENV1
export OMNECT_PART_OFFSET_UBOOT_ENV2
export OMNECT_PART_SIZE_UBOOT_ENV
export OMNECT_PART_SIZE_DATA
export BOOTLOADER_SEEK

# Read by build.rs for flash mode 2.
export OMNECT_USER_ID

do_install:append() {
    mv ${D}${bindir}/omnect-os-init ${D}/init
    rmdir ${D}${bindir} ${D}${exec_prefix}

    if [ -n "${OMNECT_EARLY_MODULES}" ]; then
        install -d ${D}${sysconfdir}/omnect/early-modules.d
        printf '%s\n' ${OMNECT_EARLY_MODULES} > ${D}${sysconfdir}/omnect/early-modules.d/omnect.conf
    fi
}
FILES:${PN} += "init"

# The init reads the module list from the rootfs, so the rootfs image installs
# this package.
PACKAGES =+ "${PN}-early-modules"
FILES:${PN}-early-modules = "${sysconfdir}/omnect/early-modules.d"
