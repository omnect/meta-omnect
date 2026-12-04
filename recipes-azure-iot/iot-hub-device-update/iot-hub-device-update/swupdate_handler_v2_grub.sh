#!/bin/bash

# Copyright (c) Microsoft Corporation.
# Licensed under the MIT License.

# Copyright (c) conplement AG
# Licensed under the MIT License.

# Ensure that getopt starts from first option if ". <script.sh>" was used.
OPTIND=1

ret_val=0

# Ensure we dont end the user's terminal session if invoked from source (".").
if [[ $0 != "${BASH_SOURCE[0]}" ]]; then
    ret='return'
else
    ret='exit'
fi

# Output formatting.

# Log level: 0=debug, 1=info, 2=warning, 3=error, 4=none
log_level=1

warn() { echo -e "\033[1;33mWarning:\033[0m $*" >&2; }

error() { echo -e "\033[1;31mError:\033[0m $*" >&2; }

header() { echo -e "\e[4m\e[1m\e[1;32m$*\e[0m"; }

bullet() { echo -e "\e[1;34m*\e[0m $*"; }

# Log debug prefix - blue
log_debug_pref="\033[1;30m[D]\033[0m"

# Log info prefix - blue
log_info_pref="\033[1;34m[I]\033[0m"

# Log warning prefix - yellow
log_warn_pref="\033[1;33m[W]\033[0m"

# Log error prefix - red
log_error_pref="\033[1;31m[E]\033[0m"

#
# Files and Folders information
#
workfolder=
output_file=/var/log/aduc-logs/swupdatehandlerv2.output
log_file=/var/log/aduc-logs/swupdatehandlerv2.log
swupdate_log_file=/var/log/aduc-logs/swupdate.log
result_file=/var/log/aduc-logs/swupdatehandlerv2.result

#
# Following files are based on the how the Yocto Refererence Image was built.
# This value can be replaced in this script, or specify in import manifest (handlerProperties) as needed.
#
software_version_file="/etc/sw-versions"
public_key_file="/usr/share/swupdate/public.pem"

#
# For install and apply, the --image-file <image_file_name> option must be specified.
#
image_file=""

# holds the image of the last successful install in this boot: apply writes the bootloader only of
# that image, after its rootfs was written
install_done_file="/tmp/omnect-update-installed"

#
# Device Update specific arguments
#
check_is_installed=
check_is_installable=
installed_criteria=
do_download_action=
do_install_action=
do_apply_action=
do_cancel_action=

restart_to_apply=yes
restart_agent_to_apply=

#
# Remaining aguments and parameters
#
PARAMS=

#
# Output, Logs, and Result helper functions.
#
_timestamp=

# SWUpdate doesn't support everything necessary for the dual-copy or A/B update strategy.
# Here we figure out the current OS partition and then set some environment variables
# that we use to tell swupdate which partition to target.
if [[ $(readlink -f /dev/omnect/rootCurrent) == $(readlink -f /dev/omnect/rootA) ]]; then
    selection="stable,copy2"
    update_part=3
else
    selection="stable,copy1"
    update_part=2
fi

update_timestamp() {
    # See https://man7.org/linux/man-pages/man1/date.1.html
    _timestamp="$(date +'%Y/%m/%d:%H%M%S')"
}

log_debug() {
    if [ $log_level -gt 0 ]; then
        return
    fi
    log "$log_debug_pref" "$@"
}

log_info() {
    if [ $log_level -gt 1 ]; then
        return
    fi
    log "$log_info_pref" "$@"
}

log_warn() {
    if [ $log_level -gt 2 ]; then
        return
    fi
    log "$log_warn_pref" "$@"
}

log_error() {
    if [ $log_level -gt 3 ]; then
        return
    fi
    log "$log_error_pref" "$@"
}

log() {
    update_timestamp
    if [ -z $log_file ]; then
        echo -e "[$_timestamp]" "$@" >&1
    else
        echo "[$_timestamp]" "$@" >> $log_file
    fi
}

output() {
    update_timestamp
    if [ -z $output_file ]; then
        echo "[$_timestamp]" "$@" >&1
    else
        echo "[$_timestamp]" "$@" >> "$output_file"
    fi
}

result() {
    # NOTE: don't insert timestamp in result file.
    if [ -z $result_file ]; then
        echo "$@" >&1
    else
        echo "$@" > "$result_file"
    fi
}

