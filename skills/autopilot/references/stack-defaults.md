# Stack defaults

What a strong team would set up in late 2026 when it starts a project or fills tooling gaps. Read
this during the walking skeleton (`engineering.md` section 3): greenfield, or an existing project
missing a formatter, linter, type checker, tests or CI. Gate *detection* lives in
`quality-gates.md`. This file says what to *create* when something is missing.

## 1. Principles

- **Boring and mainstream.** Use the ecosystem's current default tool that is widely adopted and
  actively maintained. Do not pick a new or niche tool because it is fashionable. A reviewer should
  recognise every config file.
- **Respect what exists.** In an existing project, keep its package manager, test runner, layout and
  style. Only fill gaps. Replacing a working tool needs an ADR with a reason a user would care about.
  Any deviation from this file also gets an ADR.
- **Reproducible.** Commit the lockfile. Pin the runtime version (`.python-version`, `engines`/
  `.nvmrc`, `rust-toolchain.toml`, Gradle toolchain, `global.json`). Install in CI with
  `--locked`/`--frozen-lockfile`/`ci`.
- **One command each** for setup, test, lint (format check + lint + types) and run, exposed through
  the ecosystem's own entry point (`package.json` scripts, `uv run`, `cargo`, `go`, Gradle tasks).
  Add a `Makefile`/`justfile` only to wrap a polyglot repo. Put the commands in the README and CI.
- **Strict from day one.** Turning strict settings on in an empty repo costs nothing. Turning them on
  later costs weeks.
- **Dev tools are project-local** (dev dependencies, `uv run`, `npx`/`pnpm exec`, `go tool`), never
  global installs.
- **Missing preferred tool.** If the preferred tool (uv, pnpm, …) is not installed, use what is
  available in the project's ecosystem (venv + pip, npm) and put "install <tool>" under "Waiting for
  you". Never install it globally on your own.

## 2. Per-ecosystem scaffold

### Python: uv + ruff + mypy/pyright + pytest
```
pyproject.toml  uv.lock  .python-version  .pre-commit-config.yaml
src/<pkg>/__init__.py  src/<pkg>/__main__.py  src/<pkg>/py.typed
tests/test_<area>.py
```
- Create with `uv init --package <name>` (src layout, `[build-system]` set). Add dev tools to
  `[dependency-groups] dev` with `uv add --dev ruff mypy pytest`.
- Put all tool config in `pyproject.toml`: `[tool.ruff]` (line-length, `target-version`;
  `lint.select` at least `E,F,W,I,B,UP,SIM,RUF`), `[tool.mypy] strict = true` with `files = ["src", "tests"]` (without it `uv run mypy` errors "Missing target module…") or
  `[tool.pyright] typeCheckingMode = "strict"`, `[tool.pytest.ini_options]` with `testpaths`,
  `addopts = "-ra --strict-markers"`.
- Gates: `uv sync --locked` · `uv run ruff format --check .` · `uv run ruff check .` ·
  `uv run mypy` · `uv run pytest -q` · `uv build` · `uvx pip-audit`.
- Use Hypothesis for parsers, serialisers and anything with a large input space. Use pre-commit
  hooks for ruff (`astral-sh/ruff-pre-commit`) and for whitespace/EOF fixes.
- Pro touches: typed config (`pydantic-settings` or a frozen dataclass built from env at startup);
  stdlib `logging` set up once in the entry point (or `structlog` for JSON); a domain exception
  hierarchy with one base class; `--version` from `importlib.metadata.version()`; CLI with `argparse`
  or Typer/Click, exposed via `[project.scripts]`.

### TypeScript / Node: pnpm or npm + strict tsc + ESLint or Biome + Vitest
```
package.json  pnpm-lock.yaml|package-lock.json  tsconfig.json  eslint.config.js|biome.json
src/index.ts  src/**/*.test.ts  .nvmrc
```
- `package.json`: `"type": "module"`, a `packageManager` field (pnpm) or `engines.node`, scripts
  `build`, `dev`, `lint`, `typecheck`, `test`, `check` (runs all gates).
