const preferred = ["codex", "claude", "agy", "opencode"];

function isVisible(id) {
    return id !== "devin" && id !== "copilot";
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
    if (/^(monthly( allowance)?|30-day)$/i.test(label))
        return "Mo";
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
        // Codex puts model-specific bucket names in title alongside generic labels.
        const title = clean(limit.title);
        const label = (id === "codex" && title) || clean(limit.label) || title || "Limit";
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
