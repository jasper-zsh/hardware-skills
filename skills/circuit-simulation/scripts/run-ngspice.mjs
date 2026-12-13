#!/usr/bin/env node

import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { basename, dirname, resolve } from 'node:path';
import { spawnSync } from 'node:child_process';

function fail(message) {
  process.stderr.write(`Simulation failed: ${message}\n`);
  process.exit(1);
}

const [netlistInput, expectationsInput, outputInput] = process.argv.slice(2);
if (!netlistInput || !expectationsInput || !outputInput) {
  fail('usage: run-ngspice.mjs <netlist.cir> <expectations.json> <output-dir>');
}

const ngspiceBin = process.env.NGSPICE_BIN || 'ngspice';
const netlistPath = resolve(netlistInput);
const expectationsPath = resolve(expectationsInput);
const outputDir = resolve(outputInput);
const logPath = resolve(outputDir, 'simulation.log');
const rawPath = resolve(outputDir, 'simulation.raw');
const rawLogPath = resolve(outputDir, 'waveform.log');
const reportPath = resolve(outputDir, 'report.json');

if (!existsSync(netlistPath)) {
  fail(`netlist does not exist: ${netlistPath}`);
}

let specification;
try {
  specification = JSON.parse(readFileSync(expectationsPath, 'utf8'));
} catch (error) {
  fail(`cannot read expectations: ${error.message}`);
}

if (!Array.isArray(specification.measurements) || specification.measurements.length === 0) {
  fail('expectations.json must contain at least one measurement');
}
for (const expectation of specification.measurements) {
  if (!expectation || typeof expectation !== 'object') {
    fail('each measurement expectation must be an object');
  }
  if (!/^[a-z][a-z0-9_]*$/i.test(expectation.name ?? '')) {
    fail('each measurement must have a valid name');
  }
  if (expectation.min === undefined && expectation.max === undefined) {
    fail(`measurement ${expectation.name} must define min or max`);
  }
  for (const bound of ['min', 'max']) {
    if (expectation[bound] !== undefined && !Number.isFinite(expectation[bound])) {
      fail(`measurement ${expectation.name} ${bound} must be a finite number`);
    }
  }
}

mkdirSync(outputDir, { recursive: true });
rmSync(rawPath, { force: true });
rmSync(rawLogPath, { force: true });

const simulation = spawnSync(
  ngspiceBin,
  [
    '--batch',
    '--no-spiceinit',
    `--output=${logPath}`,
    basename(netlistPath),
  ],
  {
    cwd: dirname(netlistPath),
    encoding: 'utf8',
  },
);

if (simulation.error) {
  fail(simulation.error.message);
}

let log = '';
try {
  log = readFileSync(logPath, 'utf8');
} catch (error) {
  fail(`ngspice did not produce a log: ${error.message}`);
}

const fatalLines = log
  .split('\n')
  .filter((line) => /^\s*(fatal|error)(?:\s|:)/i.test(line));

let waveform = null;
if (specification.captureRaw === true && simulation.status === 0 && fatalLines.length === 0) {
  const waveformSimulation = spawnSync(
    ngspiceBin,
    [
      '--batch',
      '--no-spiceinit',
      `--output=${rawLogPath}`,
      `--rawfile=${rawPath}`,
      basename(netlistPath),
    ],
    {
      cwd: dirname(netlistPath),
      encoding: 'utf8',
    },
  );
  waveform = {
    exitCode: waveformSimulation.status,
    generated: waveformSimulation.status === 0 && existsSync(rawPath),
  };
}

const values = new Map();
const measurementPattern = /^\s*([a-z][a-z0-9_]*)\s*=\s*([-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?)/gim;
for (const match of log.matchAll(measurementPattern)) {
  values.set(match[1].toLowerCase(), Number(match[2]));
}

const results = specification.measurements.map((expectation) => {
  const name = String(expectation.name ?? '').toLowerCase();
  const value = values.get(name);
  const hasValue = Number.isFinite(value);
  const aboveMinimum = expectation.min === undefined || (hasValue && value >= expectation.min);
  const belowMaximum = expectation.max === undefined || (hasValue && value <= expectation.max);
  return {
    name,
    value: hasValue ? value : null,
    unit: expectation.unit ?? null,
    min: expectation.min ?? null,
    max: expectation.max ?? null,
    pass: hasValue && aboveMinimum && belowMaximum,
  };
});

const waveformPassed = waveform === null || waveform.generated;
const passed = simulation.status === 0 && fatalLines.length === 0 && waveformPassed && results.every((result) => result.pass);
const versionResult = spawnSync(ngspiceBin, ['--version-small'], { encoding: 'utf8' });
const versionOutput = `${versionResult.stdout ?? ''}${versionResult.stderr ?? ''}`;
const version = versionOutput.match(/\bngspice-[\w.-]+/i)?.[0] ?? 'unknown';
const report = {
  case: specification.case ?? basename(dirname(netlistPath)),
  description: specification.description ?? null,
  netlist: netlistInput,
  ngspiceVersion: version,
  passed,
  exitCode: simulation.status,
  fatalLines,
  waveform,
  measurements: results,
};

writeFileSync(reportPath, `${JSON.stringify(report, null, 2)}\n`);

process.stdout.write(`${report.case}: ${passed ? 'PASS' : 'FAIL'}\n`);
for (const result of results) {
  const range = `[${result.min ?? '-inf'}, ${result.max ?? '+inf'}]`;
  process.stdout.write(
    `  ${result.pass ? 'PASS' : 'FAIL'} ${result.name}=${result.value ?? 'missing'}${result.unit ? ` ${result.unit}` : ''} expected ${range}\n`,
  );
}
process.stdout.write(`  log: ${logPath}\n`);
if (waveform?.generated) process.stdout.write(`  raw: ${rawPath}\n`);
process.stdout.write(`  report: ${reportPath}\n`);

if (!passed) {
  if (simulation.stderr) process.stderr.write(simulation.stderr);
  if (fatalLines.length > 0) process.stderr.write(`${fatalLines.join('\n')}\n`);
  process.exit(1);
}
