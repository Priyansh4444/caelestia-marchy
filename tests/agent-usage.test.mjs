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
    const provider = parse("codex", limits);
    assert.deepEqual(provider.primary.map(m => m.label), ["5h", "5h", "5h", "7d", "Model A Weekly"]);
    assert.deepEqual(Array.from(usage.columns(provider)), [provider.primary[0], provider.primary[3]]);
    assert.deepEqual(Array.from(usage.extras(provider), m => m.label), ["5h", "5h", "Model A Weekly"]);
});

test("leaves missing windows blank and preserves a fully exhausted quota", () => {
    const provider = parse("agy", [{label: "Weekly", percent: 1}, {label: "Flow credits", percent: 0}]);
    assert.deepEqual(Array.from(usage.columns(provider)), [null, provider.primary[0]]);
    assert.deepEqual(Array.from(usage.extras(provider)), provider.secondary);
});

test("drops all monthly quotas including named buckets and credit limits", () => {
    for (const label of ["Monthly", "Mo", "Monthly allowance", "30-day", "30d", "Monthly credits", "720h"]) {
        assert.equal(parse("x", [{label, percent: 0.5}]), null);
        assert.equal(parse("codex", [{title: label, label: "Model A", percent: 1}]), null);
    }
});

test("distinguishes almost empty or full limits from exact endpoints", () => {
    assert.deepEqual([0, 0.0058, 0.01, 0.5, 0.99, 0.998, 1].map(usage.percentText),
        ["0%", "<1%", "1%", "50%", "99%", ">99%", "100%"]);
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
        ["codex", "claude", "agy", "a", "copilot", "devin", "opencode", "z"]);
});

test("Utilities hides and skips refreshing OpenCode, Devin and Copilot", () => {
    const ids = ["codex", "devin", "claude", "agy", "copilot", "opencode", "new-agent"];
    assert.deepEqual(ids.filter(usage.isVisible), ["codex", "claude", "agy", "new-agent"]);
    assert.deepEqual(Array.from(usage.refreshCommand()), ["omarchy", "agent", "usage", "update", "--limits-only",
        "--except", "copilot", "--except", "devin", "--except", "opencode"]);
});
