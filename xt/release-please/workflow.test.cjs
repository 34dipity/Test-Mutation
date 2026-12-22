"use strict";
const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const YAML = require("yaml");
const expression = (body) => `\${{ ${body} }}`;
const workflow = YAML.parse(
	fs.readFileSync(
		path.resolve(__dirname, "../../.github/workflows/release-please.yml"),
		"utf8",
	),
);
const parents = (name) => [workflow.jobs[name].needs ?? []].flat();
const ancestors = (name) =>
	parents(name).flatMap((parent) => [parent, ...ancestors(parent)]);

function started(github, given) {
	const jobs = {};
	for (const [name, job] of Object.entries(workflow.jobs)) {
		const success = () =>
			ancestors(name).every((parent) => jobs[parent].result === "success");
		const condition = job.if ?? "success()";
		const asks = /\b(?:always|cancelled|failure|success)\(\)/.test(condition);
		const starts =
			(asks || success()) &&
			vm.runInNewContext(condition, {
				github: {
					event_name: "push",
					ref: "refs/heads/main",
					ref_protected: true,
					...github,
				},
				needs: Object.fromEntries(
					parents(name).map((parent) => [parent, jobs[parent]]),
				),
				cancelled: () => false,
				success,
			});
		const outputs = Object.keys(job.outputs ?? {}).map((key) => [key, ""]);
		jobs[name] = {
			result: starts ? (given[name]?.result ?? "success") : "skipped",
			outputs: {
				...Object.fromEntries(outputs),
				...(starts && given[name]?.outputs),
			},
		};
	}
	return Object.keys(jobs)
		.filter((name) => jobs[name].result !== "skipped")
		.join(" ");
}

test("only the push of a merged proposal with passing checks starts the publication", () => {
	assert.deepEqual(workflow.on, {
		push: { branches: ["main"] },
		workflow_dispatch: null,
	});
	const release = {
		proposal: { outputs: { number: "66" } },
		prepare: { outputs: { release_id: "5" } },
	};
	const failed = { result: "failure" };
	for (const [event, github, given, expected] of [
		["an ordinary push", {}, {}, "proposal prepare"],
		["a request", { event_name: "workflow_dispatch" }, {}, "proposal prepare"],
		["a merged proposal", {}, release, "proposal checks prepare publish"],
		["a failed check", {}, { ...release, checks: failed }, "proposal checks"],
		["a failed lookup", {}, { ...release, proposal: failed }, "proposal"],
		["another branch", { ref: "refs/heads/other" }, release, ""],
		["an unprotected main", { ref_protected: false }, release, ""],
	])
		assert.equal(started(github, given), expected, event);
});

test("only protected main proposals and authentic merged drafts reach their own environments", () => {
	assert.deepEqual(workflow.permissions, {
		contents: "read",
		"pull-requests": "read",
		statuses: "read",
	});
	assert.deepEqual(workflow.concurrency, {
		group: `release-proposal-${expression("github.sha")}`,
		"cancel-in-progress": false,
	});
	const { proposal, prepare, publish } = workflow.jobs;
	assert.equal(proposal.environment, undefined);
	const number = expression("needs.proposal.outputs.number");
	const find = proposal.steps.find((s) => s.id === "find");
	assert.equal(find.if, expression("github.event_name == 'push'"));
	assert.equal(
		proposal.outputs.number,
		expression("steps.find.outputs.number"),
	);
	assert.equal(prepare.environment, "release-please");
	assert.equal(
		prepare.concurrency.group,
		`release-please-${expression("needs.proposal.outputs.number || 'proposals'")}`,
	);
	for (const step of prepare.steps.filter((step) => step.uses))
		assert.match(step.uses, /@[a-f0-9]{40}$/);
	const doppler = prepare.steps.find((s) => s.id === "credentials");
	assert.equal(
		doppler.with["doppler-token"],
		expression("secrets.DOPPLER_TOKEN"),
	);
	const app = prepare.steps.find((s) => s.id === "app");
	assert.equal(
		app.with["client-id"],
		expression("steps.credentials.outputs.GITHUB_APP_CLIENT_ID"),
	);
	assert.equal(
		app.with["private-key"],
		expression("steps.credentials.outputs.GITHUB_APP_PRIVATE_KEY"),
	);
	const install = prepare.steps.findIndex((s) => s.run?.includes("npm ci"));
	const local = prepare.steps.find((s) => s.id === "local");
	assert.equal(local.if, expression("needs.proposal.outputs.number != ''"));
	assert.equal(local.run, "bash xt/bin/verify-local-release-check");
	assert.deepEqual(local.env, {
		GH_TOKEN: expression("github.token"),
		SOURCE_SHA: expression("github.sha"),
		REPOSITORY_OWNER_ID: expression("github.repository_owner_id"),
	});
	const checkout = prepare.steps.findIndex((s) =>
		s.uses?.startsWith("actions/checkout@"),
	);
	assert.ok(
		checkout >= 0 &&
			checkout < prepare.steps.indexOf(local) &&
			prepare.steps.indexOf(local) < install &&
			install < prepare.steps.indexOf(doppler),
	);
	assert.match(prepare.steps[install].run, /--ignore-scripts/);
	const run = prepare.steps.find((s) => s.id === "prepare");
	assert.equal(run.env.PROPOSAL_NUMBER, number);
	assert.deepEqual(publish.permissions, {
		contents: "write",
		actions: "read",
		"pull-requests": "read",
		statuses: "read",
	});
	assert.equal(publish.uses, "./.github/workflows/publish-cpan.yml");
	for (const name of ["tag", "version", "source_sha", "release_id"]) {
		assert.equal(
			prepare.outputs[name],
			expression(`steps.prepare.outputs.${name}`),
		);
		assert.equal(
			publish.with[name],
			expression(`needs.prepare.outputs.${name}`),
		);
	}
});
