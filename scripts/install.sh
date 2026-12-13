#!/usr/bin/env bash
# Idempotently mount all 9 managed hardware skills (5 upstream vendor/* + 4 local skills/*)
# into ~/.agents/skills/ (and optionally ~/.claude/skills/ with --claude).
#
# Safety guarantees:
# - Tracks managed skill names in <target-dir>/.hardware-skills-managed.
# - Automatically cleans up stale managed symlinks that were removed from this repo.
# - Never touches unrelated skills in ~/.agents/skills/ or ~/.claude/skills/.
# - Refuses to silently overwrite existing regular directories or foreign symlinks unless
#   --replace-managed is explicitly passed (in which case existing directories are backed
#   up and byte-verified before replacement).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
MANIFEST_PATH="${REPO_ROOT}/upstream.manifest.json"
VENDOR_DIR="${REPO_ROOT}/vendor"
LOCAL_SKILLS_DIR="${REPO_ROOT}/skills"

AGENTS_DIR="${HOME}/.agents/skills"
CLAUDE_DIR="${HOME}/.claude/skills"
INSTALL_CLAUDE=0
SKIP_SYNC=0
REPLACE_MANAGED=0
DRY_RUN=0

usage() {
  cat <<'EOF'
Usage: scripts/install.sh [options]

Options:
  --claude               Also symlink all managed skills into ~/.claude/skills/.
  --skip-sync            Skip running scripts/sync-upstream.sh before mounting.
  --replace-managed      Allow replacing existing regular directories or foreign symlinks
                         for the 9 managed skill names (existing directories are copied to
                         a timestamped backup and verified before removal).
  --dry-run              Show planned changes without modifying the filesystem.
  --agents-dir <dir>     Override global agents skills directory (default: ~/.agents/skills).
  --claude-dir <dir>     Override global Claude skills directory (default: ~/.claude/skills).
  -h, --help             Show this help.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --claude)
      INSTALL_CLAUDE=1
      ;;
    --skip-sync)
      SKIP_SYNC=1
      ;;
    --replace-managed)
      REPLACE_MANAGED=1
      ;;
    --dry-run)
      DRY_RUN=1
      ;;
    --agents-dir)
      shift
      [ $# -gt 0 ] || { echo "[install] Missing value for --agents-dir" >&2; exit 2; }
      AGENTS_DIR="$1"
      ;;
    --agents-dir=*)
      AGENTS_DIR="${1#*=}"
      ;;
    --claude-dir)
      shift
      [ $# -gt 0 ] || { echo "[install] Missing value for --claude-dir" >&2; exit 2; }
      CLAUDE_DIR="$1"
      ;;
    --claude-dir=*)
      CLAUDE_DIR="${1#*=}"
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "[install] Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if ! command -v node >/dev/null 2>&1; then
  echo "[install] Required command not found on PATH: node" >&2
  exit 1
fi

if [ "${SKIP_SYNC}" -eq 0 ]; then
  if [ "${DRY_RUN}" -eq 1 ]; then
    echo "[install] [dry-run] Would run: bash '${SCRIPT_DIR}/sync-upstream.sh'"
  else
    bash "${SCRIPT_DIR}/sync-upstream.sh"
  fi
fi

# Delegate discovery, conflict pre-flight, backup/replace, symlink installation,
# stale managed symlink cleanup, and tracker updates to Node for atomic precision
# and macOS/Linux path canonicalization consistency.
node - \
  "${REPO_ROOT}" \
  "${MANIFEST_PATH}" \
  "${VENDOR_DIR}" \
  "${LOCAL_SKILLS_DIR}" \
  "${AGENTS_DIR}" \
  "${CLAUDE_DIR}" \
  "${INSTALL_CLAUDE}" \
  "${REPLACE_MANAGED}" \
  "${DRY_RUN}" <<'NODE'
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const [
  repoRoot,
  manifestPath,
  vendorDir,
  localSkillsDir,
  agentsDir,
  claudeDir,
  installClaudeFlag,
  replaceManagedFlag,
  dryRunFlag,
] = process.argv.slice(2);

const installClaude = installClaudeFlag === '1';
const replaceManaged = replaceManagedFlag === '1';
const dryRun = dryRunFlag === '1';
const trackerFileName = '.hardware-skills-managed';
const canonicalRepoRoot = fs.realpathSync(repoRoot);

