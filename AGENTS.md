# Niimbot BT Driver

## Git

Explicitly enable the `aiw-git` skill for all Git, versioning, and release work in this project. Read its `SKILL.md` before relevant work. The app and build must work independently of aiw.

- Branch from `dev` into `feat/<name>` for ordinary work. Merge validated work into `dev`. Reserve `main` for explicitly requested releases.
- Write commit, merge, and release text in Russian using completed-action wording. Prefix corrective subjects with `fix:` and `new:` or `fix:` for detailed change-list items.
- Use `X.Y.Z` versions and keep the bundle version and distributable artifacts consistent. Derive release notes from the final diff and have the user review them before publication.
- Review outgoing files and history for private material. Keep builds, machine-specific files, printer identifiers, and diagnostics out of commits.
- Project rules apply to authorized actions. Commit, push, and release authorization comes from the current task.

## Verification

Build with `./build.sh`. Check system jobs in emulation and verify the service stops when the app quits. Report Bluetooth hardware checks separately from emulation.
