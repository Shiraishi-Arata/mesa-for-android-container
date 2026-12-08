#!/usr/bin/env bash
set -euo pipefail
export TMPDIR=/tmp

if (( EUID != 0 )); then
   printf 'Run inside the chroot as root.\n' >&2
   exit 1
fi

backup_dir=$(realpath -- "${1:?Usage: uninstall.sh BACKUP_DIRECTORY}")
for file in package-files preexisting-files added-files preexisting.tar; do
   [[ -f $backup_dir/$file ]] || { printf 'Invalid backup: %s\n' "$backup_dir" >&2; exit 1; }
done

while IFS= read -r entry; do
   [[ $entry != /* && $entry != *..* && $entry == usr/* ]] || exit 1
   rm -f -- "/$entry"
done < "$backup_dir/added-files"
tar -xpf "$backup_dir/preexisting.tar" -C /
if [[ -f /etc/environment ]]; then
   environment_tmp=$(mktemp)
   awk '/^# BEGIN panvk-chromium$/{skip=1; next} /^# END panvk-chromium$/{skip=0; next} !skip' \
      /etc/environment > "$environment_tmp"
   cat "$environment_tmp" > /etc/environment
   rm -f -- "$environment_tmp"
fi
ldconfig
printf 'Restored files from %s. Start a new login session.\n' "$backup_dir"
