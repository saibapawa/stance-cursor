# Contributing

Thanks for helping. Bug reports, new cars and fixes are all welcome.

## Ideas and bugs

Open an issue with the **Bug report** or **Car idea** form. For a bug, say what you did, what
happened and your macOS version. If your pointer ever stays hidden, that's the most important
kind of bug: say so in the title.

## Making a car

Follow [docs/MAKING-A-CAR.md](docs/MAKING-A-CAR.md). Cars must be original: no real makers,
model names, badges or factory paint names. Check it with
`"build/Stance Cursor.app/Contents/MacOS/StanceCursor" --check-cars Cars` before you send it.

## Changing the code

1. Install Xcode (see the README), then fork and clone the repository.
2. Turn on the commit checks once: `git config core.hooksPath scripts/hooks`. They need
   `brew install gitleaks zstd`. Before each commit they look for secrets, and for personal
   details such as your home folder path or email, even inside binary and Blender files.
3. Make your change with tests. Run `swift test` and `./build.sh --no-install`; both must pass.
4. Use your GitHub private email for commits (GitHub → Settings → Emails → **Keep my email
   addresses private**), so your real address doesn't end up in public history.
5. Open a pull request saying what changed and why, with a screenshot or clip for anything
   you can see. The checks on GitHub must pass before it's merged.

## How changes get accepted

1. New issues get the `needs triage` label. The maintainer marks each one `accepted` (wanted;
   anyone can pick it up) or `won't do`, with a reason. Small, well explained ones also get
   `good first issue`.
2. For anything big, comment on an `accepted` issue before starting, so two people don't build
   the same thing.
3. A pull request needs passing checks and the maintainer's approval before it's merged. For
   first-time contributors, the checks start once the maintainer allows them to run.
4. `needs changes` means it's close: push more commits to the same pull request.

Keep the pointer safe: the normal arrow must come back whenever the car stops, for any
reason. Changes that could leave it hidden need a test showing they don't.

By contributing you agree your work is released under the [MIT license](LICENSE), and to
follow the [code of conduct](CODE_OF_CONDUCT.md).
