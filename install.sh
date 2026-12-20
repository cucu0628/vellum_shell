#!/usr/bin/env bash
# A Vellum Shell telepitoje: egyetlen parancs a csomagoktol a kesz asztalig.
#
#   curl -fsSL https://raw.githubusercontent.com/cucu0628/vellum_shell/main/install.sh | bash
#   ./install.sh [opciok]
#
# Ha a repon kivulrol fut (curl | bash), eloszor a helyere klonozza a repot,
# majd az ottani peldanyt inditja. Terminalban a gum-mal interaktiv: rakerdez az
# osszetevokre, megmutatja a tervet, es lepesenkent halad. A gum hianyaban sima
# szoveges kerdesekre esik vissza; a --yes kapcsoloval kerdes nelkul fut.
#
# Az egesz script fuggvenyekbe van zarva, es csak a legvegen indul: a
# `curl | bash` a stdin-rol olvassa a scriptet, egy felig beolvasott fajl
# kulonben a kozben futo parancsok bemenetebe csuszna.
set -euo pipefail

VELLUM_REPO_URL=${VELLUM_REPO_URL:-https://github.com/cucu0628/vellum_shell.git}
VELLUM_BRANCH=${VELLUM_BRANCH:-main}

# -- csomaglistak ---------------------------------------------------------------
#
# Futasidoben szukseges eszkozok a shell minden beepitett funkciojahoz. A `rust`
# nem opcionalis: a backend forrasbol epul, es a temazas mar csak abban letezik.
# A `gum` a telepito sajat feluletehez kell.

arch_repo_packages=(
  base-devel
  bash
  bluez
  bluez-utils
  btop
  brightnessctl
  cava
  coreutils
  curl
  desktop-file-utils
  dolphin
  fastfetch
  findutils
  fzf
  gawk
  git
  glib2
  greetd
  grep
  grim
  gum
  hyprland
  imagemagick
  inetutils
  inter-font
  iproute2
  jq
  kconfig
  kitty
  libnotify
  libpulse
  libqalculate
  network-manager-applet
  networkmanager
  noto-fonts-emoji
  pam
  pipewire
  pipewire-pulse
  playerctl
  polkit
  power-profiles-daemon
  procps-ng
  python
  qt6ct
  quickshell
  rust
  sed
  slurp
  sudo
  udisks2
  util-linux
  upower
  wireplumber
  wl-clipboard
  xdg-desktop-portal-gtk
  xdg-desktop-portal-hyprland
  xdg-terminal-exec
  xdg-user-dirs
  xdg-utils
  xorg-xrandr
)

arch_aur_packages=(
  wayfreeze-git
  yaru-icon-theme
)

fedora_packages=(
  ImageMagick
  NetworkManager
  NetworkManager-applet
  bash
  bluez
  bluez-tools
  btop
  brightnessctl
  cargo
  cava
  coreutils
  curl
  desktop-file-utils
  fastfetch
  findutils
  fontconfig
  fontconfig-devel
  fzf
  gawk
  gcc
  git
  glib2
  greetd
  grep
  grim
  gtk4-devel
  gum
  iproute
  jq
  kitty
  libadwaita-devel
  libepoxy-devel
  libnotify
  libqalculate
  libxkbcommon-devel
  pam
  pipewire
  pipewire-pulseaudio
  pipewire-utils
  pulseaudio-utils
  pkgconf-pkg-config
  playerctl
  polkit
  procps-ng
  python3
  qalculate
  qt6ct
  quickshell
  rsms-inter-fonts
  rust
  sed
  slurp
  sudo
  tar
  udisks2
  util-linux
  upower
  wireplumber
  wl-clipboard
  xdg-desktop-portal-gtk
  xdg-terminal-exec
  xdg-user-dirs
  xdg-utils
  xrandr
  xz
  yaru-icon-theme
)

fedora_hyprland_packages=(
  hyprland
  xdg-desktop-portal-hyprland
)

# -- bootstrap: curl | bash ------------------------------------------------------

bootstrap_platform() {
  local os_release=${VELLUM_OS_RELEASE:-/etc/os-release}
  [[ -r $os_release ]] || return 1
  (
    ID=""
    ID_LIKE=""
    # shellcheck disable=SC1090
    . "$os_release"
    case " ${ID,,} ${ID_LIKE,,} " in
      *" arch "*) printf '%s\n' arch ;;
      *" fedora "*) printf '%s\n' fedora ;;
      *) exit 1 ;;
    esac
  )
}

# A repo meg nincs a gepen: ide csak a sima bash-re es a git-re szamithatunk.
bootstrap() {
  local target=${VELLUM_SHELL_DIR:-$HOME/.config/quickshell/vellum_shell}
  local platform tty=/dev/null
  # A `curl | bash` stdin-je a script maga. Ha van terminal, onnan kerdezunk;
  # ha nincs (ssh parancs, CI), a kerdezo programok ures bemenetet kapnak.
  if { : </dev/tty; } 2>/dev/null; then
    tty=/dev/tty
  fi

  printf '\n  Vellum Shell installer\n  ──────────────────────\n\n'

  if ! command -v git >/dev/null 2>&1; then
    platform=$(bootstrap_platform || true)
    printf 'git is needed to download the repository.\n'
    case "$platform" in
      arch) sudo pacman -Syu --needed --noconfirm git <"$tty" ;;
      fedora) sudo dnf install -y git <"$tty" ;;
      *)
        printf 'Error: this installer supports Arch Linux, CachyOS and Fedora Linux.\n' >&2
        exit 1
        ;;
    esac
  fi

  if [[ -d $target/.git ]]; then
    printf 'Repository already present: %s\n' "$target"
    if [[ -n $(git -C "$target" status --porcelain 2>/dev/null) ]]; then
      printf 'It has local changes, so it is left as is.\n'
    elif [[ $(git -C "$target" branch --show-current 2>/dev/null) != "$VELLUM_BRANCH" ]]; then
      # Egy masik agon allo klont nem leptetunk at: az a felhasznalo dontese.
      printf 'It is not on the %s branch, so it is left as is.\n' "$VELLUM_BRANCH"
    else
      printf 'Updating (%s)...\n' "$VELLUM_BRANCH"
      git -C "$target" pull --ff-only --quiet origin "$VELLUM_BRANCH" \
        || printf 'Warning: the update failed; continuing with the current checkout.\n' >&2
    fi
  elif [[ -e $target || -L $target ]]; then
    printf 'Error: the target exists but is not a git repository: %s\n' "$target" >&2
    printf 'Rename or remove it, then run the installer again.\n' >&2
    exit 1
  else
    printf 'Downloading to %s\n' "$target"
    mkdir -p "$(dirname -- "$target")"
    git clone --quiet --branch "$VELLUM_BRANCH" "$VELLUM_REPO_URL" "$target"
  fi

  chmod +x "$target/install.sh"
  # A varazslonak a terminal kell, nem a script csove.
  if [[ $tty == /dev/tty ]]; then
    exec bash "$target/install.sh" "$@" </dev/tty
  fi
  printf 'No terminal attached; continuing without questions.\n'
  exec bash "$target/install.sh" --yes "$@"
}

# -- beallitasok -------------------------------------------------------------------

# Az osszetevok sorrendje egyben a futasi sorrend is.
all_components=(packages backend hyprland theming pam services zen greeter)

component_name() {
  case "$1" in
    packages) printf '%s\n' "Packages" ;;
    backend) printf '%s\n' "Backend" ;;
    hyprland) printf '%s\n' "Hyprland modules" ;;
    theming) printf '%s\n' "Themes" ;;
    pam) printf '%s\n' "Lock screen" ;;
    services) printf '%s\n' "Services" ;;
    zen) printf '%s\n' "Zen Browser theme" ;;
    greeter) printf '%s\n' "Login screen" ;;
  esac
}

component_description() {
  case "$1" in
    packages) printf '%s\n' "Hyprland, Quickshell and the shell's tools" ;;
    backend) printf '%s\n' "Build and start the Rust daemon" ;;
    hyprland) printf '%s\n' "Key bindings, window rules, autostart and colours" ;;
    theming) printf '%s\n' "kitty, GTK, btop and Neovim follow the theme" ;;
    pam) printf '%s\n' "PAM module for the lock screen (sudo)" ;;
    services) printf '%s\n' "NetworkManager, Bluetooth and PipeWire" ;;
    zen) printf '%s\n' "Edits your existing Zen profile's user.js" ;;
    greeter) printf '%s\n' "greetd + Vellum greeter; replaces your login manager" ;;
  esac
}