#
# Helper function for creating extended result code that indicates
# errors from this script.
# Note: these error range (0x30101000 - 0x30101fff) a free to use.
#
# Usage: make_swupdate_handler_erc error_value result_variable
#
# e.g.
#         error_code=20
#         RESULT=0
#         make_swupdate_handler_erc RESULT $error_code
#         echo $RESULT
#
#  (RESULT is 0x30101014)
#
make_swupdate_handler_erc() {
    local base_erc=0x30101000
    local -n res=$2 # name reference
    res=$((base_erc + $1))
}

# usage: make_aduc_result_json $resultCode $extendedResultCode $resultDetails <out param>
# shellcheck disable=SC2034
make_aduc_result_json() {
    local -n res=$4 # name reference
    res="{\"resultCode\":$1, \"extendedResultCode\":$2,\"resultDetails\":\"$3\"}"
}

#
# Usage
#
print_help() {
    echo ""
    echo "Usage: <script-file-name>.sh [options...]"
    echo ""
    echo ""
    echo "Device Update reserved argument"
    echo "==============================="
    echo ""
    echo "--action-is-installed                     Perform 'is-installed' check."
    echo "                                          Check whether the selected component [or primary device] current states"
    echo "                                          satisfies specified 'installedCriteria' data."
    echo "--installed-criteria                      Specify the Installed-Criteria string."
    echo ""
    echo "--action-download                         Perform 'download' aciton."
    echo "--action-install                          Perform 'install' action."
    echo "--action-apply                            Perform 'apply' action."
    echo "--action-cancel                           Perform 'cancel' action."
    echo ""
    echo "--restart-to-apply                        Request the host device to restart when applying update to this component."
    echo "--restart-agent-to-apply                  Request the DU Agent to restart when applying update to this component."
    echo ""
    echo "File and Folder information"
    echo "==========================="
    echo ""
    echo "--work-folder             A work-folder (or sandbox folder)."
    echo "--swu-file, --image-file  An image file (.swu) file to install. Needed by install and apply."
    echo "--output-file             An output file."
    echo "--log-file                A log file."
    echo "--swupdate-log-file       A file contains output from swupdate tool."
    echo "--result-file             A file contain ADUC_Result data (in JSON format)."
    echo "--software-version-file   A file contain image version number."
    echo "--public-key-file         A public key file for signature validateion."
    echo "                          See InstallUpdate() function for more details."
    echo ""
    echo "--log-level <0-4>         A minimum log level. 0=debug, 1=info, 2=warning, 3=error, 4=none."
    echo "-h, --help                Show this help message."
    echo ""
    echo "Example:"
    echo ""
    echo "Scenario: is-installed check"
    echo "========================================"
    echo "    <script> --log-level 0 --action-is-installed --intalled-criteria 1.0"
    echo ""
    echo "Scenario: perform install action"
    echo "================================"
    echo "    <script> --log-level 0 --action-install --intalled-criteria 1.0 --swu-file example-device-update.swu --work-folder <sandbox-folder>"
    echo ""
}

log "Log begin:"
output "Output begin:"

