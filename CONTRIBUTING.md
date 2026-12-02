# Contributing

Thanks for helping! For anything bigger than a small fix, open an issue first.

1. Fork the repository and make a branch.
2. Make the change. `CLAUDE.md` explains the code, and the reasons behind it, for people as well as for AI tools.
3. Run `swift test`. The tests never touch your real Dock.
4. Try it safely: follow `.claude/skills/run-dockswitch/SKILL.md`, which uses a scratch copy instead of your real Dock.
5. Open a pull request and say what you tried.

Please don't include your own Dock, `docks.json`, wallpaper, or certificates. Contributions are licensed under the [MIT license](LICENSE).

## Reviewing a pull request

Read the diff before you build or run it: `build.sh`, `Package.swift` and the tests run code on your Mac. Look extra carefully at `.github/`, `.claude/` and `CLAUDE.md`; AI tools follow those last two as instructions, so read them before you open the branch in one.

CI runs on GitHub's machines, with read-only access and no secrets. Keep it that way: don't use `pull_request_target`, and pin actions to a commit.
