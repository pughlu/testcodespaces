#!/usr/bin/env bash
# Snapshots the workspace to the 'autosave' branch every few seconds.
#
# It uses its own git directory (in the persistent store, outside the repo)
# with the student's folder as the work tree. So it never touches the
# student's index, branch or files, needs no copy of the workspace, and
# snapshots that couldn't be pushed yet survive a container rebuild.
# It never force-pushes, so it works with a branch ruleset that blocks
# force pushes and deletion.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

exec 8>"$WS_LOCK_WATCHER"
flock -n 8 || { echo "another autosave is already running"; exit 0; }
trap 'exit 0' TERM INT
cd "$WS_ROOT" || exit 1

G="$WS_AUTOSAVE_GIT"
BRANCH=autosave
MAX_SIZE_MB=5
LOG="$WS_STORE/autosave.log"

g() { git --git-dir="$G" --work-tree="$WS_ROOT" "$@"; }
log() { echo "$(date '+%F %T') $*"; }
pause() { sleep "$1" 8>&- & wait $!; }

init_repo() {
    rm -rf "$G"
    git init -q --bare "$G" || return 1
    git --git-dir="$G" config core.bare false
    git --git-dir="$G" config gc.auto 256
    if [[ -z $(git -C "$WS_ROOT" config user.name) ]]; then
        git --git-dir="$G" config user.name "Workshop autosave"
        git --git-dir="$G" config user.email "autosave@localhost"
    fi
    git --git-dir="$G" remote add origin "$(git -C "$WS_ROOT" remote get-url origin 2>/dev/null)"
    cat > "$G/info/exclude.base" <<'EOF'
.git
.workshop/
*.zip
*.bundle
__pycache__/
*.py[cod]
.venv/
venv/
env/
node_modules/
.ipynb_checkpoints/
.pytest_cache/
EOF
    # Carry on from GitHub's autosave branch if there is one, otherwise start
    # from the student's current commit so the two histories are related.
    if timeout 60 git --git-dir="$G" fetch -q origin "+refs/heads/$BRANCH:refs/remotes/origin/$BRANCH" 2>/dev/null; then
        git --git-dir="$G" update-ref "refs/heads/$BRANCH" "refs/remotes/origin/$BRANCH"
    else
        git --git-dir="$G" fetch -q "$WS_ROOT" HEAD 2>/dev/null &&
            git --git-dir="$G" update-ref "refs/heads/$BRANCH" FETCH_HEAD
    fi
    git --git-dir="$G" symbolic-ref HEAD "refs/heads/$BRANCH"
    git --git-dir="$G" rev-parse -q --verify HEAD >/dev/null && g read-tree HEAD
    return 0
}

repo_ok() {
    [[ -d $G ]] && git --git-dir="$G" rev-parse -q --verify HEAD >/dev/null 2>&1
}

