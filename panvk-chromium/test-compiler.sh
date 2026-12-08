#!/usr/bin/env bash
set -euo pipefail

project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
compiler=${1:-"$project_dir/../build-native/src/compiler/glsl/glsl_compiler"}
tmp_dir=$(mktemp -d)
trap 'rm -rf -- "$tmp_dir"' EXIT

for shader in ext_shader_texture_lod.frag ext_shader_texture_grad.vert; do
   log="$tmp_dir/$shader.log"
   "$compiler" --just-log --version 100 "$project_dir/tests/$shader" >"$log" 2>&1
   if grep -q 'error:' "$log"; then
      cat "$log" >&2
      exit 1
   fi
   printf 'PASS %s\n' "$shader"
done

for shader in ext_shader_texture_lod_disabled.frag ext_shader_texture_lod_vertex.vert; do
   log="$tmp_dir/$shader.log"
   "$compiler" --just-log --version 100 "$project_dir/tests/$shader" >"$log" 2>&1
   if ! grep -q 'error:' "$log"; then
      printf 'FAIL %s compiled but must be rejected\n' "$shader" >&2
      exit 1
   fi
   printf 'PASS %s rejected as required\n' "$shader"
done
