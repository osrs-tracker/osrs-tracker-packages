#!/usr/bin/env bash
# Runs every verify check: the root Prettier, knip, jscpd and ShellCheck checks, and lint, build, type check and tests
# for every package in the workspace, all at once (none stops at another's failure). Only a package that builds against
# the local models (hiscores) waits, for models' build. Then prints each failed check's log and a summary line per
# check. Exits 1 when any check failed. Run from the checkout's root; it takes no options.
set -u
# Plain output: the logs are read by Claude, not a terminal
export NO_COLOR=1 FORCE_COLOR=0

# A worktree has no node_modules of its own; one workspace, so one install covers every package. npm writes
# .package-lock.json at the end of an install, so this also installs after an interrupted one, or when the folder holds
# only a tool's cache
if [ ! -f node_modules/.package-lock.json ]; then
  echo 'npm ci at the root'
  npm ci --no-audit --no-fund >/dev/null || { echo 'npm ci failed at the root'; exit 1; }
fi

# Each check: a name, the folder it runs in, its command and whether it waits for models' build
names=() dirs=() commands=() waits=()
add() { names+=("$1") dirs+=("$2") commands+=("$3") waits+=("${4:-}"); }

add prettier . 'npm run prettier:ci'
# Unused files, dependencies and internal exports (knip.jsonc); the packages' public exports count as used
add knip . 'npm run knip'
# Copy-pasted code in packages/ (.jscpd.json), the specs left out: fails over 1% duplicated lines
add jscpd . 'npm run jscpd'
# A system binary, not an npm package: where it isn't installed, only CI runs it
if command -v shellcheck >/dev/null; then
  add shellcheck . 'shellcheck scripts/*.sh .github/scripts/*.sh .claude/hooks/*.sh .claude/skills/*/*.sh'
else
  echo 'skipped shellcheck: not installed, so only CI runs it'
fi

# The workspace order in the root package.json: models, hiscores, logger, express-metrics. Every check runs from the
# root: Vitest's projects are in the root vitest.config.mts
for dir in $(jq -r '.workspaces[]' package.json); do
  name=${dir##*/}
  add "$name lint" . "npm run lint -w $dir"
  # Vitest doesn't type-check; `typecheck` (tsconfig.spec.json) type-checks the specs where a package has one. Never
  # `vitest` without `run`: it's watch mode.
  test="npx vitest run --project $name"
  jq -e '.scripts.typecheck' "$dir/package.json" >/dev/null && test="npm run typecheck -w $dir && $test"
  if [ "$name" = models ]; then
    # Split, so hiscores waits only for the build, not for models' in-memory MongoDB tests
    models_build=${#names[@]}
    add 'models build' . "npm run build -w $dir"
    add 'models test' . "$test"
  elif jq -e '.devDependencies["@osrs-tracker/models"]' "$dir/package.json" >/dev/null; then
    # Builds and type-checks against the local models, whose exports point at its dist/
    add "$name build+test" . "npm run build -w $dir && $test" wait
  else
    # The tests use what the build checks first
    add "$name build+test" . "npm run build -w $dir && $test"
  fi
done

out=$(mktemp -d)
pids=()
run() {
  (
    start=$SECONDS
    cd "${dirs[$1]}" && bash -c "${commands[$1]}" >"$out/$1.log" 2>&1
    echo "$? $((SECONDS - start))" >"$out/$1.status"
  ) &
  pids[$1]=$!
}

for i in "${!names[@]}"; do
  [ -z "${waits[$i]}" ] && run "$i"
done
wait "${pids[$models_build]}"
for i in "${!names[@]}"; do
  [ -n "${waits[$i]}" ] && run "$i"
done
wait

summary=()
failed=0
for i in "${!names[@]}"; do
  read -r code secs <"$out/$i.status"
  line="${names[$i]} (${secs}s): ${dirs[$i]}: ${commands[$i]}"
  if [ "$code" -eq 0 ]; then
    summary+=("passed  $line")
  else
    failed=1
    summary+=("FAILED  $line")
    echo "=== ${names[$i]} failed: ${dirs[$i]}: ${commands[$i]}"
    if [ "$(wc -l <"$out/$i.log")" -gt 60 ]; then
      echo "(last 60 lines; full log: $out/$i.log)"
      tail -n 60 "$out/$i.log"
    else
      cat "$out/$i.log"
    fi
    echo
  fi
done

echo '=== Summary'
printf '%s\n' "${summary[@]}"
# Keep the logs a failure points to
[ "$failed" -eq 0 ] && rm -rf "$out"
exit "$failed"
