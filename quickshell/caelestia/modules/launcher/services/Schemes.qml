pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.utils
import qs.modules.launcher

Searcher {
    id: root

    property string currentScheme
    property string currentVariant
    property bool schemesLoaded: false

    function ensureLoaded(): void {
        if (!schemesLoaded && !getSchemes.running) {
            schemesLoaded = true;
            getSchemes.running = true;
        }
    }

    function transformSearch(search: string): string {
        ensureLoaded();
        return search.slice(`${GlobalConfig.launcher.actionPrefix}scheme `.length);
    }

    function selector(item: var): string {
        return `${item.name} ${item.flavour}`;
    }

    function reload(): void {
        currentSchemeFile.reload();
        if (schemesLoaded)
            getSchemes.running = true;
    }

    list: schemes.instances
    useFuzzy: GlobalConfig.launcher.useFuzzy.schemes
    keys: ["name", "flavour"]
    weights: [0.9, 0.1]

    Variants {
        id: schemes

        Scheme {}
    }

    FileView {
        id: currentSchemeFile

        path: `${Paths.state}/scheme.json`
        printErrors: false
        onLoaded: {
            try {
                const data = JSON.parse(text());
                root.currentScheme = `${data.name ?? ""} ${data.flavour ?? ""}`.trim();
                root.currentVariant = data.variant ?? "";
            } catch (e) {
                getCurrentFallback.running = true;
            }
        }
        onLoadFailed: getCurrentFallback.running = true
    }

    Process {
        id: getSchemes

        running: false
        command: ["caelestia", "scheme", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const schemeData = JSON.parse(text);
                const list = Object.entries(schemeData).map(([name, f]) => Object.entries(f).map(([flavour, colours]) => ({
                                name,
                                flavour,
                                colours
                            })));

                const flat = [];
                for (const s of list)
                    for (const f of s)
                        flat.push(f);

                schemes.model = flat.sort((a, b) => String(a.name + a.flavour).localeCompare((b.name + b.flavour)));
            }
        }
    }

    Process {
        id: getCurrentFallback

        running: false
        command: ["caelestia", "scheme", "get", "-nfv"]
        stdout: StdioCollector {
            onStreamFinished: {
                const [name, flavour, variant] = text.trim().split("\n");
                root.currentScheme = `${name} ${flavour}`;
                root.currentVariant = variant;
            }
        }
    }

    component Scheme: QtObject {
        required property var modelData
        readonly property string name: modelData.name
        readonly property string flavour: modelData.flavour
        readonly property var colours: modelData.colours

        function onClicked(list: AppList): void {
            list.screenState.launcher = false;
            Quickshell.execDetached(["caelestia", "scheme", "set", "-n", name, "-f", flavour]);
        }
    }
}
