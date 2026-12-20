# Vellum Shell célstruktúra

Ez a dokumentum a shell végleges, feature-alapú szerkezetét írja le. A gyökérben csak a stabil belépési pontok, a felhasználói adatok és a külső segédprogramok maradnak. Az alkalmazás-összeállítás az `app/`, a platform- és állapotkezelés a `core/`, az újrahasznosítható vizuális elemek a `ui/`, az önálló felületek pedig a `features/` könyvtárba kerülnek.

## Célfa

```text
vellum_shell/
├── shell.qml                         # Stabil fő belépési pont, csak kompozíció
├── LockShell.qml                     # Stabil külön processzes lock belépési pont
├── GreeterShell.qml                  # greetd greeter belépési pont (telepítve shell.qml)
├── SplashShell.qml                   # Munkamenet eleji indítóképernyő (a shell-start indítja)
├── layout.md                         # Architektúra és célstruktúra
├── README.md                         # Telepítés, használat és IPC dokumentáció
├── AGENTS.md                         # Közreműködői útmutató (a CLAUDE.md ide mutat)
├── CLAUDE.md                         # Az AGENTS.md betöltése Claude Code alatt
├── .agents/skills/vellum-plugin-dev/ # Agent skill: pluginírás (SKILL.md)
├── .claude/skills/vellum-plugin-dev  # Symlink a fenti skillre Claude Code-nak
├── app/                              # Alkalmazásszintű összekötés
│   ├── LazyPopup.qml                 # Popup héj: az objektumfa csak nyitáskor épül fel
│   ├── PopupCoordinator.qml          # Popup kizárás, monitor és nyitási szabályok
│   └── ShellIpc.qml                  # Publikus Quickshell IPC felület
├── assets/                           # Logó, képernyőkép, betűk (fonts/: Cormorant Garamond, OFL)
│   ├── Overview.png
│   ├── screensaver/                  # A képernyővédő-témák GIF bemutatói (README)
│   └── vellum-logo.svg               # A shell emblémája QML-en kívüli használatra
├── backend/
│   ├── src/
│   │   ├── ipc/
│   │   │   ├── client.rs             # CLI kliens ugyanahhoz a sockethez
│   │   │   ├── hub.rs                # Snapshotok, szétszórás és lazy topicok
│   │   │   ├── mod.rs
│   │   │   ├── protocol.rs           # Newline-delimited JSON protokoll
│   │   │   └── server.rs             # Unix socket szerver
│   │   ├── modules/
│   │   │   ├── ai.rs                 # AI-előfizetések limitjei: beépített és saját szolgáltatók
│   │   │   ├── audio.rs              # Hangkártya-profilok (pw-dump, wpctl), stream-áthelyezés
│   │   │   ├── brightness.rs         # Háttérvilágítás: sysfs értesítés, logind SetBrightness
│   │   │   ├── calendar.rs           # Google Naptár: OAuth (loopback + PKCE) és események
│   │   │   ├── clipboard/
│   │   │   │   ├── mod.rs            # Vágólap-előzmény modul (mindig fut)
│   │   │   │   ├── store.rs          # Előzmény a lemezen: index, tartalom, előnézetek
│   │   │   │   └── wayland.rs        # wlr-data-control figyelő és forrás
│   │   │   ├── health.rs             # Verzió, pid, uptime; a huzalozás próbája
│   │   │   ├── hypr.rs               # Hyprland monitorok és kompozitor-opciók
│   │   │   ├── mod.rs
│   │   │   ├── netsecrets.rs         # NetworkManager secret agent: jelszókérés a shellben
│   │   │   ├── network.rs            # Aktív kapcsolat, LAN cím, VPN jelenlét
│   │   │   ├── portal/
│   │   │   │   ├── mod.rs            # xdg-desktop-portal backend (mindig fut): kérések, shell-válasz, GTK-tartalék
│   │   │   │   ├── dialogs.rs        # AppChooser, Access, Account, DynamicLauncher
│   │   │   │   ├── email.rs          # Email: xdg-email indítása
│   │   │   │   ├── filechooser.rs    # FileChooser: megnyitás, mentés, mappa
│   │   │   │   ├── gvariant.rs       # GVariant szövegformátum (gsettings kimenete) olvasása
│   │   │   │   ├── inhibit.rs        # Inhibit: logind zárak, tétlenség-gátlás, munkamenet-figyelő
│   │   │   │   ├── notification.rs   # Notification: továbbítás az értesítési szervernek
│   │   │   │   ├── print.rs          # Print: továbbítás a GTK portálnak
│   │   │   │   ├── settings.rs       # Settings: appearance a témából, GSettings, változásjelzés
│   │   │   │   └── wallpaper.rs      # Wallpaper: előnézet, másolás, beállítás a téma-motorral
│   │   │   ├── privacy.rs            # Kamerát használó folyamatok
│   │   │   ├── removable.rs          # Cserélhető adathordozók udisks2-n
│   │   │   ├── session.rs            # Zárolás alvás előtt (logind delay inhibitor)
│   │   │   ├── sysstats.rs           # CPU, RAM és lemez
│   │   │   ├── theme.rs              # A paletta mint topic, a témaváltás mint parancs
│   │   │   ├── vpn.rs                # ProtonVPN állapot és vezérlés
│   │   │   └── weather.rs            # Open-Meteo lekérdezés és formázás
│   │   ├── theme/
│   │   │   ├── generators/
│   │   │   │   ├── btop.rs           # btop színséma
│   │   │   │   ├── fastfetch.rs      # Fastfetch konfiguráció és logó
│   │   │   │   ├── folder_icons.rs   # Palettából generált mappaikon-téma
│   │   │   │   ├── gtk.rs            # GTK3/GTK4 színváltozók
│   │   │   │   ├── hyprland.rs       # Ablakkeret-színek
│   │   │   │   ├── hyprtoolkit.rs    # Hyprland GUI (megosztásválasztó) palettája
│   │   │   │   ├── icon.rs           # Ikontéma választása és beállítása
│   │   │   │   ├── kitty.rs          # kitty színséma
│   │   │   │   ├── mod.rs
│   │   │   │   ├── neovim.rs         # Neovim colorscheme (LazyVim)
│   │   │   │   ├── qt6ct.rs           # Qt6/portal színpaletta
│   │   │   │   ├── t3code.rs         # T3 Code környezeti téma (JSON)
│   │   │   │   └── zen.rs            # Zen Browser stíluslapok és profil-bekötés
│   │   │   ├── color.rs              # Színműveletek (mix, luminancia, árnyalat)
│   │   │   ├── material.rs           # Natív Material You paletta háttérképből
│   │   │   ├── mod.rs
│   │   │   ├── palette.rs            # A theme.conf olvasása
│   │   │   ├── paths.rs              # A backend által ismert útvonalak
│   │   │   └── render.rs             # Sablonmotor és atomikus fájlkiírás
│   │   ├── dbus.rs                   # Megosztott rendszerbusz-kapcsolat
│   │   ├── edid.rs                   # Monitor-azonosítás EDID-ből
│   │   ├── greeter.rs                # A greeter állapotmappája és a layout.conf
│   │   ├── lib.rs                    # Könyvtár gyökér a teszteknek és a binárisnak
│   │   ├── login.rs                  # Közös logind proxyk és a grafikus munkamenet
│   │   ├── main.rs                   # CLI és daemon belépési pont
│   │   ├── module.rs                 # A `Module` trait és a modul-önleírás
│   │   ├── nm.rs                     # NetworkManager D-Bus proxyk
│   │   ├── proc.rs                   # Külső parancsok időkorláttal, folyamatcsoportként
│   │   └── secret.rs                 # Secret Service kulcstár (a naptár tokenje)
│   ├── templates/                    # Téma-sablonok ({{KULCS}} helyőrzőkkel)
│   │   ├── btop.theme.tmpl
│   │   ├── dynamic-theme.conf.tmpl
│   │   ├── folder-icon.svg.tmpl
│   │   ├── gtk-theme.css.tmpl
│   │   ├── hyprland-colors.lua.tmpl
│   │   ├── hyprtoolkit.conf.tmpl
│   │   ├── kitty.conf.tmpl
│   │   ├── nvim-colors.lua.tmpl
│   │   ├── qt6ct-colors.conf.tmpl
│   │   ├── zen-content-theme.css.tmpl
│   │   └── zen-theme.css.tmpl
│   ├── tests/
│   │   ├── golden/                   # A régi bash generátorok rögzített kimenete
│   │   ├── golden.rs                 # Golden teszt a bash baseline ellen
│   │   ├── greeter_background.rs     # A greeter háttérkép-másolata
│   │   ├── ipc_contract.rs           # A `vellum describe` szerződés pillanatképe
│   │   └── theme_transaction.rs      # Témaváltás: minden kimenet vagy egyik sem
│   ├── build.rs                      # Git revízió beégetése a binárisba
│   ├── Cargo.lock
│   ├── Cargo.toml
│   └── rustfmt.toml                  # A fa stílusához rögzített formázás
├── core/                             # UI-független shell szolgáltatások
│   ├── AiUsageController.qml         # AI-használat a backend `ai` topicjából
│   ├── AudioSummaryController.qml    # Panel hangerőállapot, 100%-os felső korlát
│   ├── BrightnessController.qml      # Beépített kijelző fényereje a `brightness` topicból
│   ├── BarLayoutController.qml       # Topbar modulzónák és perzisztens sorrend
│   ├── Backend.qml
│   ├── BatteryStatusController.qml   # Opcionális rendszerakku állapot
│   ├── BluetoothStatusController.qml # Bluez adapter és eszközlista nézete
│   ├── CalendarController.qml        # Google Naptár a backend `calendar` topicjából, napi index
│   ├── CavaController.qml            # Hangvizualizáció, csak lejátszás közben fut
│   ├── GameModeController.qml        # Játék mód: teljes képernyő / játékablak észlelése, `hypr.gameMode`
│   ├── IdleWatch.qml                 # Tétlenség-figyelő, ami az időkorlát változását is követi
│   ├── MprisController.qml           # Aktív médialejátszó kiválasztása
│   ├── NetworkStatusController.qml   # Aktív kapcsolat a backend `network` topicjából
│   ├── Paths.qml                     # XDG- és shell-útvonalak egyetlen forrásból
│   ├── PluginApi.qml                 # A pluginok `api` objektuma (plugin API 1)
│   ├── PluginManifest.js             # A `plugin.json` ellenőrzése (tiszta JS, tesztelt)
│   ├── PluginRegistry.qml            # Pluginok felfedezése, ki/be kapcsolás, példányosítás
│   ├── PluginSlot.qml                # Egy plugin bar- vagy settings-példányának helye
│   ├── PrivacyController.qml         # Mikrofon- és kamerahasználat figyelése
│   ├── RemovableDeviceController.qml # Cserélhető kötetek és mount műveletek
│   ├── SettingsStore.qml             # Felhasználói beállítások egyetlen `settings.json`-ban
│   ├── TerminalController.qml        # Alapértelmezett terminál (`xdg-terminals.list`)
│   ├── ThemeStore.qml                # Paletta betöltése, frissítése és színátmenete
│   ├── VpnController.qml             # ProtonVPN állapot a backend `vpn` topicjából
│   ├── WallpaperController.qml       # Háttérkép állapot, monitorablakok és tus-átmenet
│   ├── shaders/                      # wallpaper-fan.frag (legyező-átmenet) és a .qsb
│   ├── WeatherController.qml         # Időjárásállapot a backend `weather` topicjából
│   └── WorkspaceController.qml       # Hyprland workspace állapot
├── features/                         # Önálló shell funkciók
│   ├── about/
│   │   └── FastfetchTerminal.qml     # Lebego kitty ablak fastfetch-csel
│   ├── ai/
│   │   └── AiUsagePopup.qml          # AI-előfizetések limitjei (a daemon `ai` topicja)
│   ├── appearance/
│   │   ├── AppearanceStudio.qml      # Teljes képernyős ablak: háttérkép- és témanézet
│   │   ├── BrushStroke.qml           # Ecsetvonás a kijelölt nézet neve alatt
│   │   ├── FanDeck.qml               # Közös festékminta-legyező csappal
│   │   ├── StudioBackdrop.qml        # Teljes képernyős háttérkép átúszással
│   │   ├── ThemeBlade.qml            # Téma-lap: háttér + "Aa", akcentus- és terminálsávok
│   │   ├── ThemePickerController.qml # Téma: élő előnézet, Enterre `theme apply`
│   │   ├── WallpaperBlade.qml        # Háttérkép-lap: a kép ékbe vágott szelete
│   │   └── WallpaperPickerController.qml # Háttérkép: Enterre `setWallpaper`
│   ├── audio/
│   │   ├── AudioPopup.qml
│   │   ├── DeviceCard.qml            # Alapértelmezett eszköz, benne az eszközváltó lista
│   │   ├── EmptyCard.qml             # Üres állapot (nincs eszköz)
│   │   ├── StreamRow.qml             # Lejátszó vagy felvevő alkalmazás
│   │   └── VolumeBar.qml             # Lekerekített hangerő-csúszka gombbal
│   ├── bar/
│   │   ├── AiStatusItem.qml          # AI használat jelző a sávon
│   │   ├── AudioStatusItem.qml
│   │   ├── BarWindow.qml
│   │   ├── BatteryStatusItem.qml
│   │   ├── BluetoothStatusItem.qml
│   │   ├── BtopStatusItem.qml
│   │   ├── CenterClock.qml
│   │   ├── ConnectivityStatusItem.qml # Hálózat + VPN egyetlen modulban
│   │   ├── NotificationStatusItem.qml
│   │   ├── PrivacyStatusItem.qml     # Mikrofon/kamera jelző a workspacek mellett
│   │   ├── RemovableDeviceStatusItem.qml
│   │   ├── TrayGroup.qml
│   │   └── WorkspaceGroup.qml
│   ├── bluetooth/
│   │   └── BluetoothPopup.qml
│   ├── clipboard/
│   │   ├── ClipboardController.qml
│   │   ├── ClipboardPopup.qml
│   │   └── ClipboardResultRow.qml
│   ├── launcher/
│   │   ├── DesktopIconResolver.qml
│   │   ├── EmojiData.qml             # Emoji adatbázis a launchernek
│   │   ├── FrecencyStore.qml
│   │   ├── LauncherActions.qml       # Rendszerműveletek a launcherben
│   │   ├── LauncherPopup.qml
│   │   └── LauncherResultRow.qml
│   ├── livewallpaper/
│   │   ├── LiveAudio.qml             # Közös hang-elemzés (cava spektrum) az élő hátterekhez
│   │   ├── LiveScenes.qml            # Az élő háttér-jelenetek listája
│   │   ├── LiveWallpaper.qml         # Egy jelenet: teljes képernyős shader a témaszínekkel
│   │   └── shaders/                  # Jelenetenként egy .frag + common.glsl, és a lefordított .qsb
│   ├── lock/
│   │   ├── AmbientLockView.qml       # Többi monitor ambient nézete
│   │   ├── AuthenticationController.qml
│   │   ├── GreeterAccounts.qml       # Felhasználók, munkamenetek, utolsó választás
│   │   ├── GreeterActionButton.qml   # Energia- és kiosztásgomb
│   │   ├── GreeterChoice.qml         # Felfelé nyíló felhasználó- / munkamenet-választó
│   │   ├── GreeterInputView.qml      # Greeter beviteli monitor
│   │   ├── GreeterRoot.qml           # GreeterShell.qml belső implementációja
│   │   ├── GreeterSessionController.qml # greetd hitelesítés és indítás
│   │   ├── GreeterThemeController.qml # Paletta, háttérkép, kiosztás /var/lib/vellum-greeter-ből
│   │   ├── ExposureLine.qml          # Fénycsík: jelszóvonások utófénnyel, ellenőrzés, hiba, feloldás
│   │   ├── LockBackground.qml        # Befagyott háttérkép; gépeléskor 2,39:1 sávok, homály, árnyék
│   │   ├── InputLockView.qml         # Beviteli monitor: óra a sávban, felhasználó, fénycsík
│   │   ├── LockClock.qml             # Kis óra és dátum az alsó sáv középvonalán
│   │   ├── LockFrame.qml             # Közös geometria: sávmagasság, margó, a csík helye
│   │   ├── LockReveal.qml            # Közös fokozatos megjelenés
│   │   ├── LockRoot.qml              # LockShell.qml belső implementációja
│   │   ├── LockScreenSettingsController.qml
│   │   ├── LockStatusLine.qml        # Hitelesítési állapot a mező alatt
│   │   ├── LockThemeController.qml   # Paletta és háttérkép a `theme` topicból
│   │   ├── PasswordField.qml         # Láthatatlan TextInput a fénycsíkon
│   │   ├── lockkeys.js               # Caps Lock a begépelt betűből
│   │   └── PowerStatusController.qml
│   ├── connectivity/
│   │   ├── ConnectivityPopup.qml     # Közös Wi-Fi/VPN panel fülekkel
│   │   ├── NetworkController.qml     # A backend Wi-Fi műveleteinek UI-kliense
│   │   ├── NetworkPanel.qml          # Wi-Fi fül tartalma
│   │   ├── NetworkSecretAgent.qml    # A `netsecrets` topic kliense (válasz, elutasítás)
│   │   ├── NetworkSecretDialog.qml   # Hálózati jelszókérő overlay
│   │   ├── ThroughputController.qml  # Le-/feltöltési sebesség a /proc/net/dev-ből
│   │   └── VpnPanel.qml              # Proton VPN fül tartalma
│   ├── media/
│   │   ├── CalendarCard.qml            # Havi rács, eseményes napokon ponttal
│   │   ├── CalendarDetail.qml          # Kinagyított naptár; bekötve a nap eseményeivel
│   │   ├── MediaPopup.qml              # Dashboard: lejátszó felül, alatta naptár/időjárás/rendszer
│   │   ├── PlaybackPositionController.qml
│   │   ├── PlayerBand.qml              # Borítós lejátszósáv, csendben vékony sorrá húzódik
│   │   ├── SystemStatsCard.qml
│   │   ├── SystemStatsController.qml
│   │   ├── WeatherDetail.qml           # Kinagyított időjárás: mostani mérések és öt napos előrejelzés
│   │   └── WeatherSummaryCard.qml
│   ├── notifications/
│   │   ├── NotificationCenter.qml
│   │   ├── NotificationEntryRow.qml  # Egyetlen értesítés sor akciógombokkal
│   │   ├── NotificationGroup.qml     # Alkalmazás szerinti csoport fejléccel és nyitható listával
│   │   ├── NotificationsController.qml
│   │   ├── NotificationsHost.qml
│   │   └── NotificationToast.qml
│   ├── osd/
│   │   └── VolumeOsd.qml             # Hangerő OSD
│   ├── polkit/
│   │   └── PolkitDialog.qml          # Polkit hitelesítési ügynök
│   ├── portal/
│   │   ├── AppChooserDialog.qml      # „Megnyitás ezzel” lista
│   │   ├── FileChooserDialog.qml     # Megnyitás/mentés overlay: helyek, mappalista, szűrők
│   │   ├── PortalController.qml      # A `portal` topic kliense (válasz, elvetés, útvonal, gátlások)
│   │   └── PortalPromptDialog.qml    # Engedély, fiókadat, indító és háttérkép kérése
│   ├── privacy/
│   │   └── PrivacyPopup.qml          # Mikrofont/kamerát használó appok listája
│   ├── removable/
│   │   └── RemovableDevicePopup.qml  # Mount, unmount, megnyitás és leválasztás
│   ├── screensaver/
│   │   ├── AsciiScene.qml            # Két shader-menet: raymarch + karakterrács
│   │   ├── ScreensaverController.qml # Tétlenség, indítás, bármilyen bemenetre leáll
│   │   ├── ScreensaverThemes.js      # Témák palettája és az évszak-naptár
│   │   ├── ScreensaverWindow.qml     # Monitoronként egy overlay réteg
│   │   └── shaders/                  # Témánként egy .frag + common.glsl, és a lefordított .qsb
│   ├── screenshot/
│   │   └── ScreenshotController.qml  # Képernyőkép-módok indítása
│   ├── settings/
│   │   ├── AiPage.qml                # AI panel szolgáltatói: be/ki, saját parancsok
│   │   ├── AutostartController.qml   # XDG autostart és systemd user service állapot
│   │   ├── AutostartPage.qml         # Autostart és szolgáltatáskezelő
│   │   ├── BarLayoutPage.qml         # Topbar-szerkesztő: előnézet, kijelölt modul, rejtett polc
│   │   ├── BarLayoutPreview.qml      # A sáv vízszintes előnézete bal/közép/jobb zónával
│   │   ├── BarModuleChip.qml         # Húzható modul: ikon a sávon, felirattal a polcon
│   │   ├── CalendarPage.qml          # Google Naptár bejelentkezés és naptárválasztás
│   │   ├── DefaultAppsController.qml # MIME-alapú alapértelmezett alkalmazások és terminál
│   │   ├── DefaultAppsPage.qml       # Alapértelmezett alkalmazások oldala
│   │   ├── DisplayPage.qml           # Monitorok, visszaszámlálós megerősítéssel
│   │   ├── InputPage.qml             # Bevitel oldal
│   │   ├── KeybindingsController.qml # Gyorsbillentyűk beolvasása
│   │   ├── KeybindingsPage.qml       # Kereshető gyorsbillentyű-jegyzék
│   │   ├── MonitorCanvas.qml         # Monitor-elrendezés vászon
│   │   ├── PluginsPage.qml           # Pluginok kapcsolói és saját beállításaik
│   │   ├── SegmentedTabs.qml         # Nézetváltó (pl. Login apps / User services)
│   │   ├── SettingsController.qml    # A settings állapota és backend-hívásai
│   │   ├── SettingsSection.qml       # Szekció: cím, leírás, műveletek, sorok kártyában
│   │   ├── SettingsSidebar.qml       # Oldalsáv: kereső, csoportos lista, daemon-állapot
│   │   ├── SettingsWindow.qml        # A settings FloatingWindow ablaka
│   │   ├── SoundController.qml       # Hangkártya-profilok és áthelyezés az `audio` modulból
│   │   ├── SoundPage.qml             # Hang oldal: eszközök, alkalmazások, kártyaprofilok
│   │   ├── StatusBadge.qml           # Rövid állapotcímke egy sor szélén
│   │   ├── SystemController.qml      # Rendszer-oldal állapota
│   │   ├── SystemPage.qml            # Rendszer oldal
│   │   ├── TextSetting.qml           # Szöveges beállítás
│   │   └── WindowsPage.qml           # Ablakok oldal
│   ├── tray/
│   │   └── TrayMenu.qml
│   └── welcome/
│       ├── WelcomeController.qml     # `scripts/doctor --json` egyszeri futtatása, indulási döntés
│       └── WelcomeWindow.qml         # Első lépések és a hiányzó elemek javítása
├── hypr/                             # Telepíthető Hyprland modulok
│   ├── splash/
│   │   ├── SplashHandoff.qml         # Fő shell oldal: kész háttérképnél `splash dismiss`
│   │   ├── SplashRoot.qml            # Külön példány: tus-terülés, kiírt logó, felszakadás
│   │   ├── SplashView.qml            # Egy kijelző lapja: papír, ensō, logó, felirat
│   │   └── shaders/                  # splash-ink.frag + a lefordított .qsb
│   ├── alt-tab.lua                   # Alt+Tab az aktuális munkaterületen, MRU sorrendben
│   ├── autostart.lua                 # Session-környezet és a shell indítása
│   ├── bindings.lua                  # A shell gyorsbillentyűi
│   ├── defaults.lua                  # Bemenet, kinézet, animációk (a vellum_tuning felülírja)
│   └── rules.lua                     # Ablak- és layer-szabályok
├── nvim/                             # Telepíthető Neovim modulok
│   ├── vellum-keys/                  # Állandó gyorsbillentyű-súgó plugin
│   │   └── lua/vellum_keys/
│   │       ├── init.lua              # Lebegő ablak, módkövetés, kapcsoló
│   │       └── keys.lua              # A súgó tartalma módonként
│   ├── vellum-keys.lua               # LazyVim spec a súgóhoz
│   └── vellum.lua                    # LazyVim spec: colorscheme és élő újratöltés
├── pam/                              # PAM profil a zárolóképernyőhöz
│   └── vellum-shell
├── plugins/                          # Opcionális pluginok, bekapcsolásig nem futnak
│   ├── README.md                     # Rövid útmutató; a teljes leírás a skill
│   └── uptime/                       # Referencia-plugin: main, barWidget, settings
├── scripts/                          # Külső shell műveletek
│   ├── aur-install
│   ├── backend-install
│   ├── community-install             # AUR (Arch) vagy COPR (Fedora)
│   ├── doctor                        # Mi hiányzik: szöveg vagy --json (a Welcome ablaknak)
│   ├── fastfetch-panel               # Az about ablak tartalma
│   ├── build-shaders                 # .frag -> .qsb (csak shader szerkesztése után)
│   ├── screensaver-cursor            # Egérmutató elrejtése a képernyővédő alatt
│   ├── portal                        # A Vellum portál-backend be/ki az xdg-desktop-portalban
│   ├── floating-terminal
│   ├── greeter-install               # greetd greeter telepítése / előnézete
│   ├── keybindings-list
│   ├── lib.sh
│   ├── lockscreen-monitor
│   ├── pkg-install
│   ├── pkg-remove
│   ├── screenshot-capture            # A képernyőkép-módok leképezése a hyprscreenshot kapcsolóira
│   ├── settings-autostart
│   ├── settings-migrate              # Régi beállításfájlok átemelése a `settings.json`-ba
│   ├── shell-run                     # Felügyelt Quickshell: összeomlás után újraindítja
│   ├── test-vm                       # Eldobható QEMU teszt-VM (Arch/Fedora) a telepítő kipróbálásához
│   ├── shell-start
│   ├── theme-refresh
│   ├── tui-install
│   ├── tui-remove
│   ├── weather-location
│   ├── webapp-install
│   └── webapp-remove
├── greeter/
│   └── hyprland.lua                  # A greeter compositor konfigja (root tulajdonú)
├── systemd/                          # A backend user service-e
│   └── vellum-shelld.service
├── themes/                           # Deklaratív színpaletták
│   ├── catppuccin-mocha/
│   │   └── theme.conf
│   ├── dynamic-matugen/
│   │   └── theme.conf
│   ├── gruvbox-material/
│   │   └── theme.conf
│   ├── japanese-ink/
│   │   └── theme.conf
│   ├── kanagawa-wave/
│   │   └── theme.conf
│   ├── monochrome/
│   │   └── theme.conf
│   ├── rose-pine/
│   │   └── theme.conf
│   ├── sakura-blossom/
│   │   └── theme.conf
│   ├── tokyo-night/
│   │   └── theme.conf
│   ├── varnished-horizon/
│   │   └── theme.conf
│   └── vice-sunset/
│       └── theme.conf
├── ui/                               # Feature-független vizuális elemek
│   ├── ActionButton.qml              # Feliratos, billentyűzettel kezelhető gomb
│   ├── CalendarGrid.qml              # Közös 6x7 naptárrács
│   ├── DashPanel.qml                 # Dashboard panelkeret fejléccel
│   ├── FocusRing.qml                 # Egységes billentyűzet-fókuszjelzés
│   ├── Pressable.qml                 # Kattintás, billentyűzet és Accessible egy helyen
│   ├── HeaderChip.qml                # Csendes kapcsoló/gomb a popupfejlécben és a paneleken
│   ├── ListRow.qml                   # Listasor a lenyíló panelekben: csempe, cím, metaadat, művelet
│   ├── PopupFrame.qml                # Popupok közös, a sávból lenyíló kerete
│   ├── PopupHeader.qml               # Popupok közös fejléce
│   ├── SearchField.qml               # Közös kereső- és jelszómező
│   ├── SectionBar.qml                # Szakaszcím darabszámmal és csendes műveletekkel
│   ├── SettingRow.qml                # Beállítássor: címke, leírás, vezérlő
│   ├── SettingSelect.qml             # Legördülő vezérlő
│   ├── SettingSlider.qml             # Csúszka vezérlő
│   ├── SettingToggle.qml             # Kapcsoló vezérlő
│   ├── StatusCard.qml                # Állapotkártya a lenyíló panelek tetején
│   ├── ShellLogo.qml                 # Shell embléma (kalligrafikus V), témaszínt vesz fel
│   └── WheelScroll.qml               # Lendület nélküli görgős görgetés: utána az első kattintás is átmegy
├── .gitignore
├── install.sh                        # Interaktív (gum) telepítő; `curl | bash` bootstrap is
└── setup.sh                          # Kompatibilitási alias: exec install.sh

# Futásidőben keletkező, nem verziózott állapot a shell gyökerében:
#   settings.json (a felhasználói beállítások, core/SettingsStore.qml),
#   current-theme, current-wallpaper, kitty-theme.conf, gtk-theme.css,
#   zen-theme.css
```

