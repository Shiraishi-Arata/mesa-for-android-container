#!/usr/bin/env bash
set -euo pipefail
export TMPDIR=/tmp

if (( EUID != 0 )); then
   printf 'Run inside the chroot as root.\n' >&2
   exit 1
fi
if [[ $(uname -m) != aarch64 ]]; then
   printf 'This package targets AArch64; current architecture: %s\n' "$(uname -m)" >&2
   exit 1
fi

package=$(realpath -- "${1:?Usage: install.sh PACKAGE.tar.gz}")
[[ -f $package ]]
if [[ -f $package.sha256 ]]; then
   (cd -- "$(dirname -- "$package")" && sha256sum -c -- "$(basename -- "$package.sha256")")
else
   printf 'No checksum file; skipping verification for %s\n' "$package" >&2
fi

backup_root=/var/backups/panvk-chromium
mkdir -p -- "$backup_root"
backup_dir=$(mktemp -d "$backup_root/$(date -u +%Y%m%dT%H%M%SZ).XXXXXX")
manifest="$backup_dir/package-files"
existing="$backup_dir/preexisting-files"
added="$backup_dir/added-files"

tar -tzf "$package" | while IFS= read -r entry; do
   entry=${entry#./}
   [[ -z $entry || $entry == */ ]] && continue
   if [[ $entry == /* || $entry == *..* || $entry != usr/* ]]; then
      printf 'Unsafe package entry: %s\n' "$entry" >&2
      exit 1
   fi
   printf '%s\n' "$entry"
done > "$manifest"

while IFS= read -r entry; do
   if [[ -e /$entry || -L /$entry ]]; then
      printf '%s\n' "$entry"
   fi
done < "$manifest" > "$existing"
comm -23 "$manifest" "$existing" > "$added"
tar -cpf "$backup_dir/preexisting.tar" -C / -T "$existing"
[[ ! -f /etc/environment ]] || cp -a /etc/environment "$backup_dir/environment"
printf '%s\n' "$package" > "$backup_dir/package-path"

tar -xzf "$package" -C /

environment_tmp=$(mktemp)
if [[ -f /etc/environment ]]; then
   awk '/^# BEGIN panvk-chromium$/{skip=1; next} /^# END panvk-chromium$/{skip=0; next} !skip' \
      /etc/environment > "$environment_tmp"
fi
cat >> "$environment_tmp" <<'EOF'
# BEGIN panvk-chromium
MESA_LOADER_DRIVER_OVERRIDE=zink
GALLIUM_DRIVER=zink
# Avoid stale per-stage CSF descriptor tables (Minecraft/UI corruption).
PANVK_CSF_DESC_DIRTY=0
VK_DRIVER_FILES=/usr/share/vulkan/icd.d/panfrost_icd.aarch64.json
# END panvk-chromium
EOF
cat "$environment_tmp" > /etc/environment
rm -f -- "$environment_tmp"
ldconfig

printf 'Installed. Backup: %s\n' "$backup_dir"
printf 'Start a new login session before launching the desktop or Chromium.\n'
