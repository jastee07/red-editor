# Working on Red

Read the issue and its latest status before editing. Check for already shipped work in tests and on main. Keep changes scoped and record the exact checks run and any unverified platforms in the handoff.

## Find the code

- Work in Blood 0.0.22 as pinned by workspace.blood. Run `blood pkg fetch` on a new checkout. Keep package.lock intact unless intentionally changing dependencies.
- The native window lives in app/. Keep core/ headless. For MCP changes update the guide, schema and dispatch in core/tools.blood together, plus the progress label in core/agent.blood. Check the protocol through a fresh CLI process.
- Route timeline writes through core/store.blood. Check expected revisions inside the project lock. Use the Editor author for agent changes and preserve protected ranges. Never modify source media. On stale writes refresh and replan.
- Treat project files as untrusted. Exercise old, damaged and newer projects when changing persistence. Keep credentials out of project files, prompts, logs and fixtures.

## Verify

Run `tools/verify.sh` with Blood, Clang and FFmpeg (including ffprobe) on PATH. It checks the workspace, tests core and runs the concurrent writer and cut workflows in temporary projects. Pass other smoke tests as additional arguments, e.g. `tools/verify.sh tools/test_recovery.py`. See README.md for the full list and native builds. For window changes also exercise the affected interaction on a supported desktop.