#
# Parsing arguments
#
while [[ $1 != "" ]]; do
    case $1 in

    #
    # Device Update specific arguments.
    #
    --action-download)
        shift
        do_download_action=yes
        ;;

    --action-install)
        shift
        log_info "Will runscript as 'installer' script."
        do_install_action=yes
        ;;

    --action-apply)
        shift
        do_apply_action=yes
        ;;

    --restart-to-apply)
        shift
        restart_to_apply=yes
        ;;

    --restart-agent-to-apply)
        shift
        restart_agent_to_apply=yes
        ;;

    --action-cancel)
        shift
        do_cancel_action=yes
        ;;

    --action-is-installed)
        shift
        check_is_installed=yes
        ;;

    --action-is-installable)
        shift
        check_is_installable=yes
        ;;

    --installed-criteria)
        shift
        if [[ -z $1 || $1 == -* ]]; then
            error "--installed-criteria requires an installedCriteria parameter."
            $ret 1
        fi
        installed_criteria="$1"
        shift
        ;;

    #
    # Update artifacts
    #
    --swu-file)
        shift
        if [[ -z $1 || $1 == -* ]]; then
            error "--swu-file parameter is mandatory."
            $ret 1
        fi
        image_file="$1"
        echo "swu file (image_file): $image_file"
        shift
        ;;

    --work-folder)
        shift
        if [[ -z $1 || $1 == -* ]]; then
            error "--work-folder parameter is mandatory."
            $ret 1
        fi
        workfolder="$1"
        echo "work folder: $workfolder"
        shift
        ;;

    #
    # Output-related arguments.
    #
    # --out-file <file_path>, --result-file <file_path>, --log-file <file_path>
    #
    --output-file)
        shift
        if [[ -z $1 || $1 == -* ]]; then
            error "--out-file parameter is mandatory."
            $ret 1
        fi
        output_file="$1"

        #
        #Create output file path.
        #
        # Delete existing log.
        rm -f -r "$output_file"
        # Create dir(s) recursively (include filename, well remove it in the following line...).
        mkdir -p "$output_file"
        # Delete leaf-dir (w)
        rm -f -r "$output_file"

        shift
        ;;

    --result-file)
        shift
        if [[ -z $1 || $1 == -* ]]; then
            error "--result-file parameter is mandatory."
            $ret 1
        fi
        result_file="$1"
        #
        #Create result file path.
        #
        # Delete existing log.
        rm -f -r "$result_file"
        # Create dir(s) recursively (include filename, well remove it in the following line...).
        mkdir -p "$result_file"
        # Delete leaf-dir (w)
        rm -f -r "$result_file"
        shift
        ;;

    --software-version-file)
        shift
        if [[ -z $1 || $1 == -* ]]; then
            error "--software-version-file parameter is mandatory."
            $ret 1
        fi
        software_version_file="$1"
        shift
        ;;

    --image-file)
        shift
        if [[ -z $1 || $1 == -* ]]; then
            error "--image-file parameter is mandatory."
            $ret 1
        fi
        image_file="$1"
        shift
        ;;

    --public-key-file)
        shift
        if [[ -z $1 || $1 == -* ]]; then
            error "--public-key-file parameter is mandatory."
            $ret 1
        fi
        public_key_file="$1"
        shift
        ;;

    --log-file)
        shift
        if [[ -z $1 || $1 == -* ]]; then
            error "--log-file parameter is mandatory."
            $ret 1
        fi
        log_file="$1"
        shift
        ;;

    --swupdate-log-file)
        shift
        if [[ -z $1 || $1 == -* ]]; then
            error "--swupdate-log-file parameter is mandatory."
            $ret 1
        fi
        swupdate_log_file="$1"
        shift
        ;;

    --log-level)
        shift
        if [[ -z $1 || $1 == -* ]]; then
            error "--log-level parameter is mandatory."
            $ret 1
        fi
        log_level=$1
        shift
        ;;

    -h | --help)
        print_help
        $ret 0
        ;;

    *) # preserve positional arguments
        PARAMS="$PARAMS $1"
        shift
        ;;
    esac
done

#
# Device Update related functions.
#

#
# A helper function that evaluates whether an update is currently installed on the target,
# based on 'installedCriteria'.
#
# Usage: is_installed $installedCriteria $imageVersionFile <out resultCode> <out extendedResultCode> <out resultDetails>
#
# shellcheck disable=SC2034
function is_installed() {
    local -n rc=$3  # name reference for resultCode
    local -n erc=$4 # name reference for extendedResultCode
    local -n rd=$5  # name reference for resultDetails

    if ! [[ -f $2 ]]; then
        rc=0
        make_swupdate_handler_erc 100 erc
        rd="Image version file name is empty."
    elif [[ $1 == "" ]]; then
        rc=0
        make_swupdate_handler_erc 101 erc
        rd="Installed criteria is empty."
    else
        {
            grep "^$1$" "$software_version_file"
        }

        grep_res=$?

        if [[ $grep_res -eq "0" ]]; then
            rc=900
        else
            rc=901
        fi
        erc=0
        rd=""
    fi
}

#
# A helper function that compares two software versions.
#
# version number schema:
# - based on Major.Minor.Patch.Buildnumber
# - based only on digits
#
# If version1 newer than version2           -> return 1
# If version1 older than version2           -> return 2
# If version1 equal version2                -> return 3
# Illegal format in version1 or version2    -> return 0
#
# Usage: version_comp $version1 $version2
#
# shellcheck disable=SC2034
function version_comp () {

    # regex: four groups, dot separated, only digits, remove leading 0
    # e.g. https://regex101.com/r/rhe1hM/1
    local regex='^0*([0-9]+)\.0*([0-9]+)\.0*([0-9]+)\.0*([0-9]+)$'
    local -a v1
    local -a v2

    if [[ "$1" =~ $regex ]]
    then
        v1=("${BASH_REMATCH[@]}")
    else
        return 0        # version format illegal
    fi
    if [[ "$2" =~ $regex ]]
    then
        v2=("${BASH_REMATCH[@]}")
    else
        return 0        # version format illegal
    fi

    for ((i=1; i<=4; i++))
    do
        if ((v1[i] > v2[i]))
        then
            return 1    # newer
        fi
        if ((v1[i] < v2[i]))
        then
            return 2    # older
        fi
    done
    return 3            # same
}

