# Quickshell (`modules/home/dots/quickshell/`)

Desktop shell completo em QML (**Qt 6.11.3**) com estética **Material 3 Expressive**, otimizado para monitor 180Hz / Direct Scanout e **0% de CPU em idle**.

## Estrutura de Módulos

- `shell.qml` / `ShellBody.qml`: ponto de entrada com pragmas Qt6 e raiz que monta a barra, widgets por tela e painéis/overlays sob demanda via `LazyLoader`.
- `Theme.qml` / `Prefs.qml`: tokens Material 3 reativos (lidos de `~/.cache/arzon/matugen.json` + 7 presets fixos) e preferências persistentes em `~/.local/state/arzon/qs-prefs.json`.
- `bar/`: barra superior (`BarWindow.qml`) e pílulas (`ActiveWindowPill`, `WorkspacesPill`, `ClockPill`, `ChronoPill`, `MediaPill`, `SystemPill`, `TrayPill`, `NotifPill`, `PrivacyPill`, `RecPill`, `PinPill`).
- `panels/`: painéis e overlays (`ControlCenter`, `AudioMixerPanel`, `MediaPlayerPanel`, `ClockPanel`, `NotifPanel`, `NotifToasts`, `OsdOverlay`, `PowerPanel`, `PrivacyPopup`, `TrayMenuPopup`, `PolkitDialog`, `PhoneDropZone`, `KeybindsOverlay`, `WindowSwitcherOverlay`, `MorphDockLauncher`).
- `launcher/`, `dock/`, `overview/`, `hub/`, `lock/`, `shot/`, `widgets/`, `edit/`: Command Palette + Rest Dashboard, gaveta de wallpapers, Workspace Overview, Settings Hub, Lock Screen PAM nativo, captura congelada + Reference Pins, camada de Desktop Widgets e modo de edição.
- `services/`: singletons reativos (`AudioService`, `BluetoothService`, `CavaService`, `ChronoService`, `ClipboardService`, `ClockService`, `HardwareService`, `HyprService`, `IdleService`, `KdeConnectService`, `KeybindsService`, `LyricsService`, `MediaService`, `NetworkService`, `NotificationService`, `OsdService`, `PrivacyService`, `SoundService`, `TailscaleService`, `ThemeBridge`, `WallpaperService`, `WeatherService`).
- `ui/`: componentes reutilizáveis (`Anim`, `BarFlare`, `Card`, `Chip`, `CircularGauge`, `ConcaveCorner`, `ConcaveFillet`, `DragManager`, `Icon`, `KeyCap`, `Pill`, `PopupSurface`, `RoundedArt`, `SkewedArt`, `Slider`, `StateLayer`, `Switch`, `Tabs`).
- `scripts/`:
  - `apply-palette.sh` + `gen-folder-icons.py`: motor unificado de paleta Material 3 + pastas dinâmicas do Nautilus.
  - `media-ctl.sh`, `media-probe.sh`, `mpv-guard.lua`: controle MPRIS e backend `My Music` (`mpv` + `yt-dlp`).
  - `app-updater.sh`: atualizador interativo de apps Nix (`nh home switch`), sistema (`nh os switch`) e Flatpak disparado pelo Settings Hub.
  - `control-ctl.sh`, `control-info.sh`, `audio-ctl.sh`, `huion-ctl.sh`, `replay-ctl.sh`, `screenshot.sh`, `clipboard-picker.sh`, `kdeconnect-share.sh`, `wp-thumbs.sh`.
  - `qs-lint.sh`: gate obrigatório de validação QML.

## Validação Local

```bash
# Gate qmllint + regras de segurança Qt 6.11.3
~/arzon130/modules/home/dots/quickshell/scripts/qs-lint.sh

# Teste de boot limpo (0 ERROR, 0 WARN scene, 0 binding loops)
timeout 6 quickshell -v -p ~/arzon130/modules/home/dots/quickshell

# Recarregar sessão ativa
~/.config/hypr/scripts/shell-ipc.sh reload
```
