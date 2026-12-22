"""Compare independent trials in matching environments. Lower is better."""
from math import isfinite
from statistics import median


def summarize(samples):
    if not samples:
        raise ValueError("no samples")
    columns = samples[0].keys()
    if not columns or any(row.keys() != columns for row in samples):
        raise ValueError("measurement set changed")
    for row in samples:
        if not all(isfinite(v) and v >= 0 for v in row.values()):
            raise ValueError("invalid measurement")
    return {k: median(s[k] for s in samples) for k in columns}


def compare(prior, current, budgets):
    """Require both a fractional increase and an absolute increase."""
    if prior["version"] != current["version"] or prior["scenario"] != current["scenario"]:
        raise ValueError("scenario, hardware, renderer or report format changed")
    baseline = summarize(prior["samples"])
    measured = summarize(current["samples"])
    if baseline.keys() != measured.keys() or baseline.keys() != budgets.keys():
        raise ValueError("baseline and measurement columns must match the budgets")
    checks = {}
    for key, (fraction, floor) in budgets.items():
        if not 0 <= fraction < float("inf") or not 0 <= floor < float("inf"):
            raise ValueError("invalid regression threshold")
        old, new = baseline[key], measured[key]
        tolerance = max(old * fraction, floor)
        checks[key] = dict(before=old, after=new, limit=old+tolerance, failed=new > old+tolerance)
    return checks