#
# A helper function that evaluates whether an update is installable based on sofware version comparison on the target.
#
# Usage: is_installable $installedCriteria $software_version_file <out resultCode> <out extendedResultCode> <out resultDetails>
#
# shellcheck disable=SC2034
function is_installable() {
    local -n rc=$3  # name reference for resultCode
    local -n erc=$4 # name reference for extendedResultCode
    local -n rd=$5  # name reference for resultDetails
    local current_version=$(awk '{print $2; exit}' $software_version_file)
    local new_version=$(awk '{print $2; exit}' <<< "$1")

    if ! [[ -f $2 ]]; then
        rc=0
        make_swupdate_handler_erc 100 erc
        rd="Image version file name is empty."
    elif [[ $1 == "" ]]; then
        rc=0
        make_swupdate_handler_erc 101 erc
        rd="Installed criteria is empty."
    else
        {
            version_comp $new_version $current_version
        }
        comp_res=$?

        if [[ $comp_res -eq "1" ]]; then
            rc=1    # software version is higher, that's OK!
            erc=0
            rd=""
        elif [[ $comp_res -eq "2" ]]; then
            rc=0    # software version is older
            make_swupdate_handler_erc 202 erc
            rd="Image not installable. Downgrade not allowed!"
        elif [[ $comp_res -eq "3" ]]; then
            rc=0    # software version is equal
            make_swupdate_handler_erc 203 erc
            rd="Image not installable. Software already installed!"
        else
            rc=0    # version format illegal
            make_swupdate_handler_erc 200 erc
            rd="Image not installable. Illegal version format!"
        fi
    fi
}

#
# Example implementation of 'IsInstalled' function, for the reference Yocto Image.
#
# Design Goal:
#   Determine whether the specified 'installedCriteria' (parameter $1) is met.
#
#   'installedCriteria' is a combination of os name and a version number of the image (generated by DU Yocto internal build pipeline).
#   This version is saved in $software_version_file.
#
# Expected resultCode:
#     ADUC_Result_Failure = 0,
#     ADUC_Result_IsInstalled_Installed = 900,     /**< Succeeded and content is installed. */
#     ADUC_Result_IsInstalled_NotInstalled = 901,  /**< Succeeded and content is not installed */
#
CheckIsInstalledState() {
    log_info "IsInstalledTask(\"$1\"), adu-version path:\"$software_version_file\""

    local local_rc=2
    local local_erc=3
    local local_rd="4"
    local aduc_result=""

    # Evaluates installedCriteria string.
    is_installed "$1" "$software_version_file" local_rc local_erc local_rd

    make_aduc_result_json "$local_rc" "$local_erc" "$local_rd" aduc_result

    # Show output.
    output "Result:" "$aduc_result"

    # Write ADUC_Result to result file.
    result "$aduc_result"
}

#
# Implementation of 'IsInstallable' function, for an omnect-os image.
#
# Design Goal:
#   Determine whether the specified 'installedCriteria' (parameter $1) is met.
#
#   'installedCriteria' is a combination of os name and a version number of the image.
#   The version number must be newer compared to the target version to be installable.
#
# Expected resultCode:
#     ADUC_Result_Failure = 0,
#     ADUC_Result_Success = 1,     /**< Succeeded and content can be installed. */
#
CheckIsInstallableState() {
    log_info "IsInstallableTask(\"$1\"), adu-version path:\"$software_version_file\""

    local local_rc=2
    local local_erc=3
    local local_rd="4"
    local aduc_result=""

    # Evaluates installedCriteria string.
    is_installable "$1" "$software_version_file" local_rc local_erc local_rd

    make_aduc_result_json "$local_rc" "$local_erc" "$local_rd" aduc_result

    # Show output.
    output "Result:" "$aduc_result"

    # Write ADUC_Result to result file.
    result "$aduc_result"
}

