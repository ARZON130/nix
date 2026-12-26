pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

// Strictly on-demand native Clipboard History service powered by cliphist + wl-copy.
// - Zero background polling or idle timers (180Hz / Game Mode safe).
// - Shell-injection safe: clipboard payloads are ALWAYS passed via positional args ("$1").
// - Lazy image thumbnail decoding via a single serialized queue into /tmp/arzon-clip-thumbs.
Singleton {
    id: root

    readonly property string thumbDir: "/tmp/arzon-clip-thumbs"
    readonly property int maxCachedThumbs: 24

    property var entries: []          // [{ raw, id, preview, isImage, imgWidth, imgHeight, format, pinned, pinnedOnly, pinKey }]
    property bool loading: false
    property bool available: true
    property var thumbMap: ({})       // { "<id>": "file:///tmp/arzon-clip-thumbs/<id>.<ext>" }
    property int _rev: 0

    property var _decodingIds: ({})
    property var _decodeQueue: []
    property var _currentDecode: null
    property var _thumbOrder: []      // LRU list [{ id, path }] capped at maxCachedThumbs
    property var _rawCache: []        // Latest parsed cliphist list (without synthetic pins)

    function _makePinKey(id, preview, isImage) {
        return isImage ? ("i:" + String(id || "")) : ("t:" + String(preview || ""));
    }

    function _parseLine(line) {
        if (!line)
            return null;
        const tabIdx = line.indexOf("\t");
        if (tabIdx <= 0)
            return null;
        const id = line.slice(0, tabIdx).trim();
        if (!/^\d+$/.test(id))
            return null;
        const body = line.slice(tabIdx + 1);
        const imgMatch = /^\d+\t\[\[.*binary data.*\b(\d+)x(\d+)\b.*\]\]$/i.exec(line);
        if (imgMatch) {
            const w = Math.max(1, parseInt(imgMatch[1], 10) || 0);
            const h = Math.max(1, parseInt(imgMatch[2], 10) || 0);
            const fmtMatch = /\b(png|jpe?g|webp|bmp|gif|tiff|avif)\b/i.exec(body);
            let fmt = fmtMatch ? fmtMatch[1].toLowerCase() : "png";
            if (fmt === "jpeg")
                fmt = "jpg";
            return {
                raw: line,
                id: id,
                preview: "Image · " + w + "×" + h + " (" + fmt.toUpperCase() + ")",
                isImage: true,
                imgWidth: w,
                imgHeight: h,
                format: fmt,
                pinned: false,
                pinnedOnly: false,
                pinKey: root._makePinKey(id, "", true)
            };
        }
        const cleanPreview = body.replace(/[\r\n\t]+/g, " ").replace(/\s{2,}/g, " ").trim();
        return {
            raw: line,
            id: id,
            preview: cleanPreview || "(empty)",
            isImage: false,
            imgWidth: 0,
            imgHeight: 0,
            format: "",
            pinned: false,
            pinnedOnly: false,
            pinKey: root._makePinKey(id, cleanPreview, false)
        };
    }

    function _rebuildEntries() {
        const pins = Array.isArray(Prefs.pinnedClipboard) ? Prefs.pinnedClipboard : [];
        const pinSet = {};
        for (let p = 0; p < pins.length; p++) {
            const item = pins[p];
            if (item && item.key)
                pinSet[item.key] = item;
        }

        const pinnedOut = [];
        const normalOut = [];
        const seenPinKeys = {};

        for (let i = 0; i < root._rawCache.length; i++) {
            const src = root._rawCache[i];
            const isPinned = !!pinSet[src.pinKey];
            const obj = {
                raw: src.raw,
                id: src.id,
                preview: src.preview,
                isImage: src.isImage,
                imgWidth: src.imgWidth,
                imgHeight: src.imgHeight,
                format: src.format,
                pinned: isPinned,
                pinnedOnly: false,
                pinKey: src.pinKey
            };
            if (isPinned) {
                seenPinKeys[src.pinKey] = true;
                pinnedOut.push(obj);
            } else {
                normalOut.push(obj);
            }
        }

        // Preserve pinned text snippets even if evicted from cliphist history
        for (let p = 0; p < pins.length; p++) {
            const item = pins[p];
            if (!item || !item.key || seenPinKeys[item.key] || item.isImage)
                continue;
            const txt = String(item.preview || "").trim();
            if (!txt)
                continue;
            pinnedOut.push({
                raw: "",
                id: "pin-" + p,
                preview: txt,
                isImage: false,
                imgWidth: 0,
                imgHeight: 0,
                format: "",
                pinned: true,
                pinnedOnly: true,
                pinKey: item.key
            });
        }

        root.entries = pinnedOut.concat(normalOut);
        root._rev += 1;
    }

    function _pruneOrphanThumbs(validImageIds) {
        const keepList = [];
        for (const id in validImageIds) {
            if (validImageIds[id])
                keepList.push(id + "." + validImageIds[id]);
        }
        // Pass valid filenames as positional args ($2..$N) to safely prune stale thumbs inside thumbDir
        const cmd = [
            "sh", "-c",
            "dir=\"$1\"; shift; [ -d \"$dir\" ] || exit 0; " +
            "for f in \"$dir\"/*; do " +
            "  [ -f \"$f\" ] || continue; " +
            "  base=\"$(basename \"$f\")\"; " +
            "  keep=0; " +
            "  for k in \"$@\"; do [ \"$base\" = \"$k\" ] && keep=1 && break; done; " +
            "  [ \"$keep\" -eq 0 ] && rm -f -- \"$f\"; " +
            "done",
            "arzon-clip-prune", root.thumbDir
        ].concat(keepList);
        Quickshell.execDetached(cmd);

        const nextMap = {};
        for (const tid in root.thumbMap) {
            if (validImageIds[tid])
                nextMap[tid] = root.thumbMap[tid];
        }
        root.thumbMap = nextMap;
    }

    function refresh() {
        thumbCleanupTimer.stop();
        if (listProc.running)
            return;
        root.loading = true;
        listProc.command = [
            "sh", "-c",
            "if ! command -v cliphist >/dev/null 2>&1; then printf '__NO_CLIPHIST__\\n'; exit 0; fi; " +
            "cliphist list 2>/dev/null || true"
        ];
        listProc.running = true;
    }

    function filterEntries(query) {
        void root._rev;
        const list = root.entries || [];
        const q = String(query || "").trim().toLowerCase();
        if (q === "")
            return list;
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const it = list[i];
            if (!it)
                continue;
            const hay = (it.preview + " " + it.format + (it.pinned ? " pinned" : "") + (it.isImage ? " image" : "")).toLowerCase();
            if (hay.indexOf(q) !== -1)
                out.push(it);
        }
        return out;
    }

    function thumbSourceFor(entry) {
        void root._rev;
        if (!entry || !entry.isImage || !entry.id)
            return "";
        return root.thumbMap[entry.id] || "";
    }

    function ensureThumb(entry) {
        if (!entry || !entry.isImage || !entry.id || !entry.raw)
            return;
        const id = String(entry.id);
        if (root.thumbMap[id] || root._decodingIds[id])
            return;
        const nextDec = {};
        for (const k in root._decodingIds)
            nextDec[k] = root._decodingIds[k];
        nextDec[id] = true;
        root._decodingIds = nextDec;

        const fmt = entry.format || "png";
        const outPath = root.thumbDir + "/" + id + "." + fmt;
        const q = root._decodeQueue.slice();
        q.push({ id: id, raw: entry.raw, outPath: outPath });
        root._decodeQueue = q;
        root._pumpDecodeQueue();
    }

    function _pumpDecodeQueue() {
        if (thumbProc.running || root._decodeQueue.length === 0)
            return;
        const q = root._decodeQueue.slice();
        const job = q.shift();
        root._decodeQueue = q;
        root._currentDecode = job;
        thumbProc.command = [
            "sh", "-c",
            "mkdir -p \"$1\" && if [ ! -s \"$2\" ]; then " +
            "  printf '%s\\n' \"$3\" | cliphist decode > \"$2.tmp.$$\" && mv -f \"$2.tmp.$$\" \"$2\"; " +
            "fi",
            "arzon-clip-thumb", root.thumbDir, job.outPath, job.raw
        ];
        thumbProc.running = true;
    }

    function copy(entry, showOsd) {
        if (!entry)
            return false;
        if (entry.pinnedOnly || !entry.raw) {
            const txt = String(entry.preview || "");
            if (!txt)
                return false;
            Quickshell.execDetached([
                "sh", "-c",
                "command -v wl-copy >/dev/null 2>&1 && printf '%s' \"$1\" | wl-copy || true",
                "arzon-clip-copy", txt
            ]);
        } else {
            Quickshell.execDetached([
                "sh", "-c",
                "printf '%s\\n' \"$1\" | cliphist decode | wl-copy",
                "arzon-clip-copy", entry.raw
            ]);
        }
        if (showOsd !== false) {
            const detail = entry.isImage
                ? (entry.imgWidth + "×" + entry.imgHeight + " " + entry.format.toUpperCase())
                : (entry.preview.length > 42 ? (entry.preview.slice(0, 41) + "…") : entry.preview);
            OsdService.showMessage("󰅌", "Copied to clipboard", detail, false, false, 1100);
        }
        return true;
    }

    function togglePin(entry) {
        if (!entry || !entry.pinKey)
            return false;
        const pinnedNow = Prefs.togglePinnedClipboard({
            key: entry.pinKey,
            preview: entry.preview,
            isImage: !!entry.isImage
        });
        root._rebuildEntries();
        return pinnedNow;
    }

    function deleteEntry(entry) {
        if (!entry)
            return;
        if (entry.pinned && entry.pinKey)
            Prefs.unpinClipboardKey(entry.pinKey);

        // Remove cached thumb immediately if image
        if (entry.isImage && entry.id) {
            const fmt = entry.format || "png";
            const thumbPath = root.thumbDir + "/" + entry.id + "." + fmt;
            Quickshell.execDetached(["rm", "-f", "--", thumbPath]);
            if (root.thumbMap[entry.id]) {
                const nextMap = {};
                for (const k in root.thumbMap) {
                    if (k !== entry.id)
                        nextMap[k] = root.thumbMap[k];
                }
                root.thumbMap = nextMap;
            }
        }

        // Optimistic UI removal
        root._rawCache = root._rawCache.filter((it) => it && it.raw !== entry.raw);
        root._rebuildEntries();

        if (!entry.pinnedOnly && entry.raw) {
            if (deleteProc.running)
                deleteProc.running = false;
            deleteProc.command = [
                "sh", "-c",
                "printf '%s\\n' \"$1\" | cliphist delete 2>/dev/null || true",
                "arzon-clip-del", entry.raw
            ];
            deleteProc.running = true;
        }
    }

    function scheduleThumbCleanup() {
        if (Object.keys(root.thumbMap).length > 0 || root._decodeQueue.length > 0 || root._thumbOrder.length > 0)
            thumbCleanupTimer.restart();
    }

    function cancelThumbCleanup() {
        thumbCleanupTimer.stop();
    }

    function clearTransientThumbs() {
        thumbCleanupTimer.stop();
        root._decodeQueue = [];
        root._currentDecode = null;
        if (thumbProc.running)
            thumbProc.running = false;
        root._decodingIds = ({});
        root._thumbOrder = [];
        if (Object.keys(root.thumbMap).length > 0) {
            root.thumbMap = ({});
            root._rev += 1;
        }
        Quickshell.execDetached(["rm", "-rf", "--", root.thumbDir]);
    }

    function wipe() {
        thumbCleanupTimer.stop();
        root._decodeQueue = [];
        root._currentDecode = null;
        if (thumbProc.running)
            thumbProc.running = false;
        root._decodingIds = ({});
        root._thumbOrder = [];
        root.thumbMap = ({});
        root._rawCache = [];
        Prefs.clearPinnedClipboard();
        root.entries = [];
        root._rev += 1;

        if (wipeProc.running)
            wipeProc.running = false;
        wipeProc.command = [
            "sh", "-c",
            "command -v cliphist >/dev/null 2>&1 && cliphist wipe 2>/dev/null || true; rm -rf -- \"$1\"",
            "arzon-clip-wipe", root.thumbDir
        ];
        wipeProc.running = true;
    }

    Process {
        id: listProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                const raw = text;
                if (raw.trim() === "__NO_CLIPHIST__") {
                    root.available = false;
                    root._rawCache = [];
                    root._rebuildEntries();
                    return;
                }
                root.available = true;
                const lines = raw ? raw.split(/\r?\n/) : [];
                const parsed = [];
                const validImages = {};
                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i];
                    if (!line)
                        continue;
                    const obj = root._parseLine(line);
                    if (!obj)
                        continue;
                    parsed.push(obj);
                    if (obj.isImage)
                        validImages[obj.id] = obj.format || "png";
                    if (parsed.length >= 160)
                        break;
                }
                root._rawCache = parsed;
                root._rebuildEntries();
                root._pruneOrphanThumbs(validImages);
            }
        }
        onExited: (code) => {
            if (root.loading && code !== 0) {
                root.loading = false;
            }
        }
    }

    Process {
        id: thumbProc
        onExited: (code) => {
            const job = root._currentDecode;
            root._currentDecode = null;
            if (job) {
                const nextDec = {};
                for (const k in root._decodingIds) {
                    if (k !== job.id)
                        nextDec[k] = root._decodingIds[k];
                }
                root._decodingIds = nextDec;
                if (code === 0) {
                    const nextMap = {};
                    for (const tk in root.thumbMap)
                        nextMap[tk] = root.thumbMap[tk];
                    nextMap[job.id] = "file://" + job.outPath;

                    // Enforce strict tmpfs cap (maxCachedThumbs) by evicting oldest decoded files
                    const order = root._thumbOrder.filter((o) => o && o.id !== job.id);
                    order.push({ id: job.id, path: job.outPath });
                    while (order.length > root.maxCachedThumbs) {
                        const evicted = order.shift();
                        if (evicted) {
                            delete nextMap[evicted.id];
                            Quickshell.execDetached(["rm", "-f", "--", evicted.path]);
                        }
                    }
                    root._thumbOrder = order;
                    root.thumbMap = nextMap;
                    root._rev += 1;
                }
            }
            root._pumpDecodeQueue();
        }
    }

    Process {
        id: deleteProc
        onExited: root.refresh()
    }

    Process {
        id: wipeProc
        onExited: root.refresh()
    }

    Timer {
        id: thumbCleanupTimer
        interval: 5000
        repeat: false
        onTriggered: root.clearTransientThumbs()
    }

    Component.onDestruction: {
        thumbCleanupTimer.stop();
        root._decodeQueue = [];
        if (listProc.running) listProc.running = false;
        if (thumbProc.running) thumbProc.running = false;
        if (deleteProc.running) deleteProc.running = false;
        if (wipeProc.running) wipeProc.running = false;
    }
}