function readManagedSkillMap() {
  const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
  if (!Array.isArray(manifest.skills) || manifest.skills.length === 0) {
    throw new Error('upstream.manifest.json contains no upstream skills');
  }

  const map = new Map();

  for (const entry of manifest.skills) {
    const src = path.join(vendorDir, entry.name);
    if (!dryRun && !fs.existsSync(path.join(src, 'SKILL.md'))) {
      throw new Error(
        `Missing upstream skill '${entry.name}' at ${src}. Run scripts/sync-upstream.sh first (or omit --skip-sync).`,
      );
    }
    map.set(entry.name, src);
  }

  if (!fs.existsSync(localSkillsDir)) {
    throw new Error(`Missing local skills directory: ${localSkillsDir}`);
  }
  const localEntries = fs.readdirSync(localSkillsDir, { withFileTypes: true });
  for (const dirent of localEntries) {
    if (!dirent.isDirectory() || dirent.name.startsWith('.')) continue;
    const src = path.join(localSkillsDir, dirent.name);
    if (!fs.existsSync(path.join(src, 'SKILL.md'))) continue;
    if (map.has(dirent.name)) {
      throw new Error(`Skill name collision between vendor/ and skills/: ${dirent.name}`);
    }
    map.set(dirent.name, src);
  }

  return new Map([...map.entries()].sort(([a], [b]) => a.localeCompare(b)));
}

function resolveSymlinkTarget(linkPath) {
  const raw = fs.readlinkSync(linkPath);
  const abs = path.isAbsolute(raw) ? path.normalize(raw) : path.resolve(path.dirname(linkPath), raw);
  let real = null;
  try {
    real = fs.realpathSync(linkPath);
  } catch {
    real = null;
  }
  return { raw, abs, real };
}

function isInsideRepo(candidatePath) {
  if (!candidatePath) return false;
  const rel = path.relative(canonicalRepoRoot, candidatePath);
  return rel !== '' && !rel.startsWith('..') && !path.isAbsolute(rel);
}

function readTracker(targetDir) {
  const trackerPath = path.join(targetDir, trackerFileName);
  if (!fs.existsSync(trackerPath)) return [];
  return fs
    .readFileSync(trackerPath, 'utf8')
    .split('\n')
    .map((line) => line.trim())
    .filter((line) => line.length > 0 && !line.startsWith('#'));
}

function makeBackupRoot() {
  const base = process.env.HARDWARE_SKILLS_BACKUP_DIR || path.join(os.homedir(), '.local', 'share', 'hardware-skills-backups');
  const stamp = new Date().toISOString().replace(/[:.]/g, '-');
  return path.join(base, stamp);
}