#
# Example implementation of 'DownloadUpdateArtifacts' function, for the reference Yocto Image.
#
# This fuction is no-op since no additional files are required for this update.
#
DownloadUpdateArtifacts() {
    log_info "DownloadUpdateArtifacts called"

    # Return ADUC_Result_Download_Success (500), no extended result code, no result details.
    make_aduc_result_json 500 0 "" aduc_result

    # Show output.
    output "Result:" "$aduc_result"

    # Write ADUC_Result to result file.
    result "$aduc_result"

    $ret $ret_val
}

#
# InstallUpdate:
# Copies a 'firmware.json' to component's folder (properties.path).
#
InstallUpdate() {
    log_info "InstallUpdate called"

    resultCode=0
    extendedResultCode=0
    resultDetails=""
    ret_val=1

    #
    # Note: we could simulate 'component off-line' scenario here.
    #

    # Check whether the component is already installed the specified update...
    is_installed "$installed_criteria" "$software_version_file" resultCode extendedResultCode resultDetails

    is_installed_ret=$?

    # a refused or failed install must not leave the marker of an earlier one for apply. /tmp has the
    # sticky bit, so a marker of another user, e.g. root after a manual install, cannot be removed.
    if ! rm -f "${install_done_file}"; then
        resultCode=0
        make_swupdate_handler_erc 303 extendedResultCode
        resultDetails="Cannot remove ${install_done_file}: remove it as its owner or reboot."
        log_error "$resultDetails"
    elif [[ $is_installed_ret -ne 0 ]]; then
        # is_installed functin failed to execute.
        resultCode=0
        make_swupdate_handler_erc "$is_installed_ret" extendedResultCode
        resultDetails="Internal error in 'is_installed' function."
    elif [[ $resultCode == 0 ]]; then
        # Failed to determine whether the update has been installed or not.
        # Return current ADUC_Result
        echo "Failed to determine wehther the update has been installed or not."
    elif [[ $resultCode -eq 901 ]] && { [[ -f /tmp/omnect-bootloader-update ]] || [[ "$(sudo bootloader_env.sh get omnect_os_bootpart)" == "${update_part}" ]] || [[ "$(sudo bootloader_env.sh get omnect_validate_update_part)" == "${update_part}" ]]; }; then
        # a switch to the update partition is pending: writing it again would leave no complete rootfs to
        # boot if this install or its validation fails. Finish the switch and reboot; the agent then checks
        # the deployment again on the new rootfs. Without the marker the update partition is already
        # selected, directly or for the trial boot.
        if [[ ! -f /tmp/omnect-bootloader-update ]] || SwitchToUpdatePart; then
            resultCode=605
            extendedResultCode=0
            resultDetails="Switch to the update partition pending: reboot before installing another update."
            log_info "$resultDetails"
        else
            resultCode=0
            make_swupdate_handler_erc 300 extendedResultCode
            if [[ "$(sudo bootloader_env.sh get omnect_os_bootpart)" == "${update_part}" ]]; then
                resultDetails="Switch to the update partition pending, but it failed: reboot before installing another update."
            else
                resultDetails="Bootloader updated, but the new rootfs is not selected: do not reboot, the current rootfs may not start with the new bootloader."
            fi
            log_error "$resultDetails"
        fi
        ret_val=0
    elif [[ $resultCode -eq 901 ]]; then
        # Not installed.

        # install an update.
        echo "Installing update." >> "${log_file}"
        # keep the backup of the first attempt in this boot: it holds the args of the current rootfs. A
        # missing file means no args, like in omnect_extra_bootargs.sh, and is backed up as an empty one.
        if [[ ! -f /tmp/omnect_extra_bootargs_omnect.backup ]]; then
            if [ -f /boot/omnect_extra_bootargs_omnect ]; then
                cp /boot/omnect_extra_bootargs_omnect /tmp/omnect_extra_bootargs_omnect.backup
            else
                : > /tmp/omnect_extra_bootargs_omnect.backup
            fi || rm -f /tmp/omnect_extra_bootargs_omnect.backup
        fi
        if [[ ! -f /tmp/omnect_extra_bootargs_omnect.backup ]]; then
            resultCode=0
            make_swupdate_handler_erc 301 extendedResultCode
            resultDetails="Failed to back up /boot/omnect_extra_bootargs_omnect."
            log_error "$resultDetails"
        elif [[ -f $image_file ]]; then

            # Note: Swupdate can use a public key to validate the signature of an image.
            #
            # Here is how we generated the private key for signing the image
            # and how we generated that public key file used to validate the image signature.
            #
            # Generated RSA private key with password using command:
            # openssl genrsa -aes256 -passout file:priv.pass -out priv.pem
            #
            # Generated RSA public key from private key using command:
            # openssl rsa -in ${WORKDIR}/priv.pem -out ${WORKDIR}/public.pem -outform PEM -pubout

            ret_val=255
            if [[ ${public_key_file} != "" ]]; then
                swupdate -v -i "${image_file}" -k "${public_key_file}" -e ${selection} &>> "${swupdate_log_file}" && \
                    swupdate -v -i "${image_file}" -k "${public_key_file}" -e stable,kernelargs &>> "${swupdate_log_file}"
                ret_val=$?
            fi

            if [[ $ret_val -eq 0 ]] && ! readlink -f "${image_file}" > "${install_done_file}"; then
                resultCode=0
                make_swupdate_handler_erc 304 extendedResultCode
                resultDetails="Cannot write ${install_done_file}."
            elif [[ $ret_val -eq 0 ]]; then
                resultCode=600
                extendedResultCode=0
                resultDetails=""
            else
                resultCode=0
                make_swupdate_handler_erc "$ret_val" extendedResultCode
                resultDetails="SWUpdate command failed."
            fi
        else
            echo "Image file ${image_file} was not found." >> "${log_file}"
            resultCode=0
            # ADUC_ERC_SWUPDATE_HANDLER_INSTALL_FAILURE_IMAGE_FILE_NOT_FOUND (0x202)
            extendedResultCode=$((0x30100202))
            resultDetails="Image file ${image_file} was not found."
        fi
        ret_val=0
    else
        # Installed.
        log_info "It appears that this component already installed the specified update."
        resultCode=603
        extendedResultCode=0
        resultDetails="Already installed."
        ret_val=0
    fi

    # Prepare ADUC_Result json.
    make_aduc_result_json "$resultCode" "$extendedResultCode" "$resultDetails" aduc_result

    # Show output.
    output "Result:" "$aduc_result"

    # Write ADUC_Result to result file.
    result "$aduc_result"

    $ret $ret_val
}