- `tsconfig.json`: `strict`, `noUncheckedIndexedAccess`, `noImplicitOverride`,
  `verbatimModuleSyntax`, `isolatedModules`. Use `module`/`moduleResolution: "nodenext"` for Node
  code and `"bundler"` for Vite apps. Add `exactOptionalPropertyTypes` when the codebase can bear it.
- Linting: ESLint flat config (`eslint.config.js`) + `typescript-eslint` type-checked presets +
  Prettier, or Biome alone (format + lint, one dependency). Choose one, never both.
- Run with `tsx` in dev. Build apps with plain `tsc` or Vite. For libraries use `tsdown`, the
  successor to `tsup`, which is no longer actively maintained (keep an existing tsup setup). Test
  with Vitest and web end-to-end with Playwright.
- Gates: `pnpm install --frozen-lockfile` (or `npm ci`) · `pnpm lint` · `pnpm typecheck`
  (`tsc --noEmit`) · `pnpm test` · `pnpm build` · `pnpm audit --prod`.
- Pro touches: env parsed and validated once with a schema (zod/valibot) into a typed config object;
  `pino` for structured logs; `Error` subclasses with `cause`; for libraries, an `exports` map with
  `types`, checked with `publint` and `@arethetypeswrong/cli`.

### Web frontend: Vite + the framework the project needs
- Scaffold: `pnpm create vite` with React, Vue or Svelte + TypeScript. Use a meta-framework
  (Next.js, Nuxt, SvelteKit) only when SSR or routing needs justify it. Record the choice in an ADR.
- Accessibility linting: `eslint-plugin-jsx-a11y` (React) or `eslint-plugin-vuejs-accessibility`.
  Svelte's compiler a11y warnings are treated as errors. Playwright tests include an
  `@axe-core/playwright` scan of each main page.
- Component tests use Vitest + Testing Library (or Vitest browser mode). The end-to-end smoke test
  covers the main user journey.
- Pro touches: typed API client generated from OpenAPI or shared types; error boundary and
  empty/loading/error states; a CSP-friendly build (no inline scripts); budgets checked with
  Lighthouse.

### Go: modules + golangci-lint v2 + table tests
```
go.mod  go.sum  .golangci.yml  cmd/<name>/main.go  internal/<pkg>/…  internal/<pkg>/*_test.go
```
- `go mod init <module path>`. Keep private code in `internal/` and binaries in `cmd/`. Pin dev
  tools with `tool` directives in `go.mod` (Go 1.24+). Install golangci-lint as a pinned binary in
  CI, as its docs recommend.
- `.golangci.yml` with `version: "2"`: enable `errcheck, govet, staticcheck, unused, ineffassign,
  gosec, errorlint, revive`, and formatters `gofumpt` or `gofmt` plus `goimports`.
- Gates: `golangci-lint fmt --diff` · `golangci-lint run` · `go test -race ./...` ·
  `go build ./...` · `govulncheck ./...`.
- Pro touches: table-driven tests with `t.Run` and `t.Parallel()`; `log/slog` with a JSON handler;
  wrapped errors (`fmt.Errorf("…: %w", err)`, sentinel errors checked with `errors.Is`/`As`);
  `context.Context` as the first parameter of anything that does I/O; version injected through
  `-ldflags "-X main.version=…"` or read from `debug.ReadBuildInfo()`.

### Rust: cargo + clippy + rustfmt
```
Cargo.toml  Cargo.lock  rust-toolchain.toml  rustfmt.toml?  src/main.rs|lib.rs  tests/*.rs
```
- `cargo new` (edition 2024). Set `rust-version` (MSRV) in `Cargo.toml` and commit `Cargo.lock` for
  binaries and libraries alike. Add a `[lints]` table with `rust.unsafe_code = "forbid"` (where
  feasible) and clippy groups.
