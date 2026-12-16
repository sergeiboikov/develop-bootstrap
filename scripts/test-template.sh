#!/usr/bin/env bash
# Render the template in several configurations and check that every generated project
# passes its own checks right away: just setup, pre-commit on all files, tests, type checking.
# Then check that `copier update` delivers a template change into an existing project.
#
# Usage: scripts/test-template.sh [work-dir] [scenario ...]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${1:-$(mktemp -d)}"
shift || true
ONLY=("$@")
mkdir -p "$WORK"
echo "work dir: $WORK"

# -------------------------------------------------------------------------------------
# Pinned versions must match between copier.yml and scripts/versions.env
# -------------------------------------------------------------------------------------
check_sync() {
    local env_key="$1" yml_key="$2" env_val yml_val
    env_val="$(grep "^${env_key}=" "$ROOT/scripts/versions.env" | cut -d= -f2)"
    yml_val="$(awk -v k="^${yml_key}:" '$0 ~ k {f=1} f && /default:/ {gsub(/[" ]/, "", $2); print $2; exit}' "$ROOT/copier.yml")"
    if [[ "$env_val" != "$yml_val" ]]; then
        echo "FAIL: $env_key=$env_val (versions.env) != $yml_key=$yml_val (copier.yml)"
        exit 1
    fi
}
check_sync UV_VERSION uv_version
check_sync PNPM_VERSION pnpm_version
check_sync TRIVY_VERSION trivy_version
check_sync TRIVY_SHA256_LINUX_AMD64 trivy_sha256_linux_amd64
check_sync GITLEAKS_VERSION gitleaks_version
check_sync GITLEAKS_SHA256_LINUX_AMD64 gitleaks_sha256_linux_amd64
echo "ok: pinned versions are in sync"

# -------------------------------------------------------------------------------------
# Tools
# -------------------------------------------------------------------------------------
if command -v just >/dev/null; then JUST=(just); else JUST=(uvx --from rust-just just); fi
if command -v copier >/dev/null; then COPIER=(copier); else COPIER=(uvx copier); fi
SKIP_HOOKS=""
command -v gitleaks >/dev/null || { echo "warn: gitleaks not installed, its hook is skipped"; SKIP_HOOKS="gitleaks"; }
# macOS ships /usr/bin/javac stubs without a JDK: check that javac really runs
HAVE_JDK=1
javac -version >/dev/null 2>&1 || { echo "warn: no JDK, Java scenarios are only rendered, not built"; HAVE_JDK=0; }

# -------------------------------------------------------------------------------------
# Template as a git repository with a version tag (copier needs one for `update`)
# -------------------------------------------------------------------------------------
TPL="$WORK/template"
rm -rf "$TPL" && mkdir -p "$TPL"
(cd "$ROOT" && tar --exclude=.git -cf - .) | (cd "$TPL" && tar -xf -)
git -C "$TPL" init -q -b main
git -C "$TPL" add -A
git -C "$TPL" -c user.name=test -c user.email=test@example.com commit -qm "template" --no-verify
git -C "$TPL" tag v0.0.1

# -------------------------------------------------------------------------------------
# Scenarios: name | copier --data arguments
# -------------------------------------------------------------------------------------
SCENARIOS=(
    "py-small|languages=[python]"
    "py-pip|languages=[python] package_manager=pip"
    "ts-sql|languages=[typescript,sql] sql_dialect=postgres"
    "py-medium|languages=[python] size=medium"
    "java-gradle|languages=[java] java_build_tool=gradle"
    "java-maven-pip|languages=[java,sql] java_build_tool=maven package_manager=pip java_version=21"
    "java-maven-large|languages=[python,java] java_build_tool=maven size=large ci=both java_group=org.acme.tools"
    "java-gradle-large|languages=[java,typescript] java_build_tool=gradle size=large ci=gitlab"
    "full-large|languages=[python,typescript,sql] size=large ci=both docker=true renovate=true conventional_commit_hook=true"
)

