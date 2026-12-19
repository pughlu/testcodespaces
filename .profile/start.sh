#!/usr/bin/env bash
# Runs each time the codespace starts (postStartCommand).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
ws_ensure_supervisor
echo "Autosave supervisor started (mode: $(ws_mode), autosave: $(ws_autosave))."
