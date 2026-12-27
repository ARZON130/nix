import QtQuick
import Quickshell
import Quickshell.Io
import ".."
import "../services"

// Lightweight pure-QML/JS reactive dispatcher for the Hybrid Command Palette.
// Supports unified search (Apps with frecency + Open Windows) and explicit prefixes:
// ";" Files (fd in $HOME), ">" Run Command (with persistent history), "/" System Actions.
Item {
    id: root

    property bool active: false
    property string query: ""
    property string filterTab: "all"       // "all" | "apps" | "windows" | "actions"
    property bool showRestDashboard: true

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string frecencyPath: homeDir + "/.config/arzon/launcher-frecency.json"
    readonly property string cmdHistoryPath: homeDir + "/.config/arzon/launcher-cmd-history.json"

    property var frecencyMap: ({})         // { "<appId>": { count: N, last: ms } }
    property var cmdHistory: []            // ["htop", "pavucontrol", ...]
    property int _rev: 0

    // Async fd file search state
    property var fileItems: []             // [{ path, relPath, name, isDir }]
    property bool fileAvailable: true
    property bool fileBusy: false
    property string lastFileQuery: ""
    property bool _clipRefreshedThisSession: false

    signal requestClose()
    signal feedback(string message)
    signal triggerAction(string actionId)

    // Detect leading prefix or active tab
    readonly property string trimmedQuery: root.query.trim()
    readonly property string leadingChar: root.trimmedQuery.length > 0 ? root.trimmedQuery.charAt(0) : ""
    readonly property bool hasExplicitPrefix: leadingChar === ";" || leadingChar === ">" || leadingChar === "/" || leadingChar === ":"

    readonly property string effectiveMode: {
        if (leadingChar === ";") return "files";
        if (leadingChar === ">") return "run";
        if (leadingChar === "/") return "actions";
        if (leadingChar === ":") return "clipboard";
        return root.filterTab;
    }

    readonly property string searchTerm: root.hasExplicitPrefix
        ? root.trimmedQuery.slice(1).trim()
        : root.trimmedQuery

    readonly property bool isRestState: root.showRestDashboard && root.trimmedQuery === "" && root.filterTab === "all"
    readonly property bool busy: root.fileBusy || (root.effectiveMode === "clipboard" && ClipboardService.loading)

    // === FRECENCY STORE ===
    function frecencyScore(appId) {
        const entry = appId ? root.frecencyMap[appId] : null;
        if (!entry) return 0;
        if (typeof entry === "number") return entry * 100;
        const count = Number(entry.count) || 0;
        const last = Number(entry.last) || 0;
        const ageHours = Math.max(0, (Date.now() - last) / 3600000);
        const recency = ageHours < 1 ? 80 : (ageHours < 24 ? 40 : (ageHours < 168 ? 15 : 0));
        return count * 100 + recency;
    }

    function recordAppLaunch(appId) {
        const id = String(appId || "").trim();
        if (!id) return;
        const next = {};
        for (const k in root.frecencyMap)
            next[k] = root.frecencyMap[k];
        const prev = next[id];
        const prevCount = typeof prev === "number" ? prev : (prev && typeof prev.count === "number" ? prev.count : 0);
        next[id] = { count: prevCount + 1, last: Date.now() };
        root.frecencyMap = next;
        frecencySaveTimer.restart();
    }

    function _flushFrecencyNow() {
        frecencySaveTimer.stop();
        const payload = JSON.stringify(root.frecencyMap, null, 2) + "\n";
        Quickshell.execDetached([
            "sh", "-c",
            "mkdir -p \"$(dirname \"$1\")\" && tmp=\"$1.tmp.$$\" && printf '%s' \"$2\" > \"$tmp\" && mv -f \"$tmp\" \"$1\"",
            "arzon-frecency", root.frecencyPath, payload
        ]);
    }

    Timer {
        id: frecencySaveTimer
        interval: 250
        repeat: false
        onTriggered: root._flushFrecencyNow()
    }

    FileView {
        id: frecencyFile
        path: root.frecencyPath
        watchChanges: false
        printErrors: false
        onLoaded: {
            try {
                const obj = JSON.parse(frecencyFile.text());
                if (obj && typeof obj === "object")
                    root.frecencyMap = obj;
            } catch (e) {
            }
        }
    }

    // === RUN COMMAND HISTORY STORE (~/.config/arzon/launcher-cmd-history.json) ===
    function _dedupeHistory(arr) {
        const out = [];
        const seen = ({});
        if (!Array.isArray(arr))
            return out;
        for (let i = 0; i < arr.length; i++) {
            if (typeof arr[i] !== "string")
                continue;
            const item = arr[i].trim();
            if (!item || seen[item])
                continue;
            seen[item] = true;
            out.push(item);
            if (out.length >= 25)
                break;
        }
        return out;
    }

    function recordCommand(cmd) {
        const clean = String(cmd || "").trim();
        if (!clean)
            return;
        root.cmdHistory = root._dedupeHistory([clean].concat(root.cmdHistory || []));
        cmdHistorySaveTimer.restart();
    }

    function _flushCmdHistoryNow() {
        cmdHistorySaveTimer.stop();
        const payload = JSON.stringify(root.cmdHistory, null, 2) + "\n";
        Quickshell.execDetached([
            "sh", "-c",
            "mkdir -p \"$(dirname \"$1\")\" && tmp=\"$1.tmp.$$\" && printf '%s' \"$2\" > \"$tmp\" && mv -f \"$tmp\" \"$1\"",
            "arzon-cmd-history", root.cmdHistoryPath, payload
        ]);
    }

    Timer {
        id: cmdHistorySaveTimer
        interval: 200
        repeat: false
        onTriggered: root._flushCmdHistoryNow()
    }

    FileView {
        id: cmdHistoryFile
        path: root.cmdHistoryPath
        watchChanges: false
        printErrors: false
        onLoaded: {
            try {
                const arr = JSON.parse(cmdHistoryFile.text());
                if (Array.isArray(arr))
                    root.cmdHistory = root._dedupeHistory(arr);
            } catch (e) {
            }
        }
    }

    // === INTERNAL SYSTEM & SHELL ACTIONS CATALOG ===
    readonly property var actionCatalog: [
        { id: "color-picker", title: "Color Picker",                    subtitle: "Sample any screen pixel to #HEX (hyprpicker)", icon: "󰈊", shortcut: "",               needsConfirm: false, keys: "pick color picker eyedropper hex hyprpicker sample" },
        { id: "clipboard",    title: "Clipboard History",               subtitle: "Search, pin & copy text and image history",    icon: "󰅌", shortcut: ":",              needsConfirm: false, keys: "clipboard history copy paste cliphist snippets" },
        { id: "keybinds",     title: "Keybinds Cheat Sheet",            subtitle: "Browse live Hyprland shortcuts & 3D keycaps",  icon: "󰌌", shortcut: "",               needsConfirm: false, keys: "keybinds shortcuts cheatsheet keys hotkeys hyprland bindings" },
        { id: "audio-mixer",  title: "Audio Mixer",                     subtitle: "Per-app PipeWire volumes & output/input switcher", icon: "󰕾", shortcut: "",           needsConfirm: false, keys: "audio mixer sound volume pipewire microphone output input streams" },
        { id: "windows",      title: "Window Switcher",                 subtitle: "MRU Alt-Tab switcher with instant search & window actions", icon: "󰖯", shortcut: "",  needsConfirm: false, keys: "windows switcher tabs win alt-tab focus pull close" },
        { id: "lock",         title: "Lock Screen",                     subtitle: "Lock Wayland session via PAM",           icon: "󰌾", shortcut: "Super+Ctrl+Shift+L", needsConfirm: false, keys: "lock screen pam session" },
        { id: "shot-region",  title: "Screenshot · Frozen Area",        subtitle: "Freeze monitors, crop and annotate",     icon: "󰹑", shortcut: "Print",              needsConfirm: false, keys: "screenshot region area crop annotate capture shot" },
        { id: "shot-full",    title: "Screenshot · Instant Fullscreen", subtitle: "Capture focused monitor immediately",    icon: "󰊓", shortcut: "Super+Print",        needsConfirm: false, keys: "screenshot fullscreen full print instant shot" },
        { id: "rec-toggle",   title: "Toggle Screen Recording",         subtitle: HardwareService.recOn ? ("Stop recording · " + HardwareService.recElapsed) : ("Start recording (" + Prefs.recFps + "fps)"), icon: HardwareService.recOn ? "󰻃" : "󰑋", shortcut: "Super+Shift+R", needsConfirm: false, keys: "record screen video rec gsr mp4" },
        { id: "dropzone",     title: "Phone Drop Zone",                 subtitle: "Drag & drop files or clipboard to phone", icon: "󰄜", shortcut: "Super+Ctrl+P",      needsConfirm: false, keys: "phone kde connect drop zone share mobile" },
        { id: "wallpapers",   title: "Wallpaper Picker",                subtitle: "Browse Carousel, Grid or List views",    icon: "󰸉", shortcut: "Super+W",            needsConfirm: false, keys: "wallpaper background theme matugen" },
        { id: "hub",          title: "Arzon Hub",                       subtitle: "Open Quickshell & Hyprland settings",    icon: "󰒓", shortcut: "Super+'",            needsConfirm: false, keys: "hub settings preferences config" },
        { id: "edit-widgets", title: "Edit Desktop Widgets",            subtitle: "Reposition and resize widgets with snap", icon: "󰏫", shortcut: "Super+Alt+E",       needsConfirm: false, keys: "edit widgets layout desktop" },
        { id: "toggle-dnd",   title: "Toggle Do Not Disturb",           subtitle: Prefs.notifMode === "dnd" ? "Currently silenced (DND)" : "Silence incoming notifications", icon: Prefs.notifMode === "dnd" ? "󰂛" : "󰂚", shortcut: "", needsConfirm: false, keys: "dnd do not disturb mute notifications" },
        { id: "toggle-game",  title: "Toggle Game Mode",                subtitle: HardwareService.gameMode ? "Currently active (restore FX)" : "Disable blur, shadows & animations live", icon: "󰊗", shortcut: "", needsConfirm: false, keys: "game mode performance latency blur" },
        { id: "reload-shell", title: "Reload Quickshell",               subtitle: "Clean restart of Quickshell daemon",     icon: "󰑐", shortcut: "Super+Ctrl+Shift+E", needsConfirm: false, keys: "reload restart quickshell shell" },
        { id: "suspend",      title: "Suspend",                         subtitle: "Put system to sleep (systemctl suspend)", icon: "󰤄", shortcut: "",                  needsConfirm: false, keys: "suspend sleep power" },
        { id: "reboot",       title: "Reboot",                          subtitle: "Restart computer (requires confirmation)", icon: "󰜉", shortcut: "",                 needsConfirm: true,  keys: "reboot restart power" },
        { id: "poweroff",     title: "Power Off",                       subtitle: "Shut down computer (requires confirmation)", icon: "⏻", shortcut: "",               needsConfirm: true,  keys: "poweroff shutdown turn off" }
    ]

    // === ASYNC FD FILE SEARCH (180ms debounce, max-depth 4, limit 25) ===
    Timer {
        id: fileDebounce
        interval: 180
        repeat: false
        onTriggered: {
            const term = root.searchTerm;
            if (!root.active || root.effectiveMode !== "files")
                return;
            if (term.length < 1) {
                root.fileItems = [];
                root.fileBusy = false;
                root.lastFileQuery = "";
                root._rev += 1;
                return;
            }
            if (fdProc.running)
                fdProc.running = false;
            root.fileBusy = true;
            root.lastFileQuery = term;
            fdProc.command = [
                "sh", "-c",
                "if ! command -v fd >/dev/null 2>&1; then printf '__NO_FD__\\n'; exit 0; fi; " +
                "timeout 3 fd --max-depth 4 --hidden --exclude .git --max-results 25 --color never -- \"$1\" \"$2\" 2>/dev/null || true",
                "arzon-fd", term, root.homeDir
            ];
            fdProc.running = true;
        }
    }

    Process {
        id: fdProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.fileBusy = false;
                const raw = text.trim();
                if (raw === "__NO_FD__") {
                    root.fileAvailable = false;
                    root.fileItems = [];
                    root._rev += 1;
                    return;
                }
                root.fileAvailable = true;
                const lines = raw ? raw.split(/\r?\n/) : [];
                const out = [];
                const prefix = root.homeDir + "/";
                for (let i = 0; i < lines.length; i++) {
                    const p = lines[i].trim();
                    if (!p) continue;
                    const isDir = p.endsWith("/");
                    const clean = isDir ? p.slice(0, -1) : p;
                    const slash = clean.lastIndexOf("/");
                    const name = slash >= 0 ? clean.slice(slash + 1) : clean;
                    const rel = clean.indexOf(prefix) === 0 ? ("~/" + clean.slice(prefix.length)) : clean;
                    out.push({ path: clean, relPath: rel, name: name || clean, isDir: isDir });
                }
                root.fileItems = out;
                root._rev += 1;
            }
        }
    }

    function syncAsyncProviders() {
        if (!root.active) {
            if (root._clipRefreshedThisSession) {
                root._clipRefreshedThisSession = false;
                ClipboardService.scheduleThumbCleanup();
            }
            return;
        }
        if (root.effectiveMode === "clipboard") {
            fileDebounce.stop();
            ClipboardService.cancelThumbCleanup();
            if (!root._clipRefreshedThisSession) {
                root._clipRefreshedThisSession = true;
                ClipboardService.refresh();
            }
            return;
        }
        if (root._clipRefreshedThisSession) {
            root._clipRefreshedThisSession = false;
            ClipboardService.scheduleThumbCleanup();
        }
        if (root.effectiveMode === "files") {
            const t = root.searchTerm;
            if (t.length >= 1) {
                if (t !== root.lastFileQuery)
                    fileDebounce.restart();
            } else {
                fileDebounce.stop();
                root.fileItems = [];
                root.lastFileQuery = "";
                root.fileBusy = false;
            }
        } else {
            fileDebounce.stop();
        }
    }

    onActiveChanged: {
        if (root.active) {
            root.lastFileQuery = "";
            root._clipRefreshedThisSession = false;
            root.syncAsyncProviders();
        } else {
            fileDebounce.stop();
            if (fdProc.running)
                fdProc.running = false;
            root.fileBusy = false;
            if (root._clipRefreshedThisSession) {
                root._clipRefreshedThisSession = false;
                ClipboardService.scheduleThumbCleanup();
            }
        }
    }

    Component.onDestruction: {
        fileDebounce.stop();
        if (fdProc.running)
            fdProc.running = false;
        if (frecencySaveTimer.running)
            root._flushFrecencyNow();
        if (cmdHistorySaveTimer.running)
            root._flushCmdHistoryNow();
    }

    onQueryChanged: root.syncAsyncProviders()
    onFilterTabChanged: root.syncAsyncProviders()

    // === SAFE INLINE MATH EVALUATOR ===
    function evalMathExpression(raw) {
        const expr = String(raw || "").trim();
        if (expr.length < 2 || expr.length > 96)
            return null;
        if (!/[0-9]/.test(expr))
            return null;
        if (!(/[+\-*/%^]/.test(expr) || /\(/.test(expr)))
            return null;

        // Tokenize numbers, identifiers, operators, parentheses
        const tokens = [];
        let i = 0;
        while (i < expr.length) {
            const ch = expr.charAt(i);
            if (ch === " " || ch === "\t") {
                i++;
                continue;
            }
            if ((ch >= "0" && ch <= "9") || ch === ".") {
                let start = i;
                let hasDot = (ch === ".");
                i++;
                while (i < expr.length) {
                    const c = expr.charAt(i);
                    if (c >= "0" && c <= "9") {
                        i++;
                    } else if (c === "." && !hasDot) {
                        hasDot = true;
                        i++;
                    } else {
                        break;
                    }
                }
                const num = parseFloat(expr.slice(start, i));
                if (isNaN(num))
                    return null;
                tokens.push({ type: "num", val: num });
                continue;
            }
            if ((ch >= "a" && ch <= "z") || (ch >= "A" && ch <= "Z")) {
                let start = i;
                i++;
                while (i < expr.length) {
                    const c = expr.charAt(i);
                    if ((c >= "a" && c <= "z") || (c >= "A" && c <= "Z"))
                        i++;
                    else
                        break;
                }
                tokens.push({ type: "id", val: expr.slice(start, i).toLowerCase() });
                continue;
            }
            if ("+-*/%^()".indexOf(ch) !== -1) {
                tokens.push({ type: "op", val: ch });
                i++;
                continue;
            }
            return null;
        }
        if (tokens.length === 0)
            return null;

        let pos = 0;
        let usedOpOrFunc = false;

        function peek() { return pos < tokens.length ? tokens[pos] : null; }
        function next() { return tokens[pos++]; }

        function parseExpr() {
            let left = parseTerm();
            if (left === null) return null;
            while (peek() && peek().type === "op" && (peek().val === "+" || peek().val === "-")) {
                const op = next().val;
                usedOpOrFunc = true;
                const right = parseTerm();
                if (right === null) return null;
                left = op === "+" ? (left + right) : (left - right);
            }
            return left;
        }

        function parseTerm() {
            let left = parsePower();
            if (left === null) return null;
            while (peek() && peek().type === "op" && (peek().val === "*" || peek().val === "/" || peek().val === "%")) {
                const op = next().val;
                usedOpOrFunc = true;
                const right = parsePower();
                if (right === null) return null;
                if (op === "*") left = left * right;
                else if (op === "/") left = right === 0 ? NaN : (left / right);
                else left = right === 0 ? NaN : (left % right);
            }
            return left;
        }

        function parsePower() {
            let base = parseUnary();
            if (base === null) return null;
            if (peek() && peek().type === "op" && peek().val === "^") {
                next();
                usedOpOrFunc = true;
                const exp = parsePower();
                if (exp === null) return null;
                return Math.pow(base, exp);
            }
            return base;
        }

        function parseUnary() {
            if (peek() && peek().type === "op" && (peek().val === "+" || peek().val === "-")) {
                const op = next().val;
                const val = parseUnary();
                if (val === null) return null;
                return op === "-" ? -val : val;
            }
            return parsePrimary();
        }

        function parsePrimary() {
            const tok = peek();
            if (!tok) return null;
            if (tok.type === "num") {
                next();
                return tok.val;
            }
            if (tok.type === "id") {
                next();
                if (tok.val === "pi") return Math.PI;
                if (tok.val === "e") return Math.E;
                if (peek() && peek().type === "op" && peek().val === "(") {
                    next();
                    const arg = parseExpr();
                    if (arg === null) return null;
                    if (!peek() || peek().type !== "op" || peek().val !== ")")
                        return null;
                    next();
                    usedOpOrFunc = true;
                    switch (tok.val) {
                    case "sqrt": return Math.sqrt(arg);
                    case "abs": return Math.abs(arg);
                    case "sin": return Math.sin(arg);
                    case "cos": return Math.cos(arg);
                    case "tan": return Math.tan(arg);
                    case "log": return Math.log10 ? Math.log10(arg) : (Math.log(arg) / Math.LN10);
                    case "ln": return Math.log(arg);
                    case "round": return Math.round(arg);
                    case "floor": return Math.floor(arg);
                    case "ceil": return Math.ceil(arg);
                    case "exp": return Math.exp(arg);
                    default: return null;
                    }
                }
                return null;
            }
            if (tok.type === "op" && tok.val === "(") {
                next();
                const val = parseExpr();
                if (val === null) return null;
                if (!peek() || peek().type !== "op" || peek().val !== ")")
                    return null;
                next();
                return val;
            }
            return null;
        }

        const result = parseExpr();
        if (result === null || pos !== tokens.length || !usedOpOrFunc || !isFinite(result))
            return null;
        const cleanNum = Number(result.toPrecision(12));
        return String(cleanNum);
    }

    function buildMathRows(term) {
        const clean = String(term || "").trim();
        const val = root.evalMathExpression(clean);
        if (val === null)
            return [];
        return [{
            id: "math:" + val,
            kind: "math",
            title: "= " + val,
            subtitle: clean + "  ·  Enter to copy result",
            badge: "Calc",
            icon: "󰃬",
            iconPath: "",
            shortcut: "Copy",
            needsConfirm: false,
            payload: { value: val, expression: clean }
        }];
    }

    // === PROVIDERS ===
    function buildAppRows(term, maxCount) {
        const raw = DesktopEntries.applications ? DesktopEntries.applications.values : [];
        const q = String(term || "").toLowerCase();
        const scored = [];
        for (let i = 0; i < raw.length; i++) {
            const e = raw[i];
            if (!e || e.noDisplay) continue;
            const name = String(e.name || "").trim();
            if (!name) continue;
            const lowName = name.toLowerCase();
            const comment = String(e.comment || "").trim();
            const generic = String(e.genericName || "").trim();
            const kw = Array.isArray(e.keywords) ? e.keywords.join(" ") : String(e.keywords || "");
            const hay = (lowName + " " + comment + " " + generic + " " + kw + " " + String(e.execString || "")).toLowerCase();

            let matchScore = 0;
            if (q !== "") {
                if (lowName === q) matchScore = 1000;
                else if (lowName.indexOf(q) === 0) matchScore = 600;
                else if (lowName.indexOf(q) !== -1) matchScore = 350;
                else if (hay.indexOf(q) !== -1) matchScore = 150;
                else continue;
            }
            const appId = String(e.id || name).toLowerCase();
            const fScore = root.frecencyScore(appId);
            scored.push({
                entry: e,
                appId: appId,
                name: name,
                comment: comment || generic || "Application",
                score: matchScore * 10 + fScore
            });
        }
        scored.sort((a, b) => {
            if (b.score !== a.score) return b.score - a.score;
            return a.name.localeCompare(b.name);
        });
        const out = [];
        const limit = Math.min(maxCount, scored.length);
        for (let j = 0; j < limit; j++) {
            const s = scored[j];
            out.push({
                id: "app:" + s.appId,
                kind: "app",
                title: s.name,
                subtitle: s.comment,
                badge: "App",
                icon: "󰣆",
                iconPath: s.entry.icon ? Quickshell.iconPath(s.entry.icon, true) : "",
                shortcut: "",
                needsConfirm: false,
                payload: { entry: s.entry, appId: s.appId }
            });
        }
        return out;
    }

    function buildWindowRows(term, maxCount) {
        const list = HyprService.clients || [];
        const q = String(term || "").toLowerCase();
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const c = list[i];
            if (!c) continue;
            const addr = String(c.address || "").trim();
            if (!addr) continue;
            const title = String(c.title || c.initialTitle || "").trim();
            const cls = String(c.class || c.initialClass || "Window").trim();
            const wsId = (c.workspace && typeof c.workspace.id === "number") ? c.workspace.id : 0;
            const hay = (title + " " + cls + " ws" + wsId).toLowerCase();
            if (q !== "" && hay.indexOf(q) === -1)
                continue;
            out.push({
                id: "win:" + addr,
                kind: "window",
                title: title || cls,
                subtitle: cls + (wsId > 0 ? (" · Workspace " + wsId) : " · Special"),
                badge: wsId > 0 ? ("WS " + wsId) : "Window",
                icon: "󰖯",
                iconPath: "",
                shortcut: "Focus",
                needsConfirm: false,
                payload: { address: addr }
            });
            if (out.length >= maxCount)
                break;
        }
        return out;
    }

    function buildActionRows(term) {
        const q = String(term || "").toLowerCase();
        const out = [];
        for (let i = 0; i < root.actionCatalog.length; i++) {
            const a = root.actionCatalog[i];
            if (q !== "") {
                const hay = (a.title + " " + a.subtitle + " " + a.keys).toLowerCase();
                if (hay.indexOf(q) === -1)
                    continue;
            }
            out.push({
                id: "action:" + a.id,
                kind: "action",
                title: a.title,
                subtitle: a.subtitle,
                badge: a.needsConfirm ? "Confirm" : "Action",
                icon: a.icon,
                iconPath: "",
                shortcut: a.shortcut,
                needsConfirm: a.needsConfirm,
                payload: { actionId: a.id }
            });
        }
        return out;
    }

    function buildRunRows(term) {
        const clean = String(term || "").trim();
        const low = clean.toLowerCase();
        const out = [];
        if (clean !== "") {
            out.push({
                id: "run:live:" + clean,
                kind: "run",
                title: "Run command: " + clean,
                subtitle: "Enter: run in background  ·  Shift+Enter: run in Alacritty",
                badge: "Run",
                icon: "",
                iconPath: "",
                shortcut: "",
                needsConfirm: false,
                payload: { cmd: clean }
            });
        }
        const seen = ({});
        if (clean !== "")
            seen[clean] = true;
        for (let i = 0; i < root.cmdHistory.length; i++) {
            const h = String(root.cmdHistory[i] || "").trim();
            if (!h || seen[h])
                continue;
            seen[h] = true;
            if (low !== "" && h.toLowerCase().indexOf(low) === -1)
                continue;
            out.push({
                id: "run:hist:" + h,
                kind: "run",
                title: h,
                subtitle: "Recent command  ·  Enter: background · Shift+Enter: terminal",
                badge: "History",
                icon: "󰋚",
                iconPath: "",
                shortcut: "",
                needsConfirm: false,
                payload: { cmd: h }
            });
            if (out.length >= 16)
                break;
        }
        return out;
    }

    function buildFileRows() {
        const out = [];
        for (let i = 0; i < root.fileItems.length; i++) {
            const f = root.fileItems[i];
            out.push({
                id: "file:" + f.path,
                kind: "file",
                title: f.name,
                subtitle: f.relPath + "  ·  Enter open · Ctrl+C copy path",
                badge: f.isDir ? "Folder" : "File",
                icon: f.isDir ? "󰉋" : "󰈔",
                iconPath: "",
                shortcut: "",
                needsConfirm: false,
                payload: { path: f.path, isDir: f.isDir }
            });
        }
        return out;
    }

    function buildClipboardRows(term) {
        void ClipboardService._rev;
        const items = ClipboardService.filterEntries(term);
        const out = [];
        for (let i = 0; i < items.length; i++) {
            const entry = items[i];
            if (!entry)
                continue;
            out.push({
                id: "clip:" + entry.id + ":" + (entry.pinned ? "1" : "0"),
                kind: "clipboard",
                title: entry.preview,
                subtitle: entry.isImage
                    ? (entry.imgWidth + "×" + entry.imgHeight + " · " + String(entry.format || "png").toUpperCase() + (entry.pinned ? " · Pinned" : ""))
                    : (entry.pinned ? "Pinned · Enter copy · Ctrl+P unpin · Shift+Del remove" : "Enter copy · Ctrl+P pin · Shift+Del remove"),
                badge: entry.isImage ? (entry.imgWidth + "×" + entry.imgHeight) : (entry.pinned ? "Pinned" : ""),
                icon: entry.isImage ? "󰋩" : (entry.pinned ? "󰐃" : "󰅌"),
                iconPath: "",
                shortcut: "",
                needsConfirm: false,
                payload: { entry: entry }
            });
        }
        return out;
    }

    readonly property var results: {
        void root._rev;
        void root.frecencyMap;
        void root.cmdHistory;
        void HyprService.clients;
        void HardwareService.recOn;
        void HardwareService.gameMode;
        void Prefs.notifMode;
        void ClipboardService._rev;

        if (root.isRestState)
            return [];

        const m = root.effectiveMode;
        const t = root.searchTerm;

        if (m === "clipboard")
            return root.buildClipboardRows(t);
        if (m === "run")
            return root.buildRunRows(t);
        if (m === "actions")
            return root.buildActionRows(t);
        if (m === "files")
            return root.buildFileRows();
        if (m === "apps")
            return root.buildAppRows(t, 36);
        if (m === "windows")
            return root.buildWindowRows(t, 30);

        // Unified "all" mode: inline math + matching apps + open windows + quick utility actions
        const merged = [];
        if (t !== "") {
            const mathRows = root.buildMathRows(t);
            for (let mIdx = 0; mIdx < mathRows.length; mIdx++)
                merged.push(mathRows[mIdx]);
        }
        const apps = root.buildAppRows(t, 18);
        for (let i = 0; i < apps.length; i++)
            merged.push(apps[i]);
        const wins = root.buildWindowRows(t, 8);
        for (let j = 0; j < wins.length; j++)
            merged.push(wins[j]);
        if (t.length >= 2) {
            const acts = root.buildActionRows(t);
            const actLimit = Math.min(4, acts.length);
            for (let a = 0; a < actLimit; a++)
                merged.push(acts[a]);
        }
        return merged;
    }

    readonly property string emptyHint: {
        if (root.busy) return "Searching...";
        const m = root.effectiveMode;
        if (m === "clipboard") {
            if (!ClipboardService.available) return "cliphist is not installed";
            return root.searchTerm === "" ? "Clipboard history is empty" : ("No clipboard entries matching \"" + root.searchTerm + "\"");
        }
        if (m === "run") return "Type a shell command (e.g. > htop or > pavucontrol)";
        if (m === "files") {
            if (!root.fileAvailable) return "fd is not installed";
            return root.searchTerm === "" ? "Type a filename to search in ~ (up to 4 levels)" : ("No files matching \"" + root.searchTerm + "\"");
        }
        if (m === "windows") return "No open windows found";
        if (m === "actions") return "No matching system actions";
        return "No results matching \"" + root.searchTerm + "\"";
    }

    function copyTextToClipboard(val, label) {
        const s = String(val || "");
        if (!s) return;
        Quickshell.execDetached([
            "sh", "-c",
            "command -v wl-copy >/dev/null 2>&1 && printf '%s' \"$1\" | wl-copy || true",
            "arzon-wl-copy", s
        ]);
        root.feedback("Copied " + (label || s) + " to clipboard");
    }

    function copyItem(item) {
        if (!item || !item.payload) return false;
        if (item.kind === "clipboard" && item.payload.entry) {
            return ClipboardService.copy(item.payload.entry, true);
        }
        if (item.kind === "math" && item.payload.value) {
            root.copyTextToClipboard(item.payload.value, item.payload.value);
            return true;
        }
        if (item.kind === "file" && item.payload.path) {
            root.copyTextToClipboard(item.payload.path, item.title);
            return true;
        }
        if (item.kind === "run" && item.payload.cmd) {
            root.copyTextToClipboard(item.payload.cmd, item.payload.cmd);
            return true;
        }
        return false;
    }

    function togglePinClipboardItem(item) {
        if (!item || item.kind !== "clipboard" || !item.payload || !item.payload.entry)
            return false;
        const pinnedNow = ClipboardService.togglePin(item.payload.entry);
        root.feedback(pinnedNow ? "Pinned to top" : "Unpinned from clipboard");
        return true;
    }

    function deleteClipboardItem(item) {
        if (!item || item.kind !== "clipboard" || !item.payload || !item.payload.entry)
            return false;
        ClipboardService.deleteEntry(item.payload.entry);
        root.feedback("Deleted clipboard entry");
        return true;
    }

    function executeItem(item, inTerminal) {
        if (!item) return false;
        if (item.kind === "clipboard" && item.payload && item.payload.entry) {
            ClipboardService.copy(item.payload.entry, true);
            root.requestClose();
            return true;
        }
        if (item.kind === "math") {
            root.copyTextToClipboard(item.payload.value, item.payload.value);
            root.requestClose();
            return true;
        }
        if (item.kind === "run") {
            const cmd = String(item.payload.cmd || "").trim();
            if (!cmd) return false;
            root.recordCommand(cmd);
            if (inTerminal) {
                Quickshell.execDetached([
                    "alacritty", "-e", "sh", "-c",
                    cmd + '; echo ""; read -n 1 -p "Press any key..."'
                ]);
            } else {
                Quickshell.execDetached(["sh", "-c", cmd]);
            }
            root.requestClose();
            return true;
        }
        if (item.kind === "app") {
            if (item.payload.entry) {
                root.recordAppLaunch(item.payload.appId);
                item.payload.entry.execute();
                root.requestClose();
                return true;
            }
            return false;
        }
        if (item.kind === "window") {
            HyprService.focusWindow(item.payload.address);
            root.requestClose();
            return true;
        }
        if (item.kind === "action") {
            const actId = item.payload.actionId;
            if (actId !== "wallpapers" && actId !== "clipboard" && actId !== "keybinds" && actId !== "audio-mixer" && actId !== "windows" && actId !== "dropzone" && actId !== "hub" && actId !== "edit-widgets")
                root.requestClose();
            root.triggerAction(actId);
            return true;
        }
        if (item.kind === "file") {
            Quickshell.execDetached(["xdg-open", item.payload.path]);
            root.requestClose();
            return true;
        }
        return false;
    }
}
