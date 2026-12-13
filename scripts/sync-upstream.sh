#!/usr/bin/env bash
# Sync upstream official EasyEDA skills defined in upstream.manifest.json into vendor/<name>/.
# Fail-closed: any fetch, checkout, extraction, dependency install, or verification failure
# exits non-zero without leaving a partial directory in vendor/.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
MANIFEST_PATH="${REPO_ROOT}/upstream.manifest.json"
VENDOR_DIR="${REPO_ROOT}/vendor"
STATE_PATH="${VENDOR_DIR}/.sync-state.json"

UPDATE_LATEST=0
FORCE=0
FILTER_SKILL=""

usage() {
  cat <<'EOF'
Usage: scripts/sync-upstream.sh [options]

Options:
  --latest          Query remote HEAD for each manifest skill, update upstream.manifest.json,
                    and then sync the updated commits.
  --force           Re-fetch and reinstall dependencies even when vendor/<name> already
                    matches the locked commit in upstream.manifest.json.
  --skill <name>    Only sync (or update with --latest) a single named skill from manifest.
  -h, --help        Show this help.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --latest)
      UPDATE_LATEST=1
      ;;
    --force)
      FORCE=1
      ;;
    --skill)
      shift
      [ $# -gt 0 ] || { echo "[sync-upstream] Missing value for --skill" >&2; exit 2; }
      FILTER_SKILL="$1"
      ;;
    --skill=*)
      FILTER_SKILL="${1#*=}"
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "[sync-upstream] Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

for bin in git node npm; do
  if ! command -v "${bin}" >/dev/null 2>&1; then
    echo "[sync-upstream] Required command not found on PATH: ${bin}" >&2
    exit 1
  fi
done

if [ ! -f "${MANIFEST_PATH}" ]; then
  echo "[sync-upstream] Missing manifest: ${MANIFEST_PATH}" >&2
  exit 1
fi

TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/hardware-skills-sync.XXXXXX")"
ACTIVE_STAGING=""
cleanup() {
  rm -rf "${TMP_ROOT}"
  if [ -n "${ACTIVE_STAGING}" ] && [ -e "${ACTIVE_STAGING}" ]; then
    rm -rf "${ACTIVE_STAGING}"
  fi
}
trap cleanup EXIT INT TERM

# Step 1: Optional --latest manifest refresh
if [ "${UPDATE_LATEST}" -eq 1 ]; then
  echo "[sync-upstream] Querying remote HEAD commits..."
  node - "${MANIFEST_PATH}" "${FILTER_SKILL}" <<'NODE'
const fs = require('node:fs');
const { execFileSync } = require('node:child_process');

const [manifestPath, filterSkill] = process.argv.slice(2);
const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
if (!Array.isArray(manifest.skills) || manifest.skills.length === 0) {
  throw new Error('upstream.manifest.json has no skills');
}

let matched = 0;
let changed = 0;
for (const entry of manifest.skills) {
  if (filterSkill && entry.name !== filterSkill) continue;
  matched += 1;
  const ref = `refs/heads/${entry.branch || 'main'}`;
  const out = execFileSync('git', ['ls-remote', entry.repo, ref], { encoding: 'utf8' }).trim();
  const sha = out.split(/\s+/)[0] || '';
  if (!/^[0-9a-f]{40}$/.test(sha)) {
    throw new Error(`Failed to resolve 40-char HEAD commit for ${entry.name} (${entry.repo} ${ref})`);
  }
  if (entry.commit !== sha) {
    console.log(`[sync-upstream] ${entry.name}: ${entry.commit.slice(0, 12)} -> ${sha.slice(0, 12)}`);
    entry.commit = sha;
    changed += 1;
  } else {
    console.log(`[sync-upstream] ${entry.name}: already at latest (${sha.slice(0, 12)})`);
  }
}

if (filterSkill && matched === 0) {
  throw new Error(`Unknown skill in --skill: ${filterSkill}`);
}

if (changed > 0) {
  const now = new Date();
  const yyyy = now.getFullYear();
  const mm = String(now.getMonth() + 1).padStart(2, '0');
  const dd = String(now.getDate()).padStart(2, '0');
  manifest.updatedAt = `${yyyy}-${mm}-${dd}`;
  const tmpFile = `${manifestPath}.tmp.${process.pid}`;
  fs.writeFileSync(tmpFile, `${JSON.stringify(manifest, null, 2)}\n`);
  fs.renameSync(tmpFile, manifestPath);
  console.log(`[sync-upstream] Updated ${manifestPath} (${changed} skill(s) changed).`);
}
NODE
fi

# Step 2: Parse target skills into tab-separated records via Node
SKILL_LIST_FILE="${TMP_ROOT}/skills.tsv"
node - "${MANIFEST_PATH}" "${FILTER_SKILL}" "${SKILL_LIST_FILE}" <<'NODE'
const fs = require('node:fs');
const [manifestPath, filterSkill, outPath] = process.argv.slice(2);
const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
if (!Array.isArray(manifest.skills) || manifest.skills.length === 0) {
  throw new Error('upstream.manifest.json has no skills');
}

