import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const source = new URL("../quickshell/caelestia/modules/utilities/cards/AgentUsage.js", import.meta.url);
const usage = {};
vm.runInNewContext(readFileSync(source, "utf8"), usage);

function parse(id, limits, extra = {}) {
    return structuredClone(usage.parse(id, JSON.stringify({ limits, ...extra })));
}

test("keeps zero and stale data while separating credits", () => {
    const resetsAt = "2027-03-01T00:00:00Z";
    const provider = parse("devin", [
        { label: "Daily", percent: 0, resetsAt },
        { label: "Weekly", percent: 0.4 },
        { label: "Prompt credits", percent: 1 },
        { label: "Flow credits", percent: 0 }
    ], { name: "Devin", limitsStale: true });
    assert.deepEqual(provider, {
        id: "devin", name: "Devin", stale: true,
        primary: [{ label: "1d", percent: 0, resetsAt }, { label: "7d", percent: 0.4, resetsAt: "" }],
        secondary: [{ label: "Prompt", percent: 1, resetsAt: "" }, { label: "Flow", percent: 0, resetsAt: "" }]
    });
    const credits = parse("devin", [{ label: "Flex credits", percent: 0 }]);
    assert.equal(credits.primary[0].label, "Flex");
    assert.deepEqual(credits.secondary, []);
});

test("normalizes known windows without conflating model-specific quotas", () => {
    const labels = ["Session (5-hour)", "Rolling (5h)", "5h window", "Weekly (7-day)", "Monthly allowance", "Monthly"];
    const limits = labels.map(label => ({ label, percent: 0.5 }));
    limits.push({ label: "Weekly (7-day)", title: "Model A Weekly", percent: 0.2 });
    assert.deepEqual(parse("codex", limits).primary.map(m => m.label), ["5h", "5h", "5h", "7d", "Mo", "Mo", "Model A Weekly"]);
});

test("ignores malformed entries and treats percent as a fraction of quota used", () => {
    for (const input of ["{", "null", "{}", '{"limits":[{"percent":1e999}]}'])
        assert.equal(usage.parse("x", input), null);
    const invalid = [null, {}, { percent: false }, { percent: null }, { percent: "0" }];
    assert.equal(parse("x", invalid), null);
    const mixed = parse("x", [...invalid, { percent: 1.2 }, { percent: -0.2 }]);
    assert.deepEqual(mixed.primary.map(m => m.percent), [1, 0]);
});

test("prioritizes known agents without filtering additional providers", () => {
    const ids = ["z", "devin", "opencode", "agy", "a", "claude", "codex", "copilot"];
    const providers = ids.map(id => parse(id, [{ percent: 0 }]));
    assert.deepEqual(providers.sort(usage.compare).map(p => p.id),
        ["codex", "claude", "agy", "opencode", "a", "copilot", "devin", "z"]);
});

test("hides only the Devin and Copilot collectors from Utilities", () => {
    const ids = ["codex", "devin", "claude", "agy", "copilot", "opencode", "new-agent"];
    assert.deepEqual(ids.filter(usage.isVisible), ["codex", "claude", "agy", "opencode", "new-agent"]);
});
