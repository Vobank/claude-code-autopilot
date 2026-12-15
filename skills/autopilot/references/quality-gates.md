# Quality gates

Quality gates are the commands that must pass before any commit. Detect them once during Discover,
write the exact commands into the log ("Quality gates" section), run the fast ones on every change
and the full set before every commit. If a gate the ecosystem expects is missing (no linter, no
formatter, no CI), adding it is a plan item — usually a high-value one.

## Policy

1. **Prefer the project's own entry points** — `make check`, `npm run lint`, `just test`, `tox`,
   scripts in `package.json`/`pyproject.toml`/`Makefile`/CI config. CI config is the best source of
   truth for what "green" means.
2. **No new warnings.** If the baseline has warnings, record the count and never let it grow;
   reduce it opportunistically.
3. **Never weaken a gate to pass it** — no deleting tests, `skip`, `xfail`, `// @ts-ignore`,
   `# noqa`, `eslint-disable`, lowered coverage thresholds — unless the test itself is wrong, and
   then say so in the commit message and the log: a `Declared test changes: <paths> — <why>` line or a
   decision D-n naming the files (the review packet's tamper note lists such changes as declared).
   **A criterion or test that is wrong is a legal outcome, not a gate to beat** (#53). When a bar criterion or a
   test contradicts the goal, the spec or itself, stop working on it and record the decision line
   `D-n: criterion <id> looks wrong: <evidence>; parked` (or `test <path> looks wrong: …`), mark the criterion
   `[parked: D-n]` in the Bar and list it under "Waiting for you". Gaming it, special-casing it or silently
   editing it is not legal. The evidence is a failing command with its output, or the contradiction quoted from
   the spec; without it the review treats the criterion as open. Do not park a criterion only because it is hard.
   `autopilot-verify-bar.sh` counts a `[parked: D-n]` criterion as parked, on its own line, not met and not failing.
4. **A new test for a bug fix must fail on the old code** (#44). Commit the test first (or name the commit that
   has the test without the fix as `--base`), then record
   `python -I "${CLAUDE_PLUGIN_ROOT}/scripts/autopilot-receipt.py" failfirst --project "<root>" --test "<command running only the new test>" [--base <rev>]`
   (add `--in '<worktree>'` under isolation). It runs the test on a temporary detached checkout of the base (expects a
   failure) and on the current tree (expects a pass), and records a `failfirst` receipt. "does not fail first" or
   "timeout" is a note, not a block: say in the log why the test is still worth keeping, or strengthen it.
5. **Fast feedback loop:** run only the affected tests while iterating (`pytest path -x`,
   `vitest related`, `go test ./pkg/...`), full suite before commit. Long runs go to the background.
5. **Trim output** — quiet flags and `| tail -n 40`; read only failures.
6. **Real run beats green tests.** After gates pass, exercise the actual program for the slice you
   built (CLI invocation, HTTP request, opening the UI and looking at it).

## Detection table

| Ecosystem (marker files) | Format | Lint / static | Types | Test | Build / package | Audit |
|---|---|---|---|---|---|---|
| Node / TypeScript (`package.json`) | `prettier --check .` or `biome format` | `eslint .` / `biome lint` | `tsc --noEmit` | `npm test` (vitest/jest), `playwright test` for UI | `npm run build` | `npm audit --omit=dev` |
| Python (`pyproject.toml`, `requirements*.txt`) | `ruff format --check` / `black --check` | `ruff check` | `mypy` / `pyright` | `pytest -q` | `python -m build` | `pip-audit` |
| Go (`go.mod`) | `gofmt -l .` | `go vet ./...`, `staticcheck ./...` | (compiler) | `go test ./... -race` | `go build ./...` | `govulncheck ./...` |
| Rust (`Cargo.toml`) | `cargo fmt --check` | `cargo clippy --all-targets --all-features -- -D warnings` | (compiler) | `cargo test` | `cargo build --release` | `cargo audit` |
| Java / Kotlin (`pom.xml`, `build.gradle*`) | spotless | checkstyle / detekt / ktlint | (compiler) | `mvn -q verify` / `gradle test` | `mvn package` / `gradle build` | OWASP dependency-check |
| .NET (`*.csproj`, `*.sln`) | `dotnet format --verify-no-changes` | analyzers (`TreatWarningsAsErrors`) | (compiler) | `dotnet test` | `dotnet build -c Release` | `dotnet list package --vulnerable` |
| C / C++ (`CMakeLists.txt`, `Makefile`, `meson.build`) | `clang-format --dry-run -Werror` | `clang-tidy`, `-Wall -Wextra` | (compiler) | `ctest` | `cmake --build` | — |
| Shell (`*.sh`) | `shfmt -d` | `shellcheck` | — | bats / project test script | — | — |
| Web UI (any) | — | — | — | open it: screenshot at desktop and phone width, keyboard-only pass | Lighthouse for perf/a11y when available | — |

If a tool is not installed, do not install global tools silently: prefer the project's dev
dependencies (`npx`, `uv run`, `poetry run`, `go run`), otherwise note it in the log and use what is
available. Adding the tool as a dev dependency with config is a legitimate plan item.

## Minimum gate set by project type

- **Library:** format, lint, types, unit tests, public API documented, example compiles/runs.
- **CLI:** the above + an end-to-end test that runs the binary with real arguments and checks
  exit codes and output for success and failure cases.
- **Web app / API:** the above + integration tests against a real (containerised or in-memory)
  datastore, a smoke test of the main user journey, and a visual check of every changed screen.
- **Anything distributed to others:** CI running the gates on every supported OS/runtime, and a
  release path that builds from a clean checkout.
