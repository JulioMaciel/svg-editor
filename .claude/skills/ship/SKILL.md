---
name: ship
description: Run this project's whole pipeline for a finished change in ONE call - parse check, tests, EXE build, optional commit of exactly the files you name. Use after a batch of related edits is done (not after each micro-edit), or with a filter while iterating.
---

Run `tools\ship.ps1` (PowerShell) instead of calling the parse check, `tests\run_tests.ps1`, `build_exe.ps1` and `git` separately.

- Iterating: `.\tools\ship.ps1 -Filter <suite substring>` - parse check + matching suites, no build, no commit.
- Finished code change: `.\tools\ship.ps1` - parse + whole suite + build (reports path + size).
- Finished `*.md` / `tests/`-only change: `.\tools\ship.ps1 -SkipBuild`.
- Commit on green (project rule: auto-commit to `main`, never push): add
  `-Message "<type(scope): subject>" -Add <path1>,<path2> -Trailer "<the Co-Authored-By line from the attribution reminder>"`.
  Only the `-Add` paths are committed; never pass `projects/library.svgartdb` or `.vscode/*` unless the user asked.
- Exit 1 means a step failed and its output is already printed: fix it, say so; never commit red.
- Never launch `build\svg-editor.exe`. Adding tests with every change is still on you (see CLAUDE.md "Pipeline").