usage() {
  cat <<'EOF'
Usage: ./install.sh [options]
       curl -fsSL https://raw.githubusercontent.com/cucu0628/vellum_shell/main/install.sh | bash

Interactive in a terminal: asks which components to set up and shows the plan.

  -y, --yes          No questions; use the default (or given) components.
  --only LIST        Only these components, comma-separated:
                     packages, backend, hyprland, theming, pam, services, zen, greeter
  --skip-packages    Do not install packages.
  --packages-only    Only install packages (short for --only packages).
  --with-greeter     Also install and enable the Vellum greeter (greetd).
  --with-zen         Also apply the theme to an existing Zen Browser profile.
  --keyboard LAYOUT  Hyprland keyboard layout (xkb), e.g. hu or us,hu. Asked
                     interactively when not given; Settings > Input changes it.
  --dry-run, --plan  Only run the checks and print the plan; change nothing.
  --demo             Walk through the whole interactive install without changing
                     anything: every step is simulated (for trying it out).
  --verbose          Stream each step's full output instead of a spinner.
  --no-gum           Plain text prompts even when gum is available.
  -h, --help         Show this help.

Safe to re-run at any time: anything already in place is skipped.
EOF
}

declare -A selected=()
only_list=""
assume_yes=false
dry_run=false
demo=false
verbose=false
use_gum=true
interactive=false
keyboard_layout=""

parse_args() {
  local default
  for default in packages backend hyprland theming pam services; do
    selected[$default]=1
  done

  while (( $# > 0 )); do
    case "$1" in
      -y|--yes) assume_yes=true ;;
      --only)
        [[ $# -ge 2 ]] || { printf 'Error: --only needs a list of components.\n' >&2; exit 2; }
        only_list=$2
        shift
        ;;
      --only=*) only_list=${1#--only=} ;;
      --skip-packages) unset 'selected[packages]' ;;
      --packages-only) only_list=packages ;;
      --with-greeter) selected[greeter]=1 ;;
      --with-zen) selected[zen]=1 ;;
      --keyboard)
        [[ $# -ge 2 ]] || { printf 'Error: --keyboard needs a layout, e.g. hu.\n' >&2; exit 2; }
        keyboard_layout=$2
        shift
        ;;
      --keyboard=*) keyboard_layout=${1#--keyboard=} ;;
      --dry-run|--plan) dry_run=true ;;
      --demo) demo=true ;;
      --verbose) verbose=true ;;
      --no-gum) use_gum=false ;;
      -h|--help) usage; exit 0 ;;
      *) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
    esac
    shift
  done

  if [[ -n $only_list ]]; then
    local item known component items=()
    selected=()
    IFS=',' read -ra items <<<"$only_list"
    for item in "${items[@]}"; do
      item=${item// /}
      [[ -n $item ]] || continue
      known=false
      for component in "${all_components[@]}"; do
        [[ $component == "$item" ]] && known=true
      done
      if [[ $known == false ]]; then
        printf 'Unknown component: %s\n' "$item" >&2
        exit 2
      fi
      selected[$item]=1
    done
  fi

  if [[ -t 0 && -t 1 && $assume_yes == false ]]; then
    interactive=true
  fi
}

wants() {
  [[ -n ${selected[$1]:-} ]]
}

# -- felulet: gum, vagy sima szoveg --------------------------------------------

color_accent="#b7372f"
color_muted="#958b7a"
color_foreground="#e8ddc7"
color_ok="#7f9a65"
color_warn="#c9693f"

# Az aktualis tema szinei, ha mar van generalt kitty-tema: igy a telepito is
# ugyanabban a palettaban beszel, mint az asztal.
load_theme_colors() {
  local theme_file="$source_dir/kitty-theme.conf" key value
  [[ -r $theme_file ]] || return 0
  while read -r key value _; do
    [[ $value =~ ^#[[:xdigit:]]{6}$ ]] || continue
    case "$key" in
      foreground) color_foreground=$value ;;
      active_border_color) color_accent=$value ;;
      inactive_border_color) color_muted=$value ;;
      color2) color_ok=$value ;;
      color3) color_warn=$value ;;
    esac
  done <"$theme_file"
}

# "#rrggbb" -> 24 bites ANSI eloter; nem terminalba irva ures.
# Szinezunk-e: egyszer, a script elejen dol el. Az `ansi` mindig `$(...)`
# belsejeben fut, ahol a stdout cso -- ott a `-t 1` mindig hamis lenne, es a
# telepito egyetlen sajat szint sem mutatna. NO_COLOR (no-color.org) kikapcsolja.
use_color=false
if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
  use_color=true
fi

ansi() {
  [[ $use_color == true ]] || return 0
  local hex=${1#\#}
  printf '\033[38;2;%d;%d;%dm' "0x${hex:0:2}" "0x${hex:2:2}" "0x${hex:4:2}"
}

reset_color() {
  [[ $use_color == true ]] && printf '\033[0m'
  return 0
}

ensure_gum() {
  [[ $use_gum == true && $interactive == true ]] || { use_gum=false; return 0; }
  has gum && return 0

  # A felulet maga is telepitest jelentene, ezt --dry-run alatt nem tesszuk.
  if [[ $dry_run == true ]]; then
    use_gum=false
    return 0
  fi
  if [[ $demo == true ]]; then
    fetch_demo_gum || use_gum=false
    return 0
  fi

  local answer=""
  printf 'The interactive installer uses gum (charmbracelet/gum).\n'
  printf 'Install it now? [Y/n] '
  read -r answer || true
  case "${answer,,}" in
    n|no) use_gum=false; return 0 ;;
  esac

  case "$platform" in
    arch) sudo pacman -S --needed --noconfirm gum || true ;;
    fedora) sudo dnf install -y gum || true ;;
  esac
  if ! has gum; then
    printf 'gum was not installed; continuing with plain text prompts.\n'
    use_gum=false
  fi
}

# A demo a rendszerhez nem nyul, ezert a gum-ot sem telepiti: a hivatalos
# kiadast a felhasznalo cache-ebe tolti le (ellenorzott checksummal), es csak
# ennek a futasnak a PATH-jara teszi. Torolheto: ~/.cache/vellum-shell/gum
fetch_demo_gum() {
  local version=2.0.2 dir="$HOME/.cache/vellum-shell/gum" machine answer="" tmp archive
  if [[ -x $dir/gum ]]; then
    PATH="$dir:$PATH"
    return 0
  fi
  case "$(uname -m)" in
    x86_64) machine=x86_64 ;;
    aarch64) machine=arm64 ;;
    *) return 1 ;;
  esac
  printf 'The demo shows the gum interface, but gum is not installed.\n'
  printf 'Download it just for the demo to %s (no system-wide install)? [Y/n] ' "$dir"
  read -r answer || true
  case "${answer,,}" in
    n|no) return 1 ;;
  esac

  archive="gum_${version}_Linux_${machine}.tar.gz"
  tmp=$(mktemp -d)
  if ! curl -fsSL -o "$tmp/$archive" \
      "https://github.com/charmbracelet/gum/releases/download/v$version/$archive" \
    || ! curl -fsSL -o "$tmp/checksums.txt" \
      "https://github.com/charmbracelet/gum/releases/download/v$version/checksums.txt" \
    || ! (cd "$tmp" && grep -F " $archive" checksums.txt | sha256sum -c --quiet -); then
    printf 'Downloading or verifying gum failed; using plain text prompts.\n'
    rm -rf "$tmp"
    return 1
  fi
  mkdir -p "$dir"
  tar -xzf "$tmp/$archive" -C "$tmp"
  install -m 755 "$tmp/gum_${version}_Linux_${machine}/gum" "$dir/gum"
  rm -rf "$tmp"
  PATH="$dir:$PATH"
}

gum_theme() {
  export GUM_CONFIRM_PROMPT_FOREGROUND=$color_foreground
  export GUM_CONFIRM_SELECTED_BACKGROUND=$color_accent
  export GUM_CONFIRM_SELECTED_FOREGROUND="#ffffff"
  export GUM_SPIN_SPINNER_FOREGROUND=$color_accent
  export GUM_SPIN_TITLE_FOREGROUND=$color_foreground
}

# A felirat "ANSI Shadow" stilusban; 53 oszlop szeles.
vellum_logo=(
  '██╗   ██╗███████╗██╗     ██╗     ██╗   ██╗███╗   ███╗'
  '██║   ██║██╔════╝██║     ██║     ██║   ██║████╗ ████║'
  '██║   ██║█████╗  ██║     ██║     ██║   ██║██╔████╔██║'
  '╚██╗ ██╔╝██╔══╝  ██║     ██║     ██║   ██║██║╚██╔╝██║'
  ' ╚████╔╝ ███████╗███████╗███████╗╚██████╔╝██║ ╚═╝ ██║'
  '  ╚═══╝  ╚══════╝╚══════╝╚══════╝ ╚═════╝ ╚═╝     ╚═╝'
)

