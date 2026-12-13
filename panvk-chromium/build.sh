#!/usr/bin/env bash
set -euo pipefail

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
build_dir=${BUILD_DIR:-"$source_dir/build-panvk-chromium"}
package_dir=${PACKAGE_DIR:-"$source_dir/panvk-chromium/packages"}
stage_dir="$build_dir/stage"

if [[ ${1:-} == --deps ]]; then
   ID=unknown
   # shellcheck disable=SC1091
   [[ ! -r /etc/os-release ]] || . /etc/os-release
   case "$ID" in
      debian|ubuntu)
         export DEBIAN_FRONTEND=noninteractive
         apt-get update
         apt-get install -y build-essential meson ninja-build pkg-config bison flex \
            python3-mako python3-yaml python3-venv libdrm-dev libx11-dev libx11-xcb-dev \
            libxcb1-dev libxcb-dri3-dev libxcb-present-dev libxcb-sync-dev \
            libxcb-xfixes0-dev libxcb-shm0-dev libxcb-glx0-dev \
            libxcb-randr0-dev libxshmfence-dev libxext-dev libxfixes-dev \
            libxxf86vm-dev libxrandr-dev libglvnd-dev libwayland-dev libwayland-egl-backend-dev \
            x11proto-gl-dev wayland-protocols libexpat1-dev zlib1g-dev libzstd-dev \
            llvm-dev clang libclang-dev spirv-tools
         ;;
      arch|archlinux|archarm)
         pacman -Syyu --noconfirm
         pacman -S --noconfirm base-devel meson ninja pkgconf bison flex \
            python-mako python-yaml python-pip libdrm libx11 libxcb \
            libxshmfence libxext libxfixes libxxf86vm libxrandr libglvnd \
            wayland xorgproto wayland-protocols expat zlib zstd llvm clang \
            spirv-tools spirv-llvm-translator
         ;;
      *)
         printf 'Unsupported distribution for --deps: %s\n' "$ID" >&2
         exit 1
         ;;
   esac

   llvm_major=$(llvm-config --version)
   llvm_major=${llvm_major%%.*}
   if (( llvm_major < 18 )); then
      printf 'PanVK requires LLVM 18 or newer; found LLVM %s.\n' "$llvm_major" >&2
      exit 1
   fi
   if [[ $ID == debian || $ID == ubuntu ]]; then
      apt-get install -y "libllvmspirvlib-${llvm_major}-dev"
   fi
fi

meson_version=$(meson --version)
if [[ $(printf '%s\n' "$meson_version" 1.4 | sort -V | head -n1) != 1.4 ]]; then
   if [[ ${1:-} != --deps ]]; then
      printf 'Mesa requires Meson 1.4 or newer; found %s. Run with --deps.\n' \
         "$meson_version" >&2
      exit 1
   fi
   python3 -m venv "$build_dir/.meson-venv"
   "$build_dir/.meson-venv/bin/pip" install 'meson>=1.4,<2'
   export PATH="$build_dir/.meson-venv/bin:$PATH"
fi

options=(
   --prefix=/usr
   -Dbuildtype=release
   -Db_ndebug=true
   -Dplatforms=x11,wayland
   -Dgallium-drivers=zink,llvmpipe
   -Dvulkan-drivers=panfrost
   -Dpanfrost-kmds=kbase
   -Dpanfrost-rust=false
   -Degl=enabled
   -Dopengl=true
   -Dgles1=disabled
   -Dgles2=enabled
   -Dglvnd=enabled
   -Dglx=dri
   -Dgbm=enabled
   -Dxlib-lease=disabled
   -Dgallium-va=disabled
   -Dgallium-mediafoundation=disabled
   -Dvulkan-layers=
   -Dintel-rt=disabled
   -Dmicrosoft-clc=disabled
   -Dllvm=enabled
   -Dvalgrind=disabled
   -Dbuild-tests=false
   -Dlibunwind=disabled
   -Dlmsensors=disabled
   -Dandroid-libbacktrace=disabled
)

if [[ -f "$build_dir/meson-private/coredata.dat" ]]; then
   meson setup --reconfigure "$build_dir" "$source_dir" "${options[@]}"
else
   meson setup "$build_dir" "$source_dir" "${options[@]}"
fi

ninja -C "$build_dir"
ninja -C "$build_dir" src/compiler/glsl/glsl_compiler
"$source_dir/panvk-chromium/test-compiler.sh" \
   "$build_dir/src/compiler/glsl/glsl_compiler"
rm -rf -- "$stage_dir"
DESTDIR="$stage_dir" meson install --no-rebuild -C "$build_dir"

mkdir -p -- "$package_dir"
revision=$(git -c safe.directory="$source_dir" -C "$source_dir" rev-parse --short=12 HEAD)
package="$package_dir/panvk-chromium_${revision}_$(uname -m).tar.gz"
tar --sort=name --numeric-owner --owner=0 --group=0 \
   -czf "$package" -C "$stage_dir" .
package_name=$(basename -- "$package")
(cd -- "$package_dir" && sha256sum -- "$package_name" > "$package_name.sha256")
printf '%s\n' "$package"