## Rétegek felelőssége

### `shell.qml`

- Stabil Quickshell belépési pont.
- Létrehozza a core szolgáltatásokat és feature gyökereket.
- Összeköti a feature signalokat az alkalmazásszintű koordinátorokkal.
- Nem tartalmaz hosszú UI delegate-et, adatparsert vagy polling implementációt.

### `app/`

- Több feature-t érintő alkalmazásszintű szabályokat kezel.
- A popupok kölcsönös kizárása itt történik.
- Az IPC targetek csak ezt a réteget hívják.
- Nem végez platform pollingot és nem rajzol felületet.

### `core/`

- Hyprland, PipeWire, MPRIS és a Rust backend állapotát kezeli.
- Nem ismeri a popupok vizuális felépítését.
- Szűk property és függvény API-t ad a feature-öknek.
- A `core/Backend.qml` az egyetlen pont, ami a backend sockethez beszél; a többi
  controller csak a `topics` térképre köt rá.

### `backend/`

- Rust daemon: téma-motor és rendszerállapot, Unix socketen JSON-lines protokollal.
- Egy fájl egy képesség a `src/modules/` alatt, plusz egy sor a registryben.
- Nem ismeri a QML-t: a topicok és metódusok neve a szerződés, amit a `describe`
  művelet ad ki.

