pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool ready: false
    // Set when the host backend could not be run or answered with something
    // that is not the capability document. Without it a missing or broken
    // binary leaves the UI waiting on "checking…" forever.
    property bool probeFailed: false
    property string probeError: ""
    property string packageManager: ""
    property string init: ""
    property var snapshots: ({ "supported": false, "reason": "" })
    property var aur: ({ "supported": false, "reason": "" })
    property var users: ({ "supported": false, "reason": "" })

    function capability(name) {
        if (name === "snapshots")
            return root.snapshots;
        if (name === "aur")
            return root.aur;
        if (name === "users")
            return root.users;
        return null;
    }

    function supports(name) {
        var cap = root.capability(name);
        return root.ready && cap !== null && cap.supported === true;
    }

    function reason(name) {
        var cap = root.capability(name);
        return cap && cap.reason ? String(cap.reason) : "";
    }

    Process {
        command: ["omarchy-settings-host", "capabilities"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                probeFailed = false;
                probeError = "";
                try {
                    const value = JSON.parse(text);
                    root.packageManager = String(value.packageManager || "");
                    root.init = String(value.init || "");
                    root.snapshots = value.snapshots || ({ "supported": false, "reason": "" });
                    root.aur = value.aur || ({ "supported": false, "reason": "" });
                    root.users = value.users || ({ "supported": false, "reason": "" });
                    root.ready = root.packageManager !== "" && root.init !== "";
                } catch (e) {
                    root.failProbe();
                }
            }
        }
        onExited: (code) => {
            if (code !== 0 && !root.ready)
                root.failProbe();
        }
    }

    function failProbe() {
        const reason = probeError !== ""
            ? probeError
            : "The Omarchy Settings host backend did not answer: omarchy-settings-host is missing or failed to run.";
        probeFailed = true;
        probeError = reason;
        ready = false;
        packageManager = "";
        init = "";
        snapshots = ({ "supported": false, "reason": reason });
        aur = ({ "supported": false, "reason": reason });
        users = ({ "supported": false, "reason": reason });
    }
}