#
# Performs steps to finalize the update.
#
ApplyUpdate() {
    log_info "Applying update..."

    ret_val=0
    resultCode=0
    extendedResultCode=0
    resultDetails=""

    echo "Applying." >> "${log_file}"

    # with the marker the bootloader was already written in this boot: only the switch is left
    if [ ! -f "/tmp/omnect-bootloader-update" ]; then
        if [[ ! -f "${image_file}" ]]; then
            ret_val=1
            # ADUC_ERC_SWUPDATE_HANDLER_INSTALL_FAILURE_IMAGE_FILE_NOT_FOUND (0x202)
            extendedResultCode=$((0x30100202))
            resultDetails="Apply needs --swu-file with the image of the install."
        elif [[ ! -f "${install_done_file}" ]] || [[ "$(< "${install_done_file}")" != "$(readlink -f "${image_file}")" ]]; then
            ret_val=1
            make_swupdate_handler_erc 302 extendedResultCode
            resultDetails="No successful install of this image in this boot: run install before apply."
        else
            InstallBootloader
            ret_val=$?
            [[ $ret_val -eq 0 ]] || resultDetails="Failed to update the bootloader."
        fi
    fi

    if [[ $ret_val -eq 0 ]] && [ -f "/tmp/omnect-bootloader-update" ]; then
        # the bootloader cannot be rolled back, so the update is not validated: switch directly
        SwitchToUpdatePart
        ret_val=$?
        [[ $ret_val -eq 0 ]] || resultDetails="Cannot complete the switch to the update partition."
        echo "use omnect_os_bootpart environment" >> "${log_file}"
    elif [[ $ret_val -eq 0 ]]; then
        # bootargs handling
        # normally we would use omnect_extra_bootargs.sh here, but as long as we have to support updates from releases prior to 5.0.16 where it isn't available, the logic has to be implemented here directly.
        # TODO: switch to omnect_extra_bootargs.sh once no supported release is older than 5.0.16 (updates from 5.0.9 on dehndetect)
        current_bootargs="$(sudo bootloader_env.sh get omnect_extra_bootargs)"
        new_bootargs="$(< /boot/omnect_extra_bootargs_omnect) $(< /boot/omnect_extra_bootargs_custom)"
        new_bootargs="$(echo ${new_bootargs} | awk '{$1=$1};1')" # remove possibly trailing space
        if [ "${current_bootargs}" != "${new_bootargs}" ]; then
            if [ -n "${new_bootargs}" ]; then
                sudo bootloader_env.sh set omnect_validate_extra_bootargs "${new_bootargs}"
            else
                sudo bootloader_env.sh set omnect_validate_extra_bootargs "#noargs"
            fi
            ret_val=$?
        else
            # a value left by an earlier attempt would otherwise be applied on the trial boot
            sudo bootloader_env.sh unset omnect_validate_extra_bootargs
            ret_val=$?
        fi

        # Set the bootloader environment variable
        # to tell the bootloader to boot into the update partition.
        if [[ $ret_val -eq 0 ]]; then
            sudo bootloader_env.sh set omnect_validate_update_part $update_part
            ret_val=$?
            echo "use omnect_validate_update_part environment" >> "${log_file}"
        fi
        [[ $ret_val -eq 0 ]] || resultDetails="Cannot set update partition."
    fi

    if [[ $ret_val -eq 0 ]]; then

        log_info "restart_to_apply=$restart_to_apply"
        log_info "restart_agent_to_apply=$restart_agent_to_apply"

        if [[ ${restart_to_apply} == "yes" ]]; then
            log_info "Returning ADUC_Result_Apply_RequiredImmediateReboot(705)"
            resultCode=705
        elif [[ ${restart_agent_to_apply} == "yes" ]]; then
            log_info "Returning ADUC_Result_Apply_RequiredImmediateAgentRestart(707)"
            resultCode=707
        else
            log_info "Returning ADUC_Result_Apply_Success(700)"
            resultCode=700
        fi
        extendedResultCode=0
        resultDetails=""
    else
        resultCode=0
        [[ $extendedResultCode -ne 0 ]] || make_swupdate_handler_erc "$ret_val" extendedResultCode
        log_error "$resultDetails"
    fi

    # Prepare ADUC_Result json.
    aduc_result=""
    make_aduc_result_json "$resultCode" "$extendedResultCode" "$resultDetails" aduc_result

    # Show output.
    output "Result:" "$aduc_result"

    # Write ADUC_Result to result file.
    result "$aduc_result"

    $ret $ret_val
}