### `ui/`

- Csak általánosan újrahasznosítható vizuális primitiveket tartalmaz.
- Nem hivatkozik shell feature ID-kra vagy core singletonokra.
- Az adatokat property-ken, a műveleteket signalokon keresztül kapja.

### `plugins/`

- Egy mappa egy plugin: `plugin.json` (id, name, version, author, description,
  `vellumApi`, `entryPoints`) és QML belépési pontok (`main`, `barWidget`,
  `settings`).
- A `core/PluginRegistry.qml` esemény-vezérelten fedezi fel őket; a ki/be
  kapcsolt állapot és a pluginok saját beállításai a `settings.json` `plugins`
  szekciójában vannak. Új plugin alapból ki van kapcsolva.
- A plugin csak a `ui/` réteget importálja, a shell állapotát a kapott `api`
  objektumon (`core/PluginApi.qml`) keresztül éri el. Egy hibás plugin csak
  önmagát tiltja le.
- Bekapcsolt plugin QML-fájljának mentése az egész shellt újratölti (a QML motor
  gyorsítótárazza a lefordított komponenst); a manifest változása élőben hat.

### `features/`

- Egy mappa egy felhasználói funkció.
- A feature popup, controller, tároló és saját delegate fájljai együtt maradnak.
- Más feature belső ID-jára nem hivatkozhat.
- Feature-k közötti koordináció az `app/` rétegen keresztül történik.

