#!/usr/bin/env node

import { existsSync, mkdirSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';

const [projectInput, caseName, analysis] = process.argv.slice(2);
if (!projectInput || !caseName || !analysis) {
  process.stderr.write('usage: new-case.mjs <hardware-project-dir> <case-name> <tran|dc|ac>\n');
  process.exit(1);
}
if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(caseName)) {
  process.stderr.write('case-name must use lowercase kebab-case\n');
  process.exit(1);
}

const templates = {
  tran: {
    netlist: `Transient simulation case template

VINPUT in 0 PULSE(0 5 1m 1u 1u 20m 40m)
R1 in out 1k
C1 out 0 1u

.tran 10u 20m
.meas tran v_out FIND v(out) AT=20m

.end
`,
    measurement: { name: 'v_out', unit: 'V', min: 4.9, max: 5.0 },
  },
  dc: {
    netlist: `DC sweep simulation case template

VINPUT in 0 0
R1 in out 1k
R2 out 0 1k

.dc VINPUT 0 12 0.1
.meas dc v_out MAX v(out)

.end
`,
    measurement: { name: 'v_out', unit: 'V', min: 5.9, max: 6.1 },
  },
  ac: {
    netlist: `AC simulation case template

VINPUT in 0 AC 1
R1 in out 1k
C1 out 0 159.155n

.ac dec 100 10 100k
.meas ac real_gain_at_1k FIND v(out) AT=1k

.end
`,
    measurement: { name: 'real_gain_at_1k', unit: 'V/V', min: 0.49, max: 0.51 },
  },
};

const template = templates[analysis];
if (!template) {
  process.stderr.write('analysis must be one of: tran, dc, ac\n');
  process.exit(1);
}

const caseDir = resolve(projectInput, 'simulation', 'cases', caseName);
if (existsSync(caseDir)) {
  process.stderr.write(`case already exists: ${caseDir}\n`);
  process.exit(1);
}

mkdirSync(caseDir, { recursive: true });
writeFileSync(resolve(caseDir, 'circuit.cir'), template.netlist);
writeFileSync(
  resolve(caseDir, 'expectations.json'),
  `${JSON.stringify({
    case: caseName,
    description: 'Replace this template description with the engineering question.',
    captureRaw: false,
    measurements: [template.measurement],
  }, null, 2)}\n`,
);
writeFileSync(
  resolve(caseDir, 'README.md'),
  `# ${caseName}\n\n## 目标\n\n说明需要回答的工程问题。\n\n## 假设\n\n列出模型、激励、负载和容差假设。\n\n## 验收\n\n说明每个测量边界的工程来源。\n`,
);

process.stdout.write(`Created ${analysis} simulation case: ${caseDir}\n`);
