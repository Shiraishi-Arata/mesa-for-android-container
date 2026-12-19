# PanVK + Zink Chromium stack

Reproducible Mesa build for AArch64 Android chroots using Termux:X11. This is a
complete driver stack, not a Chromium command-line workaround.

## Changes relative to `dev/mali-main`

- Implement OpenGL ES `GL_EXT_shader_texture_lod`, including all eight Lod/Grad
  overloads. Zink already supplies the underlying texture operations.
- Connect EGL kopper `get_sync_values` to the existing kopper/Present
  implementation. Previously EGL advertised `EGL_CHROMIUM_sync_control` but the
  kopper vtable left its callback empty.
- Initialize shared X11 screen resources for kopper and use RandR for GLX
  refresh-rate queries when XFree86 VidMode is unavailable.
- Populate Kopper's X11 fallback texture when pixmap DMA-BUF import fails;
  advertising DMA-BUF support does not guarantee that every pixmap imports.
- Disable PanVK's per-stage CSF descriptor-dirty optimization by default in
  the installer. It leaves stale descriptor tables in Minecraft and Plasma on
  the affected Mali-G610 stack; `PANVK_CSF_DESC_DIRTY=1` re-enables it.
- Always request the kbase tiler-heap OOM exception handler when creating a
  queue group. It was previously disabled for the two-group layout, allowing
  tiler-heap exhaustion to terminate the group instead of growing the heap.
- Do not latch recoverable `BASE_GPU_QUEUE_GROUP_QUEUE_ERROR_FAULT` CSF
  notifications as fatal device loss. Fatal, timeout, and tiler-heap OOM
  notifications still mark the device lost.
- Build PanVK, Zink, EGL, GLX, OpenGL, and OpenGL ES together. The upstream
  PanVK-only archive does not build the layers containing these fixes.
- Use Mesa's supported release configuration. LTO is intentionally not used:
  this Mesa tree rejects it unless `allow-broken-lto` is enabled.

These changes do not make chroot or Zink zero-copy and do not promise native
Android driver performance. PanVK executes Vulkan on Mali; Zink translates
OpenGL to Vulkan; Termux:X11 presents the result. Benchmark before applying any
additional tuning.

## Build on the target distribution

Run inside an AArch64 Debian/Ubuntu or Arch Linux chroot. Matching the target
distribution and userspace is required; do not install an Ubuntu-built archive
in Debian or an Arch Linux archive in a Debian-based distribution. The
build needs LLVM 18 or newer and the matching `libllvmspirvlib` development
package. Debian 12's stock LLVM 16 is insufficient; install a newer matching
LLVM toolchain or upgrade the target OS before building.

```sh
cd mesa-for-android-container
sudo panvk-chromium/build.sh --deps
```

The `--deps` path uses `apt-get` on Debian/Ubuntu and `pacman` on Arch Linux.

The archive and SHA-256 file are written to `panvk-chromium/packages/`. If the
`.sha256` file is present, the installer verifies it; otherwise it prints a
warning and continues without checksum verification. Set `BUILD_DIR` or
`PACKAGE_DIR` to override the output locations. `CFLAGS` and
`CXXFLAGS` may be set for a device-specific build; keep the defaults for a
portable AArch64 package.

For a Debian 13 ARM64 build without compiling on the phone, push the
`custom/panvk-chromium` branch to the fork. The push triggers **Build PanVK
Chromium stack**, which compiles and runs the compiler tests, then uploads
`panvk-chromium-debian-trixie-aarch64` and
`panvk-chromium-archlinux-aarch64`. Rerun it from **Actions → Build PanVK
Chromium stack → Run workflow**.

For an x86_64 frontend-only check:

```sh
meson setup build-native \
  -Dbuildtype=release -Dplatforms= -Dgallium-drivers=zink \
  -Dvulkan-drivers= -Dopengl=true -Dgles1=disabled -Dgles2=enabled \
  -Degl=disabled -Dglx=disabled -Dgbm=disabled -Dllvm=disabled \
  -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled \
  -Dandroid-libbacktrace=disabled -Dbuild-tests=false -Dtools=glsl
ninja -C build-native src/compiler/glsl/glsl_compiler
panvk-chromium/test-compiler.sh
```

## Install and roll back

Close Chromium and the desktop first. Install inside the chroot as root:

```sh
panvk-chromium/install.sh panvk-chromium/packages/panvk-chromium_REVISION_aarch64.tar.gz
```

The installer:

1. Validates package entries and verifies the checksum when `.sha256` is
   present; otherwise warns and continues without verification.
2. Saves overwritten files and the file manifest under
   `/var/backups/panvk-chromium/`.
3. Installs into `/usr` and refreshes the linker cache.
4. Selects PanVK + Zink in `/etc/environment` between marked lines.

Start a new login session after installation. To restore the exact backup made
by an installation:

```sh
panvk-chromium/uninstall.sh /var/backups/panvk-chromium/BACKUP_DIRECTORY
```

## Verify on the device

Install runtime test dependencies:

