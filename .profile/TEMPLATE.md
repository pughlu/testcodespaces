# Workshop template: notes for template authors

A base repo for Python workshops in GitHub Codespaces. Copy it (GitHub's
**Use this template**), replace `README.md` and the starter files, and set the
mode. Students get a plain-looking workspace, a friendlier terminal, a
`git_helper` command for saving to GitHub, and optional automatic backups.

## Setting the mode

One line in `.profile/workshop.conf`, or run `git_helper --mode course` (or
`practice`) in a codespace on the template and it commits the change.

| | `practice` (default) | `course` |
|---|---|---|
| For | Students practising on their own, in their own repos | Taught work you'll review |
| Automatic backup to `autosave` | Off; student turns on with `git_helper --autosave on` | Always on |
| Terminal history | Local; student can save it in the repo with `git_helper --history repo` | Command log (time, exit status, folder, command) saved on `autosave` |
| Editor auto save | Browser default (on), student can turn off | Forced on (in `.vscode/settings.json`), so snapshots see the work |
| Public repo | Student is warned and must type yes; pushes pause if a private repo goes public | Never pushes to a public repo |
| `git_helper --purge-autosave` | Available | Not available |

Commands that look like they contain a password or key are removed before
the command log leaves the codespace, in both modes. Students in practice
mode can also start a command with a space to keep it out of the history.

## What students get

- **Terminal:** a prompt showing the folder and git branch, a red ✗ after a
  failed command, history kept across restarts and rebuilds (seeded from
  `.profile/history_seed`, so the up arrow is useful from the start), and plain
  hints for common mistakes (typing `hello.py` or Python code into bash, `py`,
  `cls`, `quit`).
- **`git_helper`:** `--commit [message]`, `--status`, `--zip`, `--sync`,
  `--rollback`, plus the practice-mode settings. `git_helper --help` lists them.
- **`check`:** if the repo has a `ref_output/` folder, `check` runs each
  `name.py` that has a `ref_output/name.txt` and shows which lines differ.
  10-second time limit, errors shown, no input.

## Course mode: setting up the organisation

The scripts can't stop a student publishing their own repo. The organisation
setup does:

1. **Own the student repos in your org, private, with students as Write
   collaborators.** Changing visibility needs Admin, so students can't make
   them public.
   ```bash
   gh repo create ORG/ws1-alice --private --template ORG/ws1-template
   gh api -X PUT repos/ORG/ws1-alice/collaborators/alice -f permission=push
   ```
2. **Org settings → Member privileges:** turn off "Allow members to change
   repository visibilities" and leave private forking off.
3. **Protect the `autosave` branch** so its history can't be rewritten or
   deleted (autosave itself never force-pushes):
   ```bash
   gh api -X POST repos/ORG/ws1-alice/rulesets --input - <<'EOF'
   {"name": "protect autosave", "target": "branch", "enforcement": "active",
    "conditions": {"ref_name": {"include": ["refs/heads/autosave"], "exclude": []}},
    "rules": [{"type": "deletion"}, {"type": "non_fast_forward"}]}
   EOF
   ```
   Or one org-wide ruleset for every repo. Rulesets on **private** repos need a
   paid plan (GitHub Team, which education orgs can get free through GitHub
   Education). Check before relying on it.
4. **Codespaces policies** (org settings → Codespaces): a short retention
   period (e.g. 7 days), 2-core machines only, and a spending limit. If the
   org pays for codespaces, it pays for every codespace's disk until it's
   deleted.

For review, GitHub's own record of pushes (the repo's **Activity** page) has
times students can't change, unlike commit dates. Snapshots are evidence of
how work developed, not proof: a student can stop the backup (that leaves a
gap) or retype code from elsewhere.

Tell students what course mode records. The welcome message in the terminal
says so, but say it in the module information too.

## How automatic backup works

- `start.sh` (each codespace start) launches `autosave-supervisor.sh`, which
  keeps `autosave.sh` running and restarts it after a crash, waiting longer
  after repeated failures. The terminal prompt also restarts the supervisor if
  it has gone (checked once a minute). Only one of each runs, using locks.
- `autosave.sh` has its own git directory in the persistent store (below),
  with the student's folder as its work tree. It never touches the student's
  own branch, index or files. Every `AUTOSAVE_INTERVAL` seconds it commits any
  changes to `autosave` and pushes. If GitHub can't be reached, snapshots are
  kept and pushed later, with growing waits; they survive a rebuild.
- If another codespace on the same repo has pushed snapshots, the two
  histories are joined with a merge commit rather than overwritten.
- Skipped: files over 5 MB, `.git`, zips, bundles, `__pycache__`, virtual
  environments, plus anything in the repo's `.gitignore`.
- Status: `git_helper --status`. Log: `<store>/autosave.log`.

Storage: snapshots of small text files cost very little (git stores each
version once, compressed): well under 1 MB per student per workshop.

## Where things are stored

`/workspaces/.workshop/<repo>/` (next to the repo, outside it, and kept when
the container is rebuilt). If that can't be written, `~/.workshop/<repo>/`
(lost on rebuild). It holds `bash_history`, `commands.log`, `autosave.git`,
`autosave.status` and `autosave.log`. Deleting the codespace deletes it; in
history `repo` mode the command log is restored from `autosave` in a new
codespace.

## Files

| File | Purpose |
|---|---|
| `.devcontainer/devcontainer.json` | Image (Python 3.12), editor settings, start-up commands |
| `.profile/workshop.conf` | Mode and settings |
| `.profile/setup.sh` | Once per create/rebuild: commands, terminal, history, packages |
| `.profile/start.sh` | Each start: launches automatic backup |
| `.profile/autosave-supervisor.sh`, `autosave.sh` | Automatic backup |
| `.profile/bashrc` | Terminal: prompt, history, command log, hints |
| `.profile/git_helper.sh` | The `git_helper` command |
| `.profile/check.sh` | The `check` command |
| `.profile/lib.sh` | Shared functions |
| `.profile/history_seed` | Commands available with the up arrow from the start |
| `.profile/requirements.txt` | Python packages to install |
| `.vscode/settings.json` | Hides the set-up files from the file list |

## Testing a change

In a codespace on a test copy: `git_helper --status` should show automatic
backup running, the `autosave` branch should appear on GitHub within about
10 seconds of editing a file (if on), and `pkill -f autosave.sh` should be
followed by a restart within a few seconds (see the log).