# Ket "#rrggbb" szin keveke: mix_color <a> <b> <lepes> <lepesek>.
mix_color() {
  local a=${1#\#} b=${2#\#} step=$3 steps=$4 i out="#" x y
  for i in 0 2 4; do
    x=$((16#${a:i:2}))
    y=$((16#${b:i:2}))
    printf -v out '%s%02x' "$out" $((x + (y - x) * step / steps))
  done
  printf '%s\n' "$out"
}

# A meretet a terminalbol kerdezzuk, nem a stdout-bol: `$(...)` alatt az cso.
terminal_columns() {
  local size=""
  size=$(stty size 2>/dev/null </dev/tty || true)
  printf '%s\n' "${size#* }" | grep -E '^[0-9]+$' || printf '80\n'
}

# A felirat soronkent az akcensbol a tompa szin fele halvanyul. Keskeny
# terminalban (vagy ha nem terminalba irunk) csak a nev marad.
ui_banner() {
  local subtitle=$1 index last=$((${#vellum_logo[@]} - 1))
  printf '\n'
  if [[ $use_color == true ]] && (( $(terminal_columns) >= 60 )); then
    for index in "${!vellum_logo[@]}"; do
      printf '  %s%s%s\n' "$(ansi "$(mix_color "$color_accent" "$color_muted" "$index" "$last")")" \
        "${vellum_logo[index]}" "$(reset_color)"
    done
    printf '\n  %sShell installer · %s%s\n' "$(ansi "$color_muted")" "$subtitle" "$(reset_color)"
  else
    printf '%sVellum Shell%s\n%s%s%s\n' "$(ansi "$color_accent")" "$(reset_color)" \
      "$(ansi "$color_muted")" "$subtitle" "$(reset_color)"
  fi
}

ui_section() {
  printf '\n%s%s%s\n' "$(ansi "$color_accent")" "$1" "$(reset_color)"
}

# ui_item <ok|warn|error|plan|info> <szoveg>
ui_item() {
  local glyph color
  case "$1" in
    ok) glyph="✓" color=$color_ok ;;
    warn) glyph="!" color=$color_warn ;;
    error) glyph="✗" color=$color_warn ;;
    plan) glyph="•" color=$color_accent ;;
    *) glyph="·" color=$color_muted ;;
  esac
  printf '  %s%s%s %s\n' "$(ansi "$color")" "$glyph" "$(reset_color)" "$2"
}

ui_note() {
  printf '  %s%s%s\n' "$(ansi "$color_muted")" "$1" "$(reset_color)"
}

ui_confirm() {
  local prompt=$1 answer=""
  if [[ $use_gum == true ]]; then
    gum confirm --default --affirmative "Yes" --negative "Cancel" "$prompt"
    return
  fi
  printf '\n%s [Y/n] ' "$prompt"
  read -r answer || true
  case "${answer,,}" in
    n|no) return 1 ;;
  esac
  return 0
}

# Jelolonegyzetes menu: a nyilakkal (vagy j/k) lehet lepkedni, a szokoz vagy
# az x ki-be kapcsol, az `a` mindet, az Enter tovabblep, a q megszakit. Sajat
# megvalositas, nem `gum choose`: abban csak az x kapcsol, es nincs helye a
# leirasnak -- igy viszont gum nelkul is ugyanez a menu jelenik meg.
choose_components() {
  local cursor=0 count=${#all_components[@]} key rest drawn=0 i component chosen
  local name_width=18 pointer box name_color frame line
  # A szinkodok, nevek es leirasok egyszer: rajzolas kozben nincs subshell.
  local c_fg c_accent c_muted c_reset
  c_fg=$(ansi "$color_foreground")
  c_accent=$(ansi "$color_accent")
  c_muted=$(ansi "$color_muted")
  c_reset=$(reset_color)
  local names=() descriptions=()
  for component in "${all_components[@]}"; do
    names+=("$(component_name "$component")")
    descriptions+=("$(component_description "$component")")
  done

  # A kurzor rejtve a menu alatt; minden kilepesi uton (Ctrl+C is) visszakapja.
  printf '\033[?25l'
  trap 'printf "\033[?25h"' EXIT

  # Villodzasmentes rajzolas: a teljes kepkocka elobb egy valtozoba kerul, es
  # egyetlen irassal megy ki. Nem torlunk elore (az egy pillanatra ures
  # kepernyot mutatna): a kurzor visszaugrik a menu tetejere, es minden sor
  # felulirja a regit, a vegen `\033[K` torli a sor maradekat. A
  # `\033[?2026h`...`l` (szinkronizalt kimenet) kozott a terminal egyben
  # jeleniti meg a kepkockat; ahol nem ismerik, ott hatastalan.
  while true; do
    frame=$'\033[?2026h'
    if (( drawn > 0 )); then
      printf -v line '\033[%dA\r' "$drawn"
      frame+=$line
    fi
    frame+=$'\033[K\n'
    frame+="  ${c_fg}What should be installed?${c_reset}"$'\033[K\n'
    frame+="  ${c_muted}↑/↓ move · space or x toggles · a all · enter continues · q quits${c_reset}"$'\033[K\n'
    frame+=$'\033[K\n'
    chosen=0
    for i in "${!all_components[@]}"; do
      pointer="  "
      name_color=$c_fg
      box="${c_muted}[ ]${c_reset}"
      if wants "${all_components[i]}"; then
        box="${c_accent}[x]${c_reset}"
        chosen=$((chosen + 1))
      fi
      if (( i == cursor )); then
        pointer="${c_accent}›${c_reset} "
        name_color=$c_accent
      fi
      printf -v line '  %s%s %s%-*s%s %s%s%s' "$pointer" "$box" \
        "$name_color" "$name_width" "${names[i]}" "$c_reset" \
        "$c_muted" "${descriptions[i]}" "$c_reset"
      frame+="$line"$'\033[K\n'
    done
    frame+=$'\033[K\n'
    printf -v line '  %s%d of %d selected%s' "$c_muted" "$chosen" "$count" "$c_reset"
    frame+="$line"$'\033[K\n\033[J\033[?2026l'
    printf '%s' "$frame"
    # Ennyi sort irtunk: a kovetkezo kepkocka ennyit ugrik vissza.
    drawn=$((count + 6))

    IFS= read -rsn1 key || key=q
    case "$key" in
      $'\x1b')
        rest=""
        IFS= read -rsn2 -t 0.05 rest || true
        case "$rest" in
          '[A'|'OA') cursor=$(((cursor - 1 + count) % count)) ;;
          '[B'|'OB') cursor=$(((cursor + 1) % count)) ;;
          '') printf '\nCancelled.\n'; exit 130 ;;
        esac
        ;;
      k) cursor=$(((cursor - 1 + count) % count)) ;;
      j) cursor=$(((cursor + 1) % count)) ;;
      ' '|x|X)
        component=${all_components[cursor]}
        if wants "$component"; then unset "selected[$component]"; else selected[$component]=1; fi
        ;;
      a|A)
        if (( chosen == count )); then
          selected=()
        else
          for component in "${all_components[@]}"; do selected[$component]=1; done
        fi
        ;;
      q|Q) printf '\nCancelled.\n'; exit 130 ;;
      '') break ;;
    esac
  done

  # Enter utan a menu egyetlen sorra csukodik: a valasztas latszik, de a
  # terv mar nem a menu alatt kezdodik.
  local names=()
  for component in "${all_components[@]}"; do
    wants "$component" && names+=("$(component_name "$component")")
  done
  printf '\033[%dA\033[J' "$drawn"
  if (( ${#names[@]} > 0 )); then
    printf '\n  %s✓%s %s\n' "$c_accent" "$c_reset" "$(IFS=','; printf '%s' "${names[*]}" | sed 's/,/, /g')"
  else
    printf '\n  %sNothing selected; only the base folders will be set up.%s\n' "$c_muted" "$c_reset"
  fi
  printf '\033[?25h'
  trap - EXIT
}

# -- elofeltetelek --------------------------------------------------------------
#
# Minden elofeltetel egyszerre derul ki, nem egyesevel, felig elvegzett
# telepites kozben. A figyelmeztetes nem allitja meg a telepitest, de a vegen
# ujra elhangzik -- kulonben egy megorzott sajat bindings.lua mellett a
# telepites sikeresnek latszana Vellum gyorsbillentyuk nelkul.

problems=()
warnings=()
plan=()

# "1.88" <= "1.98"? A sort -V a verziok rendezesere valo.
version_at_least() {
  local have=$1 want=$2
  [[ $have == "$want" ]] && return 0
  [[ $(printf '%s\n%s\n' "$want" "$have" | sort -V | head -n1) == "$want" ]]
}

required_rust() {
  sed -n 's/^rust-version = "\(.*\)"/\1/p' "$source_dir/backend/Cargo.toml" | head -n1
}

preflight() {
  problems=()
  warnings=()
  plan=()

  case "$platform" in
    arch)
      wants packages && ! has pacman && \
        problems+=("pacman was not found on this Arch/CachyOS system")
      ;;
    fedora)
      wants packages && ! has dnf && \
        problems+=("dnf was not found on this Fedora system; the installer does not layer packages with rpm-ostree on Atomic editions")
      ;;
    *)
      problems+=("unsupported distribution; Arch Linux, CachyOS or Fedora Linux is required")
      ;;
  esac

  if [[ -e $target_dir || -L $target_dir ]] \
    && [[ $(readlink -f "$target_dir") != "$source_dir" ]]; then
    problems+=("the target already exists and does not point to this repository: $target_dir")
  fi

  if wants packages; then
    plan+=("install $(vellum_platform_name "$platform") packages")
    if [[ $platform == fedora ]]; then
      plan+=("enable the lionheartp/Hyprland COPR for Hyprland 0.55+")
    fi
  fi

  # A backend nem opcionalis: a temazas es a rendszerallapot mar csak benne
  # letezik. A csomaglepes hozza a Rustot; nelkule a felhasznalonak kell.
  if wants backend; then
    local msrv have
    msrv=$(required_rust)
    if has cargo; then
      # A cargo lehet a PATH-on a rustc nelkul (pl. rustup proxy): a hianyzo
      # rustc ne allitsa meg a `set -e`-s scriptet, csak a verzio maradjon ures.
      have=$(rustc --version 2>/dev/null | awk '{print $2}' || true)
      if [[ -n $have && -n $msrv ]] && ! version_at_least "$have" "$msrv"; then
        problems+=("Rust $have is too old; the backend needs at least $msrv")
      fi
    elif ! wants packages; then
      problems+=("cargo is missing and packages are not being installed ($(vellum_package_hint "$platform" rust))")
    fi
    plan+=("build and start the backend (vellum-shelld.service)")
  fi

  if wants hyprland; then
    if [[ ! -e $HOME/.config/hypr/hyprland.lua && ! -r /usr/share/hypr/hyprland.lua ]] \
      && ! wants packages; then
      problems+=("no Hyprland Lua base config; Hyprland 0.55 or newer is required")
    fi
    # A sajat Hyprland moduljaidhoz nem nyulunk. Ha van sajat bindings.lua vagy
    # autostart.lua, a Vellum valtozata NEM kerul be -- ezt latni kell.
    local module target
    for module in defaults rules alt-tab bindings autostart; do
      target="$HOME/.config/hypr/$module.lua"
      if [[ -e $target ]] && ! cmp -s "$source_dir/hypr/$module.lua" "$target"; then
        warnings+=("your own $module.lua stays in use; the Vellum $module.lua is NOT installed (compare: $source_dir/hypr/$module.lua)")
      fi
    done
    plan+=("Hyprland modules: defaults, rules, alt-tab, colors, bindings, autostart, vellum_display, vellum_tuning")
    if [[ -n $keyboard_layout ]]; then
      if valid_keyboard_layout "$keyboard_layout"; then
        plan+=("keyboard layout: $keyboard_layout")
      else
        problems+=("unknown keyboard layout: $keyboard_layout (an xkb name such as hu, us or us,hu)")
      fi
    fi
  fi

  if wants theming || wants zen; then
    if ! wants backend && [[ ! -x $HOME/.local/bin/vellum ]]; then
      problems+=("themes need the backend; select it too")
    fi
    if wants theming; then
      plan+=("kitty include, GTK @import, btop theme")
      [[ -d $HOME/.config/nvim/lua/plugins ]] && \
        plan+=("LazyVim specs: ~/.config/nvim/lua/plugins/vellum.lua, vellum-keys.lua")
    fi
    wants zen && plan+=("Zen Browser theme for the existing profile")
  fi

  wants pam && plan+=("PAM module: /etc/pam.d/vellum-shell")
  wants services && plan+=("enable the NetworkManager, Bluetooth and PipeWire services")
  wants greeter && plan+=("Vellum greeter; greetd replaces any other display manager")

  if needs_sudo && [[ $dry_run == false && $demo == false ]] && ! sudo -n true 2>/dev/null; then
    warnings+=("the installer will ask for your sudo password once")
  fi
}

