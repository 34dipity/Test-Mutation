"use strict";

// Prints the score that the bundled report viewer computes for each report file, one line per file.
// The viewer derives its metrics from the status counts of every file, and this runs that code itself.
const fs = require("node:fs");
const vm = require("node:vm");

const [bundlePath, ...reports] = process.argv.slice(2);
const bundle = fs.readFileSync(bundlePath, "utf8");

const count = bundle.match(
	/function (\w+)\(e\)\{let t=\{Pending:0,Killed:0,Timeout:0,Survived:0,NoCoverage:0,RuntimeError:0,CompileError:0,Ignored:0\};for\(let n of e\)for\(let e of n\.mutants\)t\[e\.status\]\+\+;return (\w+)\([^)]*\)\}/,
);
if (!count) throw new Error(`${bundlePath} has no status count function`);
const metrics = bundle.match(
	new RegExp(
		String.raw`function ${count[2]}\([^)]*\)\{[^]*?mutationScoreBasedOnCoveredCode:[^}]*:(\w+)\}\}`,
	),
);
if (!metrics)
	throw new Error(`${bundlePath} has no metric function ${count[2]}`);
if (!bundle.includes(`${metrics[1]}=NaN`))
	throw new Error(`${bundlePath} gives ${metrics[1]} another value`);

const score = vm.runInNewContext(
	`const ${metrics[1]}=NaN;${metrics[0]};${count[0]};${count[1]}`,
);
for (const report of reports) {
	const document = JSON.parse(fs.readFileSync(report, "utf8"));
	process.stdout.write(
		`${score(Object.values(document.files)).mutationScore}\n`,
	);
}
