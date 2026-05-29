#!/bin/bash

set -Eeuo pipefail
trap 'printf "[ERROR] Error on line %s: %s\n" "$LINENO" "$BASH_COMMAND" >&2' ERR

###############################################################################
# INITIALIZATION - SETS VARIABLES AND SUCH
###############################################################################
script_initialize() {
# Absolute path of this script. This makes the script run from everywhere and still get all the paths right.
lb_work_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Refuse execution when located in base_config_for_debian_livebuild.
if [[ "$(basename "${lb_work_dir}")" == "base_config_for_debian_livebuild" ]]; then
    printf "[ERROR] This script may not be run from the base_config_for_debian_livebuild directory.\n" >&2
    printf "[ERROR] Copy the base configuration to a working directory first.\n" >&2
    exit 1
fi

log_file="${lb_work_dir}/generate_live_iso.log"
exec > >(tee -i "${log_file}")
exec 2>&1

# Check if this script is run with sudo.
# If this script is run without sudo or by root, quit.
if [[ "$(ps -o comm= -p "${PPID}")" != "sudo" ]]; then
    printf "Please run this script directly via sudo.\n" >&2
    exit 1
fi

# Check if the script is run by root and warn if so.
if [[ ! -d "/home/${SUDO_USER}" ]]; then
    printf "IT APPEARS YOU ARE TRYING TO RUN THIS SCRIPT FROM A ROOT SHELL.\n"
	printf "Please run this script directly via sudo as a normal user.\n"
	exit 1
fi

# Rsync command and user home directory path.
 rsync_cmd=(
    rsync
    -aihu
    --mkpath
)

# Detect and set current user and group.
 real_user="${SUDO_USER}"
 user_home="$(getent passwd "${real_user}" | cut -d: -f6)"
 user_group="${real_user}:${real_user}"

# Grab the desktop variant of the personalized livecd (LXQT or KDE) from the auto/config file.
# This is only used in the final name of the generated ISO.
 image_name=$(grep '^IMAGE_NAME=' auto/config | cut -d'"' -f2)
 desktop="${image_name##*-}"

# DEBUG / SETTINGS INFO STUFF
printf "[INFO] ##### SETTINGS ######\n"
printf "[INFO] Desktop: %s\n" "${desktop}"
printf "[INFO] Default rsync command: %s\n" "${rsync_cmd[*]}"
printf "[INFO] User home directory: %s\n" "${user_home}"
printf "[INFO] Livebuild work directory: %s\n" "${lb_work_dir}"
printf "[INFO] Owner of resulting ISO: %s\n" "${user_group}"
printf "[INFO] #####################\n\n"

while true; do
	read -rp "Are these settings okay? (y/n):" answer

	case "${answer}" in
    	y|Y) printf "\n"
    		 break
    		 ;;
    	n|N)
        	printf "Quitting...\n"
        	exit 1
        	;;
    	*)
        	printf "Please type 'y' or 'n'.\n"
        	continue
        	;;
	esac
done
}