# Files too big to back up are excluded (and dropped if already included).
update_excludes() {
    local big=()
    while IFS= read -r -d '' f; do big+=("${f#"$WS_ROOT"/}"); done < <(
        find "$WS_ROOT" -path "$WS_ROOT/.git" -prune -o -type f -size +"${MAX_SIZE_MB}"M -print0 2>/dev/null)
    { cat "$G/info/exclude.base"; printf '/%s\n' "${big[@]}"; } > "$G/info/exclude"
    if (( ${#big[@]} )); then
        g rm -q --cached --ignore-unmatch -- "${big[@]}" >/dev/null 2>&1
        ws_status_set skipped "${big[*]}"
    else
        ws_status_set skipped ""
    fi
}

add_workshop_files() {
    local blob
    blob=$(printf 'This branch holds automatic snapshots of the workspace.\nDo not edit it: changes here are overwritten.\n' | g hash-object -w --stdin)
    g update-index --add --cacheinfo "100644,$blob,.workshop/ABOUT.txt"
    if [[ $(ws_history) == repo && -s $WS_CMDLOG ]]; then
        blob=$(ws_redact < "$WS_CMDLOG" | g hash-object -w --stdin)
        g update-index --add --cacheinfo "100644,$blob,.workshop/commands.log"
    fi
}

snapshot() {
    update_excludes
    g add -A . 2>/dev/null
    add_workshop_files
    if ! g diff --cached --quiet 2>/dev/null; then
        g commit -q --no-verify -m "autosave $(date -u +%Y-%m-%dT%H:%M:%SZ)" >/dev/null 2>&1 &&
            ws_status_set last_snapshot "$(date +%s)"
    fi
}

unpushed() {
    local remote
    remote=$(git --git-dir="$G" rev-parse -q --verify "refs/remotes/origin/$BRANCH")
    [[ -z $remote ]] && return 0
    [[ $(git --git-dir="$G" rev-list --count "$remote..HEAD") -gt 0 ]]
}

# Returns 0 if pushing is allowed; sets the status when it isn't.
push_allowed() {
    local vis
    vis=$(ws_visibility)
    if [[ $vis == public ]]; then
        if [[ $(ws_mode) == course ]]; then
            ws_status_set state paused message "Not pushing: this repo is public (course mode never pushes to a public repo)"
            return 1
        elif [[ $(ws_get AUTOSAVE_PUBLIC no) != yes ]]; then
            ws_status_set state paused message "Not pushing: this repo is now public. Run git_helper --autosave on to choose."
            return 1
        fi
    fi
    return 0
}

push() {
    local err
    if err=$(timeout 60 git --git-dir="$G" push -q origin "HEAD:refs/heads/$BRANCH" 2>&1); then
        git --git-dir="$G" update-ref "refs/remotes/origin/$BRANCH" HEAD
        return 0
    fi
    # Rejected because GitHub has snapshots we don't (e.g. from another
    # codespace on the same repo): join the two histories, keeping our files.
    if [[ $err == *"rejected"* || $err == *"fetch first"* || $err == *"non-fast-forward"* ]] &&
        timeout 60 git --git-dir="$G" fetch -q origin "+refs/heads/$BRANCH:refs/remotes/origin/$BRANCH"; then
        local merged
        merged=$(git --git-dir="$G" commit-tree "HEAD^{tree}" -p HEAD -p "refs/remotes/origin/$BRANCH" \
            -m "autosave: join snapshots from another codespace")
        git --git-dir="$G" update-ref "refs/heads/$BRANCH" "$merged"
        log "joined snapshots from another codespace"
        timeout 60 git --git-dir="$G" push -q origin "HEAD:refs/heads/$BRANCH" 2>&1 &&
            git --git-dir="$G" update-ref "refs/remotes/origin/$BRANCH" HEAD && return 0
    fi
    log "push failed: ${err//$'\n'/ }"
    return 1
}

trim_log() {
    if [[ -f $LOG ]] && (( $(stat -c %s "$LOG" 2>/dev/null || echo 0) > 524288 )); then
        tail -n 1000 "$LOG" > "$LOG.tmp" && cat "$LOG.tmp" > "$LOG" && rm -f "$LOG.tmp"
    fi
}

log "autosave started (pid $$)"
push_delay=0       # seconds to wait before the next push attempt
next_push=0
while true; do
    interval=$(ws_get AUTOSAVE_INTERVAL 10)
    [[ $interval =~ ^[0-9]+$ ]] && (( interval >= 5 )) || interval=10

    if [[ $(ws_autosave) != on ]]; then
        ws_status_set state off message "Automatic backup is off"
        pause 15
        continue
    fi

    if ! repo_ok; then
        if ! init_repo || ! repo_ok; then
            ws_status_set state error message "Couldn't set up the backup store; retrying"
            log "init failed"
            pause 30
            continue
        fi
        log "backup store ready at $G"
    fi

    snapshot

    if unpushed && (( $(date +%s) >= next_push )); then
        if push_allowed; then
            if push; then
                push_delay=0
                ws_status_set state ok message "Backed up to GitHub" last_push "$(date +%s)"
            else
                push_delay=$(( push_delay ? push_delay * 2 : 20 ))
                (( push_delay > 300 )) && push_delay=300
                next_push=$(( $(date +%s) + push_delay ))
                ws_status_set state retrying message "Couldn't reach GitHub; snapshots are kept here and will be pushed later"
            fi
        fi
    elif ! unpushed; then
        ws_status_set state ok message "Backed up to GitHub"
    fi

    trim_log
    pause "$interval"
done