## Függőségi irány

```text
shell.qml
  ├── app/
  ├── core/
  └── features/
        └── ui/

app/      -> feature gyökér API-k
features/ -> core API-k és ui primitivek
core/     -> Quickshell szolgáltatások és külső rendszer
ui/       -> QtQuick
```

Az alsóbb réteg nem importálhat magasabb réteget. A `core/` nem importál `features/` típust, a `ui/` pedig nem importál sem `core/`, sem `features/` típust.

## Stabil kompatibilitási pontok

- `shell.qml` útvonala nem változik, mert az IPC parancsok erre hivatkoznak.
- `LockShell.qml` megmarad kompatibilitási belépési pontként; a fő shell a lockscreent IPC-n aktiválja.
- A feature popupokat a `shell.qml` közvetlen, névterezett importokkal példányosítja; nincs szükség gyökér wrapper fájlokra.
- Az IPC targetek neve és metódusai kompatibilisek maradnak: `settings`, `menu`,
  `launcher`, `clipboard`, `style`, `power`, `lock`, `screensaver`,
  `notifications`, `audio`, `about`. A `menu` és `power` a megszűnt menü paletta helyett a settings appot
  nyitja, de a nevük megmarad.
- A backend socketje (`$XDG_RUNTIME_DIR/vellum-shell.sock`), a protokoll `v: 1`
  verziója, valamint a topicok és metódusok nevei kompatibilisek maradnak: ezekre
  épül a QML kliens, a CLI és a settings app is.