needs_sudo() {
  wants packages || wants pam || wants services || wants greeter
}

report_preflight() {
  local item
  if (( ${#problems[@]} > 0 )); then
    ui_section "To fix before the install can run"
    for item in "${problems[@]}"; do ui_item error "$item"; done
  fi
  if (( ${#warnings[@]} > 0 )); then
    ui_section "Warnings"
    for item in "${warnings[@]}"; do ui_item warn "$item"; done
  fi
}

# -- lepesek futtatasa -----------------------------------------------------------

log_file=""
sudo_keepalive_pid=""

start_sudo() {
  needs_sudo || return 0
  # Ha a sudo mar jelszo nelkul megy (NOPASSWD, friss idobelyeg), nem kerunk.
  # A `sudo -v` ilyenkor is jelszot kerhet: a `verifypw=all` alapertelmezes
  # miatt eleg hozza egy jelszavas szabaly (pl. Fedoran a %wheel sora).
  if ! sudo -n true 2>/dev/null; then
    sudo -v
  fi
  # A hosszu forditas alatt se jarjon le a sudo idobelyege; a pergettyu alatt
  # futo lepesek nem tudnanak jelszot kerni.
  (
    while kill -0 "$$" 2>/dev/null; do
      sudo -n true 2>/dev/null || exit 0
      sleep 50
    done
  ) &
  sudo_keepalive_pid=$!
}

cleanup() {
  if [[ -n $sudo_keepalive_pid ]]; then
    kill "$sudo_keepalive_pid" 2>/dev/null || true
  fi
}

step_failed() {
  local title=$1
  ui_item error "$title — failed"
  if [[ -s $log_file ]]; then
    ui_note "End of the log ($log_file):"
    tail -n 25 "$log_file" | sed 's/^/    /'
  fi
  printf '\nFix the problem and run it again; finished steps are skipped.\n'
  exit 1
}

# A lepesek `set -e` alatt futnak, es az elso hibas parancsnal meg kell
# allniuk. Egy `( ... ) || hiba` vagy `if ( ... )` alakban a bash a
# subshellben figyelmen kivul hagyja a `set -e`-t (meg ha ujra be is
# kapcsoljuk), ezert a kilepesi kodot kulon olvassuk ki, sima utasitaskent.

# Csendes lepes: a kimenet a naploba megy, a terminalon pergettyu fut. A
# fuggveny hatterben, ugyanebben a scriptben fut, igy minden fuggveny es
# valtozo elerheto; a gum csak a vegere var.
run_quiet() {
  local title=$1
  shift
  printf '\n==> %s\n' "$title" >>"$log_file"

  if [[ $verbose == true || $use_gum == false ]]; then
    printf '%s…%s %s\n' "$(ansi "$color_accent")" "$(reset_color)" "$title"
    local status
    set +e
    if [[ $verbose == true ]]; then
      ( set -e; "$@" ) 2>&1 | tee -a "$log_file"
      status=${PIPESTATUS[0]}
    else
      ( set -e; "$@" ) >>"$log_file" 2>&1 </dev/null
      status=$?
    fi
    set -e
    (( status == 0 )) || step_failed "$title"
    ui_item ok "$title"
    return 0
  fi

  ( "$@" ) >>"$log_file" 2>&1 </dev/null &
  local pid=$!
  if ! gum spin --spinner dot --title "$title" -- tail --pid="$pid" -f /dev/null; then
    # A hatterben futo parancsok nem kapjak meg a Ctrl+C-t (job control nelkul
    # a bash figyelmen kivul hagyatja veluk), ezert kezzel allitjuk le oket.
    pkill -TERM -P "$pid" 2>/dev/null || true
    kill "$pid" 2>/dev/null || true
    printf '\nCancelled.\n'
    exit 130
  fi
  if wait "$pid"; then
    ui_item ok "$title"
  else
    step_failed "$title"
  fi
}

# Elo lepes: a csomagkezelo kimenete es kerdesei a terminalon maradnak.
run_live() {
  local title=$1
  shift
  printf '\n==> %s (live output in the terminal)\n' "$title" >>"$log_file"
  ui_section "$title"
  local status
  set +e
  ( set -e; "$@" )
  status=$?
  set -e
  (( status == 0 )) || step_failed "$title"
  ui_item ok "$title"
}

# A lepesek cime; a valodi es a demo futas ugyanezt mutatja.
step_title() {
  case "$1" in
    base) printf '%s\n' "Base folders and defaults" ;;
    packages) printf '%s\n' "Packages" ;;
    backend) printf '%s\n' "Build and start the backend (can take a few minutes)" ;;
    hyprland) printf '%s\n' "Hyprland modules" ;;
    theming) printf '%s\n' "Connect and apply themes" ;;
    pam) printf '%s\n' "PAM module" ;;
    services) printf '%s\n' "Services" ;;
    zen) printf '%s\n' "Zen Browser theme" ;;
    greeter) printf '%s\n' "Login screen" ;;
    reload) printf '%s\n' "Reload Hyprland and restart the shell" ;;
  esac
}