#
# Writes the bootloader of the image if its version differs from the installed one. The sw-description
# hook creates /tmp/omnect-bootloader-update if an update is needed, else
# /tmp/omnect-bootloader-update-not-necessary; swupdate then fails because there is nothing to install.
#
InstallBootloader() {
    local rc

    [[ -n "${public_key_file}" ]] || return 255
    # workaround for update from image without set bootloader version
    [ -f /boot/EFI/BOOT/omnect_bootloader_version ] || echo > /boot/EFI/BOOT/omnect_bootloader_version
    rm -f /tmp/omnect-bootloader-update-not-necessary
    swupdate -v -i "${image_file}" -k "${public_key_file}" -e stable,bootloader &>> "${swupdate_log_file}"
    rc=$?
    if [ ${rc} -ne 0 ] && [ -f "/tmp/omnect-bootloader-update-not-necessary" ]; then
        rm /tmp/omnect-bootloader-update-not-necessary
        return 0
    elif [ ${rc} -ne 0 ]; then
        # the hook creates the marker before the bootloader is written, so without this a failed write
        # would make CancelUpdate() switch to the new rootfs
        rm -f /tmp/omnect-bootloader-update
    elif [ ! -f "/tmp/omnect-bootloader-update-not-necessary" ]; then
        # the bootloader was written: switch without validation even if the hook did not create the marker
        touch /tmp/omnect-bootloader-update
    fi
    return ${rc}
}

#
# Boots the new rootfs with its bootargs from now on, without validation. Used if the bootloader was
# updated: it cannot be rolled back and must not boot the current rootfs again. The partition is set
# first and the other steps run even if one fails: the new rootfs with the old args is the lesser failure.
#
SwitchToUpdatePart() {
    local bootargs rc

    sudo bootloader_env.sh set omnect_os_bootpart ${update_part} || return
    sudo bootloader_env.sh set omnect_bootloader_updated 1
    rc=$?
    bootargs="$(< /boot/omnect_extra_bootargs_omnect) $(< /boot/omnect_extra_bootargs_custom)"
    bootargs="$(echo ${bootargs} | awk '{$1=$1};1')" # remove possibly trailing space
    if [ "$(sudo bootloader_env.sh get omnect_extra_bootargs)" != "${bootargs}" ]; then
        if [ -n "${bootargs}" ]; then
            sudo bootloader_env.sh set omnect_extra_bootargs "${bootargs}" || rc=$?
        else
            sudo bootloader_env.sh unset omnect_extra_bootargs || rc=$?
        fi
    fi
    return $rc
}