- A plugin API 1 (`core/PluginApi.qml` tagjai, a `plugin.json` mezői és a
  belépési pontok kezdőértékei: `api`, `barScreen`) csak bővülhet; a `plugins`
  IPC target (`list`, `enable`, `disable`, `toggle`, `rescan`, `settings`)
  kompatibilis marad.
- A `themes/<slug>/theme.conf` kulcsai kompatibilisek maradnak; a generátorok
  kimenetét golden teszt védi a korábbi bash scriptek rögzített kimenetével.

## Migráció állapota

### Elkészült

- `core/` theme, wallpaper, workspace, audio summary, VPN és MPRIS controllerek.
- `app/PopupCoordinator.qml` és `app/ShellIpc.qml`.
- `features/bar/` teljes topbar felbontás.
- Notification controller, toast és center felbontás.
- Értesítés csoportosítás alkalmazás szerint (`NotificationGroup.qml`, `NotificationEntryRow.qml`).
- Media, weather, system stats és calendar card felbontás.
- Launcher frecency és desktop ikon resolver.
- Clipboard backend és perzisztencia controller.
- Közös keresőmező és naptárrács.
- Audio és Power levélkomponensek.
- Appearance Studio: teljes képernyős festékminta-legyező két külön nézettel
  (háttérkép és téma), mindkettő saját controllerrel és saját commit-tal.
  A téma előnézete az élő shell; a háttérkép csak Enterre vált.