- Gates: `cargo fmt --check` · `cargo clippy --all-targets --all-features -- -D warnings` ·
  `cargo test` (or `cargo nextest run` + `cargo test --doc`, since nextest skips doctests) ·
  `cargo build --release` · `cargo deny check` or `cargo audit`.
- Errors: `thiserror` for library error enums that callers match on. `anyhow` (with `.context()`)
  only in binaries and application glue. Never `unwrap()` on input-derived values outside tests.
- Pro touches: `clap` derive with `#[command(version)]`; `tracing` + `tracing-subscriber`; typed
  config via `serde`; property tests with `proptest` for parsers.

### Others (one line each)
| Ecosystem | Default scaffold and gates | Pro touches |
|---|---|---|
| Java / Kotlin | Gradle Kotlin DSL with wrapper committed, toolchains, version catalog `gradle/libs.versions.toml`; `./gradlew build` (runs `check` + tests), JUnit Jupiter, Spotless; detekt/ktlint for Kotlin, Error Prone for Java | SLF4J + Logback structured output; immutable records/data classes for config |
| .NET | `dotnet new` templates; `Directory.Build.props` with `<Nullable>enable</Nullable>`, `<TreatWarningsAsErrors>true</TreatWarningsAsErrors>`, `<AnalysisLevel>latest-recommended</AnalysisLevel>`; central package management (`Directory.Packages.props`); `global.json`; gates `dotnet format --verify-no-changes`, `dotnet build -c Release`, `dotnet test` | `IOptions<T>` with validation on start; `ILogger` with message templates; `--version` via `System.CommandLine` |
| C / C++ | CMake ≥ 3.25 with `CMakePresets.json` (`dev`, `release`, `asan`); deps via vcpkg manifest mode or Conan; `cmake --preset dev && cmake --build --preset dev && ctest --preset dev`; `-Wall -Wextra -Wpedantic` locally, plus `-Werror` in CI; ASan + UBSan in the debug preset; clang-format + clang-tidy configs | Targets set standards via `target_compile_features`; `compile_commands.json` exported; no global `include_directories` |

## 3. Cross-cutting scaffold for anything distributed to others

| File | Content |
|---|---|
| `README.md` | One-sentence what + why. Install (one command). Quick start (copy-paste, shows output). Configuration (table: option, env var, default). Troubleshooting (top 3 errors and fixes). Development (setup/test/lint commands). License line. |
| `LICENSE` | MIT by default. Apache-2.0 when patent grants matter (company-backed, larger libraries). Match the ecosystem norm (Rust: MIT OR Apache-2.0 dual). Follow the user's or existing project's choice, and never relicense. Add the SPDX id to the manifest. |
| `.gitignore` | Ecosystem build output, dependency dirs, `.env*` (keep `.env.example`), editor/OS files, coverage output. |
| `.editorconfig` | `root = true`, UTF-8, LF, final newline, trim trailing whitespace, indent per language. Add `.gitattributes` with `* text=auto eol=lf` for cross-OS repos. |
| `.github/workflows/ci.yml` | Gates on push to main and on PRs. Matrix of supported OS × runtime versions, dependency cache, `permissions: contents: read`, `concurrency` cancelling superseded runs, `timeout-minutes`. |
| `.github/dependabot.yml` or `renovate.json` | Weekly updates for the package ecosystem and for `github-actions`, with minor/patch grouped. Pick one tool. |
| `CHANGELOG.md` | Keep a Changelog format, with an `Unreleased` section updated in the same commit as the change. |
| Versioning | SemVer. Start at `0.1.0` and go `1.0.0` when the public surface is stable. Tag `vX.Y.Z`. The version lives in one place (the manifest). |
| Release | Workflow triggered on `v*` tags: build from a clean checkout, run gates, publish artifacts with checksums. Use trusted publishing (OIDC) to PyPI/npm/crates.io and no long-lived tokens. Tools: release-please or Changesets (JS), GoReleaser (Go), `dist` formerly cargo-dist (Rust). |

