# Shared helpers for the workshop scripts. Source this file; don't run it.

WS_PROFILE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
WS_ROOT=$(dirname "$WS_PROFILE")
WS_NAME=$(basename "$WS_ROOT")
WS_CONF="$WS_PROFILE/workshop.conf"

# Persistent storage outside the repo. In Codespaces /workspaces survives a
# container rebuild; fall back to $HOME if it can't be written to.
ws_store_dir() {
    local d
    d="$(dirname "$WS_ROOT")/.workshop/$WS_NAME"
    if mkdir -p "$d" 2>/dev/null && [[ -w $d ]]; then
        echo "$d"
    else
        d="$HOME/.workshop/$WS_NAME"
        mkdir -p "$d"
        echo "$d"
    fi
}
WS_STORE=$(ws_store_dir)
chmod 700 "$WS_STORE" 2>/dev/null
WS_AUTOSAVE_GIT="$WS_STORE/autosave.git"
WS_STATUS="$WS_STORE/autosave.status"
WS_CMDLOG="$WS_STORE/commands.log"
WS_HISTFILE="$WS_STORE/bash_history"
WS_LOCK_SUPERVISOR="/tmp/workshop-$WS_NAME-supervisor.lock"
WS_LOCK_WATCHER="/tmp/workshop-$WS_NAME-watcher.lock"

# Read KEY from workshop.conf (not sourced, so the file can't run code).
ws_get() {
    local v
    v=$(grep -E "^[[:space:]]*$1=" "$WS_CONF" 2>/dev/null | tail -1 | cut -d= -f2- | tr -d '[:space:]"'"'")
    echo "${v:-$2}"
}

ws_set() {
    local key=$1 value=$2 tmp
    tmp=$(mktemp)
    if grep -qE "^[[:space:]]*$key=" "$WS_CONF"; then
        sed -E "s|^[[:space:]]*$key=.*|$key=$value|" "$WS_CONF" > "$tmp"
    else
        cat "$WS_CONF" > "$tmp"
        echo "$key=$value" >> "$tmp"
    fi
    cat "$tmp" > "$WS_CONF"
    rm -f "$tmp"
}

ws_mode() {
    case $(ws_get MODE practice) in
        course) echo course ;;
        *) echo practice ;;
    esac
}

ws_autosave() {
    if [[ $(ws_mode) == course ]]; then echo on; return; fi
    [[ $(ws_get AUTOSAVE off) == on ]] && echo on || echo off
}

ws_history() {
    if [[ $(ws_mode) == course ]]; then echo repo; return; fi
    [[ $(ws_get HISTORY local) == repo ]] && echo repo || echo local
}

ws_repo_slug() {
    if [[ -n ${GITHUB_REPOSITORY:-} ]]; then echo "$GITHUB_REPOSITORY"; return; fi
    git -C "$WS_ROOT" remote get-url origin 2>/dev/null |
        sed -E 's#^(https://([^@/]+@)?github\.com/|git@github\.com:)##; s#\.git$##'
}

# public | private | internal | unknown. Cached for 10 minutes.
ws_visibility() {
    if [[ -n ${WS_TEST_VISIBILITY:-} ]]; then echo "$WS_TEST_VISIBILITY"; return; fi
    local cache="$WS_STORE/visibility" now when value slug
    now=$(date +%s)
    if [[ -f $cache ]]; then
        read -r when value < "$cache"
        if (( now - when < 600 )) && [[ -n $value ]]; then echo "$value"; return; fi
    fi
    slug=$(ws_repo_slug)
    value=unknown
    if [[ -n $slug ]]; then
        value=$(curl -fsS --max-time 10 \
            ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} \
            "https://api.github.com/repos/$slug" 2>/dev/null |
            python3 -c 'import json,sys; print(json.load(sys.stdin).get("visibility","unknown"))' 2>/dev/null)
        [[ $value =~ ^(public|private|internal)$ ]] || value=unknown
    fi
    if [[ $value != unknown ]]; then
        echo "$now $value" > "$cache"
    elif [[ -f $cache ]]; then
        read -r when value < "$cache"   # keep the last answer we had
    fi
    echo "${value:-unknown}"
}

# Replace commands that look like they contain a secret. Reads lines of the
# command log (epoch<TAB>exit<TAB>dir<TAB>command) or plain commands.
ws_redact() {
    python3 -c '
import re, sys
pat = re.compile(r"password|passwd|secret|token|api[_-]?key|bearer|ghp_|gho_|github_pat_"
                 r"|sk-[A-Za-z0-9]{8}|AKIA[0-9A-Z]{8}|PRIVATE KEY|export\s+\w+="
                 r"|(?=[\w-]*\d)(?=[\w-]*[A-Za-z])[\w-]{32,}", re.I)
for line in sys.stdin:
    line = line.rstrip("\n")
    parts = line.split("\t", 3)
    cmd = parts[-1]
    if pat.search(cmd):
        parts[-1] = "[removed: may have contained a secret]"
    print("\t".join(parts))
'
}

ws_status_set() {
    local tmp key
    tmp=$(mktemp "$WS_STORE/.status.XXXXXX")
    [[ -f $WS_STATUS ]] && cp "$WS_STATUS" "$tmp"
    while (( $# >= 2 )); do
        key=$1
        grep -v "^$key=" "$tmp" > "$tmp.n"; mv "$tmp.n" "$tmp"
        printf '%s=%s\n' "$key" "$2" >> "$tmp"
        shift 2
    done
    mv "$tmp" "$WS_STATUS"
}

ws_status_get() {
    grep "^$1=" "$WS_STATUS" 2>/dev/null | tail -1 | cut -d= -f2-
}

ws_ago() {
    local s=$(( $(date +%s) - $1 ))
    if (( s < 90 )); then echo "${s}s ago"
    elif (( s < 5400 )); then echo "$(( s / 60 )) min ago"
    elif (( s < 172800 )); then echo "$(( s / 3600 )) h ago"
    else echo "$(( s / 86400 )) days ago"; fi
}

# Course mode: the editor saves automatically, so snapshots see the work.
# This workspace setting overrides the student's own preference.
ws_apply_editor_settings() {
    python3 - "$WS_ROOT/.vscode/settings.json" "$(ws_mode)" <<'EOF'
import json, sys, os
path, mode = sys.argv[1], sys.argv[2]
try:
    data = json.load(open(path))
except (OSError, ValueError):
    data = {}
before = dict(data)
if mode == "course":
    data["files.autoSave"] = "afterDelay"
else:
    data.pop("files.autoSave", None)
if data != before:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        json.dump(data, f, indent=4)
        f.write("\n")
EOF
}

# Start the autosave supervisor unless one is already running.
ws_ensure_supervisor() {
    if flock -n "$WS_LOCK_SUPERVISOR" true 2>/dev/null; then
        setsid nohup bash "$WS_PROFILE/autosave-supervisor.sh" \
            </dev/null >>"$WS_STORE/autosave.log" 2>&1 &
    fi
}