function planAndInstallTarget(targetDir, skillMap) {
  const label = targetDir;
  const actions = [];
  const conflicts = [];

  for (const [name, src] of skillMap.entries()) {
    const canonicalSrc = fs.existsSync(src) ? fs.realpathSync(src) : path.resolve(src);
    const dst = path.join(targetDir, name);

    let stat = null;
    try {
      stat = fs.lstatSync(dst);
    } catch (err) {
      if (err.code !== 'ENOENT') throw err;
    }

    if (!stat) {
      actions.push({ type: 'create', name, src: canonicalSrc, dst });
      continue;
    }

    if (stat.isSymbolicLink()) {
      const info = resolveSymlinkTarget(dst);
      if (info.real && info.real === canonicalSrc) {
        actions.push({ type: 'noop', name, src: canonicalSrc, dst });
      } else if (isInsideRepo(info.real) || isInsideRepo(info.abs)) {
        actions.push({ type: 'relink-repo', name, src: canonicalSrc, dst, prev: info.raw });
      } else if (replaceManaged) {
        actions.push({ type: 'replace-foreign-symlink', name, src: canonicalSrc, dst, prev: info.raw });
      } else {
        conflicts.push({
          name,
          dst,
          kind: 'foreign symlink',
          detail: `points to ${info.raw}`,
        });
      }
      continue;
    }

    // Regular directory or file exists at managed skill destination
    if (replaceManaged) {
      actions.push({ type: 'backup-and-replace', name, src: canonicalSrc, dst });
    } else {
      conflicts.push({
        name,
        dst,
        kind: stat.isDirectory() ? 'existing directory' : 'existing file',
        detail: 'not a symlink managed by hardware-skills',
      });
    }
  }

  if (conflicts.length > 0) {
    console.error(`[install] Refusing to overwrite existing path(s) in ${label}:`);
    for (const c of conflicts) {
      console.error(`  - ${c.name}: ${c.dst} (${c.kind}: ${c.detail})`);
    }
    console.error(
      '[install] Inspect and confirm content parity first, then re-run with --replace-managed (which backs up existing directories before replacing with symlinks).',
    );
    process.exit(1);
  }

  // Detect stale managed entries from previous tracker
  const previousManaged = readTracker(targetDir);
  const staleCleanups = [];
  for (const oldName of previousManaged) {
    if (skillMap.has(oldName)) continue;
    const oldDst = path.join(targetDir, oldName);
    let stat = null;
    try {
      stat = fs.lstatSync(oldDst);
    } catch (err) {
      if (err.code === 'ENOENT') continue;
      throw err;
    }
    if (!stat.isSymbolicLink()) {
      console.warn(`[install] Skipping stale managed entry '${oldName}' at ${oldDst}: not a symlink.`);
      continue;
    }
    const info = resolveSymlinkTarget(oldDst);
    const isBroken = info.real === null;
    if (isBroken || isInsideRepo(info.real) || isInsideRepo(info.abs)) {
      staleCleanups.push({ name: oldName, dst: oldDst, prev: info.raw });
    } else {
      console.warn(`[install] Skipping stale managed entry '${oldName}' at ${oldDst}: points outside hardware-skills (${info.raw}).`);
    }
  }

  // Execute planned changes
  if (!dryRun) {
    fs.mkdirSync(targetDir, { recursive: true });
  }

  let backupRoot = null;
  const counts = { create: 0, noop: 0, updated: 0, replaced: 0, cleaned: 0 };

  for (const act of actions) {
    if (act.type === 'noop') {
      counts.noop += 1;
      if (dryRun) {
        console.log(`[install] [dry-run] ok (unchanged): ${act.dst} -> ${act.src}`);
      }
      continue;
    }
    if (act.type === 'create') {
      counts.create += 1;
      if (dryRun) {
        console.log(`[install] [dry-run] link: ${act.dst} -> ${act.src}`);
      } else {
        fs.symlinkSync(act.src, act.dst);
        console.log(`[install] linked: ${act.name} -> ${act.src}`);
      }
      continue;
    }
    if (act.type === 'relink-repo') {
      counts.updated += 1;
      if (dryRun) {
        console.log(`[install] [dry-run] relink: ${act.dst} (${act.prev} -> ${act.src})`);
      } else {
        fs.unlinkSync(act.dst);
        fs.symlinkSync(act.src, act.dst);
        console.log(`[install] relinked: ${act.name} -> ${act.src}`);
      }
      continue;
    }
    if (act.type === 'replace-foreign-symlink') {
      counts.replaced += 1;
      if (dryRun) {
        console.log(`[install] [dry-run] replace foreign symlink: ${act.dst} (was ${act.prev}) -> ${act.src}`);
      } else {
        backupRoot = backupRoot || makeBackupRoot();
        fs.mkdirSync(backupRoot, { recursive: true });
        fs.appendFileSync(path.join(backupRoot, 'replaced-symlinks.log'), `${act.dst} -> ${act.prev}\n`);
        fs.unlinkSync(act.dst);
        fs.symlinkSync(act.src, act.dst);
        console.log(`[install] replaced symlink: ${act.name} (old target logged in ${backupRoot})`);
      }
      continue;
    }
    if (act.type === 'backup-and-replace') {
      counts.replaced += 1;
      if (dryRun) {
        console.log(`[install] [dry-run] backup & replace directory: ${act.dst} -> ${act.src}`);
      } else {
        backupRoot = backupRoot || makeBackupRoot();
        const backupDest = path.join(backupRoot, act.name);
        fs.mkdirSync(backupRoot, { recursive: true });
        execFileSync('cp', ['-Rp', act.dst, backupDest], { stdio: 'inherit' });
        // Verify backup integrity byte-for-byte before removing original
        execFileSync('diff', ['-rq', act.dst, backupDest], { stdio: 'inherit' });
        fs.rmSync(act.dst, { recursive: true, force: true });
        fs.symlinkSync(act.src, act.dst);
        console.log(`[install] backed up to ${backupDest} and linked: ${act.name} -> ${act.src}`);
      }
    }
  }

  for (const stale of staleCleanups) {
    counts.cleaned += 1;
    if (dryRun) {
      console.log(`[install] [dry-run] remove stale managed symlink: ${stale.dst} (was ${stale.prev})`);
    } else {
      fs.unlinkSync(stale.dst);
      console.log(`[install] removed stale managed symlink: ${stale.name}`);
    }
  }

  const trackerPath = path.join(targetDir, trackerFileName);
  const trackerContent = `${[...skillMap.keys()].join('\n')}\n`;
  if (dryRun) {
    console.log(`[install] [dry-run] update tracker: ${trackerPath} (${skillMap.size} skills)`);
  } else {
    const tmpTracker = `${trackerPath}.tmp.${process.pid}`;
    fs.writeFileSync(tmpTracker, trackerContent);
    fs.renameSync(tmpTracker, trackerPath);
  }

  console.log(
    `[install] Target ${label}: ${skillMap.size} managed (created=${counts.create}, updated=${counts.updated}, replaced=${counts.replaced}, unchanged=${counts.noop}, cleaned=${counts.cleaned})`,
  );
}

const skillMap = readManagedSkillMap();
const targets = [agentsDir];
if (installClaude) {
  targets.push(claudeDir);
}

for (const targetDir of targets) {
  planAndInstallTarget(targetDir, skillMap);
}
NODE
