#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
flutter create --platforms=android --org=com.hblcreativestudios --project-name=chess_coach --no-pub .
flutter pub get
