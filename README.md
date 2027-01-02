# 🗻 fujictl

Manage Fujifilm film simulation recipes as YAML over USB. Export your custom
banks, edit recipes locally and preview changes before applying them.

Experimental. Tested on the **X100V with firmware 3.01**. Building requires
macOS 14 or later and Swift 6 or later.

## Connect

Set **Connection Setting → Connection Mode → USB RAW CONV./BACKUP RESTORE**.
Connect one camera with a USB data cable and turn it on.

```sh
swift run fujictl get cameras
swift run fujictl get recipes
swift run fujictl describe recipe C1
```

Reading multiple banks temporarily changes the USB bank selector. Keep the
camera connected while fujictl restores it. If interrupted, check the
selector with `swift run fujictl describe camera`.

## Edit recipes

Export to a new file. The subshell prevents overwriting an existing file.

```sh
(set -C; swift run fujictl export -o yaml > recipes.yaml)
```

Each `Recipe` defines settings. The `Camera` document assigns recipes to C1–C7
by name. Edit the file and omit any slots or settings you want left alone.
The root `recipes.yaml` is ignored by Git.

```sh
swift run fujictl validate -f recipes.yaml
swift run fujictl diff -f recipes.yaml
swift run fujictl apply --dry-run --slot C1 -f recipes.yaml
```

Validation runs offline. Add `--against saved.yaml` to diff or dry run to
compare with a previous export offline. Diff exits with 0 for a match,
2 for changes and 1 for an error.

## Apply changes

Close other camera apps and keep the camera connected until completion.

```sh
swift run fujictl apply --slot C1 -f recipes.yaml
```

Review the plan and type the requested confirmation or press Return to
cancel. Omitting `--slot` targets all assigned banks.

Before writing, fujictl backs up all seven banks under
`~/Library/Application Support/fujictl/backups/` and checks for changes
since the preview. It reads back each write and verifies all seven banks.

**Writes are not atomic.** On failure, earlier changes may persist. There
is no automatic rollback. Compare the camera with the backup's
`recipes.yaml` before retrying. The backup covers tracked recipe settings
only.

## Development

Run `swift test` without a camera, or use `mise run check` for formatting
checks and tests. `mise run install` installs the CLI in `~/.local/bin`.
