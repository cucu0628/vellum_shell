#!/usr/bin/env bash
# Kompatibilitasi belepesi pont: a teljes telepites mostantol az install.sh-ban
# el (interaktiv, gum-mal). A regi kapcsolok (--skip-packages, --with-greeter,
# --with-zen, --dry-run) ugyanugy mukodnek.
set -euo pipefail

exec "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/install.sh" "$@"
