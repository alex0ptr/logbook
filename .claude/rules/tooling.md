# Tooling

All development tools (Flutter, Dart, [Task](https://taskfile.dev), and anything added later) are managed with [mise](https://mise.jdx.dev) and pinned in `mise.toml` at the repository root. Install them with `mise install`. Add new tools to `mise.toml` instead of installing them with Homebrew or other package managers.

Run every development command as a task from `Taskfile.yml`, through mise: `mise exec -- task <name>` (or `task <name>` with mise's shell activation). `mise exec -- task --list` shows them all; the main ones are `test`, `check` (format, analyze, test), `build` (`MODE=debug` for a debug build), `install` (builds the release app and copies it to `/Applications`) and `run`. Don't call `flutter` or `dart` directly for something a task covers; when a new recurring command is needed, add a task for it first.