# -- lepesek: alap ---------------------------------------------------------------

step_base() {
  # A celhely egyezeset a preflight mar ellenorizte.
  if [[ $source_dir != "$target_dir" ]]; then
    mkdir -p "$(dirname "$target_dir")"
    if [[ ! -e $target_dir && ! -L $target_dir ]]; then
      ln -s "$source_dir" "$target_dir"
    fi
  fi

  # Egy forrasarchivumbol kicsomagolt fan a jogosultsagok nem maradnak meg.
  chmod +x "$source_dir/install.sh" "$source_dir/setup.sh" "$source_dir/scripts/"*

  xdg-user-dirs-update >/dev/null 2>&1 || true
  mkdir -p \
    "$HOME/.config/hypr" \
    "$HOME/.config/kitty" \
    "$HOME/.config/gtk-3.0" \
    "$HOME/.config/gtk-4.0" \
    "$HOME/.config/btop/themes" \
    "$HOME/.config/fastfetch" \
    "$HOME/.local/share/applications/vellum-tui" \
    "$HOME/.local/share/applications/vellum-webapps" \
    "$HOME/.cache/quickshell" \
    "$HOME/.cache/vellum-shell" \
    "$HOME/Pictures/wallpapers" \
    "$HOME/Pictures/Screenshots" \
    "$HOME/Projects"

  local current_theme=""
  [[ -r "$target_dir/current-theme" ]] && current_theme=$(<"$target_dir/current-theme")
  if [[ -z $current_theme || ! -d "$target_dir/themes/$current_theme" ]]; then
    printf '%s\n' japanese-ink >"$target_dir/current-theme"
  fi

  local current_wallpaper="" wallpapers=()
  [[ -r "$target_dir/current-wallpaper" ]] && current_wallpaper=$(<"$target_dir/current-wallpaper")
  if [[ ! -r $current_wallpaper ]]; then
    shopt -s nullglob nocaseglob
    wallpapers=("$HOME/Pictures/wallpapers/"*.png "$HOME/Pictures/wallpapers/"*.jpg \
      "$HOME/Pictures/wallpapers/"*.jpeg "$HOME/Pictures/wallpapers/"*.webp \
      "$HOME/Pictures/wallpapers/"*.gif)
    shopt -u nullglob nocaseglob
    if (( ${#wallpapers[@]} > 0 )); then
      printf '%s\n' "${wallpapers[0]}" >"$target_dir/current-wallpaper"
    fi
  fi
}

# -- lepesek: csomagok -----------------------------------------------------------

install_arch_packages() {
  local aur_helper package packages=()
  # A `rust` utkozik a rustuppal; ha mar van Rust eszkozlanc, azt hagyjuk.
  for package in "${arch_repo_packages[@]}"; do
    if [[ $package == rust ]] && { pacman -Qq rustup >/dev/null 2>&1 || has cargo; }; then
      continue
    fi
    packages+=("$package")
  done

  printf 'Checking and installing repository packages...\n'
  # A tervet a varazslo mar jovahagyatta, ezert itt nem kerdezunk ujra. Archon
  # csak teljes frissitessel szabad telepiteni: egy elavult csomagadatbazisbol
  # a tukrok mar nem adjak a regi verziot, a `-Sy` frissites nelkul pedig
  # reszleges frissites lenne.
  sudo pacman -Syu --needed --noconfirm "${packages[@]}"

  if has paru; then
    aur_helper=paru
  elif has yay; then
    aur_helper=yay
  elif pacman -Si paru >/dev/null 2>&1; then
    printf 'Installing paru from the system repositories...\n'
    sudo pacman -S --needed --noconfirm paru
    aur_helper=paru
  else
    printf 'Building paru from the AUR...\n'
    (
      build_dir=$(mktemp -d)
      trap 'rm -rf "$build_dir"' EXIT
      git clone https://aur.archlinux.org/paru.git "$build_dir/paru"
      cd "$build_dir/paru"
      makepkg -si --noconfirm
    )
    aur_helper=paru
  fi

  # Interaktiv futasnal az AUR-csomagoknal nincs --noconfirm: a PKGBUILD
  # atnezese a felhasznalo dontese marad. Kerdes nelkul (--yes, terminal
  # nelkul) viszont senki nem tudna valaszolni, ott a helper sem kerdez.
  local aur_flags=()
  if [[ $interactive == false ]]; then
    aur_flags=(--noconfirm)
    case "$aur_helper" in
      paru) aur_flags+=(--skipreview) ;;
      yay) aur_flags+=(--answerdiff None --answerclean None --answeredit None) ;;
    esac
  fi
  printf 'Checking and installing AUR packages...\n'
  "$aur_helper" -S --needed "${aur_flags[@]}" "${arch_aur_packages[@]}"
}

install_fedora_copr_plugin() {
  if dnf copr --help >/dev/null 2>&1; then
    return 0
  fi

  printf 'Installing the DNF COPR plugin...\n'
  if ! sudo dnf install -y dnf5-plugins; then
    sudo dnf install -y dnf-plugins-core
  fi
  dnf copr --help >/dev/null 2>&1 || {
    printf 'Error: the DNF copr command is still unavailable after installing the plugin.\n' >&2
    exit 1
  }
}

# A shell szovege Interrel megy (csomagbol jon), az ikonok OpenMono Nerddel, a
# lock screen es a greeter pedig OpenMono Kinkyvel. Az OpenMonot egyik
# disztribucio sem csomagolja, ezert a rogzitett kiadast a felhasznalo
# fontjai koze tesszuk; a keskeny szelessegek nem kellenek a shellnek.
openmono_version=1.001

has_font_family() {
  [[ $(fc-match -f '%{family[0]}' "$1" 2>/dev/null) == "$1" ]]
}

install_openmono() {
  local work font_dir base_url
  if has_font_family 'OpenMono Kinky' && has_font_family 'OpenMono Nerd'; then
    return 0
  fi

  printf 'Installing the OpenMono fonts into your user fonts...\n'
  work=$(mktemp -d)
  font_dir="$HOME/.local/share/fonts/OpenMono"
  base_url="https://github.com/anomalyco/openmono/releases/download/v$openmono_version"
  curl -fL "$base_url/OpenMonoKinky-$openmono_version.zip" -o "$work/openmono.zip"
  curl -fL "$base_url/OpenMonoNerd-$openmono_version.zip" -o "$work/openmono-nerd.zip"
  python3 -I -m zipfile -e "$work/openmono.zip" "$work/openmono"
  python3 -I -m zipfile -e "$work/openmono-nerd.zip" "$work/openmono-nerd"
  mkdir -p "$font_dir"
  find "$work/openmono" -path '*/ttf/OpenMonoKinky-*.ttf' ! -name '*Condensed*' \
    -exec install -m 644 -t "$font_dir" {} +
  find "$work/openmono-nerd" -path '*/ttf/OpenMonoNerd-*.ttf' \
    -exec install -m 644 -t "$font_dir" {} +
  rm -rf "$work"
  fc-cache -f "$font_dir" >/dev/null
}

install_fedora_source_tools() {
  if ! has wayfreeze && [[ ! -x $HOME/.local/bin/wayfreeze ]]; then
    printf 'Building wayfreeze from source...\n'
    (
      wayfreeze_src=$(mktemp -d)
      trap 'rm -rf "$wayfreeze_src"' EXIT
      git clone --depth 1 https://github.com/Jappie3/wayfreeze.git "$wayfreeze_src"
      cargo install --locked --path "$wayfreeze_src" --root "$HOME/.local"
    )
  fi
}

install_fedora_power_profiles() {
  # Fedora a tuned-ppd szolgaltatast hasznalja alapertelmezetten. Ugyanazt a
  # PPD D-Bus API-t adja, mint a power-profiles-daemon, ezert a ket csomag
  # szandekosan utkozik. Egy mar telepitett szolgaltatot nem cserelunk le.
  if rpm -q --whatprovides ppd-service >/dev/null 2>&1; then
    return 0
  fi

  printf 'Installing the Fedora power-profile service...\n'
  sudo dnf install -y tuned-ppd
}

install_fedora_packages() {
  local enabled_repos package required_command
  local -a missing_commands missing_fedora_packages missing_hyprland_packages

  install_fedora_copr_plugin

  # A Vellum Hyprland 0.55+ Lua konfiguraciojat hasznalja. A Hyprland sajat
  # dokumentacioja Fedora alatt ezt a COPR-t ajanlja.
  enabled_repos=$(dnf repolist --enabled 2>/dev/null || true)
  if ! grep -Eqi 'lionheartp.*hyprland' <<<"$enabled_repos"; then
    printf 'Enabling the Hyprland Fedora COPR...\n'
    sudo dnf -y copr enable lionheartp/Hyprland
  fi

  missing_hyprland_packages=()
  for package in "${fedora_hyprland_packages[@]}"; do
    rpm -q -- "$package" >/dev/null 2>&1 || missing_hyprland_packages+=("$package")
  done
  if (( ${#missing_hyprland_packages[@]} > 0 )); then
    printf 'Installing the missing Fedora Hyprland packages...\n'
    # A kulcsfontossagu COPR csomagoknal ne rejtse el a hibat a
    # --skip-unavailable. A --refresh az ujonnan engedelyezett repo metaadatait
    # azonnal betolti.
    sudo dnf install -y --refresh --setopt=install_weak_deps=False \
      "${missing_hyprland_packages[@]}"
  fi

  missing_fedora_packages=()
  for package in "${fedora_packages[@]}"; do
    rpm -q -- "$package" >/dev/null 2>&1 || missing_fedora_packages+=("$package")
  done

  # A Vellum sajat panelt es launchert ad. A gyenge fuggosegek kikapcsolasa
  # megakadalyozza, hogy a COPR ajanlott Wofit, nwg-panelt vagy masik shell
  # komponenst huzzon be. A fajlkezelo az xdg-open rendszeralapertelmezese.
  # A mar telepitett csomagokat sem adjuk at ujra a DNF-nek: egy telepites nem
  # indithat el mellekesen teljes Fedora/KDE frissitest.
  if (( ${#missing_fedora_packages[@]} > 0 )); then
    printf 'Installing the missing Fedora packages...\n'
    sudo dnf install -y --skip-unavailable --setopt=install_weak_deps=False \
      "${missing_fedora_packages[@]}"
  else
    printf 'Every required Fedora package is already installed.\n'
  fi
  install_fedora_power_profiles
  install_fedora_source_tools

  missing_commands=()
  for required_command in cargo hyprctl jq nmcli quickshell; do
    has "$required_command" || missing_commands+=("$required_command")
  done
  # A wayfreeze nem kotelezo: nelkule a kepernyokep a hyprpickerrel fagyaszt,
  # vagy fagyasztas nelkul keszul (lasd scripts/screenshot-capture).
  if (( ${#missing_commands[@]} > 0 )); then
    printf 'Error: still missing after the Fedora install: %s\n' "${missing_commands[*]}" >&2
    printf 'Check that this is a supported Fedora release and that the COPR/DNF transaction succeeded.\n' >&2
    exit 1
  fi
}

step_packages() {
  case "$platform" in
    arch) install_arch_packages ;;
    fedora) install_fedora_packages ;;
  esac
  install_openmono
}

# -- lepesek: rendszer es backend -----------------------------------------------

step_pam() {
  sudo install -Dm644 "$source_dir/pam/vellum-shell" /etc/pam.d/vellum-shell
}

step_backend() {
  # A cargo meglete a preflightban dolt el; a csomaglepes ota viszont
  # valtozhatott, ezert itt meg egyszer megnezzuk.
  if ! has cargo; then
    printf 'Error: cargo is missing. Install it with: %s\n' "$(vellum_package_hint "$platform" rust)" >&2
    exit 1
  fi
  "$source_dir/scripts/backend-install"
}

# -- lepesek: Hyprland -------------------------------------------------------------

# -- billentyuzet-kiosztas ---------------------------------------------------------
#
# A valasztas a backend store-jaba kerul (vellum-settings.json, `input:kb_layout`),
# amibol a vellum_tuning.lua lesz -- az a require-lista vegen ul, tehat nyer a
# defaults.lua rendszerkiosztasa felett, es a Settings > Input oldal is ezt
# mutatja. A lista ugyanaz a rovid keszlet, mint a Settings oldalon.
keyboard_choices=(
  "hu  Hungarian"
  "us  English (US)"
  "gb  English (UK)"
  "de  German"
  "fr  French"
  "es  Spanish"
  "other  Another xkb layout…"
)

# Az aktualis kiosztas: amit a Vellum mar eltarolt, az elo Hyprland, vagy a
# rendszer (localectl) -- ebben a sorrendben, vegul "us".
current_keyboard_layout() {
  local store="$HOME/.config/hypr/vellum-settings.json" layout=""
  if has jq && [[ -r $store ]]; then
    layout=$(jq -r '.options["input:kb_layout"] // empty' "$store" 2>/dev/null || true)
  fi
  if [[ -z $layout && -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && has hyprctl && has jq; then
    layout=$(hyprctl getoption input:kb_layout -j 2>/dev/null | jq -r '.str // empty' 2>/dev/null || true)
    [[ $layout == "[[EMPTY]]" ]] && layout=""
  fi
  if [[ -z $layout ]] && has localectl; then
    layout=$(localectl status 2>/dev/null | awk -F': *' '/X11 Layout/ {print $2; exit}' || true)
  fi
  printf '%s\n' "${layout:-us}"
}

# Csak xkb-nevek (vesszovel tobb is), igy a JSON-ba es a Lua-ba is biztonsagosan
# kerul. Ha az xkb symbols konyvtar megvan, a kiosztasnak leteznie is kell.
valid_keyboard_layout() {
  local layout=$1 part parts=()
  [[ $layout =~ ^[a-z0-9_]+(,[a-z0-9_]+)*$ ]] || return 1
  [[ -d /usr/share/X11/xkb/symbols ]] || return 0
  IFS=',' read -ra parts <<<"$layout"
  for part in "${parts[@]}"; do
    [[ -e /usr/share/X11/xkb/symbols/$part ]] || return 1
  done
}

choose_keyboard_layout() {
  local current choice preselect="" entry
  current=$(current_keyboard_layout)
  ui_section "Keyboard"
  while :; do
    if [[ $use_gum == true ]]; then
      for entry in "${keyboard_choices[@]}"; do
        [[ ${entry%% *} == "$current" ]] && preselect=$entry
      done
      [[ -n $preselect ]] || preselect="${keyboard_choices[-1]}"
      choice=$(gum choose --header "Keyboard layout" --selected "$preselect" "${keyboard_choices[@]}") \
        || { printf 'OK, nothing was changed.\n'; exit 0; }
      choice=${choice%% *}
      if [[ $choice == other ]]; then
        choice=$(gum input --header "xkb layout (several: us,hu)" --value "$current") \
          || { printf 'OK, nothing was changed.\n'; exit 0; }
      fi
    else
      printf '\nKeyboard layout, xkb name such as hu, us, de or us,hu [%s]: ' "$current"
      read -r choice || true
      choice=${choice:-$current}
    fi
    choice=${choice// /}
    if valid_keyboard_layout "$choice"; then
      keyboard_layout=$choice
      ui_item ok "Keyboard layout: $keyboard_layout"
      return 0
    fi
    ui_item warn "Unknown xkb layout: ${choice:-(empty)}"
  done
}

step_keyboard_layout() {
  local store="$HOME/.config/hypr/vellum-settings.json" tmp
  local payload="{\"values\":{\"input:kb_layout\":\"$keyboard_layout\"}}"
  # A daemonon at eloben is ervenyre jut, es a vellum_tuning.lua is ujraepul.
  if [[ -x $HOME/.local/bin/vellum ]] \
    && "$HOME/.local/bin/vellum" call hypr setOptions "$payload" >/dev/null 2>&1; then
    printf 'Keyboard layout set: %s\n' "$keyboard_layout"
    return 0
  fi
  # Daemon nelkul a store-t irjuk; a backend a shell kovetkezo indulasakor
  # (hypr prepare) generalja belole a vellum_tuning.lua-t.
  if ! has jq; then
    printf 'jq is missing; set the keyboard layout in Settings > Input.\n' >&2
    return 0
  fi
  tmp=$(mktemp)
  if [[ -s $store ]]; then
    jq --arg layout "$keyboard_layout" '.options["input:kb_layout"] = $layout' "$store" >"$tmp"
  else
    jq -n --arg layout "$keyboard_layout" '{monitors: [], options: {"input:kb_layout": $layout}}' >"$tmp"
  fi
  install -m 644 "$tmp" "$store"
  rm -f "$tmp"
  printf 'Keyboard layout stored: %s (applies when the shell starts)\n' "$keyboard_layout"
}

install_user_file() {
  local source=$1 target=$2
  if [[ -e $target ]]; then
    if ! cmp -s "$source" "$target"; then
      printf 'Kept existing Hyprland module: %s\n' "$target"
    fi
    return 0
  fi
  install -m 644 "$source" "$target"
}

step_hyprland() {
  local hypr_main="$HOME/.config/hypr/hyprland.lua" generated target module
  local hypr_additions=() backup_suffix
  backup_suffix="vellum-backup-$(date +%Y%m%d-%H%M%S)"

  if [[ ! -e $hypr_main ]]; then
    if [[ ! -r /usr/share/hypr/hyprland.lua ]]; then
      printf 'Error: no Hyprland Lua base config found. Hyprland 0.55+ is required.\n' >&2
      exit 1
    fi
    cp /usr/share/hypr/hyprland.lua "$hypr_main"
  fi

  for module in defaults rules alt-tab bindings autostart; do
    install_user_file "$source_dir/hypr/$module.lua" "$HOME/.config/hypr/$module.lua"
  done

  # A settings app generalja ezeket, de a Lua `require` hibaval all meg egy
  # hianyzo modulon -- ezert egy ures valtozatnak mar most letezniuk kell.
  for generated in vellum_display vellum_tuning; do
    target="$HOME/.config/hypr/$generated.lua"
    if [[ ! -e $target ]]; then
      printf -- '-- Generated by vellum_shell. Do not edit: use the Vellum settings app.\n' >"$target"
      chmod 644 "$target"
    fi
  done
  # A colors.lua-t a temagenerator irja; amig nem futott, egy ures modul is
  # eleg, hogy a require ne alljon meg.
  if [[ ! -e $HOME/.config/hypr/colors.lua ]]; then
    printf -- '-- Generated by vellum_shell.\n' >"$HOME/.config/hypr/colors.lua"
  fi

  if ! grep -Fq -- '-- Vellum Shell modules' "$hypr_main"; then
    hypr_additions+=("-- Vellum Shell modules")
  fi
  # A sorrend szamit: a generalt modulok a felhasznalo sajat moduljai utan
  # jonnek, hogy az itt beallitott ertekek nyerjenek.
  for module in defaults rules alt-tab colors bindings autostart vellum_display vellum_tuning; do
    if ! grep -Eq "^[[:space:]]*require\\([\"']${module}[\"']\\)" "$hypr_main"; then
      hypr_additions+=("require(\"$module\")")
    fi
  done
  if (( ${#hypr_additions[@]} > 0 )); then
    cp -a "$hypr_main" "$hypr_main.$backup_suffix"
    printf '\n%s\n' "${hypr_additions[@]}" >>"$hypr_main"
  fi

  if [[ -n $keyboard_layout ]]; then
    step_keyboard_layout
  fi
}

# -- lepesek: temak ---------------------------------------------------------------

step_theming() {
  local kitty_conf="$HOME/.config/kitty/kitty.conf" gtk_version gtk_css gtk_tmp
  if ! grep -Fq "$target_dir/kitty-theme.conf" "$kitty_conf" 2>/dev/null; then
    printf '\n# Vellum Shell theme\ninclude %s/kitty-theme.conf\n' "$target_dir" >>"$kitty_conf"
  fi

  # A CSS @import csak minden mas szabaly ELOTT ervenyes, ezert a fajl elejere
  # kerul. Hozzafuzve a GTK csendben figyelmen kivul hagyna, ha a
  # felhasznalonak mar volt sajat tartalma a gtk.css-ben.
  for gtk_version in 3.0 4.0; do
    gtk_css="$HOME/.config/gtk-$gtk_version/gtk.css"
    if ! grep -Fq "$target_dir/gtk-theme.css" "$gtk_css" 2>/dev/null; then
      gtk_tmp=$(mktemp)
      printf '/* Vellum Shell theme */\n@import url("%s/gtk-theme.css");\n\n' "$target_dir" >"$gtk_tmp"
      [[ -r $gtk_css ]] && cat "$gtk_css" >>"$gtk_tmp"
      install -m 644 "$gtk_tmp" "$gtk_css"
      rm -f "$gtk_tmp"
    fi
  done

  # LazyVim: a colorscheme-et a backend generalja a Neovim site mappajaba, itt
  # csak a plugin spec kerul a helyere. Sajat vellum.lua-t nem irunk felul.
  local nvim_plugins="$HOME/.config/nvim/lua/plugins" nvim_module nvim_spec
  if [[ -d $nvim_plugins ]]; then
    for nvim_module in vellum.lua vellum-keys.lua; do
      nvim_spec="$nvim_plugins/$nvim_module"
      if [[ ! -e $nvim_spec ]]; then
        install -m 644 "$source_dir/nvim/$nvim_module" "$nvim_spec"
      elif ! cmp -s "$source_dir/nvim/$nvim_module" "$nvim_spec"; then
        printf 'Warning: your own %s stays in use; the Vellum spec is NOT installed.\n' "$nvim_spec"
      fi
    done
  fi

  local btop_config="$HOME/.config/btop/btop.conf"
  if [[ -r $btop_config ]] && grep -Eq '^[[:space:]]*color_theme[[:space:]]*=' "$btop_config"; then
    sed -i -E 's|^[[:space:]]*color_theme[[:space:]]*=.*$|color_theme = "vellum"|' "$btop_config"
  else
    printf '\ncolor_theme = "vellum"\n' >>"$btop_config"
  fi

  apply_theme
  fc-cache -f >/dev/null 2>&1 || true
}

# Egy hivas az osszes generatort lefuttatja. Ha a daemon mar fut, o vegzi el
# (es azonnal ertesiti a shellt); ha nem, a binaris helyben futtatja le.
apply_theme() {
  local current_theme zen_flag=(--no-zen)
  current_theme=$(<"$target_dir/current-theme")
  wants zen && zen_flag=()
  "$HOME/.local/bin/vellum" theme apply "$current_theme" "${zen_flag[@]}" >/dev/null
}

# -- lepesek: szolgaltatasok ------------------------------------------------------

step_services() {
  sudo systemctl enable --now NetworkManager.service
  # A Bluetooth nem minden gepen letezik; a hianya nem allithatja meg a telepitest.
  sudo systemctl enable --now bluetooth.service || \
    printf 'Warning: bluetooth.service could not start (no adapter?).\n'
  # Az energiaprofil-szolgaltatas (Arch: power-profiles-daemon, Fedora:
  # tuned-ppd) telepites utan nem mindig indul el magatol.
  local power_unit
  for power_unit in power-profiles-daemon.service tuned-ppd.service; do
    if systemctl list-unit-files --quiet "$power_unit" >/dev/null 2>&1; then
      sudo systemctl enable --now "$power_unit" || \
        printf 'Warning: %s could not start.\n' "$power_unit"
      break
    fi
  done
  systemctl --user enable --now pipewire.socket pipewire-pulse.socket wireplumber.service || \
    printf 'Warning: the PipeWire user services will start at your next login.\n'
}

step_greeter() {
  # Felhasznalokent: a rendszerreszhez maga ker sudo-t, a szinkronhoz viszont
  # az elo munkamenet kell. A display manager a kovetkezo inditaskor valt.
  "$target_dir/scripts/greeter-install" --enable
}

# Az elo Hyprland munkamenetben azonnal ervenyesitjuk: ujratoltjuk a
# konfigot, es ujrainditjuk a shellt (a theme-refresh maga levalik a
# terminalrol, igy innen is biztonsagosan indithato).
step_reload() {
  local errors
  hyprctl reload >/dev/null
  if ! errors=$(hyprctl configerrors 2>&1); then
    printf 'Checking the Hyprland config failed:\n%s\n' "$errors" >&2
    exit 1
  fi
  if [[ -n $errors && $errors != *"no errors"* ]]; then
    printf 'Hyprland config errors:\n%s\n' "$errors" >&2
    exit 1
  fi
  "$target_dir/scripts/theme-refresh" >/dev/null 2>&1 || true
}

# -- demo -------------------------------------------------------------------------
#
# A demo a valodi feluletet es sorrendet mutatja, de a lepesek helyett csak
# kiirja, mit tenne. Ami lefut, az csak olvas: a csomaglistat a telepitett
# csomagokkal veti ossze, a vegen pedig a valodi doctor-jelentes jon.

demo_wait() {
  sleep "$1"
}

demo_packages() {
  local package installed=() missing=() list=()
  case "$platform" in
    arch) list=("${arch_repo_packages[@]}" "${arch_aur_packages[@]}") ;;
    fedora) list=("${fedora_hyprland_packages[@]}" "${fedora_packages[@]}") ;;
    *) printf 'Unknown distribution: there would be no package step here.\n'; return 0 ;;
  esac
  printf 'Comparing the package list with this system (read-only)...\n'
  for package in "${list[@]}"; do
    if { [[ $platform == arch ]] && pacman -Qq -- "$package" >/dev/null 2>&1; } \
      || { [[ $platform == fedora ]] && rpm -q -- "$package" >/dev/null 2>&1; }; then
      installed+=("$package")
    else
      missing+=("$package")
    fi
  done
  printf '  already installed: %d packages\n' "${#installed[@]}"
  if (( ${#missing[@]} > 0 )); then
    printf '  would be installed (%d): %s\n' "${#missing[@]}" "${missing[*]}"
  else
    printf '  nothing would need installing\n'
  fi
  demo_wait 1.5
}

demo_step() {
  case "$1" in
    base) demo_wait 0.8 ;;
    backend) demo_wait 3 ;;
    theming) demo_wait 1.8 ;;
    *) demo_wait 1.2 ;;
  esac
}

# -- osszegzes -------------------------------------------------------------------

show_summary() {
  local item
  ui_section "Status"
  # A doctor ugyanazt a listat adja, mint a shell Welcome ablaka.
  local color=""
  [[ -t 1 ]] && color=1
  VELLUM_DOCTOR_COLOR=$color "$source_dir/scripts/doctor" | sed '/^$/d; s/^/  /' || true

  if (( ${#warnings[@]} > 0 )); then
    ui_section "Keep in mind"
    for item in "${warnings[@]}"; do ui_item warn "$item"; done
  fi

  printf '\n'
  if [[ $demo == true ]]; then
    local message="This was a demo: nothing on this system changed."
    local hint="Run it without --demo to install for real."
    if [[ $use_gum == true ]]; then
      gum style --border rounded --border-foreground "$color_accent" --padding "1 4" \
        "$(gum style --bold --foreground "$color_foreground" "Demo finished.")" \
        "$(gum style --foreground "$color_muted" "$message")" \
        "$(gum style --foreground "$color_muted" "$hint")"
    else
      printf 'Demo finished. %s\n%s\n' "$message" "$hint"
    fi
    return 0
  fi
  if [[ $use_gum == true ]]; then
    gum style --border rounded --border-foreground "$color_accent" --padding "1 4" \
      "$(gum style --bold --foreground "$color_foreground" "Done.")" \
      "$(gum style --foreground "$color_muted" "The shell starts on its own in Hyprland.")" \
      "$(gum style --foreground "$color_muted" "On first start the Welcome window shows anything still missing.")"
  else
    printf 'Done. The shell starts on its own in Hyprland.\n'
    printf 'On first start the Welcome window shows anything still missing.\n'
  fi
  ui_note "Log: $log_file"
  if [[ ! -r "$target_dir/current-wallpaper" ]]; then
    ui_note "Put an image in $HOME/Pictures/wallpapers; the shell picks the first one automatically."
  fi
}

# Ugyanaz a sorrend es ugyanazok a cimek, mint a valodi futasnal, de minden
# lepes a demo_* valtozat; sudo es naplofajl nincs.
run_demo() {
  local component
  log_file=/dev/null
  ui_section "Install (demo)"
  run_quiet "$(step_title base)" demo_step base
  for component in "${all_components[@]}"; do
    wants "$component" || continue
    case "$component" in
      packages) run_live "$(step_title packages)" demo_packages ;;
      backend) run_quiet "$(step_title backend)" demo_step backend ;;
      hyprland) run_quiet "$(step_title hyprland)" demo_step hyprland ;;
      theming) run_quiet "$(step_title theming)" demo_step theming ;;
      pam) run_quiet "$(step_title pam)" demo_step pam ;;
      services) run_quiet "$(step_title services)" demo_step services ;;
      zen) wants theming || run_quiet "$(step_title zen)" demo_step zen ;;
      greeter) run_quiet "$(step_title greeter)" demo_step greeter ;;
    esac
  done
}

# -- fo folyamat -----------------------------------------------------------------

source_dir=""
target_dir=""
platform=""

main() {
  if (( EUID == 0 )); then
    printf 'Error: do not run this with sudo; the installer asks for privileges when it needs them.\n' >&2
    exit 1
  fi

  # Repon kivulrol (curl | bash) a BASH_SOURCE ures vagy nem a repora mutat.
  local script=${BASH_SOURCE[0]:-}
  if [[ -z $script || ! -f $script ]] \
    || [[ ! -r $(dirname -- "$script")/scripts/lib.sh || ! -r $(dirname -- "$script")/shell.qml ]]; then
    bootstrap "$@"
  fi

  source_dir=$(cd -- "$(dirname -- "$script")" && pwd)
  target_dir=${VELLUM_SHELL_DIR:-$HOME/.config/quickshell/vellum_shell}
  # shellcheck source=scripts/lib.sh
  . "$source_dir/scripts/lib.sh"
  platform=$(vellum_platform 2>/dev/null || true)

  parse_args "$@"
  load_theme_colors
  ensure_gum
  [[ $use_gum == true ]] && gum_theme

  local mode="install"
  [[ $dry_run == true ]] && mode="dry run — nothing changes"
  [[ $demo == true ]] && mode="demo — nothing changes"
  ui_banner "$(vellum_platform_name "$platform") · $mode"

  if [[ $interactive == true && -z $only_list ]]; then
    choose_components
  fi
  if [[ $interactive == true && -z $keyboard_layout ]] && wants hyprland; then
    choose_keyboard_layout
  fi

  preflight
  if (( ${#problems[@]} > 0 )); then
    report_preflight >&2
    if [[ $demo == false ]]; then
      exit 1
    fi
    ui_note "Demo: a real install would stop here; carrying on for the demo."
    problems=()
  fi

  local item component
  ui_section "Plan"
  ui_item plan "base folders, default theme and wallpaper"
  for item in "${plan[@]}"; do ui_item plan "$item"; done
  report_preflight

  if [[ $dry_run == true ]]; then
    printf '\n'
    ui_note "Dry run: nothing changed. Drop --dry-run to install for real."
    exit 0
  fi

  if [[ $interactive == true ]] && ! ui_confirm "Start the install?"; then
    printf 'OK, nothing was changed.\n'
    exit 0
  fi

  if [[ $demo == true ]]; then
    run_demo
    show_summary
    return 0
  fi

  mkdir -p "$HOME/.cache/vellum-shell"
  log_file="$HOME/.cache/vellum-shell/install-$(date +%Y%m%d-%H%M%S).log"
  : >"$log_file"
  trap cleanup EXIT
  start_sudo

  ui_section "Install"
  run_quiet "$(step_title base)" step_base
  for component in "${all_components[@]}"; do
    wants "$component" || continue
    case "$component" in
      packages) run_live "$(step_title packages)" step_packages ;;
      backend) run_quiet "$(step_title backend)" step_backend ;;
      hyprland) run_quiet "$(step_title hyprland)" step_hyprland ;;
      theming) run_quiet "$(step_title theming)" step_theming ;;
      pam) run_quiet "$(step_title pam)" step_pam ;;
      services) run_quiet "$(step_title services)" step_services ;;
      zen) wants theming || run_quiet "$(step_title zen)" apply_theme ;;
      greeter) run_live "$(step_title greeter)" step_greeter ;;
    esac
  done

  if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && { wants hyprland || wants theming; }; then
    run_quiet "$(step_title reload)" step_reload
  fi

  show_summary
}

main "$@"