- Az about panel helyett lebegő kitty ablak, benne fastfetch
  (`features/about/FastfetchTerminal.qml`).
- A felesleges gyökér popup wrapperek megszűntek; a `shell.qml` közvetlenül importálja a feature-típusokat.
- Lock theme, power, PAM controller, háttér, card és password field szétválasztása.
- Lockscreen újratervezés a shell panelnyelvén: a zárás az asztali háttérképet
  homályosítja el fekete átmenet helyett, fölötte nagy óra és `ui/PopupFrame`
  formájú kártya. A shoji redőny, a pecsét és a fényfolt megszűnt.
- A feloldás két ütemű (`closing`, majd `thawing`): előbb a panel tűnik el, utána
  enged fel a homály, a fátyol, a vignetta és a vízjel. A `WlSessionLock`-ot csak
  akkor engedjük el, amikor a felület már pontosan az asztali háttérkép, így az
  utolsó képkocka és az asztal között nincs ugrás.
- „Afterimage” lockscreen és greeter: nyugalomban csak az éles háttérkép és egy
  kis óra; az első billentyűre 2,39:1-es filmsávok, enyhe homály és egy fénycsík,
  amelyen a jelszó karakterei utófénnyel felvillanó vonások. A csík színe az
  állapot (akcent, Caps Lock sárga, hiba piros, feloldáskor felvillan). A greeter
  mindig ebben az állapotban van; a munkamenet, a kiosztás és az energia az alsó
  sávba került.
