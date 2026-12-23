# Changelog

Changes to CI, tooling and the repo itself. Package changes are logged in each package's own
`packages/<name>/CHANGELOG.md`. Housekeeping (tooling, CI) is logged on purpose, because sessions read this as the
repo's history; doc-only changes are not.

## 2026-12-23

### CI and checks

- CI no longer keeps running for a pull request's older push: a newer push cancels the older run. Every job also has a
  time limit (5 to 20 minutes), where a hung one could run for GitHub's default of 6 hours. Pushes to `main` still all
  finish.
- CI and `verify.sh` run ShellCheck on the shell scripts (Claude Code's hooks and skill scripts, the build and
  load-check scripts), as osrs-tracker-web does.
- `verify.sh` also runs `npm ci` when an earlier install didn't finish or `node_modules` holds only a tool's cache, and
  shows npm's errors when the install fails.

### Claude Code hooks

- Claude Code's pre-push hook no longer blocks a push to another repo made from a session in this one
  (`git -C <path> push`). It ran this repo's npm scripts there, which don't exist, and reported that as a lint failure.
  It now hands over to the other repo's own hook, as osrs-tracker-web's does, and leaves a repo without one alone. It
  also checks a push followed directly by `;`, `&`, `|` or `)`, such as `git push; …`, which it skipped.

### Behind the scenes

- `scripts/build-package.sh` keeps the doc comments in every package's types and takes no arguments anymore; models no
  longer builds source maps.
- Lockfile updates for advisories in dev-only dependencies (`vite`, `body-parser`, `follow-redirects`, `semver`), and
  `mongodb-memory-server` 12, the first version that asks for a fixed `mongodb` driver. No published package depends on
  any of them.

## 2026-11-04

- Logger's `tsconfig.json` no longer sets `skipLibCheck`: `thread-stream` 4.2.1 (pino's dependency, lockfile bump) no
  longer declares `TransferListItem`, which `@types/node` 26 removed (issue osrs-tracker/osrs-tracker-packages#24).

## 2026-10-29

- CI runs on Node 26 LTS (`main.yml`, `publish.yml`; Node 26 bundles npm 11.20.0, which has `npm stage`), and the shared
  `@types/node` devDependency moves to `^26.6.6` (issue osrs-tracker/osrs-tracker-packages#22). `@types/node` 26 removes
  `TransferListItem`, which pino's `thread-stream` 4.2.0 still declares, so logger's `tsconfig.json` sets `skipLibCheck`
  (as the specs' configs already do).

## 2026-10-26

- CI checks for copied and circular code: jscpd (copy-pasted code in `packages/`, failing over 1% duplicated lines,
  `.jscpd.json`) runs after knip in CI and in the verify skill, and oxlint's `import/no-cycle` fails a package's lint on
  a circular import.

## 2026-10-25

- The root `NOTICE` links the OSRS Tracker website at its new address, https://osrs-tracker.net (issue
  osrs-tracker/osrs-tracker-packages#19).

## 2026-10-18

- Publishing: a `Publish` workflow, run by hand from `main`, stages a package's version on npm with trusted publishing
  (OIDC, no stored npm token), so releases carry provenance and need no OTP in a shell. Each package's trusted publisher
  allows staging only, so nothing is released until a maintainer approves it on npm with 2FA. Build tool (`tsc`) and
  Dependabot (actions only, no npm updates) stay as they are (issue osrs-tracker/osrs-tracker-packages#6).
- CI: one workflow checks every package on each push (lint, Vitest, spec type-check, build, and a load check of the
  packed tarball with `require` and `import`), plus Prettier, a local link check and zizmor, with Dependabot keeping the
  action refs current, so the packages keep the checks they had in osrs-tracker-aws (issue
  osrs-tracker/osrs-tracker-packages#2).
- Claude Code hooks: Prettier runs on every file Claude edits, and a pre-push hook blocks a `git push` (also
  `git -C <path> push`) when the root Prettier check or any package's lint fails in the checkout being pushed, so
  formatting and lint errors are caught before CI. The conventions reviewer is limited to git, gh and grep reads. The
  oxlint config's note now points at this repo's ESLint-return issue, osrs-tracker/osrs-tracker-packages#9 (issue
  osrs-tracker/osrs-tracker-packages#3).
- Simpler package setup, with the published output unchanged: one `tsconfig.base.json` that each package's
  `tsconfig.json` extends, one `scripts/build-package.sh` for every `build`, one root `vitest.config.mts` with a project
  per package (models keeps its MongoDB `globalSetup`), and root `lint`, `build`, `typecheck` and `test` scripts that CI
  and the verify skill run. `models` and `hiscores` export by name from `src/index.ts`, so a helper another module
  imports no longer becomes public by accident; the public API is the same. knip (`npm run knip`, in CI and the verify
  skill) reports unused files, dependencies and internal exports; it found none (issue
  osrs-tracker/osrs-tracker-packages#4).
