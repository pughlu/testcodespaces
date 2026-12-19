#!/usr/bin/env bash
# Runs once when the codespace is created or rebuilt (postCreateCommand).
# Each step carries on if an earlier one fails, so one problem can't leave
# students without git_helper or their terminal set-up.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
echo "Setting up $WS_NAME (mode: $(ws_mode), storage: $WS_STORE)"

# 1. Commands on the PATH
mkdir -p "$HOME/.local/bin"
chmod +x "$WS_PROFILE"/*.sh 2>/dev/null   # already executable in the template
ln -sfn "$WS_PROFILE/git_helper.sh" "$HOME/.local/bin/git_helper"
ln -sfn "$WS_PROFILE/check.sh" "$HOME/.local/bin/check"

# 2. Terminal settings: add one line to the image's own .bashrc
hook="[[ -r \"$WS_PROFILE/bashrc\" ]] && source \"$WS_PROFILE/bashrc\""
grep -qxF "$hook" "$HOME/.bashrc" 2>/dev/null || printf '\n%s\n' "$hook" >> "$HOME/.bashrc"

# 3. Terminal history: keep what's there, else restore it from the autosave
#    branch (when history is saved in the repo), else start from the examples.
if [[ ! -s $WS_HISTFILE ]]; then
    ( umask 077; cp "$WS_PROFILE/history_seed" "$WS_HISTFILE" )
    if [[ $(ws_history) == repo ]] &&
        timeout 30 git -C "$WS_ROOT" fetch -q origin autosave 2>/dev/null; then
        saved=$(git -C "$WS_ROOT" show FETCH_HEAD:.workshop/commands.log 2>/dev/null)
        if [[ -n $saved ]]; then
            [[ -s $WS_CMDLOG ]] || printf '%s\n' "$saved" > "$WS_CMDLOG"
            printf '%s\n' "$saved" | cut -f4- | grep -v '^\[removed' >> "$WS_HISTFILE"
            echo "Restored terminal history from the autosave branch."
        fi
    fi
fi
touch "$WS_CMDLOG"
chmod 600 "$WS_HISTFILE" "$WS_CMDLOG"

# 4. Course mode: the editor saves files automatically, so backups see them
ws_apply_editor_settings

# 5. Python packages for this workshop
if grep -qvE '^\s*(#|$)' "$WS_PROFILE/requirements.txt" 2>/dev/null; then
    python3 -m pip install --quiet --no-cache-dir --disable-pip-version-check --no-warn-script-location -r "$WS_PROFILE/requirements.txt" ||
        echo "Warning: some Python packages didn't install."
fi

echo "Setup finished."
