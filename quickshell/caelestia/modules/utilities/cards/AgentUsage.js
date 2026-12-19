const preferred = ["codex", "claude", "agy"];
const excluded = ["copilot", "devin", "opencode"];
const monthly = /\b(?:monthly|month|mo|30[ -]?d(?:ays?)?|720h)\b/i;

function isVisible(id) {
    return !excluded.includes(id);
}

function refreshCommand() {
    const command = ["omarchy", "agent", "usage", "update", "--limits-only"];
    for (const id of excluded)
        command.push("--except", id);
    return command;
}

function columns(provider) {
    return ["5h", "7d"].map(label => provider.primary.find(meter => meter.label === label) || null);
}

function extras(provider) {
    const shown = columns(provider);
    return provider.primary.filter(meter => !shown.includes(meter)).concat(provider.secondary);
}

function percentText(fraction) {
    if (fraction > 0 && fraction < 0.01)
        return "<1%";
    if (fraction > 0.99 && fraction < 1)
        return ">99%";
    return Math.round(fraction * 100) + "%";
}

function compare(a, b) {
    const ai = preferred.indexOf(a.id);
    const bi = preferred.indexOf(b.id);
    if (ai === bi)
        return a.name.localeCompare(b.name) || a.id.localeCompare(b.id);
    return ai < 0 ? 1 : bi < 0 ? -1 : ai - bi;
}

function shortLabel(label) {
    if (/^(session \(5-hour\)|rolling \(5h\)|5h( window)?|5-hour)$/i.test(label))
        return "5h";
    if (/^(daily|24h( window)?|1d)$/i.test(label))
        return "1d";
    if (/^(weekly( \(7-day\))?|7-day|7d)$/i.test(label))
        return "7d";
    return label.replace(/^(Prompt|Flow|Flex) credits?$/i, "$1");
}

function clean(value) {
    return typeof value === "string" ? value.trim() : "";
}

function parse(id, raw) {
    let data;
    try {
        data = JSON.parse(raw);
    } catch (error) {
        return null;
    }
    if (!data || !Array.isArray(data.limits))
        return null;

    const primary = [];
    const credits = [];
    for (const limit of data.limits) {
        if (!limit || !Number.isFinite(limit.percent))
            continue;
        const title = clean(limit.title);
        const rawLabel = clean(limit.label);
        if (monthly.test(rawLabel) || monthly.test(title))
            continue;
        // Codex puts model-specific bucket names in title alongside generic labels.
        const label = (id === "codex" && title) || rawLabel || title || "Limit";
        const meters = /\bcredits?\b/i.test(label) ? credits : primary;
        meters.push({
            label: shortLabel(label),
            percent: Math.max(0, Math.min(1, limit.percent)),
            resetsAt: clean(limit.resetsAt)
        });
    }
    if (!primary.length && !credits.length)
        return null;
    return {
        id,
        name: clean(data.name) || id,
        stale: data.limitsStale === true,
        primary: primary.length ? primary : credits,
        secondary: primary.length ? credits : []
    };
}
