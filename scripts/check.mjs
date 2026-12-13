#!/usr/bin/env node
/**
 * Zero-dependency comprehensive self-check for hardware-skills.
 *
 * Verifies:
 *  1. upstream.manifest.json integrity & 40-char commit locks
 *  2. All 9 managed skills (5 vendor/* + 4 skills/*): files, YAML frontmatter, no residual .git
 *  3. Generic skill decoupling (no hardcoded single-board project names)
 *  4. Shell scripts & templates syntax + executable permissions
 *  5. Global ~/.agents/skills/ symlinks & .hardware-skills-managed tracker (unless --repo-only)
 *  6. Upstream dependencies (easyeda-api ws, easyeda-format ajv/ajv-formats + validate*.js smoke)
 *  7. easyeda-cli macOS/cross-platform detector script executable & live JSON probe
 *  8. circuit-simulation run-ngspice.mjs live RC voltage-divider .measure verification
 */

import {
  accessSync,
  constants as fsConstants,
  existsSync,
  lstatSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  realpathSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import { createRequire } from 'node:module';
import { tmpdir, homedir } from 'node:os';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
const REPO_ROOT = resolve(__dirname, '..');
const MANIFEST_PATH = join(REPO_ROOT, 'upstream.manifest.json');
const VENDOR_DIR = join(REPO_ROOT, 'vendor');
const LOCAL_SKILLS_DIR = join(REPO_ROOT, 'skills');

const args = new Set(process.argv.slice(2));
const repoOnly = args.has('--repo-only');
const agentsDir = process.env.AGENTS_SKILLS_DIR || join(homedir(), '.agents', 'skills');

const EXPECTED_UPSTREAM = [
  'easyeda-api',
  'easyeda-cli',
  'easyeda-eprj3',
  'easyeda-format',
  'easyeda-schematic-review',
];

const EXPECTED_LOCAL = [
  'circuit-simulation',
  'component-library-inventory',
  'freecad-headless-parametric-modeling',
  'hardware-workflow-gate',
];

const checks = [];

function pass(name, detail = '') {
  checks.push({ name, status: 'PASS', detail });
  process.stdout.write(`  [PASS] ${name}${detail ? ` — ${detail}` : ''}\n`);
}

function fail(name, detail) {
  checks.push({ name, status: 'FAIL', detail });
  process.stdout.write(`  [FAIL] ${name} — ${detail}\n`);
}

function note(message) {
  process.stdout.write(`  [NOTE] ${message}\n`);
}

/**
 * Lightweight YAML frontmatter parser supporting single-line values, quoted values,
 * folded/literal block scalars (>, >-, |, |-), and multiline plain indented scalars.
 */
function parseFrontmatter(markdown) {
  const normalized = markdown.replace(/\r\n/g, '\n');
  if (!normalized.startsWith('---\n')) return null;
  const endIdx = normalized.indexOf('\n---\n', 4);
  const endIdxEof = normalized.endsWith('\n---') ? normalized.length - 4 : -1;
  const closeIdx = endIdx !== -1 ? endIdx : endIdxEof;
  if (closeIdx === -1) return null;

  const block = normalized.slice(4, closeIdx);
  const lines = block.split('\n');
  const fields = {};

  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    if (!line.trim() || line.trim().startsWith('#')) continue;
    const match = line.match(/^([A-Za-z0-9_-]+):\s*(.*)$/);
    if (!match) continue;

    const key = match[1];
    let val = match[2].trim();

    if (val === '' || val === '>' || val === '>-' || val === '|' || val === '|-') {
      const collected = [];
      while (i + 1 < lines.length && (/^\s+/.test(lines[i + 1]) || lines[i + 1].trim() === '')) {
        i += 1;
        collected.push(lines[i].trim());
      }
      fields[key] = collected.filter(Boolean).join(' ').trim();
    } else {
      const parts = [val];
      while (i + 1 < lines.length && /^\s+\S/.test(lines[i + 1])) {
        i += 1;
        parts.push(lines[i].trim());
      }
      let joined = parts.join(' ').trim();
      if (
        (joined.startsWith('"') && joined.endsWith('"')) ||
        (joined.startsWith("'") && joined.endsWith("'"))
      ) {
        joined = joined.slice(1, -1);
      }
      fields[key] = joined;
    }
  }
  return fields;
}

