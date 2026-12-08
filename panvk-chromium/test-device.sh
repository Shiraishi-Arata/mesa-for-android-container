#!/usr/bin/env bash
set -euo pipefail

project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
tmp_dir=$(mktemp -d)
trap 'rm -rf -- "$tmp_dir"' EXIT

read -r -a cflags <<< "$(pkg-config --cflags egl glesv2 glx x11)"
read -r -a libs <<< "$(pkg-config --libs egl glesv2 glx x11)"
cc -O2 -Wall -Wextra -Werror "${cflags[@]}" \
   "$project_dir/tests/mesa_smoke.c" -o "$tmp_dir/mesa_smoke" "${libs[@]}"
timeout 20s "$tmp_dir/mesa_smoke" \
   "$project_dir/tests/ext_shader_texture_lod.frag" \
   "$project_dir/tests/ext_shader_texture_grad.vert"
