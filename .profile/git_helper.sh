#!/usr/bin/env bash
# git_helper: save work to GitHub and manage the workshop settings.

source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib.sh"
cd "$WS_ROOT" || exit 1

bold=$'\e[1m'; dim=$'\e[2m'; red=$'\e[31m'; green=$'\e[32m'; yellow=$'\e[33m'; off=$'\e[0m'
ok()   { echo "${green}$*${off}"; }
warn() { echo "${yellow}$*${off}"; }
fail() { echo "${red}$*${off}" >&2; exit 1; }

show_help() {
    cat <<EOF
${bold}git_helper${off}: save your work to GitHub

  git_helper --commit [message]   Save all your changes and upload them to GitHub
  git_helper --status             What's saved, what isn't, and the automatic backup
  git_helper --zip                Make a zip of your work (and its history) to download

  git_helper --sync               Replace this codespace's files with the GitHub version
                                  (your current work is kept on a backup branch first)
  git_helper --rollback [n]       Undo your last n commits (default 1)
EOF
    if [[ $(ws_mode) == practice ]]; then
        cat <<EOF

  git_helper --autosave on|off    Back up automatically to the 'autosave' branch
  git_helper --history local|repo Keep terminal history here only, or also in the repo
  git_helper --purge-autosave     Delete the autosave branch from GitHub
EOF
    fi
    cat <<EOF

  ${dim}For template authors:  git_helper --mode practice|course${off}
EOF
}

branch() { git symbolic-ref --short HEAD 2>/dev/null; }

