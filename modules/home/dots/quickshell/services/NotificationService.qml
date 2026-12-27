pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import ".."

// Native org.freedesktop.Notifications daemon built on Quickshell.Services.Notifications.
// Protects 180Hz direct_scanout by letting NotifToasts unmap whenever empty,
// silences ordinary alerts in fullscreen/Game Mode, and auto-detects
// 2FA/OTP verification codes with one-click copy.
Singleton {
    id: root

    property var toasts: []          // Active on-screen banners (max 5)
    property var history: []         // Saved notification history (max 40)
    property bool hovered: false     // Pause toast expiry while pointer hovers over deck
    property bool panelOpen: false
    property int _uidSeq: 0

    // Live Notification QObjects kept strictly in a plain JS map (never inside ListModel roles)
    property var _liveMap: ({})

    readonly property bool isDnd: Prefs.notifMode === "dnd"
    readonly property bool isPanelOnly: Prefs.notifMode === "panel"
    readonly property int count: root.history.length
    readonly property int toastCount: root.toasts.length
    readonly property bool serverActive: true

    signal recordingEventDetected(bool started)

    // Pure-JS grouped view of root.history by appName (ordered by latestTime desc,
    // with items inside each group ordered newest -> oldest).
    readonly property var groupedHistory: {
        const list = root.history || [];
        const byApp = {};
        const order = [];
        for (let i = 0; i < list.length; i++) {
            const it = list[i];
            if (!it)
                continue;
            const name = String(it.app || "System").trim() || "System";
            let grp = byApp[name];
            if (!grp) {
                grp = {
                    appName: name,
                    appIcon: "",
                    latestTime: it.ts || 0,
                    count: 0,
                    items: [],
                    hasUrgent: false,
                    latestUid: it.uid || ""
                };
                byApp[name] = grp;
                order.push(grp);
            }
            grp.items.push(it);
            grp.count = grp.items.length;
            if ((it.ts || 0) > grp.latestTime) {
                grp.latestTime = it.ts || 0;
                grp.latestUid = it.uid || grp.latestUid;
            }
            if (it.critical)
                grp.hasUrgent = true;
            if (grp.appIcon === "" && it.appIcon && it.appIcon !== "")
                grp.appIcon = it.appIcon;
        }
        for (let j = 0; j < order.length; j++) {
            const g = order[j];
            g.items.sort((a, b) => (b.ts || 0) - (a.ts || 0));
            if (g.items.length > 0) {
                g.latestTime = g.items[0].ts || g.latestTime;
                g.latestUid = g.items[0].uid || g.latestUid;
            }
        }
        order.sort((a, b) => (b.latestTime || 0) - (a.latestTime || 0));
        return order;
    }

    function _normalizeImgUrl(raw) {
        const s = String(raw || "").trim();
        if (!s)
            return "";
        if (s.indexOf("/") === 0)
            return "file://" + s;
        return s;
    }

    readonly property bool fullscreenQuiet: {
        const focused = HyprService.focusedMonitorName;
        return HyprService.fullscreenOnScreen(focused) || HardwareService.gameMode;
    }

    function stripMarkup(raw) {
        return String(raw || "")
            .replace(/<[^>]+>/g, "")
            .replace(/&amp;/g, "&")
            .replace(/&lt;/g, "<")
            .replace(/&gt;/g, ">")
            .replace(/&quot;/g, "\"")
            .replace(/&#39;/g, "'")
            .replace(/\s+/g, " ")
            .trim();
    }

    // Detects 4-8 digit 2FA/OTP codes when message context indicates verification/login
    function extractOtpCode(summary, body) {
        const text = (String(summary || "") + " " + String(body || "")).trim();
        if (!text)
            return "";
        const kw = /\b(code|otp|token|pin|passcode|verify|verification|2fa|two[\s-]?factor|login|sign[\s-]?in|auth|security|código|codigo|verificação|verificacao|acesso|confirmação|confirmacao)\b/i;
        if (!kw.test(text))
            return "";
        const m = text.match(/(?:^|[\s:\(\[#-])(\d{3}[\s-]\d{3}|\d{4,8})(?=$|[\s.,;!?\)\]])/);
        if (!m || !m[1])
            return "";
        return m[1].replace(/[\s-]/g, "");
    }

    function urgencyString(u) {
        if (u === NotificationUrgency.Critical) return "CRITICAL";
        if (u === NotificationUrgency.Low) return "LOW";
        return "NORMAL";
    }

    function durationFor(urgency, expireTimeout) {
        if (urgency === NotificationUrgency.Critical)
            return 0; // Stays until dismissed
        const prefMs = Math.max(2000, Math.min(15000, Math.round((Prefs.notifToastDurationSec || 6) * 1000)));
        const base = (urgency === NotificationUrgency.Low) ? Math.max(2000, Math.round(prefMs * 0.75)) : prefMs;
        if (typeof expireTimeout === "number" && expireTimeout > 0) {
            const ms = expireTimeout < 100 ? (expireTimeout * 1000) : expireTimeout;
            return Math.max(2500, Math.min(20000, Math.round(ms)));
        }
        return base;
    }

    function formatAge(tsMs) {
        const diffSec = Math.max(0, Math.floor((Date.now() - (tsMs || Date.now())) / 1000));
        if (diffSec < 60) return "now";
        const mins = Math.floor(diffSec / 60);
        if (mins < 60) return mins + "m";
        const hrs = Math.floor(mins / 60);
        if (hrs < 24) return hrs + "h";
        return Math.floor(hrs / 24) + "d";
    }

    // Detects noisy outgoing/progress file transfer popups emitted by kdeconnectd
    // while strictly preserving real incoming phone notifications (SMS, WhatsApp, calls, pings, 2FA).
    function _isKdeTransferNoise(app, summary, body) {
        const a = String(app || "").toLowerCase();
        if (a.indexOf("kde connect") === -1 && a.indexOf("kdeconnect") === -1)
            return false;
        const s = String(summary || "");
        const b = String(body || "");
        const combined = (s + " " + b).trim();
        if (/\b(sending|transferring|uploading|sharing file|file transfer|queued for transfer|transfer started|transfer complete|enviando|transferindo)\b/i.test(combined))
            return true;
        if (/(file:\/\/\/|\/home\/[^\s]+\/|\/tmp\/arzon-)/i.test(combined))
            return true;
        return false;
    }

    function _handleIncoming(notif) {
        if (!notif)
            return;
        notif.tracked = true;

        const app = String(notif.appName || "System").trim() || "System";
        const summary = root.stripMarkup(notif.summary);
        const body = root.stripMarkup(notif.body);

        // Notify HardwareService immediately when an external script or toggle reports recording start/stop
        const appLow = app.toLowerCase();
        const sumLow = summary.toLowerCase();
        if (appLow.indexOf("recording") !== -1
            || appLow.indexOf("screen rec") !== -1
            || sumLow.indexOf("recording started") !== -1
            || sumLow.indexOf("recording stopped") !== -1
            || sumLow.indexOf("recording saved") !== -1) {
            const isStart = sumLow.indexOf("started") !== -1 || sumLow.indexOf("already recording") !== -1;
            root.recordingEventDetected(isStart);
        }
        const urgency = notif.urgency;
        const isCritical = (urgency === NotificationUrgency.Critical);
        const isTransient = !!notif.transient;
        const otp = root.extractOtpCode(summary, body);

        // Suppress noisy kdeconnectd transfer progress / local-path banners when Silent Transfers is enabled
        if (Prefs.kdeSilentTransfer && !isCritical && otp === "" && root._isKdeTransferNoise(app, summary, body)) {
            try { notif.dismiss(); } catch (e) {}
            return;
        }

        const acts = [];
        const rawActs = notif.actions || [];
        for (let i = 0; i < rawActs.length; i++) {
            const a = rawActs[i];
            if (!a) continue;
            const id = String(a.identifier || "");
            const lbl = String(a.text || "").trim();
            if (id === "default" && lbl === "")
                continue;
            acts.push({ id: id, text: lbl || "Open" });
        }

        const rawImg = notif.image ? String(notif.image).trim() : "";
        const rawAppIcon = notif.appIcon ? String(notif.appIcon).trim() : "";
        const appIconIsFile = rawAppIcon.indexOf("/") === 0 || rawAppIcon.indexOf("file://") === 0;
        const imageSrc = rawImg !== ""
            ? root._normalizeImgUrl(rawImg)
            : (appIconIsFile ? root._normalizeImgUrl(rawAppIcon) : "");
        const appIconSrc = (!appIconIsFile && rawAppIcon !== "")
            ? Quickshell.iconPath(rawAppIcon, true)
            : "";
        const iconSrc = imageSrc !== "" ? imageSrc : appIconSrc;

        root._uidSeq += 1;
        const uid = "n_" + root._uidSeq + "_" + Date.now();
        const dur = root.durationFor(urgency, notif.expireTimeout);
        const nowMs = Date.now();

        const rec = {
            uid: uid,
            id: notif.id || root._uidSeq,
            app: app,
            summary: summary,
            body: body,
            urgency: root.urgencyString(urgency),
            critical: isCritical,
            otpCode: otp,
            image: imageSrc,
            appIcon: appIconSrc,
            iconPath: iconSrc,
            actions: acts,
            ts: nowMs,
            durationMs: dur,
            remainingMs: dur,
            expiresAt: dur > 0 ? (nowMs + dur) : 0
        };

        root._liveMap[uid] = notif;
        notif.closed.connect(() => {
            delete root._liveMap[uid];
            root._dropToastOnly(uid);
        });

        // Deduplicate near-identical bursts from the same app within 2s
        const filteredHist = root.history.filter((h) => {
            if (!h) return false;
            const same = h.app === rec.app && h.summary === rec.summary && h.body === rec.body && Math.abs(rec.ts - h.ts) < 2000;
            return !same;
        });

        if (!isTransient) {
            root.history = [rec].concat(filteredHist).slice(0, 40);
        }

        // Delivery gating: protect fullscreen games & honor Popups / Panel Only / DND modes
        const shouldShowBanner = (() => {
            if (Prefs.notifMode === "dnd")
                return isCritical;
            if (Prefs.notifMode === "panel")
                return isCritical || otp !== "";
            if (root.fullscreenQuiet)
                return isCritical || otp !== "";
            return true;
        })();

        if (shouldShowBanner) {
            const nextToasts = [rec].concat(root.toasts.filter((t) => {
                return !(t.app === rec.app && t.summary === rec.summary && t.body === rec.body && Math.abs(rec.ts - t.ts) < 2000);
            })).slice(0, 5);
            root.toasts = nextToasts;

            if (Prefs.notifMode !== "dnd")
                SoundService.playNotify();
        }
        root._pruneLiveMap();
    }

    // Push a first-party local notification directly into history & toasts without external
    // notify-send --action processes, so action buttons remain alive both in toasts and NotifPanel history.
    function pushLocalNotification(opts) {
        if (!opts || typeof opts !== "object")
            return "";
        const app = String(opts.appName || "System").trim() || "System";
        const summary = root.stripMarkup(opts.summary || "");
        const body = root.stripMarkup(opts.body || "");
        const isCritical = !!opts.critical;
        const isTransient = !!opts.transient;
        const otp = root.extractOtpCode(summary, body);
        const imageSrc = opts.image ? root._normalizeImgUrl(opts.image) : "";
        const rawAppIcon = opts.appIcon ? String(opts.appIcon).trim() : "";
        const appIconSrc = rawAppIcon !== "" ? Quickshell.iconPath(rawAppIcon, true) : "";
        const iconSrc = imageSrc !== "" ? imageSrc : appIconSrc;

        const acts = [];
        if (Array.isArray(opts.actions)) {
            for (let i = 0; i < opts.actions.length; i++) {
                const a = opts.actions[i];
                if (!a || !a.id)
                    continue;
                acts.push({
                    id: String(a.id),
                    text: String(a.text || "Open"),
                    icon: String(a.icon || ""),
                    active: !!a.active,
                    exec: Array.isArray(a.exec) ? a.exec.map((arg) => String(arg)) : null
                });
            }
        }

        root._uidSeq += 1;
        const uid = "local_" + root._uidSeq + "_" + Date.now();
        const dur = (typeof opts.durationMs === "number")
            ? (opts.durationMs <= 0 ? 0 : Math.max(2000, Math.min(20000, Math.round(opts.durationMs))))
            : (isCritical ? 0 : 6000);
        const nowMs = Date.now();

        const rec = {
            uid: uid,
            id: root._uidSeq,
            app: app,
            summary: summary,
            body: body,
            urgency: isCritical ? "CRITICAL" : "NORMAL",
            critical: isCritical,
            otpCode: otp,
            image: imageSrc,
            appIcon: appIconSrc,
            iconPath: iconSrc,
            actions: acts,
            ts: nowMs,
            durationMs: dur,
            remainingMs: dur,
            expiresAt: dur > 0 ? (nowMs + dur) : 0
        };

        const filteredHist = root.history.filter((h) => {
            if (!h) return false;
            const same = h.app === rec.app && h.summary === rec.summary && h.body === rec.body && Math.abs(rec.ts - h.ts) < 2000;
            return !same;
        });

        if (!isTransient)
            root.history = [rec].concat(filteredHist).slice(0, 40);

        const shouldShowBanner = (() => {
            if (Prefs.notifMode === "dnd")
                return isCritical;
            if (Prefs.notifMode === "panel")
                return isCritical || otp !== "";
            if (root.fullscreenQuiet)
                return isCritical || otp !== "";
            return true;
        })();

        if (shouldShowBanner) {
            const nextToasts = [rec].concat(root.toasts.filter((t) => {
                return !(t.app === rec.app && t.summary === rec.summary && t.body === rec.body && Math.abs(rec.ts - t.ts) < 2000);
            })).slice(0, 5);
            root.toasts = nextToasts;

            if (opts.playSound !== false && Prefs.notifMode !== "dnd")
                SoundService.playNotify();
        }
        root._pruneLiveMap();
        return uid;
    }

    function pushScreenshotNotification(filePath, copied) {
        const cleanPath = String(filePath || "").trim();
        if (!cleanPath)
            return "";
        const slash = cleanPath.lastIndexOf("/");
        const fileName = slash >= 0 ? cleanPath.slice(slash + 1) : cleanPath;
        const dirPath = slash > 0 ? cleanPath.slice(0, slash) : Prefs.screenshotDir;
        return root.pushLocalNotification({
            appName: "Screenshot",
            summary: copied ? "Screenshot Copied & Saved" : "Screenshot Saved",
            body: fileName,
            image: "file://" + cleanPath,
            durationMs: 6000,
            playSound: false,
            actions: [
                { id: "open",   text: "Open",   icon: "󰏌", active: true,  exec: ["xdg-open", cleanPath] },
                { id: "folder", text: "Folder", icon: "󰉋", active: false, exec: ["xdg-open", dirPath] }
            ]
        });
    }

    // Release Notification QObjects no longer referenced by either history (cap 40) or active toasts
    function _pruneLiveMap() {
        const liveKeys = Object.keys(root._liveMap);
        if (liveKeys.length === 0)
            return;
        const activeUids = {};
        for (let i = 0; i < root.history.length; i++) {
            if (root.history[i] && root.history[i].uid)
                activeUids[root.history[i].uid] = true;
        }
        for (let j = 0; j < root.toasts.length; j++) {
            if (root.toasts[j] && root.toasts[j].uid)
                activeUids[root.toasts[j].uid] = true;
        }
        for (let k = 0; k < liveKeys.length; k++) {
            const key = liveKeys[k];
            if (!activeUids[key]) {
                const stale = root._liveMap[key];
                delete root._liveMap[key];
                try { if (stale) stale.dismiss(); } catch (e) {}
            }
        }
    }

    function _dropToastOnly(uid) {
        let changed = false;
        const next = [];
        for (let i = 0; i < root.toasts.length; i++) {
            if (root.toasts[i].uid === uid)
                changed = true;
            else
                next.push(root.toasts[i]);
        }
        if (changed)
            root.toasts = next;
    }

    function dismissToast(uid) {
        root._dropToastOnly(uid);
        const live = root._liveMap[uid];
        if (live) {
            delete root._liveMap[uid];
            try { live.dismiss(); } catch (e) {}
        }
    }

    function removeHistory(uid) {
        root.dismissToast(uid);
        root.history = root.history.filter((h) => h.uid !== uid);
    }

    function removeGroup(appName) {
        const target = String(appName || "System").trim() || "System";
        const keep = [];
        for (let i = 0; i < root.history.length; i++) {
            const h = root.history[i];
            if (!h)
                continue;
            const hApp = String(h.app || "System").trim() || "System";
            if (hApp === target) {
                root.dismissToast(h.uid);
            } else {
                keep.push(h);
            }
        }
        root.history = keep;
    }

    function copyText(text, showOsd) {
        const clean = String(text || "").trim();
        if (!clean)
            return false;
        Quickshell.execDetached([
            "sh", "-c",
            "command -v wl-copy >/dev/null 2>&1 && printf '%s' \"$1\" | wl-copy || true",
            "arzon-notif-copy", clean
        ]);
        if (showOsd) {
            const detail = clean.length > 42 ? (clean.slice(0, 41) + "…") : clean;
            OsdService.showMessage("󰆏", "Copied notification", detail, false, false, 1200);
        }
        return true;
    }

    function clearAll() {
        const liveKeys = Object.keys(root._liveMap);
        for (let i = 0; i < liveKeys.length; i++) {
            const n = root._liveMap[liveKeys[i]];
            try { if (n) n.dismiss(); } catch (e) {}
        }
        root._liveMap = ({});
        root.toasts = [];
        root.history = [];
    }

    function copyOtp(uid, codeOverride) {
        let code = String(codeOverride || "").trim();
        if (!code) {
            for (let i = 0; i < root.toasts.length; i++) {
                if (root.toasts[i].uid === uid) { code = root.toasts[i].otpCode || ""; break; }
            }
        }
        if (!code) {
            for (let j = 0; j < root.history.length; j++) {
                if (root.history[j].uid === uid) { code = root.history[j].otpCode || ""; break; }
            }
        }
        if (!code)
            return false;
        Quickshell.execDetached([
            "sh", "-c",
            "command -v wl-copy >/dev/null 2>&1 && printf '%s' \"$1\" | wl-copy || true",
            "arzon-otp-copy", code
        ]);
        OsdService.showMessage("󰆏", "Copied " + code, "Verification Code", false, false, 1500);
        root.dismissToast(uid);
        return true;
    }

    function _findRecord(uid) {
        const key = String(uid || "");
        if (!key)
            return null;
        for (let i = 0; i < root.toasts.length; i++) {
            if (root.toasts[i] && root.toasts[i].uid === key)
                return root.toasts[i];
        }
        for (let j = 0; j < root.history.length; j++) {
            if (root.history[j] && root.history[j].uid === key)
                return root.history[j];
        }
        return null;
    }

    function invokeAction(uid, actionId) {
        const rec = root._findRecord(uid);
        if (rec && Array.isArray(rec.actions)) {
            for (let k = 0; k < rec.actions.length; k++) {
                const act = rec.actions[k];
                if (act && String(act.id) === String(actionId) && Array.isArray(act.exec) && act.exec.length > 0) {
                    Quickshell.execDetached(act.exec);
                    root._dropToastOnly(uid);
                    return;
                }
            }
        }
        const live = root._liveMap[uid];
        if (live && live.actions) {
            for (let i = 0; i < live.actions.length; i++) {
                const a = live.actions[i];
                if (a && String(a.identifier) === String(actionId)) {
                    try { a.invoke(); } catch (e) {}
                    break;
                }
            }
        }
        root.dismissToast(uid);
    }

    // Super + , shortcut: copy OTP if newest toast has one, invoke sole action, or dismiss newest toast
    function actOnNewest() {
        if (root.toasts.length === 0)
            return false;
        const top = root.toasts[0];
        if (top.otpCode && top.otpCode !== "") {
            return root.copyOtp(top.uid, top.otpCode);
        }
        if (top.actions && top.actions.length === 1) {
            root.invokeAction(top.uid, top.actions[0].id);
            return true;
        }
        root.dismissToast(top.uid);
        return true;
    }

    function setMode(mode) {
        if (mode !== "popups" && mode !== "panel" && mode !== "dnd")
            return;
        Prefs.set("notifMode", mode);
        if (mode !== "popups")
            root.toasts = root.toasts.filter((t) => t.critical);
    }

    function cycleMode() {
        const order = ["popups", "panel", "dnd"];
        const idx = order.indexOf(Prefs.notifMode);
        root.setMode(order[(idx + 1) % order.length]);
    }

    function toggleDnd(showOsd) {
        const nextDnd = (Prefs.notifMode !== "dnd");
        root.setMode(nextDnd ? "dnd" : "popups");
        if (showOsd)
            OsdService.showDnd(nextDnd);
    }

    NotificationServer {
        id: server
        keepOnReload: false
        imageSupported: true
        actionsSupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: true
        persistenceSupported: true

        onNotification: (notif) => root._handleIncoming(notif)
    }

    // Single shared expiry ticker (stops completely when no toast banners are on screen;
    // pauses remainingMs cleanly while hovered so toasts resume from exact remaining duration)
    Timer {
        id: expireTimer
        interval: 250
        repeat: true
        running: root.toasts.length > 0 && !root.hovered
        onTriggered: {
            const keep = [];
            let dropped = false;
            for (let i = 0; i < root.toasts.length; i++) {
                const t = root.toasts[i];
                if (t.durationMs > 0) {
                    t.remainingMs = Math.max(0, (t.remainingMs !== undefined ? t.remainingMs : t.durationMs) - expireTimer.interval);
                    if (t.remainingMs <= 0) {
                        dropped = true;
                        continue;
                    }
                }
                keep.push(t);
            }
            if (dropped) {
                root.toasts = keep;
                root._pruneLiveMap();
            }
        }
    }
}