Compact CI example (Node shown; swap the setup step and commands per ecosystem):
```yaml
name: ci
on:
  push:
    branches: [main]
  pull_request:
permissions:
  contents: read
concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true
jobs:
  check:
    strategy:
      fail-fast: false
      matrix:
        os: [ubuntu-latest, macos-latest, windows-latest]
        node: [22, 24]
    runs-on: ${{ matrix.os }}
    timeout-minutes: 15
    steps:
      - uses: actions/checkout@v6
      - uses: actions/setup-node@v6
        with:
          node-version: ${{ matrix.node }}
          cache: npm
      - run: npm ci
      - run: npm run lint
      - run: npm run typecheck
      - run: npm test
```
Matrix only what you promise to support: the OSes in the README and every runtime version that is
still in support. Use the action's latest major tag (check its releases page; do not guess). For
security-sensitive projects, pin actions by full commit SHA with the tag in a comment, let
Dependabot bump them, and lint workflows with `zizmor`.

## 4. Shape-specific defaults

**CLI**
- Exit codes: `0` success, `1` failure, `2` usage error, `130` on Ctrl-C. Document any others.
- `--help` with a usage line and 2–3 real examples. `--version` prints the version and exits 0.
- Results go to stdout and diagnostics, progress and logs go to stderr, so piping stays clean.
  Offer `--json` when output is likely to be scripted.
- Colour only on a TTY. Honour `NO_COLOR` (and `--no-color`). No spinners when not interactive.
- Config precedence: flags > env vars (`<APP>_*`) > config file (XDG/platform config dir) >
  defaults. Errors name the offending key and its source.
- End-to-end tests run the real binary and assert exit code, stdout and stderr.

**HTTP service**
- Liveness and readiness endpoints (`/healthz`, `/readyz`). Readiness checks dependencies.
- Graceful shutdown on SIGTERM: stop accepting new connections, drain in-flight requests within a
  deadline, close pools.
- Config only from env (12-factor), validated at startup, failing fast with a clear message. Ship a
  `.env.example` and no secrets in the repo.
- Structured JSON logs with a request ID (accept `X-Request-ID` or generate one), propagated to
  downstream calls and returned in error responses. Errors return a consistent body (RFC 9457
  problem details) without stack traces.
- Versioned schema migrations run by a migration tool, never by hand. Integration tests run against
  a real database in a container.
- Timeouts on every outbound call and server read/write. Request body size limits.
- A multi-stage `Dockerfile` with a non-root user and a pinned base image. An OpenAPI spec when
  others consume the API.

**Library**
- Minimal public surface. Export only what callers need and keep the rest internal/private.
  Everything public is documented.
- SemVer is a promise: breaking changes need a major bump and a CHANGELOG entry with a migration note.
- Doc examples are executed (doctests, `go test` `Example` functions, tested README snippets), so
  they cannot rot.
- No logging to stdout, no global state, no process exit. Return typed errors. Keep few runtime
  dependencies, and avoid narrow version ranges that break consumers.

## 5. Don't

- Hand-roll build or test scripts where the ecosystem has a standard (`setup.py` hacks, bash test
  runners, custom bundling).
- Install tools globally or tell users to `sudo pip install`. Ship a lockfile-backed one-command
  setup instead.
- Mix package managers (npm + pnpm lockfiles, pip + uv + poetry) or keep two formatters or two
  linters for the same files.
- Commit generated files (build output, coverage, `node_modules`, `.venv`, `target/`), local paths
  or secrets. The exceptions are lockfiles and code generated on purpose, which is marked as
  generated.
- Use floating action refs (`@main`, `@master`) in CI. Use at least major tags, and full SHAs in
  security-sensitive projects. Give the workflow `permissions:` broader than `contents: read`
  only on the job that needs it.
- Add a framework, monorepo tool, container setup or Kubernetes manifests the project does not need.
- Leave the scaffold at template defaults (placeholder README, `hello world` test, unused config
  keys). Every generated file must be real or removed.