web_url() {
    local slug
    slug=$(ws_repo_slug)
    [[ $slug =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] && echo "https://github.com/$slug/tree/$(branch)"
}

# Push the current branch. Plain push normally; after --rollback a
# force-with-lease is needed once, so --rollback leaves a marker.
push_branch() {
    local b err marker="$WS_ROOT/.git/git_helper_rollback"
    b=$(branch) || { warn "You're not on a branch, so nothing was uploaded."; return 1; }
    if [[ -f $marker ]]; then
        err=$(timeout 60 git push -q --force-with-lease -u origin "$b" 2>&1) && { rm -f "$marker"; return 0; }
    else
        err=$(timeout 60 git push -q -u origin "$b" 2>&1) && return 0
    fi
    if [[ $err == *rejected* || $err == *"fetch first"* || $err == *non-fast-forward* || $err == *stale* ]]; then
        warn "GitHub has changes that aren't in this codespace (perhaps a file was edited on github.com)."
        echo "Your work is committed here. To combine them, run:  git_helper --sync"
    else
        warn "Couldn't upload to GitHub. Your work is committed here; try again in a minute."
        echo "${dim}${err}${off}"
    fi
    return 1
}

save_setting_commit() {   # commit only workshop.conf and try to push it
    git commit -q -m "$1" -- "$WS_CONF" .vscode/settings.json >/dev/null 2>&1 ||
        git commit -q -m "$1" -- "$WS_CONF" >/dev/null 2>&1 || return 0
    if timeout 30 git push -q origin "$(branch)" 2>/dev/null; then
        echo "${dim}Setting saved to GitHub, so new codespaces use it too.${off}"
    else
        echo "${dim}Setting committed here; it will reach GitHub with your next git_helper --commit.${off}"
    fi
}

confirm_yes() {   # $1 = prompt; requires typing yes
    local answer
    read -r -p "$1 Type yes to continue: " answer
    [[ $answer == yes ]]
}

practice_only() {
    [[ $(ws_mode) == practice ]] || fail "This workshop is in course mode, so this setting is managed by your instructor."
}

restart_autosave() {
    pkill -f "$WS_PROFILE/autosave" 2>/dev/null
    sleep 1
    ws_ensure_supervisor
}

cmd_commit() {
    local msg="$*"
    if [[ -n $(git status --porcelain) ]]; then
        git add -A
        git commit -q -m "${msg:-Update $(date '+%Y-%m-%d %H:%M')}" || fail "Couldn't create the commit."
        ok "Saved your changes in a commit."
    else
        echo "No new changes to commit."
    fi
    if push_branch; then
        ok "Uploaded to GitHub."
        local url; url=$(web_url); [[ -n $url ]] && echo "See it at: $url"
    else
        exit 1
    fi
}

cmd_status() {
    local b changes ahead state msg last vis skipped
    b=$(branch)
    echo "${bold}$WS_NAME${off}  (mode: $(ws_mode))"
    changes=$(git status --porcelain | wc -l)
    if (( changes )); then
        warn "  $changes file(s) changed since your last commit. Save them with: git_helper --commit"
    else
        echo "  No uncommitted changes."
    fi
    if [[ -n $b ]] && timeout 15 git fetch -q origin "$b" 2>/dev/null; then
        ahead=$(git rev-list --count "origin/$b..HEAD" 2>/dev/null || echo 0)
        if (( ahead )); then warn "  $ahead commit(s) not on GitHub yet. Upload with: git_helper --commit"
        else echo "  GitHub is up to date with your commits."; fi
    else
        echo "  ${dim}Couldn't check GitHub just now.${off}"
    fi

    state=$(ws_status_get state); msg=$(ws_status_get message); last=$(ws_status_get last_push)
    if [[ $(ws_autosave) == on ]]; then
        echo -n "  Automatic backup: on"
        [[ -n $last ]] && echo -n ", last upload $(ws_ago "$last")"
        echo
        [[ $state != ok && -n $msg ]] && warn "    $msg"
        if [[ -n $last ]] && (( $(date +%s) - last > 600 )) && [[ $state == ok ]]; then
            echo "    ${dim}(nothing new to back up since then)${off}"
        fi
        flock -n "$WS_LOCK_SUPERVISOR" true 2>/dev/null && warn "    The backup process wasn't running; it will restart at your next prompt."
    else
        echo "  Automatic backup: off${dim}  (git_helper --autosave on)${off}"
    fi
    skipped=$(ws_status_get skipped)
    [[ -n $skipped ]] && warn "  Too big to back up automatically (over 5 MB): $skipped"
    echo "  Terminal history: $(ws_history)"
    vis=$(ws_visibility)
    echo "  Repository: $vis"
    [[ $WS_STORE == "$HOME"/* ]] && echo "  ${dim}Note: history is stored in $WS_STORE and won't survive a rebuild.${off}"
}

cmd_autosave() {
    practice_only
    case $1 in
        on)
            if [[ $(ws_visibility) == public ]]; then
                warn "This repository is public. Automatic backups would make every snapshot"
                warn "of your files visible to anyone, and they can't easily be removed later."
                confirm_yes "Back up automatically anyway?" || { echo "Not changed."; return; }
                ws_set AUTOSAVE_PUBLIC yes
            fi
            ws_set AUTOSAVE on
            restart_autosave
            ok "Automatic backup is on. Snapshots go to the 'autosave' branch every few seconds."
            echo "Your own commits (git_helper --commit) still go to $(branch)."
            save_setting_commit "Turn automatic backup on" ;;
        off)
            ws_set AUTOSAVE off
            ws_set AUTOSAVE_PUBLIC no
            ok "Automatic backup is off."
            echo "${dim}Existing snapshots stay on the 'autosave' branch. To delete them: git_helper --purge-autosave${off}"
            save_setting_commit "Turn automatic backup off" ;;
        *) fail "Use: git_helper --autosave on   or   git_helper --autosave off" ;;
    esac
}

cmd_history() {
    practice_only
    case $1 in
        repo)
            echo "Your terminal commands will be saved on the 'autosave' branch (automatic backup must be on),"
            echo "so a new codespace can restore them. Commands that look like they contain a password"
            echo "or key are removed first, but that can't catch everything."
            if [[ $(ws_visibility) == public ]]; then
                warn "This repository is public, so the saved commands would be visible to anyone."
                confirm_yes "Save terminal history in the repo anyway?" || { echo "Not changed."; return; }
            fi
            ws_set HISTORY repo
            ok "Terminal history will be saved in the repo."
            [[ $(ws_autosave) == on ]] || echo "Turn on automatic backup too: git_helper --autosave on"
            echo "${dim}Tip: start a command with a space to keep it out of your history.${off}"
            save_setting_commit "Save terminal history in the repo" ;;
        local)
            ws_set HISTORY local
            ok "Terminal history stays in this codespace only."
            save_setting_commit "Keep terminal history local" ;;
        *) fail "Use: git_helper --history local   or   git_helper --history repo" ;;
    esac
}

cmd_purge() {
    practice_only
    warn "This deletes the 'autosave' branch from GitHub and the snapshots stored in this codespace,"
    warn "and turns automatic backup off. Your own commits are not affected."
    echo "${dim}GitHub may keep deleted snapshots reachable by direct link for a while. If one held a"
    echo "password, change that password too.${off}"
    confirm_yes "Delete all automatic snapshots?" || { echo "Nothing deleted."; return; }
    ws_set AUTOSAVE off
    ws_set AUTOSAVE_PUBLIC no
    pkill -f "$WS_PROFILE/autosave" 2>/dev/null
    sleep 1
    if git ls-remote --exit-code --heads origin autosave >/dev/null 2>&1; then
        timeout 60 git push -q origin --delete autosave || fail "Couldn't delete the branch on GitHub. Try again in a minute."
    fi
    git branch -D autosave >/dev/null 2>&1
    git update-ref -d refs/remotes/origin/autosave 2>/dev/null
    rm -rf "$WS_AUTOSAVE_GIT"
    ws_ensure_supervisor
    ok "Automatic snapshots deleted, and automatic backup is off."
    save_setting_commit "Turn automatic backup off"
}

cmd_mode() {
    case $1 in
        practice|course) ;;
        *) fail "Use: git_helper --mode practice   or   git_helper --mode course" ;;
    esac
    if [[ $(ws_mode) == "$1" ]]; then echo "Already in $1 mode."; return; fi
    echo "This is meant for setting up a template before students copy it."
    [[ $1 == practice ]] && echo "${dim}(Leaving course mode is recorded in the repo's history.)${off}"
    confirm_yes "Switch to $1 mode?" || { echo "Not changed."; return; }
    ws_set MODE "$1"
    ws_apply_editor_settings
    restart_autosave
    ok "Now in $1 mode."
    if [[ $1 == course ]]; then
        echo "Automatic backup and the command log are on, the editor saves automatically,"
        echo "and nothing is pushed if the repository is public."
        [[ $(ws_visibility) == public ]] && warn "This repository is public: make it private before students use it."
    fi
    save_setting_commit "Switch to $1 mode"
}

cmd_rollback() {
    local count=${1:-1} b
    [[ $count =~ ^[1-9][0-9]*$ ]] || fail "Use a whole number, e.g.  git_helper --rollback 2"
    [[ -z $(git status --porcelain) ]] || fail "You have uncommitted changes. Run git_helper --commit first."
    b=$(branch) || fail "You're not on a branch."
    timeout 30 git fetch -q origin "$b" 2>/dev/null
    if [[ $(git rev-list --count "origin/$b..HEAD" 2>/dev/null || echo 0) -gt 0 ]]; then
        fail "Some commits aren't on GitHub yet. Run git_helper --commit first."
    fi
    git reset -q --hard "HEAD~$count" 2>/dev/null || fail "There aren't $count commits to undo."
    touch "$WS_ROOT/.git/git_helper_rollback"
    ok "Went back $count commit(s). To make GitHub match, run:  git_helper --commit"
}

cmd_sync() {
    local b local_hash remote_hash backup answer
    b=$(branch) || fail "You're not on a branch."
    timeout 60 git fetch -q origin || fail "Couldn't reach GitHub. Try again in a minute."
    local_hash=$(git rev-parse HEAD)
    remote_hash=$(git rev-parse "origin/$b" 2>/dev/null) || fail "There's no '$b' branch on GitHub yet. Run git_helper --commit."
    if [[ $local_hash == "$remote_hash" && -z $(git status --porcelain) ]]; then
        ok "Already the same as GitHub."; return
    fi
    warn "This makes your files match the version on GitHub."
    echo "Your current work is saved to a backup branch on GitHub first."
    read -r -p "Continue? [y/N]: " answer
    [[ $answer == [yY] ]] || { echo "Cancelled."; return; }
    if [[ -n $(git status --porcelain) ]]; then
        git add -A && git commit -q -m "Saved before sync $(date '+%Y-%m-%d %H:%M')"
    fi
    backup="backup/sync-$(date +%Y%m%d-%H%M%S)"
    timeout 60 git push -q origin "HEAD:refs/heads/$backup" ||
        fail "Couldn't save the backup branch, so nothing was changed."
    git reset -q --hard "origin/$b" || fail "Couldn't update your files."
    rm -f "$WS_ROOT/.git/git_helper_rollback"
    ok "Done. Your files match GitHub. Your previous work is on the branch '$backup'."
}

cmd_zip() {
    local stage stamp zip_name pushed=no
    stamp=$(date +%Y%m%d-%H%M)
    zip_name="${WS_NAME}_${stamp}.zip"

    if [[ -n $(git status --porcelain) ]]; then
        git add -A && git commit -q -m "Saved for zip $(date '+%Y-%m-%d %H:%M')"
    fi
    push_branch >/dev/null 2>&1 && pushed=yes
    timeout 60 git fetch -q origin 2>/dev/null

    stage=$(mktemp -d)
    trap 'rm -rf "$stage"' EXIT
    mkdir -p "$stage/project" "$stage/history"
    git archive HEAD | tar -x -C "$stage/project" || fail "Couldn't copy your files."
    git bundle create "$stage/history/repository.bundle" --all >/dev/null 2>&1 ||
        fail "Couldn't package the git history."
    if [[ -d $WS_AUTOSAVE_GIT ]] && git --git-dir="$WS_AUTOSAVE_GIT" rev-parse -q --verify autosave >/dev/null; then
        git --git-dir="$WS_AUTOSAVE_GIT" bundle create "$stage/history/autosave.bundle" autosave >/dev/null 2>&1
    fi
    if [[ $(ws_history) == repo && -s $WS_CMDLOG ]]; then
        ws_redact < "$WS_CMDLOG" > "$stage/history/commands.log"
    fi
    cat > "$stage/README.txt" <<EOF
$WS_NAME, packaged $(date '+%Y-%m-%d %H:%M')

project/                  Your files as last committed. Open them directly.
history/repository.bundle The full git history (all branches). To look at it:
                            git clone repository.bundle my-work
history/autosave.bundle   Automatic snapshots (if automatic backup was on):
                            git clone -b autosave autosave.bundle snapshots
history/commands.log      Terminal commands, if history was saved:
                            time, exit status, folder, command
EOF
    rm -f "$WS_ROOT/${WS_NAME}"_????????-????.zip
    ( cd "$stage" && python3 -m zipfile -c "$WS_ROOT/$zip_name" README.txt project history ) ||
        fail "Couldn't create the zip file."
    ok "Created $zip_name"
    echo "Find it in the file list on the left, right-click it and choose Download."
    [[ $pushed == yes ]] || warn "Note: your work wasn't uploaded to GitHub just now. Run git_helper --commit later."
}

case ${1:-} in
    --commit)          shift; cmd_commit "$@" ;;
    --status)          cmd_status ;;
    --autosave)        cmd_autosave "${2:-}" ;;
    --history)         cmd_history "${2:-}" ;;
    --purge-autosave)  cmd_purge ;;
    --mode)            cmd_mode "${2:-}" ;;
    --rollback)        cmd_rollback "${2:-}" ;;
    --sync)            cmd_sync ;;
    --zip)             cmd_zip ;;
    ""|-h|--help|help) show_help ;;
    commit|status|zip|sync|rollback)
        echo "Did you mean:  git_helper --$1"; exit 1 ;;
    *) echo "Unknown command: $1"; echo; show_help; exit 1 ;;
esac