###############################################################################
# COPY USER & SYSTEM FILES FOR INCLUSION ON LIVECD
###############################################################################
script_copy_files() {
# First check if target directory includes.chroot_after_packages exists.
 target_dir="${lb_work_dir}/config/includes.chroot_after_packages"

if [[ ! -d "${target_dir}" ]]; then
    printf "[ERROR] Directory not found: %s\n" "${target_dir}" >&2
    exit 1
fi

# Remove all files in the includes.chroot_after_packages directory except etc/calamares and /etc/skel/Desktop
# They will be recopied from the running system later on.
# Remove everything except /etc
find "${target_dir}" -mindepth 1 -maxdepth 1 \
    ! -name etc \
    -exec rm -rf -- {} +

# Remove everything in /etc except calamares and skel
find "${target_dir}/etc" -mindepth 1 -maxdepth 1 \
    ! -name calamares \
    ! -name skel \
    -exec rm -rf -- {} +

# Remove everything in /etc/skel except Desktop
find "${target_dir}/etc/skel" -mindepth 1 -maxdepth 1 \
    ! -name Desktop \
    -exec rm -rf -- {} +

# Update desktop and system configuration files.
printf -- "\n[INFO] Copying user and system configuration files for inclusion on livecd...\n"

# Fetch the user and system config files list.
source "$lb_work_dir/config_files_to_copy_list_${desktop}.list"

# This function goes through the livecd_user_system_config_files array
# and copies them to the correct folders for usage in the livecd.
for item in "${livecd_user_system_config_files[@]}"; do
    IFS='|' read -r src dest <<< "${item}"
    full_src="${src}"
    full_dest="${lb_work_dir}/config/includes.chroot_after_packages/${dest}"
    printf "[INFO]  Copying %s -> %s\n" "${full_src}" "${full_dest}"

    if [[ -e "${full_src}" ]]; then
        "${rsync_cmd[@]}" "${full_src}" "${full_dest}" > /dev/null
    else
        printf "\n[WARN]  File missing: %s\n" "${full_src}"
    fi
done

# This tries to copy the kernel config file stored in /etc/usr/src/kernel.config.
# This is the directory I usually back up a working kernel config in.
# This file gets overwritten by the most recent working kernel config in the
# most recent kernel source directory right after this step, if it exists.
# But if I did not yet configure a new kernel, and this file exists, it gets carried over to
# the new installations.
kernel_config_backup=$(find /usr/src -maxdepth 2 -type f -path '/usr/src/kernel.config' | sort -V | tail -n1)

if [[ -n "${kernel_config_backup}" ]]; then
    printf "[INFO] Found newest kernel config: %s\n" "${kernel_config_backup}"
    printf "[INFO]  Copying to %s...\n" "${lb_work_dir}/config/includes.chroot_after_packages/usr/src/kernel.config"
    "${rsync_cmd[@]}" "${kernel_config_backup}" "${lb_work_dir}/config/includes.chroot_after_packages/usr/src/kernel.config" > /dev/null
fi

# Copy the user kernel config (if available) to ./config/includes.chroot_after_packages/root/
# So that the user (me) can simply install kernel sources and copy over config and recompile a custom kernel. Yay!
printf "\n[INFO] Looking for custom kernel config in /usr/src/linux-source-*\n"

 kernel_config_mostrecent=$(find /usr/src -maxdepth 2 -type f -path '/usr/src/linux-source-*/.config' | sort -V | tail -n1)

if [[ -n "${kernel_config_mostrecent}" ]]; then
    printf "[INFO] Found newest kernel config: %s\n" "${kernel_config_mostrecent}"
    printf "[INFO]  Copying to %s...\n" "${lb_work_dir}/config/includes.chroot_after_packages/usr/src/kernel.config"
    "${rsync_cmd[@]}" "${kernel_config_mostrecent}" "${lb_work_dir}/config/includes.chroot_after_packages/usr/src/kernel.config" > /dev/null
else
    printf "[WARN] No kernel config found.\n"
fi
}

###############################################################################
# BUILD THE LIVECD
###############################################################################
script_run_livebuild() {
# Run live-build processes.
printf "\n"
printf "[INFO] Starting livecd building process...\n\n\n"
lb clean && lb config && lb build
printf "\n\n\n"
printf "[INFO] Livecd building process completed!\n"
}

###############################################################################
# MOVE THE RESULTING ISO AND CORRECT OWNERSHIP
###############################################################################
script_move_iso() {
# Move iso to lower directory and set owner of iso to user who started sudo.
printf "[INFO] Moving iso to parent directory and setting owner of iso to %s...\n" "${user_group}"
datetime=$(date +%Y%m%d_%H%M%S);

shopt -s nullglob
iso_files=( *.iso )
shopt -u nullglob
if (( ${#iso_files[@]} != 1 )); then
    printf "[ERROR] Expected exactly one ISO file, but none were found.\n"
	printf "[ERROR] Did the live-build process finish correctly?\n"
	printf "[ERROR] Quitting...\n"
    exit 1
fi

mv "${iso_files[0]}" "../debian-personal-livecd-${desktop}-amd64-${datetime}.hybrid.iso"
chown "${user_group}" ../*.iso

printf "[HURRAY] All done!\n"
}

script_initialize
script_copy_files
script_run_livebuild
script_move_iso
