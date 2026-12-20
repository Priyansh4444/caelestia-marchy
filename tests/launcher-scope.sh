#!/usr/bin/env bash
# Integration test for a running Omarchy session with Quickshell and a systemd user manager.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d /tmp/caelestia-scope.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
cp -rT "$repo/quickshell/caelestia" "$tmp"
mkdir -p "$tmp"/{data/applications,state/caelestia,config/caelestia,"work dir"}

cat > "$tmp/shell.qml" <<'QML'
import Quickshell
import QtQuick
import qs.modules.launcher.services

ShellRoot {
    settings.watchFiles: false

    Component.onCompleted: { DesktopEntries.applications; Apps; }
    Timer {
        interval: 250
        running: true
        repeat: true
        onTriggered: {
            const entries = ["benchapp", "benchterm"].map(id => DesktopEntries.byId(id));
            if (!entries.every(e => Apps.list.some(row => row.entry === e)))
                return;
            if (!entries.every(e => e?.command[0] === Quickshell.shellDir + "/check"))
                return;
            stop();
            for (const entry of entries)
                Apps.launch(entry);
            quitTimer.start();
        }
    }
    Timer { id: quitTimer; interval: 750; onTriggered: Qt.quit() }
    Timer { running: true; interval: 5000; onTriggered: Qt.quit() }
}
QML

cat > "$tmp/check" <<'SH'
#!/usr/bin/env bash
set -eu
dir=$(dirname "$0")
[[ -z ${MALLOC_CONF:-} && "$PWD" == "$dir/work dir" ]]
[[ $# == 2 && "$2" == 'two words' ]]
for ((i=0; i<100; i++)); do
    if [[ -e "$dir/shell-exited" ]]; then
        cat /proc/self/cgroup > "$dir/$1.scope"
        exit 0
    fi
    sleep 0.05
done
exit 1
SH
cat > "$tmp/term" <<'SH'
#!/usr/bin/env bash
set -eu
dir=$(dirname "$0")
[[ "$1" == "$dir/assets/wrap_term_launch.sh" ]]
touch "$dir/wrapped"
exec "$@"
SH
chmod +x "$tmp/term" "$tmp/check"
printf '{"general":{"apps":{"terminal":["%s/term"]}}}\n' "$tmp" > "$tmp/config/caelestia/shell.json"
for id in benchapp benchterm; do
    terminal=false
    if [[ $id == benchterm ]]; then terminal=true; fi
    cat > "$tmp/data/applications/$id.desktop" <<DESKTOP
[Desktop Entry]
Name=$id
Type=Application
Exec=$tmp/check $id "two words" %U
Terminal=$terminal
Path=$tmp/work dir
DESKTOP
done

systemd-run --user --wait --collect --quiet --pipe \
    --setenv="XDG_CONFIG_HOME=$tmp/config" --setenv="XDG_DATA_HOME=$tmp/data" \
    --setenv="XDG_STATE_HOME=$tmp/state" --setenv=MALLOC_CONF=narenas:2 \
    --setenv=__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json \
    --setenv="QML_IMPORT_PATH=${QML_IMPORT_PATH:-$HOME/.local/opt/caelestia-arrowlake/qml}" \
    -- qs --no-color -p "$tmp"
touch "$tmp/shell-exited"
for ((i=0; i<50; i++)); do
    if [[ -s "$tmp/benchapp.scope" && -s "$tmp/benchterm.scope" ]]; then break; fi
    sleep 0.05
done
test -f "$tmp/wrapped"
for id in benchapp benchterm; do
    grep -E '/app-graphical\.slice/[^/]+\.scope$' "$tmp/$id.scope"
done
! cmp -s "$tmp/benchapp.scope" "$tmp/benchterm.scope"
