"""Run isolated seeded simulations, independent of a particular game's schema."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import subprocess


def trials(executable, arguments, jobs=2, timeout=600):
    """Return results in input order even when shorter trials finish first."""
    if jobs < 1 or jobs > 32:
        raise ValueError("workers must be in 1..32")

    def run(args):
        command = [str(Path(executable).resolve()), *map(str, args)]
        process = subprocess.run(command, check=True, stdout=subprocess.PIPE, timeout=timeout)
        return json.loads(process.stdout)

    with ThreadPoolExecutor(max_workers=jobs) as pool:
        yield from pool.map(run, arguments)


def total(rows):
    """Combine counters with identical shapes. Pass identifiers separately."""
    items = list(rows)
    first = items[0]
    if isinstance(first, dict):
        if any(row.keys() != first.keys() for row in items):
            raise ValueError("counter keys changed")
        return {name: total(row[name] for row in items) for name in first}
    if isinstance(first, list):
        if any(len(row) != len(first) for row in items):
            raise ValueError("counter dimensions changed")
        return [total(column) for column in zip(*items)]
    return sum(items)
