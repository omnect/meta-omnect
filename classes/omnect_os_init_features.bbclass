#
#  Cargo features of omnect-os-init and the files they need in the initramfs
#
#  omnect-os-init builds with OMNECT_OS_INIT_FEATURES. The initramfs image
#  runs omnect_os_init_check_runtime_deps, so a build fails when a tool the
#  init calls for these features is missing from the image. A layer adds
#  features to OMNECT_OS_INIT_FEATURES, so the check sees them too.
#

OMNECT_PART_TABLE ??= "gpt"

# core and flash-mode-1 are default features of the crate. Without rtc, the
# init has no reliable clock, and flash mode 3 cannot check TLS certificates.
OMNECT_OS_INIT_FEATURES = "\
    core \
    flash-mode-1 \
    factory-reset \
    ${OMNECT_PART_TABLE} \
    ${@bb.utils.contains('MACHINE_FEATURES', 'efi', 'grub', 'uboot', d)} \
    ${@bb.utils.filter('DISTRO_FEATURES', 'resize-data persistent-var-log flash-mode-2 flash-mode-3', d)} \
    ${@'flash-mode-2-direct' if bb.utils.contains('DISTRO_FEATURES', 'flash-mode-2', True, False, d) and d.getVar('OMNECT_FLASH_MODE_2_DIRECT_FLASHING') == '1' else ''} \
    ${@bb.utils.contains('OMNECT_RELEASE_IMAGE', '1', 'release-image', '', d)} \
    ${@bb.utils.filter('MACHINE_FEATURES', 'rtc', d)} \
    ${@'early-modules' if d.getVar('OMNECT_EARLY_MODULES') else ''} \
"

# Keep in step with the "Runtime Dependencies" table in the omnect-os-init
# README: the *_CMD and *_SOURCE constants in its source, plus the fsck
# helpers and the files the called tools need.
#
# Each entry is <condition>:<path>. The condition is a "+"-joined list of
# features that all have to be enabled; "!" negates one. A path in a bin or
# sbin directory has to be an executable file, a path ending in "/" a
# directory, any other path a regular file.
OMNECT_OS_INIT_RUNTIME_DEPS = "\
    core:/sbin/fsck \
    core:/sbin/fsck.ext4 \
    core:/sbin/fsck.vfat \
    core:/sbin/blkid \
    core:/bin/gzip \
    core:/bin/gunzip \
    core:/bin/base64 \
    core:/bin/cp \
    core:/bin/sh \
    !release-image:/bin/bash \
    grub:/bin/grub-editenv \
    uboot:/bin/fw_printenv \
    uboot:/bin/fw_setenv \
    uboot:/etc/fw_env.config \
    factory-reset:/sbin/mkfs.ext4 \
    factory-reset:/sbin/tune2fs \
    factory-reset:/bin/sync \
    resize-data+gpt:/sbin/sgdisk \
    resize-data:/sbin/parted \
    resize-data:/sbin/resize2fs \
    resize-data:/bin/sync \
    flash-mode-1:/sbin/mkfs.ext4 \
    flash-mode-1:/sbin/tune2fs \
    flash-mode-1:/sbin/sfdisk \
    flash-mode-1:/sbin/e2image \
    flash-mode-1+grub:/usr/sbin/fatlabel \
    flash-mode-1+grub:/etc/omnect/grubenv.in \
    flash-mode-1+uboot:/etc/omnect/uboot-env.bin \
    grub:/sbin/efibootmgr \
    flash-mode-2:/sbin/ip \
    flash-mode-2:/sbin/dhcpcd \
    flash-mode-2:/sbin/dropbear \
    flash-mode-2:/usr/bin/scp \
    flash-mode-2:/home/omnect/ \
    flash-mode-3:/sbin/ip \
    flash-mode-3:/sbin/dhcpcd \
    flash-mode-3:/usr/bin/curl \
    flash-mode-3+rtc:/etc/ssl/certs/ca-certificates.crt \
"

# Returns the host path that path in rootfs points to, or None when a part of
# it is missing, a link is broken or links loop. An absolute link target is
# resolved inside rootfs.
def omnect_os_init_resolve(rootfs, path):
    import os

    parts = [p for p in path.split('/') if p]
    resolved = []
    links = 0
    while parts:
        part = parts.pop(0)
        if part == '.':
            continue
        if part == '..':
            if resolved:
                resolved.pop()
            continue
        host = os.path.join(rootfs, *resolved, part)
        if os.path.islink(host):
            links += 1
            if links > 40:
                return None
            target = os.readlink(host)
            if target.startswith('/'):
                resolved = []
            parts = [p for p in target.split('/') if p] + parts
            continue
        if not os.path.exists(host):
            return None
        resolved.append(part)
    return os.path.join(rootfs, *resolved)

def omnect_os_init_condition_met(condition, features):
    for feature in condition.split('+'):
        if feature.startswith('!'):
            if feature[1:] in features:
                return False
        elif feature not in features:
            return False
    return True

python omnect_os_init_check_runtime_deps() {
    import os
    import stat

    rootfs = d.getVar('IMAGE_ROOTFS')
    features = set(d.getVar('OMNECT_OS_INIT_FEATURES').split())
    checked = set()
    errors = []
    for entry in d.getVar('OMNECT_OS_INIT_RUNTIME_DEPS').split():
        if ':' not in entry:
            bb.fatal(f"OMNECT_OS_INIT_RUNTIME_DEPS: entry without condition: {entry}")
        condition, path = entry.split(':', 1)
        if path in checked or not omnect_os_init_condition_met(condition, features):
            continue
        checked.add(path)

        target = omnect_os_init_resolve(rootfs, path)
        if target is None:
            errors.append(f"{path}: missing or broken link")
            continue
        mode = os.stat(target).st_mode
        if path.endswith('/'):
            if not stat.S_ISDIR(mode):
                errors.append(f"{path}: not a directory")
        elif not stat.S_ISREG(mode):
            errors.append(f"{path}: not a regular file")
        elif ('/bin/' in path or '/sbin/' in path) and not mode & 0o111:
            errors.append(f"{path}: not executable")

    if errors:
        bb.fatal("omnect-os-init needs these files in the initramfs "
                 f"(features: {' '.join(sorted(features))}):\n  "
                 + "\n  ".join(errors))
}
