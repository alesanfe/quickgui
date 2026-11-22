#!/usr/bin/env bash
# Real AT-SPI verification: launches the release build inside a private
# D-Bus session with the real accessibility stack and walks the exposed
# tree with pyatspi — the same client library Orca uses. Exits non-zero
# on contract failure.
#
# Requires: dbus-daemon, at-spi2-core, python3-pyatspi (or
#   PYTHONPATH pointing at an extracted pyatspi), DISPLAY/WAYLAND_DISPLAY.
#
# Notes:
# - at-spi-bus-launcher already spawns at-spi2-registryd on demand;
#   starting a second registryd races it for the bus name and leaves
#   clients attached to an empty registry (observed hang).
# - dbus-run-session only reaps its direct child; session helpers
#   (launcher, registryd, the app) must be killed explicitly or the
#   call blocks forever — hence the bounded cleanup below.
set -euo pipefail

cd "$(dirname "$0")/.."
APP="${APP:-build/linux/x64/release/bundle/quickgui}"
PYATSPI="${PYATSPI:-/tmp/pyatspi/usr/lib/python3/dist-packages}"
APP_DELAY="${APP_DELAY:-6}"
WALK_TIMEOUT="${WALK_TIMEOUT:-60}"

# Hard ceiling so a wedged session can never hang CI.
exec timeout "${AT_SPI_TIMEOUT:-180}" dbus-run-session -- bash -c "
  set -u
  /usr/libexec/at-spi-bus-launcher --launch-immediately &
  sleep 1
  '$APP' &
  APPPID=\$!
  sleep '$APP_DELAY'
  RC=0
  PYTHONPATH='$PYATSPI' timeout '$WALK_TIMEOUT' \
    python3 tool/atspi_walk.py quickgui || RC=\$?
  kill \$APPPID 2>/dev/null || true
  sleep 1
  kill \$(jobs -p) 2>/dev/null || true
  exit \$RC
"
