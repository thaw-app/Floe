#!/usr/bin/env bash
# Runs the Swift and runtime test suites with coverage and writes the reports
# SonarQube reads:
#   coverage/swift.xml          generic coverage for Sources/
#   coverage/runtime/lcov.info  lcov for runtime/
#
# Usage:
#   ./scripts/coverage.sh            # both suites
#   ./scripts/coverage.sh --summary  # also print line coverage per measured file
set -euo pipefail
cd "$(cd "$(dirname "$0")" && pwd)/.."

SUMMARY=0
[[ "${1:-}" == "--summary" ]] && SUMMARY=1

say() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }

rm -rf coverage
mkdir -p coverage

# The FloeRust package does not resolve without its framework, which is built from Rust and not committed.
if [[ ! -d Vendor/FloeRust/Frameworks/CFloeRust.xcframework ]]; then
    say "Building the FloeRust xcframework…"
    ./scripts/build-rust.sh
fi

# The processes started below one, at any depth.
below() {
    local parent="$1" child
    for child in $(pgrep -P "$parent" || true); do
        echo "$child"
        below "$child"
    done
}

# On CI a test run that goes silent is sampled and ended: the log then says where it stood, and the job does not
# sit until its time limit. SILENCE is how many seconds without a line count as stopped.
watched_tests() {
    local kept quiet="${SILENCE:-180}" status=0
    kept=$(mktemp -d)
    local log="$kept/tests.log"
    "$@" > >(tee "$log") 2>&1 &
    local tests=$! helper sampled
    while kill -0 "$tests" 2>/dev/null; do
        sleep 5
        # Swift Testing and XCTest each say when the tests start. Before that the build can print nothing for long.
        grep -qE "Test run started|Test Suite '.*' started" "$log" || continue
        (($(date +%s) - $(stat -f %m "$log") > quiet)) || continue
        say "The tests printed nothing for $quiet seconds. Where they stand:"
        # Only this run's own test processes: another run on the same machine is left alone.
        for helper in $(below "$tests"); do
            [[ "$(ps -o command= -p "$helper" 2>/dev/null)" == *.xctest* ]] || continue
            sample "$helper" 3 -file "$kept/sample-$helper.txt" >/dev/null 2>&1 ||
                sudo -n sample "$helper" 3 -file "$kept/sample-$helper.txt" >/dev/null 2>&1 || true
            kill -9 "$helper" 2>/dev/null || true
        done
        kill "$tests" 2>/dev/null || true
        # Printed last and allowed to fail: a sample that is missing or cut short must not leave the tests running.
        for sampled in "$kept"/sample-*.txt; do
            sed -n '/^Call graph:/,/^Total number in stack/p' "$sampled" 2>/dev/null | head -600 || true
        done
        rm -rf "$kept"
        return 1
    done
    wait "$tests" || status=$?
    rm -rf "$kept"
    return "$status"
}

say "Swift tests…"
if [[ -n "${CI:-}" ]]; then
    watched_tests swift test --enable-code-coverage
else
    swift test --enable-code-coverage
fi
BIN=$(swift build --show-bin-path)
# Every test bundle, each holding the code it tests: one bundle alone leaves the other modules out of the report.
objects=()
while IFS= read -r bundle; do
    objects+=(-object "$bundle/Contents/MacOS/$(basename "$bundle" .xctest)")
done < <(find "$BIN" -maxdepth 1 -name '*.xctest' | sort)
xcrun llvm-cov export -format=lcov \
    "${objects[@]}" \
    -instr-profile "$BIN/codecov/default.profdata" \
    -ignore-filename-regex='(\.build|Tests|Vendor)/' >coverage/swift.lcov
python3 scripts/lcov-to-sonar.py

say "Runtime tests…"
# No package in runtime/ needs an install script, so none are allowed to run.
(cd runtime && bun install --ignore-scripts --frozen-lockfile >/dev/null)
bun --config=runtime/bunfig.toml test ./runtime \
    --coverage --coverage-reporter=lcov --coverage-dir=coverage/runtime

if [[ "$SUMMARY" -eq 1 ]]; then
    say "Line coverage of the measured files"
    python3 - <<'PY'
import re

excluded = []
with open("sonar-project.properties", encoding="utf-8") as properties:
    text = properties.read().replace("\\\n", "")
match = re.search(r"^sonar\.coverage\.exclusions=(.*)$", text, re.M)
if match:
    for pattern in match.group(1).split(","):
        pattern = re.escape(pattern.strip()).replace(r"\*\*/", "(.*/)?").replace(r"\*\*", ".*").replace(r"\*", "[^/]*")
        excluded.append(re.compile("^" + pattern + "$"))

total = hit = 0
for report in ("coverage/swift.lcov", "coverage/runtime/lcov.info"):
    path, lines = None, {}
    def flush():
        global total, hit
        if path and not any(rule.match(path) for rule in excluded):
            covered = sum(lines.values())
            total += len(lines); hit += covered
            print(f"  {path:44} {covered:4}/{len(lines):<4} {100 * covered / max(len(lines), 1):5.1f}%")
    import os
    root = os.getcwd() + os.sep
    with open(report, encoding="utf-8") as handle:
        for raw in handle:
            line = raw.strip()
            if line.startswith("SF:"):
                flush()
                path, lines = line[3:].replace(root, ""), {}
            elif line.startswith("DA:"):
                number, hits = line[3:].split(",")[:2]
                lines[number] = lines.get(number, False) or int(hits) > 0
    flush()
print(f"  {'TOTAL':44} {hit:4}/{total:<4} {100 * hit / max(total, 1):5.1f}%")
PY
fi
