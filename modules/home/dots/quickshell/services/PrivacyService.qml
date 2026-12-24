pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import ".."

// 100% reactive PipeWire privacy monitor (zero polling, zero idle wakeups).
// Tracks active Microphone capture, Camera capture, and Screen Share / Recording
// while filtering out audio visualizers (Cava), output monitors, and loopback noise.
Singleton {
    id: root

    readonly property var allNodes: (Prefs.showPrivacy && Pipewire.nodes && Pipewire.nodes.values)
        ? Pipewire.nodes.values : []
    readonly property var allLinks: (Prefs.showPrivacy && Pipewire.linkGroups && Pipewire.linkGroups.values)
        ? Pipewire.linkGroups.values : []

    function isAudioNode(node) {
        if (!node)
            return false;
        return !!node.audio || ((node.type & PwNodeType.Audio) !== 0);
    }

    function isVideoNode(node) {
        if (!node)
            return false;
        return (node.type & PwNodeType.Video) !== 0;
    }

    function isNoiseApp(node) {
        if (!node)
            return true;
        const props = node.properties || ({});
        if (props["stream.monitor"] === "true" || props["node.virtual"] === "true")
            return true;
        const raw = (
            String(node.name || "") + " " +
            String(props["application.name"] || "") + " " +
            String(props["application.process.binary"] || "") + " " +
            String(props["media.name"] || "")
        ).toLowerCase();
        if (/\b(cava|quickshell|pavucontrol|easyeffects|pw-top|helvum|qpwgraph|peak-detect)\b/.test(raw))
            return true;
        if (raw.indexOf("monitor of ") !== -1 || raw.indexOf("volume control") !== -1)
            return true;
        return false;
    }

    function appLabel(node) {
        if (!node)
            return "";
        const props = node.properties || ({});
        const candidates = [
            props["application.name"],
            node.nickname,
            node.description,
            props["application.process.binary"],
            node.name
        ];
        for (let i = 0; i < candidates.length; i++) {
            const raw = String(candidates[i] || "").trim();
            if (!raw)
                continue;
            const low = raw.toLowerCase();
            if (low === "vesktop") return "Vesktop";
            if (low === "firefox") return "Firefox";
            if (low === "chromium" || low === "chrome") return "Chromium";
            if (low === "obs" || low === "obs-studio") return "OBS Studio";
            if (low === "discord") return "Discord";
            if (low === "steam") return "Steam";
            if (/^input\.loopback/.test(low))
                return HardwareService.recOn ? "Screen Recorder" : "";
            return raw.length > 28 ? (raw.slice(0, 27) + "…") : raw;
        }
        return "Application";
    }

    function uniqueNames(list) {
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const s = String(list[i] || "").trim();
            if (s !== "" && out.indexOf(s) === -1)
                out.push(s);
        }
        return out;
    }

    function feedsOf(streamNode) {
        const out = [];
        const links = root.allLinks;
        for (let i = 0; i < links.length; i++) {
            const g = links[i];
            if (g && g.target === streamNode && g.source)
                out.push(g.source);
        }
        return out;
    }

    function consumersOf(sourceNodes) {
        if (!sourceNodes || sourceNodes.length === 0)
            return [];
        const out = [];
        const links = root.allLinks;
        for (let i = 0; i < links.length; i++) {
            const g = links[i];
            if (g && g.source && g.target && sourceNodes.indexOf(g.source) !== -1) {
                if (!root.isNoiseApp(g.target))
                    out.push(root.appLabel(g.target));
            }
        }
        return out;
    }

    // Candidate audio capture streams (input streams only)
    readonly property var audioCaptureStreams: root.allNodes.filter((n) => {
        return root.isAudioNode(n) && n.isStream && !n.isSink && !root.isNoiseApp(n);
    })

    // Candidate video nodes (cameras & portal screen shares)
    readonly property var videoNodes: root.allNodes.filter((n) => {
        return root.isVideoNode(n);
    })

    readonly property var cameraSourceNodes: root.videoNodes.filter((n) => {
        return (n.type & PwNodeType.Source) !== 0 && /^(v4l2|libcamera)_/.test(String(n.name || ""));
    })

    readonly property var screenSourceNodes: root.videoNodes.filter((n) => {
        return (n.type & PwNodeType.Source) !== 0 && !/^(v4l2|libcamera)_/.test(String(n.name || ""));
    })

    readonly property var trackedNodes: {
        if (!Prefs.showPrivacy)
            return [];
        const list = [];
        for (let i = 0; i < root.audioCaptureStreams.length; i++)
            list.push(root.audioCaptureStreams[i]);
        for (let j = 0; j < root.videoNodes.length; j++) {
            const vn = root.videoNodes[j];
            if ((vn.type & PwNodeType.Stream) !== 0)
                list.push(vn);
        }
        return list;
    }

    // Bind only active capture/video stream nodes so properties["application.name"] populates reactively
    PwObjectTracker {
        objects: root.trackedNodes
    }

    // Active Microphone consumers: stream must be fed by a real non-stream, non-sink input source
    readonly property var micApps: {
        if (!Prefs.showPrivacy)
            return [];
        const names = [];
        const streams = root.audioCaptureStreams;
        for (let i = 0; i < streams.length; i++) {
            const s = streams[i];
            const feeds = root.feedsOf(s);
            let fromHardwareMic = false;
            for (let j = 0; j < feeds.length; j++) {
                const src = feeds[j];
                if (src && !src.isStream && !src.isSink) {
                    fromHardwareMic = true;
                    break;
                }
            }
            if (!fromHardwareMic)
                continue;
            const lbl = root.appLabel(s);
            if (lbl !== "")
                names.push(lbl);
        }
        return root.uniqueNames(names);
    }

    // Active Camera consumers via PipeWire video links
    readonly property var cameraApps: {
        if (!Prefs.showPrivacy)
            return [];
        return root.uniqueNames(root.consumersOf(root.cameraSourceNodes));
    }

    // Active Screen Share (xdg-desktop-portal PipeWire video sources) + active Screen Recorder
    readonly property var screenApps: {
        if (!Prefs.showPrivacy)
            return [];
        const list = [];
        if (HardwareService.recOn)
            list.push("Screen Recorder");
        if (root.screenSourceNodes.length > 0) {
            const consumers = root.consumersOf(root.screenSourceNodes);
            if (consumers.length > 0) {
                for (let i = 0; i < consumers.length; i++)
                    list.push(consumers[i]);
            } else {
                list.push("Screen Share");
            }
        }
        return root.uniqueNames(list);
    }

    readonly property bool micActive: root.micApps.length > 0
    readonly property bool cameraActive: root.cameraApps.length > 0
    readonly property bool screenActive: root.screenApps.length > 0
    readonly property bool anyActive: root.micActive || root.cameraActive || root.screenActive

    readonly property var rows: {
        const out = [];
        if (root.micActive) {
            out.push({
                kind: "mic",
                icon: "󰍬",
                title: "Microphone",
                apps: root.micApps
            });
        }
        if (root.cameraActive) {
            out.push({
                kind: "camera",
                icon: "󰄀",
                title: "Camera",
                apps: root.cameraApps
            });
        }
        if (root.screenActive) {
            out.push({
                kind: "screen",
                icon: "󰍹",
                title: "Screen",
                apps: root.screenApps
            });
        }
        return out;
    }
}