RestoreOmnectBootargsFile() {
    local tmp="/boot/omnect_extra_bootargs_omnect.tmp"

    # copy to a temp file and rename it over the target, so a power loss never leaves a truncated file behind
    cp "${1}" "${tmp}" && sync && mv "${tmp}" /boot/omnect_extra_bootargs_omnect && sync && return 0
    local rc=$?
    rm -f "${tmp}"
    return $rc
}

#
# Restores the omnect bootargs of the current rootfs saved by InstallUpdate() and reverts the env
# change of ApplyUpdate(). The file is restored even without ApplyUpdate(): InstallUpdate() already
# overwrote it. The file is restored even if the env change cannot be reverted: otherwise the current
# rootfs boots with the new args.
#
RestoreBootargs() {
    local backup="/tmp/omnect_extra_bootargs_omnect.backup"
    local rc

    [ -f "${backup}" ] || return 0

    sudo bootloader_env.sh unset omnect_validate_extra_bootargs
    rc=$?

    # leave /boot untouched if install failed before changing it; a missing file was backed up as an empty one
    if [ -f /boot/omnect_extra_bootargs_omnect ]; then
        cmp -s "${backup}" /boot/omnect_extra_bootargs_omnect || RestoreOmnectBootargsFile "${backup}" || rc=$?
    elif [ -s "${backup}" ]; then
        RestoreOmnectBootargsFile "${backup}" || rc=$?
    fi
    return $rc
}

#
# Cancel current update.
#
CancelUpdate() {
    log_info "CancelUpdate called"

    echo "Cancelling update." >> "${log_file}"
    rm -f "${install_done_file}"
    resultCode=0
    extendedResultCode=0
    resultDetails=""
    ret_val=

    if [[ -f "/tmp/omnect-bootloader-update" ]]; then
        # ApplyUpdate() wrote the bootloader, but the switch may have failed: complete the update instead
        # of leaving the new bootloader with the current rootfs
        log_info "bootloader was updated: cancel not possible, switching to the new rootfs"
        echo "Complete update." >> "${log_file}"
        SwitchToUpdatePart
        ret_val=$?
        resultCode=801
        if [[ $ret_val -eq 0 ]]; then
            resultDetails="Bootloader was updated: cancel not possible, switched to the new rootfs"
        else
            make_swupdate_handler_erc "$ret_val" extendedResultCode
            resultDetails="Bootloader was updated: cancel not possible, failed to switch to the new rootfs"
        fi
    else
        echo "Revert update." >> "${log_file}"
        # deselect the update partition before the current bootargs are restored
        resultDetails="Failed to unset omnect_validate_update_part"
        sudo bootloader_env.sh unset omnect_validate_update_part
        ret_val=$?
        if [[ $ret_val -eq 0 ]]; then
            resultDetails="Failed to restore omnect_extra_bootargs"
            RestoreBootargs
            ret_val=$?
        fi
        # the marker of another user is left behind in /tmp: a later apply would still accept the install
        if [[ $ret_val -eq 0 ]] && [[ -e "${install_done_file}" ]]; then
            ret_val=303
            resultDetails="Cannot remove ${install_done_file}: remove it as its owner or reboot."
        fi

        if [[ $ret_val -eq 0 ]]; then
            resultCode=800
            resultDetails=""
        else
            resultCode=801
            make_swupdate_handler_erc "$ret_val" extendedResultCode
        fi
    fi
    ret_val=0

    make_aduc_result_json "$resultCode" "$extendedResultCode" "$resultDetails" aduc_result

    # Show output.
    output "Result:" "$aduc_result"

    # Write ADUC_Result to result file.
    result "$aduc_result"

    $ret $ret_val
}

#
# Main
#
if [ -n "$check_is_installed" ]; then
    CheckIsInstalledState "$installed_criteria"
    exit $ret_val
fi

if [ -n "$check_is_installable" ]; then
    CheckIsInstallableState "$installed_criteria"
    exit $ret_val
fi

if [ -n "$do_download_action" ]; then
    DownloadUpdateArtifacts
    exit $ret_val
fi

if [ -n "$do_install_action" ]; then
    InstallUpdate
    exit $ret_val
fi

if [ -n "$do_apply_action" ]; then
    ApplyUpdate
    exit $ret_val
fi

if [ -n "$do_cancel_action" ]; then
    CancelUpdate
    exit $ret_val
fi

$ret $ret_val