```sh
apt-get install -y build-essential pkg-config libegl-dev libgles2-mesa-dev libglx-dev libx11-dev
```

With Termux:X11 running and `DISPLAY` set, run:

```sh
panvk-chromium/test-device.sh
```

Success prints the actual GL renderer, passes all shader overloads, prints
nonzero `UST`/`MSC`/`SBC` sync values, and validates EGL and GLX refresh rates.
A sync failure after these changes means the X server did not return a valid
Present MSC event; that is outside PanVK.
Do not hide it by disabling extensions or substituting fabricated timestamps.

Development verification passed on x86_64 under Xvfb with Zink/lavapipe: the GL
extension and all overloads compiled, invalid stage/disabled cases were
rejected, and EGL sync control returned a nonzero MSC. This exercises the same
frontend code but is not a Mali/PanVK hardware validation. Xvfb advertises a
zero refresh rate, so refresh-rate checks require a server with a real mode.

## Recorded Mali validation

Validated on Debian 13 with a Mali-G610 MC4 at commit `81f91153ab89`:

- OpenGL ES 3.2 Zink/PanVK compiled every Lod/Grad overload without GL version
  overrides and returned valid EGL sync values.
- EGL and GLX both returned `984375/49558`, matching the server's current
  19.86 Hz RandR mode. An earlier mode reported 59.92 Hz; Mesa preserves the
  server's value rather than substituting 60 Hz.
- OpenCode/Electron produced no texture-LOD, sync-values, or MSC-rate errors.
  Its unrelated Electron deprecation warning remains.

One paired `glmark2 --size 1280x720 -b terrain:duration=10` sample measured 57
points / 58 FPS on the previous stack and 56 points / 57 FPS on commit
`d2135394c7fe`. This shows no demonstrated performance improvement or
regression; it is not a statistically useful benchmark. A later Termux:X11
refresh-mode change prevented another fair comparison.

For future performance comparisons, use the same Chromium workload and
`glmark2` / `vkmark` versions at the same resolution and RandR mode. Record
median FPS, frame-time variance, renderer strings, Termux:X11 version, and the
exact Mesa commit.

## KDE Plasma X11 launchers

The installer configures Zink/PanVK in `/etc/environment`, but a desktop
launcher can override it. Do not combine this package with
`LIBGL_ALWAYS_SOFTWARE=1`, `GALLIUM_DRIVER=llvmpipe`, or
`LIBGL_KOPPER_DISABLE=true`: this package builds Zink, not the Gallium
llvmpipe/swrast fallback. Roll back to the distribution Mesa packages if
software-only GL is required.

For hardware Plasma, preserve the installer environment, select OpenGL for
QtQuick, and remove stale software/version overrides:

```sh
unset LIBGL_ALWAYS_SOFTWARE LIBGL_KOPPER_DISABLE
unset MESA_GL_VERSION_OVERRIDE MESA_GLSL_VERSION_OVERRIDE
export MESA_LOADER_DRIVER_OVERRIDE=zink
export GALLIUM_DRIVER=zink
export VK_DRIVER_FILES=/usr/share/vulkan/icd.d/panfrost_icd.aarch64.json
export QT_QUICK_BACKEND=opengl
```

On Mali-G610 (v10), kbase incremental rendering is enabled by default. It
recovers from tiler-heap exhaustion instead of terminating the queue group and
losing the Vulkan device. `PANVK_KBASE_TILER_IR=0` restores the old behavior.
Keep the driver default on other architectures unless it has been validated;
in particular, the upstream notes report a first-submit hang with this override
on v14.

On Mali-G610 (v10), periodic tiler-heap renewal is disabled by default. Each
Vulkan queue commits one maximum-size heap (400 chunks, 400 MiB) upfront and
skips spare pre-creation, avoiding translation faults observed in heap growth
and replacement under sustained graphics load. This increases steady memory
use. Restore periodic renewal with `PANVK_KBASE_HEAP_RENEW_INTERVAL=128` and
`PANVK_KBASE_HEAP_RENEW_WORK=65536`; this also restores the fault risk.
`PANVK_KBASE_HEAP_CHUNKS=<initial>,<max>` overrides sizing, but smaller fixed
heaps are not reliable for the heavy Create Aeronautics workload.

When using nested Termux/Android launchers, change every `GPU=${GPU:-soft}`
default to `GPU=${GPU:-zink}`. Changing only one layer still passes `soft` to
the next layer. KWin compositing may remain disabled; Plasma's QtQuick renderer
can still use OpenGL independently.

Validated on a second Debian 13 / Mali-G610 MC4 device at commit `81f91153ab89`:
`eglinfo -B` exited successfully for X11, surfaceless, and device platforms;
GLX reported direct, accelerated OpenGL 4.6; Plasma ran with
`QT_QUICK_BACKEND=opengl`; and no DRI2-screen, drisw, QtQuick-software-fallback,
or QOpenGLContext errors remained. One 1280x720 terrain sample measured 88
points / 89 FPS. The X11 root capture showed the Plasma desktop and the glmark2
window rendering on PanVK.