const lines = [];
for (const s of manifest.skills) {
  if (filterSkill && s.name !== filterSkill) continue;
  if (!s.name || !s.repo || !/^[0-9a-f]{40}$/.test(s.commit || '')) {
    throw new Error(`Invalid manifest entry for ${s.name || '<unnamed>'}`);
  }
  const fields = [
    s.name,
    s.repo,
    s.branch || 'main',
    s.commit,
    s.subpath || '.',
    s.installCmd || '',
    (s.requiredFiles || []).join(','),
    (s.executableFiles || []).join(','),
    (s.expectedDependencies || []).join(','),
  ];
  lines.push(fields.join('\x1f'));
}

if (filterSkill && lines.length === 0) {
  throw new Error(`Unknown skill in --skill: ${filterSkill}`);
}
fs.writeFileSync(outPath, `${lines.join('\n')}\n`);
NODE

mkdir -p "${VENDOR_DIR}"

is_skill_synced() {
  local name="$1" repo="$2" commit="$3" subpath="$4" install_cmd="$5" req_files="$6" exec_files="$7" deps="$8"
  node - "${STATE_PATH}" "${VENDOR_DIR}/${name}" "${name}" "${repo}" "${commit}" "${subpath}" "${install_cmd}" "${req_files}" "${exec_files}" "${deps}" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');

const [statePath, destDir, name, repo, commit, subpath, installCmd, reqCsv, execCsv, depsCsv] = process.argv.slice(2);
if (!fs.existsSync(destDir) || !fs.existsSync(statePath)) process.exit(1);
if (fs.existsSync(path.join(destDir, '.git'))) process.exit(1);

let state;
try {
  state = JSON.parse(fs.readFileSync(statePath, 'utf8'));
} catch {
  process.exit(1);
}

const rec = state?.skills?.[name];
if (!rec) process.exit(1);
if (rec.repo !== repo || rec.commit !== commit || rec.subpath !== subpath || (rec.installCmd || '') !== installCmd) {
  process.exit(1);
}

const splitCsv = (v) => (v ? v.split(',').filter(Boolean) : []);
for (const rel of splitCsv(reqCsv)) {
  if (!fs.existsSync(path.join(destDir, rel))) process.exit(1);
}
for (const rel of splitCsv(execCsv)) {
  try {
    fs.accessSync(path.join(destDir, rel), fs.constants.X_OK);
  } catch {
    process.exit(1);
  }
}
for (const dep of splitCsv(depsCsv)) {
  if (!fs.existsSync(path.join(destDir, 'node_modules', dep, 'package.json'))) process.exit(1);
}
process.exit(0);
NODE
}

record_sync_state() {
  local name="$1" repo="$2" commit="$3" subpath="$4" install_cmd="$5"
  node - "${STATE_PATH}" "${name}" "${repo}" "${commit}" "${subpath}" "${install_cmd}" <<'NODE'
const fs = require('node:fs');
const [statePath, name, repo, commit, subpath, installCmd] = process.argv.slice(2);
let state = { schemaVersion: 1, skills: {} };
if (fs.existsSync(statePath)) {
  try {
    state = JSON.parse(fs.readFileSync(statePath, 'utf8'));
  } catch {
    state = { schemaVersion: 1, skills: {} };
  }
}
if (!state.skills || typeof state.skills !== 'object') state.skills = {};
state.skills[name] = {
  repo,
  commit,
  subpath,
  installCmd: installCmd || null,
  syncedAt: new Date().toISOString(),
};
const tmpPath = `${statePath}.tmp.${process.pid}`;
fs.writeFileSync(tmpPath, `${JSON.stringify(state, null, 2)}\n`);
fs.renameSync(tmpPath, statePath);
NODE
}