function checkExecutable(filePath) {
  try {
    accessSync(filePath, fsConstants.X_OK);
    return true;
  } catch {
    return false;
  }
}

function runCmd(cmd, cmdArgs, opts = {}) {
  return spawnSync(cmd, cmdArgs, {
    encoding: 'utf8',
    ...opts,
  });
}

function walkFiles(dir) {
  const results = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name);
    if (entry.isDirectory()) {
      results.push(...walkFiles(full));
    } else {
      results.push(full);
    }
  }
  return results;
}

process.stdout.write(`=== hardware-skills self-check (${REPO_ROOT}) ===\n\n`);

// 1. Manifest check
process.stdout.write('1. Manifest & Repository Structure\n');
let manifest = null;
try {
  manifest = JSON.parse(readFileSync(MANIFEST_PATH, 'utf8'));
  if (!Array.isArray(manifest.skills)) {
    throw new Error('manifest.skills must be an array');
  }
  const names = manifest.skills.map((s) => s.name).sort();
  if (JSON.stringify(names) !== JSON.stringify(EXPECTED_UPSTREAM)) {
    throw new Error(`expected upstream skills ${EXPECTED_UPSTREAM.join(', ')}, got ${names.join(', ')}`);
  }
  for (const s of manifest.skills) {
    if (!/^https:\/\/github\.com\/easyeda\/[\w.-]+\.git$/.test(s.repo || '')) {
      throw new Error(`unexpected repo URL for ${s.name}: ${s.repo}`);
    }
    if (!/^[0-9a-f]{40}$/.test(s.commit || '')) {
      throw new Error(`invalid 40-char commit SHA for ${s.name}: ${s.commit}`);
    }
  }
  const formatEntry = manifest.skills.find((s) => s.name === 'easyeda-format');
  if (formatEntry.subpath !== 'skill_zh-cn') {
    throw new Error(`easyeda-format subpath must be 'skill_zh-cn', got '${formatEntry.subpath}'`);
  }
  pass('upstream.manifest.json', `5 official skills locked with 40-char SHAs`);
} catch (err) {
  fail('upstream.manifest.json', err.message);
}

// Local skills check
const actualLocal = readdirSync(LOCAL_SKILLS_DIR, { withFileTypes: true })
  .filter((d) => d.isDirectory() && !d.name.startsWith('.'))
  .map((d) => d.name)
  .sort();
if (JSON.stringify(actualLocal) === JSON.stringify(EXPECTED_LOCAL)) {
  pass('skills/ local catalog', `4 local skills (${actualLocal.join(', ')})`);
} else {
  fail('skills/ local catalog', `expected ${EXPECTED_LOCAL.join(', ')}, got ${actualLocal.join(', ')}`);
}

// Scripts & templates check
for (const rel of ['scripts/sync-upstream.sh', 'scripts/install.sh', 'templates/init-skills.sh']) {
  const full = join(REPO_ROOT, rel);
  if (!existsSync(full)) {
    fail(rel, 'missing');
    continue;
  }
  const isExec = checkExecutable(full);
  const syntax = runCmd('bash', ['-n', full]);
  if (isExec && syntax.status === 0) {
    pass(rel, 'executable & bash -n clean');
  } else {
    fail(rel, `executable=${isExec}, bash -n exit=${syntax.status} ${syntax.stderr?.trim() || ''}`);
  }
}

const gitattrsPath = join(REPO_ROOT, 'templates/hardware.gitattributes');
if (existsSync(gitattrsPath)) {
  const attrText = readFileSync(gitattrsPath, 'utf8');
  const hasRules = ['*.esch2', '*.epcb2', '*.epan2', 'linguist-generated=true', 'eol=lf'].every((tok) =>
    attrText.includes(tok),
  );
  if (hasRules) {
    pass('templates/hardware.gitattributes', 'contains .eprj3 linguist-generated & LF rules');
  } else {
    fail('templates/hardware.gitattributes', 'missing required .eprj3 gitattributes rules');
  }
} else {
  fail('templates/hardware.gitattributes', 'missing');
}