# Java scenarios without a JDK: check what the template renders, nothing is run
check_java_render() {
    local name="$1" data="$2" wrapper app package
    if [[ "$data" == *java_build_tool=maven* ]]; then wrapper=mvnw; else wrapper=gradlew; fi
    [[ -x "$wrapper" ]] || { echo "FAIL: $wrapper is missing or not executable"; exit 1; }
    app="$(find src/main/java -name App.java)"
    [[ -n "$app" && -n "$(find src/test/java -name AppTest.java)" ]] || { echo "FAIL: App.java or AppTest.java is missing"; exit 1; }
    package="$(sed -n 's/^package \(.*\);$/\1/p' "$app")"
    if [[ "src/main/java/${package//.//}/App.java" != "$app" ]]; then
        echo "FAIL: $app does not match its package $package"; exit 1
    fi
    echo "ok: $name rendered ($wrapper, $app)"
}

run_scenario() {
    local name="$1" data="$2" dst="$WORK/out/$name" args=()
    for kv in $data; do args+=(--data "$kv"); done
    echo
    echo "=== $name: $data"
    rm -rf "$dst"
    "${COPIER[@]}" copy --quiet --defaults --vcs-ref HEAD \
        --data project_name="demo-$name" --data project_description="Test project" \
        --data author_name=Test --data author_email=test@example.com \
        "${args[@]}" "$TPL" "$dst"
    (
        cd "$dst"
        if [[ "$data" == *java* && $HAVE_JDK == 0 ]]; then
            check_java_render "$name" "$data"
            exit 0
        fi
        git init -q -b feature
        git config user.name test && git config user.email test@example.com
        if [[ "$data" == *package_manager=pip* ]]; then
            "${JUST[@]}" setup >/dev/null
            export PATH="$dst/.venv/bin:$PATH"
        else
            "${JUST[@]}" setup >/dev/null 2>&1
        fi
        if [[ -f gradlew && ! -f gradle.lockfile ]]; then echo "FAIL: just setup did not write gradle.lockfile"; exit 1; fi
        git add -A
        SKIP="$SKIP_HOOKS" "${JUST[@]}" lint
        if "${JUST[@]}" --summary | tr ' ' '\n' | grep -qx test; then "${JUST[@]}" test >/dev/null && echo "ok: just test"; fi
        if "${JUST[@]}" --summary | tr ' ' '\n' | grep -qx typecheck; then "${JUST[@]}" typecheck >/dev/null && echo "ok: just typecheck"; fi
        SKIP="$SKIP_HOOKS" git commit -qm "chore: initial commit" && echo "ok: commit on a feature branch"
        if [[ -n "$(git status --porcelain)" ]]; then
            echo "FAIL: working tree is dirty after the commit:"; git status --porcelain; exit 1
        fi
    )
    echo "ok: $name"
}

selected() {
    [[ ${#ONLY[@]} -eq 0 ]] && return 0
    local s; for s in "${ONLY[@]}"; do [[ "$s" == "$1" ]] && return 0; done; return 1
}

for sc in "${SCENARIOS[@]}"; do
    name="${sc%%|*}"; data="${sc#*|}"
    selected "$name" && run_scenario "$name" "$data"
done

# -------------------------------------------------------------------------------------
# copier update delivers a template change into an existing project
# -------------------------------------------------------------------------------------
if selected py-small; then
    echo
    echo "=== copier update"
    echo "# template change marker" >> "$TPL/templates/project/.editorconfig"
    git -C "$TPL" -c user.name=test -c user.email=test@example.com commit -qam "change" --no-verify
    git -C "$TPL" tag v0.0.2
    (
        cd "$WORK/out/py-small"
        "${COPIER[@]}" update --quiet --defaults >/dev/null
        grep -q "template change marker" .editorconfig
        grep -q "_commit: v0.0.2" .copier-answers.yml
    )
    echo "ok: copier update"
fi

echo
echo "all scenarios passed"