- A bejelentkező képernyő SDDM helyett greetd + Quickshell egy minimális
  Hyprlandben (`greeter/hyprland.lua`): ugyanazok a lock-komponensek, plusz
  felhasználó- és munkamenet-választó, kiosztás, energia. X szerver nincs, a
  monitorok neve és elrendezése a munkamenetével egyezik. A palettát, a
  háttérkép másolatát (1920 px JPEG) és az elrendezést a backend a
  `/var/lib/vellum-greeter/` mappába írja, mert a `/home`-ot a greeter nem éri el.
- Rust backend: protokoll, hub, lazy topicok és a `core/Backend.qml` kliens
  automatikus újracsatlakozással.
- Téma-motor: paletta, színmatek és a tíz generátor egy helyen, natív Material
  You-val (a `matugen` függőség megszűnt; a `jq`-t a screenshot- és lockscreen
  segédscriptek továbbra is használják). A kimenetet golden teszt védi.
- Állapot modulok: `network`, `netsecrets`, `vpn`, `removable`, `privacy`, `sysstats`,
  `weather`, `calendar`, `session`, `brightness`; csak hívható: `audio`.
- `netsecrets`: a shell a NetworkManager secret agentje (Wi-Fi, 802.1X, PPPoE),
  csak amíg fut; az `nm-applet` már nem indul.
