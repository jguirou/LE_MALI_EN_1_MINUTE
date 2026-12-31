#!/bin/zsh
set -e
MALI_ROOT="${0:A:h}"
MALI_APP="$MALI_ROOT/flutter_app/build/macos/Build/Products/Release/Explorons le Mali.app"
if [[ ! -d "$MALI_APP" ]]; then
  MALI_APP="$MALI_ROOT/flutter_app/build/macos/Build/Products/Debug/Explorons le Mali.app"
fi
if [[ -d "$MALI_APP" ]]; then
  open "$MALI_APP"
else
  echo "Compile l’application depuis flutter_app : flutter build macos --release"
  read -k 1
fi
