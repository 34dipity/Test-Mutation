"use strict";
const assert = require("node:assert/strict");
const { test } = require("node:test");
const { prepare, githubService } = require("./run.cjs");
const good = "a".repeat(40);
test("an ordinary push and a manual request on main only prepare proposals", async () => {
	let proposals = 0,
		waiting = [];
	const calls = [];
	const manifest = {
		createPullRequests: async () => {
			calls.push("update the proposals");
			proposals++;
		},
		buildReleases: async () => {
			calls.push("read the waiting releases");
			return waiting;
		},
	};
	const main = { ref: "refs/heads/main", source: good };
	for (const name of ["push", "workflow_dispatch"]) {
		calls.length = 0;
		waiting = [];
		assert.equal(await prepare({ name, ...main }, manifest), undefined);
		assert.deepEqual(calls, [
			"read the waiting releases",
			"update the proposals",
		]);
		waiting = [{ tag: "v0.1.0" }];
		assert.equal(await prepare({ name, ...main }, manifest), undefined);
	}
	assert.equal(proposals, 2, "a merged proposal waits for its release");
	for (const ref of ["refs/heads/work", "refs/tags/v0.1.0"]) {
		await assert.rejects(
			prepare({ name: "workflow_dispatch", ref, source: good }, manifest),
			/main/,
		);
	}
	await assert.rejects(
		prepare(
			{ name: "schedule", ref: "refs/heads/main", source: good },
			manifest,
		),
		/event/,
	);
	assert.equal(proposals, 2);
});
const pull = {
	number: 66,
	merged: true,
	state: "closed",
	merge_commit_sha: good,
	user: { id: 1234, type: "Bot", login: "release-please[bot]" },
	head: {
		ref: "release-please--branches--main",
		repo: { full_name: "home/distribution" },
	},
	base: { ref: "main", repo: { full_name: "home/distribution" } },
};
test("the number of a merged proposal selects the pull request whose release the push prepares", async () => {
	const event = {
		name: "push",
		ref: "refs/heads/main",
		source: good,
		slug: "release-please",
		repository: "home/distribution",
		proposal: "66",
	};
	const manifest = {
		createPullRequests: async () =>
			assert.fail("a release push prepares no other proposal"),
	};
	const service = {
		pull: async (number) => {
			assert.equal(number, "66");
			return pull;
		},
		botId: async () => 1234,
		versions: async () => ["0.1.0", "0.1.1"],
		tagSha: async () => good,
		findRelease: async () => ({
			id: 9,
			author: { id: 1234, type: "Bot" },
			tag_name: "v0.1.1",
			draft: true,
			prerelease: false,
			target_commitish: good,
		}),
		tagged: async () => {},
	};
	assert.deepEqual(await prepare(event, manifest, service), {
		source_sha: good,
		tag: "v0.1.1",
		release_id: "9",
		version: "0.001001",
	});
	const open = { ...service, pull: async () => ({ ...pull, merged: false }) };
	await assert.rejects(prepare(event, manifest, open), /merged release/);
});
test("the GitHub adapter loads the pull request with the number of the proposal", async () => {
	const octokit = {
		pulls: {
			get: async (request) => {
				assert.deepEqual(request, {
					owner: "home",
					repo: "distribution",
					pull_number: "66",
				});
				return { data: pull };
			},
		},
	};
	const service = githubService(
		{
			repository: { owner: "home", repo: "distribution" },
			getGitHubApi: () => ({ octokit }),
		},
		{},
	);
	assert.equal(typeof service.pull, "function");
	assert.equal(await service.pull("66"), pull);
});
test("the GitHub adapter reads exact parent and candidate manifests, release pages, and lightweight tags", async () => {
	const old = "b".repeat(40);
	const files = [];
	const data = {
		id: 9,
		tag_name: "v0.1.1",
		draft: true,
		target_commitish: good,
		prerelease: false,
	};
	const octokit = {
		repos: {
			getCommit: async ({ ref }) => {
				assert.equal(ref, good);
				return { data: { parents: [{ sha: old }] } };
			},
			listReleases: () => {},
			getRelease: async ({ release_id }) => {
				assert.equal(release_id, 9);
				return { data };
			},
		},
		git: {
			getRef: async ({ ref }) => {
				assert.equal(ref, "tags/v0.1.1");
				return { data: { object: { type: "commit", sha: good } } };
			},
		},
		paginate: {
			async *iterator() {
				yield { data: [{ id: 7, tag_name: "v0.1.0" }] };
				yield { data: [data] };
			},
		},
	};
	const api = {
		repository: { owner: "home", repo: "distribution" },
		getGitHubApi: () => ({ octokit }),
		getFileJson: async (file, ref) => {
			files.push([file, ref]);
			return { ".": ref === old ? "0.1.0" : "0.1.1" };
		},
		createRelease: async (c, opt) => {
			assert.deepEqual(opt, { draft: true, forceTag: true });
			assert.equal(c.sha, good);
			return { id: 9 };
		},
	};
	const svc = githubService(api, { buildReleases: async () => [] });
	assert.deepEqual(await svc.versions(good), ["0.1.0", "0.1.1"]);
	assert.deepEqual(
		files.map((f) => f[0]),
		[".release-please-manifest.json", ".release-please-manifest.json"],
	);
	assert.equal(await svc.tagSha("v0.1.1"), good);
	assert.equal(await svc.findRelease("v0.1.1"), data);
	assert.equal(await svc.create({ sha: good }), data);
	octokit.git.getRef = async () => {
		throw Object.assign(new Error("missing"), { status: 404 });
	};
	assert.equal(await svc.tagSha("v0.1.1"), undefined);
	octokit.git.getRef = async () => {
		throw Object.assign(new Error("denied"), { status: 403 });
	};
	await assert.rejects(svc.tagSha("v0.1.1"), /denied/);
});