- `portal`: a daemon az xdg-desktop-portal backendje a GTK portál helyett
  (FileChooser, AppChooser, Access, Account, DynamicLauncher, Wallpaper,
  Notification, Inhibit, Email, Settings; a Print a GTK-é marad). A párbeszédeket
  a shell rajzolja (`features/portal/`). A daemon a portál-nevet mindig fogja,
  mert a frontend csak induláskor választ backendet; ha a shell nem iratkozott
  fel, a párbeszédet változatlanul a GTK backendnek adja tovább. A portálos
  tétlenség-gátlás a képernyővédőt és az automatikus zárolást is megállítja.
  Bekapcsolás: `scripts/portal enable`.
- A backend systemd user service-ként indul bejelentkezéskor; a futó példány
  jelenti a git revízióját (`vellum ping`).
- Settings app (`features/settings/`) igazi `FloatingWindow` ablakban, kereshető,
  csoportosított oldalsávval: Desktop (Display, Windows, Input, Sound), Shell (Top bar,
  Calendar, Keybindings) és System (Default apps, Autostart, System). A sorok
  szakaszonként kerek kártyákban állnak; Ctrl+Tab / Ctrl+PgUp/PgDown lapoz, a
  Ctrl+F az oldalsáv keresőjébe visz. A menü
  paletta megszűnt; a műveletei, köztük a csomagkezelő workflow-k a launcherbe,
  a beállításai ide kerültek.
- `hypr` backend modul: monitorok és kompozitor-opciók olvasása `hyprctl`-lel,
  írása élőben (`hyprctl eval` + natív Lua API) és perzisztensen. A perzisztens forma egy
  `~/.config/hypr/vellum-settings.json` store, amiből a `vellum_display.lua` és
  `vellum_tuning.lua` generálódik -- a felhasználó saját moduljaihoz nem nyúlunk.
- Launcher prefix nélkül: alkalmazás, művelet, emoji és számolás egyetlen
  pontszámozott listában. A `>` csak a projektkereséshez maradt meg, a
  webkeresés megszűnt.

- A kiváltott bash tema- es allapot-scriptek eltávolítva; a `scripts/` már csak
  telepítőket és interaktív segédeket tartalmaz.

### Következő

- Integrációs teszt külön vagy nested Wayland sessionben.