// 2. Validate all 9 skills SKILL.md frontmatter + vendor cleanliness
process.stdout.write('\n2. Managed Skills Frontmatter & Integrity (9 skills)\n');
const managedSources = new Map();
if (manifest?.skills) {
  for (const s of manifest.skills) {
    managedSources.set(s.name, { kind: 'vendor', dir: join(VENDOR_DIR, s.name), entry: s });
  }
}
for (const name of EXPECTED_LOCAL) {
  managedSources.set(name, { kind: 'local', dir: join(LOCAL_SKILLS_DIR, name), entry: null });
}

for (const [name, info] of [...managedSources.entries()].sort(([a], [b]) => a.localeCompare(b))) {
  const skillMdPath = join(info.dir, 'SKILL.md');
  if (!existsSync(skillMdPath)) {
    fail(`skill:${name}`, `missing ${skillMdPath}`);
    continue;
  }
  const fm = parseFrontmatter(readFileSync(skillMdPath, 'utf8'));
  if (!fm || fm.name !== name || !fm.description || fm.description.length < 10) {
    fail(`skill:${name}`, `invalid SKILL.md frontmatter (name=${fm?.name ?? 'missing'})`);
    continue;
  }
  if (info.kind === 'vendor') {
    if (existsSync(join(info.dir, '.git'))) {
      fail(`skill:${name}`, 'residual .git directory found inside vendor/');
      continue;
    }
    const missingReq = (info.entry.requiredFiles || []).filter((f) => !existsSync(join(info.dir, f)));
    if (missingReq.length > 0) {
      fail(`skill:${name}`, `missing required files: ${missingReq.join(', ')}`);
      continue;
    }
    const nonExec = (info.entry.executableFiles || []).filter((f) => !checkExecutable(join(info.dir, f)));
    if (nonExec.length > 0) {
      fail(`skill:${name}`, `files not executable: ${nonExec.join(', ')}`);
      continue;
    }
  }
  pass(`skill:${name}`, `${info.kind} frontmatter OK`);
}

// 3. Decoupling check for generic skills
process.stdout.write('\n3. Generic Skill Decoupling Hygiene\n');
const forbiddenTerms = /\b(roadvigil|powerhub|rv1126b|esp32-spotlight|esp32-opiobdhat)\b/i;
for (const genericSkill of ['hardware-workflow-gate', 'circuit-simulation']) {
  const baseDir = join(LOCAL_SKILLS_DIR, genericSkill);
  const hits = [];
  for (const file of walkFiles(baseDir)) {
    const content = readFileSync(file, 'utf8');
    const m = content.match(forbiddenTerms);
    if (m) {
      hits.push(`${relative(REPO_ROOT, file)} (${m[0]})`);
    }
  }
  if (hits.length === 0) {
    pass(`decouple:${genericSkill}`, 'no single-project hardcoding found');
  } else {
    fail(`decouple:${genericSkill}`, `found project-specific terms: ${hits.join(', ')}`);
  }
}