SEP=$'\x1f'
while IFS="${SEP}" read -r NAME REPO BRANCH COMMIT SUBPATH INSTALL_CMD REQ_FILES EXEC_FILES DEPS; do
  [ -n "${NAME}" ] || continue

  if [ "${FORCE}" -eq 0 ] && is_skill_synced "${NAME}" "${REPO}" "${COMMIT}" "${SUBPATH}" "${INSTALL_CMD}" "${REQ_FILES}" "${EXEC_FILES}" "${DEPS}"; then
    echo "[sync-upstream] ${NAME}: up to date (${COMMIT:0:12})"
    continue
  fi

  echo "[sync-upstream] ${NAME}: fetching ${COMMIT:0:12} from ${REPO} (subpath: ${SUBPATH})..."
  CLONE_DIR="${TMP_ROOT}/clone-${NAME}"
  STAGE_DIR="${TMP_ROOT}/stage-${NAME}"
  rm -rf "${CLONE_DIR}" "${STAGE_DIR}"
  mkdir -p "${CLONE_DIR}"

  git -C "${CLONE_DIR}" init -q
  git -C "${CLONE_DIR}" remote add origin "${REPO}"
  if ! git -C "${CLONE_DIR}" fetch --depth 1 origin "${COMMIT}" -q 2>/dev/null; then
    git -C "${CLONE_DIR}" fetch origin "${BRANCH}" -q
  fi
  git -C "${CLONE_DIR}" checkout -q --detach "${COMMIT}"

  ACTUAL_SHA="$(git -C "${CLONE_DIR}" rev-parse HEAD)"
  if [ "${ACTUAL_SHA}" != "${COMMIT}" ]; then
    echo "[sync-upstream] Commit mismatch for ${NAME}: expected ${COMMIT}, got ${ACTUAL_SHA}" >&2
    exit 1
  fi

  if [ "${SUBPATH}" = "." ] || [ -z "${SUBPATH}" ]; then
    rm -rf "${CLONE_DIR}/.git"
    mv "${CLONE_DIR}" "${STAGE_DIR}"
  else
    SRC_SUBDIR="${CLONE_DIR}/${SUBPATH}"
    if [ ! -d "${SRC_SUBDIR}" ]; then
      echo "[sync-upstream] Missing subpath '${SUBPATH}' in ${REPO}@${COMMIT}" >&2
      exit 1
    fi
    cp -Rp "${SRC_SUBDIR}" "${STAGE_DIR}"
    rm -rf "${STAGE_DIR}/.git"
  fi

  if [ -e "${STAGE_DIR}/.git" ]; then
    echo "[sync-upstream] Refusing to install ${NAME}: residual .git found" >&2
    exit 1
  fi

  if [ -n "${INSTALL_CMD}" ]; then
    echo "[sync-upstream] ${NAME}: running '${INSTALL_CMD}'..."
    (cd "${STAGE_DIR}" && bash -c "${INSTALL_CMD}")
  fi

  # Ensure executable bits on declared executable scripts
  if [ -n "${EXEC_FILES}" ]; then
    IFS=',' read -r -a EXEC_ARR <<< "${EXEC_FILES}"
    for rel in "${EXEC_ARR[@]}"; do
      [ -n "${rel}" ] || continue
      if [ ! -f "${STAGE_DIR}/${rel}" ]; then
        echo "[sync-upstream] ${NAME}: missing executable file ${rel}" >&2
        exit 1
      fi
      chmod +x "${STAGE_DIR}/${rel}"
    done
  fi

  # Verify required files and expected dependencies before swapping into vendor/
  node - "${STAGE_DIR}" "${NAME}" "${REQ_FILES}" "${EXEC_FILES}" "${DEPS}" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const [stageDir, name, reqCsv, execCsv, depsCsv] = process.argv.slice(2);
const splitCsv = (v) => (v ? v.split(',').filter(Boolean) : []);

for (const rel of splitCsv(reqCsv)) {
  if (!fs.existsSync(path.join(stageDir, rel))) {
    throw new Error(`${name}: required file missing after sync: ${rel}`);
  }
}
for (const rel of splitCsv(execCsv)) {
  fs.accessSync(path.join(stageDir, rel), fs.constants.X_OK);
}
for (const dep of splitCsv(depsCsv)) {
  const depPkg = path.join(stageDir, 'node_modules', dep, 'package.json');
  if (!fs.existsSync(depPkg)) {
    throw new Error(`${name}: expected npm dependency missing after install: ${dep}`);
  }
}
NODE

  # Move onto the same filesystem as vendor/ before atomic swap
  SAME_FS_STAGE="${VENDOR_DIR}/.staging-${NAME}.$$"
  OLD_BACKUP="${VENDOR_DIR}/.old-${NAME}.$$"
  ACTIVE_STAGING="${SAME_FS_STAGE}"
  rm -rf "${SAME_FS_STAGE}" "${OLD_BACKUP}"
  cp -Rp "${STAGE_DIR}" "${SAME_FS_STAGE}"

  DEST_DIR="${VENDOR_DIR}/${NAME}"
  if [ -e "${DEST_DIR}" ] || [ -L "${DEST_DIR}" ]; then
    mv "${DEST_DIR}" "${OLD_BACKUP}"
  fi
  if mv "${SAME_FS_STAGE}" "${DEST_DIR}"; then
    ACTIVE_STAGING=""
    rm -rf "${OLD_BACKUP}"
  else
    if [ -e "${OLD_BACKUP}" ]; then
      mv "${OLD_BACKUP}" "${DEST_DIR}" || true
    fi
    echo "[sync-upstream] Failed atomic swap for ${NAME}" >&2
    exit 1
  fi

  record_sync_state "${NAME}" "${REPO}" "${COMMIT}" "${SUBPATH}" "${INSTALL_CMD}"
  echo "[sync-upstream] ${NAME}: synced (${COMMIT:0:12})"
done < "${SKILL_LIST_FILE}"

echo "[sync-upstream] Done."
