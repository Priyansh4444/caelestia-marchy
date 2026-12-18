#!/usr/bin/env bash
set -euo pipefail

# Build patched Caelestia 2.6.0 C++ QML plugins natively for the host CPU
# (e.g. -march=arrowlake on Intel Core Ultra 7 255H) without sudo or touching /usr/lib.

repo_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ver="2.6.0"
prefix="${CAELESTIA_PLUGIN_PREFIX:-$HOME/.local/opt/caelestia-arrowlake}"
workdir="${CAELESTIA_BUILD_DIR:-$HOME/.local/src/caelestia-build}"
tarball="$workdir/caelestia-shell-v${ver}.tar.gz"
src="$workdir/caelestia-shell-v${ver}"
arch_flags="${ARCH_FLAGS:--march=native -mtune=native}"

mkdir -p "$workdir"
if [[ ! -f "$tarball" ]]; then
    echo "Downloading caelestia-shell v${ver} ..."
    curl -fsSL -o "$tarball" \
        "https://github.com/caelestia-dots/shell/releases/download/v${ver}/caelestia-shell-v${ver}.tar.gz"
fi

rm -rf "$src"
tar -xzf "$tarball" -C "$workdir"
patch -d "$src" -p1 < "$repo_dir/patches/caelestia-shell-2.6.0-perf.patch"

cmake -S "$src" -B "$src/build-native" -G Ninja \
    -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DINSTALL_QMLDIR=qml \
    -DENABLE_MODULES=plugin \
    -DVERSION="$ver" \
    -DDISTRIBUTOR="caelestia-marchy (native)" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_CXX_FLAGS="$arch_flags -fno-semantic-interposition" \
    -DCMAKE_INTERPROCEDURAL_OPTIMIZATION_RELEASE=ON \
    -DCMAKE_SHARED_LINKER_FLAGS="-Wl,-O1,--as-needed,-z,now" \
    -DCMAKE_MODULE_LINKER_FLAGS="-Wl,-O1,--as-needed,-z,now"

cmake --build "$src/build-native" -j"$(nproc)"
rm -rf "$prefix"
cmake --install "$src/build-native"

echo "Installed native Caelestia plugins to $prefix/qml"
echo "Enable via systemd drop-in: Environment=QML_IMPORT_PATH=%h/.local/opt/caelestia-arrowlake/qml"