// 4. Global ~/.agents/skills/ symlink check
process.stdout.write('\n4. Global Symlink Mounts (~/.agents/skills/)\n');
if (repoOnly) {
  note('Skipping global symlink verification (--repo-only)');
} else {
  const canonicalRepoRoot = realpathSync(REPO_ROOT);
  const trackerPath = join(agentsDir, '.hardware-skills-managed');
  if (!existsSync(trackerPath)) {
    fail('global:tracker', `missing ${trackerPath}`);
  } else {
    const tracked = readFileSync(trackerPath, 'utf8')
      .split('\n')
      .map((s) => s.trim())
      .filter(Boolean)
      .sort();
    const expectedAll = [...EXPECTED_UPSTREAM, ...EXPECTED_LOCAL].sort();
    if (JSON.stringify(tracked) === JSON.stringify(expectedAll)) {
      pass('global:tracker', `tracks all ${tracked.length} managed skills`);
    } else {
      fail('global:tracker', `mismatch: expected ${expectedAll.join(', ')}, got ${tracked.join(', ')}`);
    }
  }

  let brokenOrWrong = [];
  for (const [name, info] of [...managedSources.entries()].sort(([a], [b]) => a.localeCompare(b))) {
    const dst = join(agentsDir, name);
    try {
      const st = lstatSync(dst);
      if (!st.isSymbolicLink()) {
        brokenOrWrong.push(`${name} (not a symlink; duplicate real directory/file)`);
        continue;
      }
      const realDst = realpathSync(dst);
      const realSrc = realpathSync(info.dir);
      if (realDst !== realSrc) {
        brokenOrWrong.push(`${name} (resolves to ${realDst}, expected ${realSrc})`);
      }
    } catch (err) {
      brokenOrWrong.push(`${name} (${err.code || err.message})`);
    }
  }
  if (brokenOrWrong.length === 0) {
    pass('global:symlinks', `all 9 managed skills in ${agentsDir} resolve cleanly to repo`);
  } else {
    fail('global:symlinks', brokenOrWrong.join('; '));
  }

  // Ensure no orphan symlinks in ~/.agents/skills point into this repo outside the 9 managed skills
  const orphanLinks = [];
  if (existsSync(agentsDir)) {
    for (const entry of readdirSync(agentsDir)) {
      if (entry === '.hardware-skills-managed' || managedSources.has(entry)) continue;
      const full = join(agentsDir, entry);
      try {
        const st = lstatSync(full);
        if (!st.isSymbolicLink()) continue;
        const resolvedTarget = realpathSync(full);
        const rel = relative(canonicalRepoRoot, resolvedTarget);
        if (rel && !rel.startsWith('..') && !rel.startsWith('/')) {
          orphanLinks.push(`${entry} -> ${resolvedTarget}`);
        }
      } catch {
        // Ignore unrelated dangling symlinks outside our scope
      }
    }
  }
  if (orphanLinks.length === 0) {
    pass('global:no-duplicates', 'no unmanaged/orphan symlinks pointing into hardware-skills');
  } else {
    fail('global:no-duplicates', `unexpected links: ${orphanLinks.join(', ')}`);
  }
}

// 5. Upstream dependencies & script smoke tests
process.stdout.write('\n5. Upstream Dependencies & Validators\n');

// easyeda-api ws dependency
try {
  const apiDir = join(VENDOR_DIR, 'easyeda-api');
  const req = createRequire(join(apiDir, 'package.json'));
  const wsPkg = req('./node_modules/ws/package.json');
  const syntax = runCmd('node', ['--check', join(apiDir, 'scripts/bridge-server.mjs')]);
  if (syntax.status !== 0) throw new Error(`bridge-server.mjs syntax error: ${syntax.stderr}`);
  pass('upstream:easyeda-api', `ws@${wsPkg.version} installed & bridge-server.mjs valid`);
} catch (err) {
  fail('upstream:easyeda-api', err.message);
}

// easyeda-format ajv & ajv-formats + validate.js + validate-source.js smoke
try {
  const fmtDir = join(VENDOR_DIR, 'easyeda-format');
  const req = createRequire(join(fmtDir, 'package.json'));
  const ajvPkg = req('./node_modules/ajv/package.json');
  const ajvFmtPkg = req('./node_modules/ajv-formats/package.json');

  // Smoke test validate.js with a real SCH_PAGE WIRE primitive record
  const wireLine = '{"type":"WIRE","ticket":33,"id":"886b587e4b874a39"}||{"groupId":"","locked":false,"zIndex":1}';
  const valRes = runCmd('node', [join(fmtDir, 'validate.js'), '--doc', 'SCH_PAGE', wireLine], {
    cwd: fmtDir,
  });
  if (valRes.status !== 0) {
    throw new Error(`validate.js failed (exit ${valRes.status}): ${valRes.stdout} ${valRes.stderr}`);
  }
  const valParsed = JSON.parse(valRes.stdout);
  if (valParsed.valid !== true) {
    throw new Error(`validate.js returned valid=${valParsed.valid}: ${valRes.stdout}`);
  }

  // Smoke test validate-source.js on minimal valid SCH_PAGE source via stdin
  const minimalSource = [
    '{"type":"DOCHEAD","id":"DOCHEAD","ticket":0}||{"docType":"SCH_PAGE","uuid":"0123456789abcdef","version":"2.0"}|',
    '{"type":"CANVAS","ticket":1,"id":"CANVAS"}||{"originX":0,"originY":0}|',
    '{"type":"META","ticket":2,"id":"META"}||{"schematic":"7f3e9a2c5d1b8046","title":"SmokePage","source":"","zIndex":0}|',
    '{"type":"WIRE","ticket":3,"id":"886b587e4b874a39"}||{"groupId":"","locked":false,"zIndex":1}|',
    '{"type":"LINE","ticket":4,"id":"899f254f57c290ca"}||{"fillColor":null,"fillStyle":null,"strokeColor":null,"strokeStyle":null,"strokeWidth":null,"startX":0,"startY":0,"endX":100,"endY":0,"lineGroup":"886b587e4b874a39"}|',
    '',
  ].join('\n');
  const srcRes = runCmd('node', [join(fmtDir, 'validate-source.js'), '--json', '-'], {
    cwd: fmtDir,
    input: minimalSource,
  });
  let srcParsed = null;
  try {
    srcParsed = JSON.parse(srcRes.stdout);
  } catch {
    throw new Error(`validate-source.js did not return JSON (exit ${srcRes.status}): ${srcRes.stdout} ${srcRes.stderr}`);
  }
  if (srcRes.status !== 0 || srcParsed.ok !== true) {
    throw new Error(
      `validate-source.js returned ok=${srcParsed.ok} (exit ${srcRes.status}): ${JSON.stringify(srcParsed.problems || srcParsed.summary)}`,
    );
  }

  pass(
    'upstream:easyeda-format',
    `ajv@${ajvPkg.version}, ajv-formats@${ajvFmtPkg.version}, validate.js valid=true & validate-source.js ok=true`,
  );
} catch (err) {
  fail('upstream:easyeda-format', err.message);
}

// easyeda-eprj3 syntax & zero-dep verification
try {
  const eprj3Dir = join(VENDOR_DIR, 'easyeda-eprj3');
  for (const script of ['scripts/build.js', 'scripts/eda.js', 'scripts/validate.js']) {
    const res = runCmd('node', ['--check', join(eprj3Dir, script)]);
    if (res.status !== 0) throw new Error(`${script} syntax check failed: ${res.stderr}`);
  }
  pass('upstream:easyeda-eprj3', 'build.js, eda.js, validate.js syntax OK');
} catch (err) {
  fail('upstream:easyeda-eprj3', err.message);
}

// easyeda-schematic-review syntax check
try {
  const revDir = join(VENDOR_DIR, 'easyeda-schematic-review');
  const res = runCmd('node', ['--check', join(revDir, 'scripts/review.mjs')]);
  if (res.status !== 0) throw new Error(`review.mjs syntax check failed: ${res.stderr}`);
  pass('upstream:easyeda-schematic-review', 'scripts/review.mjs syntax OK');
} catch (err) {
  fail('upstream:easyeda-schematic-review', err.message);
}

// 6. easyeda-cli detector live execution
process.stdout.write('\n6. easyeda-cli Detector Live Probe\n');
try {
  const detectScript = join(VENDOR_DIR, 'easyeda-cli', 'scripts', 'detect-easyeda-cli.sh');
  if (!checkExecutable(detectScript)) {
    throw new Error(`${detectScript} is not executable`);
  }
  const probe = runCmd('bash', [detectScript, '--json'], { timeout: 30000 });
  if (probe.error) {
    throw new Error(`failed to execute detector: ${probe.error.message}`);
  }
  let parsed;
  try {
    parsed = JSON.parse(probe.stdout);
  } catch {
    throw new Error(`detector output was not valid JSON (exit=${probe.status}): ${probe.stdout.slice(0, 300)}`);
  }
  const selected = parsed.selected || (Array.isArray(parsed.installations) ? parsed.installations[0] : null);
  const cliCapable = selected?.cliCapable ?? parsed.cliCapable ?? null;
  const detectedVersion = parsed.version || selected?.version || 'unknown';
  const summaryParts = [
    `exit=${probe.status}`,
    `ok=${parsed.ok}`,
    parsed.distribution ? `dist=${parsed.distribution}` : 'dist=none',
    `version=${detectedVersion}`,
    `cliCapable=${cliCapable}`,
  ];
  pass('easyeda-cli:detect', summaryParts.join(', '));
  if (parsed.executable) {
    note(`Detected EasyEDA executable: ${parsed.executable}`);
  }
  if (selected?.probeError) {
    note(`Detector probeError: ${selected.probeError}`);
  }
  if (Array.isArray(parsed.warnings) && parsed.warnings.length > 0) {
    for (const w of parsed.warnings) {
      note(`Detector warning: ${w}`);
    }
  }
} catch (err) {
  fail('easyeda-cli:detect', err.message);
}

// 7. circuit-simulation NGSpice live RC voltage-divider smoke test
process.stdout.write('\n7. circuit-simulation Live NGSpice Smoke Test\n');
let tempSimDir = null;
try {
  const runnerPath = join(LOCAL_SKILLS_DIR, 'circuit-simulation', 'scripts', 'run-ngspice.mjs');
  const newCasePath = join(LOCAL_SKILLS_DIR, 'circuit-simulation', 'scripts', 'new-case.mjs');
  for (const script of [runnerPath, newCasePath]) {
    const syn = runCmd('node', ['--check', script]);
    if (syn.status !== 0) throw new Error(`${script} syntax error: ${syn.stderr}`);
  }

  tempSimDir = mkdtempSync(join(tmpdir(), 'hardware-skills-ngspice-'));
  const caseDir = join(tempSimDir, 'rc-divider-smoke');
  const outDir = join(tempSimDir, 'out');
  const netlistPath = join(caseDir, 'circuit.cir');
  const expectationsPath = join(caseDir, 'expectations.json');

  // Create case directory and minimal RC voltage-divider circuit:
  // VIN = 10V step -> R1=1k -> node out -> R2=1k // C1=1uF to GND
  // Steady-state V(out) = 5.0V, tau = (R1||R2)*C1 = 500ohm * 1uF = 0.5ms.
  // At t=5ms (10*tau), V(out) >= 4.999V; at t=0.5ms (1*tau), V(out) ~= 5*(1-e^-1) = 3.1606V.
  const simCreateRes = runCmd('node', [newCasePath, tempSimDir, 'scaffold-check', 'tran']);
  if (simCreateRes.status !== 0) {
    throw new Error(`new-case.mjs failed: ${simCreateRes.stderr}`);
  }

  // Overwrite scaffolded case with our RC divider test and execute via run-ngspice.mjs
  const scaffoldDir = join(tempSimDir, 'simulation', 'cases', 'scaffold-check');
  const rcNetlist = `RC Voltage Divider Smoke Test

VINPUT in 0 PULSE(0 10 0 1n 1n 20m 40m)
R1 in out 1k
R2 out 0 1k
C1 out 0 1u

.tran 5u 10m
.meas tran v_tau FIND v(out) AT=0.5m
.meas tran v_steady FIND v(out) AT=5m

.end
`;
  const rcExpectations = {
    case: 'rc-divider-smoke',
    description: 'Verify 10V RC voltage divider reaches 1-tau (~3.16V) and steady state (~5.0V).',
    captureRaw: false,
    measurements: [
      { name: 'v_tau', unit: 'V', min: 3.10, max: 3.22 },
      { name: 'v_steady', unit: 'V', min: 4.95, max: 5.05 },
    ],
  };

  writeFileSync(join(scaffoldDir, 'circuit.cir'), rcNetlist);
  writeFileSync(join(scaffoldDir, 'expectations.json'), `${JSON.stringify(rcExpectations, null, 2)}\n`);

  const simRun = runCmd('node', [
    runnerPath,
    join(scaffoldDir, 'circuit.cir'),
    join(scaffoldDir, 'expectations.json'),
    outDir,
  ]);
  if (simRun.status !== 0) {
    throw new Error(`run-ngspice.mjs failed (exit ${simRun.status}): ${simRun.stdout} ${simRun.stderr}`);
  }

  const report = JSON.parse(readFileSync(join(outDir, 'report.json'), 'utf8'));
  if (!report.passed) {
    throw new Error(`report.json passed=false: ${JSON.stringify(report)}`);
  }
  const measSummary = report.measurements.map((m) => `${m.name}=${m.value.toFixed(4)}${m.unit || ''}`).join(', ');
  pass('circuit-simulation:ngspice', `${report.ngspiceVersion}, ${measSummary}`);
} catch (err) {
  fail('circuit-simulation:ngspice', err.message);
} finally {
  if (tempSimDir) {
    rmSync(tempSimDir, { recursive: true, force: true });
  }
}

// Summary
const failed = checks.filter((c) => c.status === 'FAIL');
process.stdout.write(`\n=== Summary: ${checks.length - failed.length}/${checks.length} passed ===\n`);
if (failed.length > 0) {
  process.exit(1);
}
