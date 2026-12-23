#!/usr/bin/env python3
"""Writes docs/sample-state.json: made-up repositories for the README's pictures."""
import json, pathlib

NOW = 800_000_000.0  # seconds since 2001, as Swift writes a date
state = dict(version=1, at=NOW, choices={}, runs={}, jobs={}, runners={}, usual={}, limit=5000, remaining=4700, resetAt=NOW + 1800)
ids = iter(range(1, 999))


def held(value):
    return dict(at=NOW, value=value)


def repo(name, runners, jobs, finished=()):
    """jobs: (workflow, job, status, minutes since it began to run or wait, usual minutes, step, label)"""
    runs = []
    for workflow, job, status, ago, usual, step, label in jobs:
        run = next(ids)
        url = f"https://github.com/{name}/actions/runs/{run}"
        began = NOW - ago * 60
        runs.append(dict(id=run, workflow=workflow, status="in_progress" if status == "in_progress" else "queued", conclusion="", branch="main" if run % 2 else "feat/search", url=url, createdAt=began, startedAt=began, updatedAt=began))
        state["jobs"][f"{name}/{run}"] = held([dict(id=run, name=job, status=status, conclusion="", step=step, url=url, labels=[label], createdAt=began, startedAt=began)])
        if usual:
            state["usual"].setdefault(f"{name}/{workflow}", dict(at=NOW, minutes={}))["minutes"][job] = usual
    for workflow, conclusion, ago in finished:
        run = next(ids)
        ended = NOW - ago * 60
        runs.append(dict(id=run, workflow=workflow, status="completed", conclusion=conclusion, branch="main", url=f"https://github.com/{name}/actions/runs/{run}", createdAt=ended, startedAt=ended, updatedAt=ended))
    state["runs"][name] = held(runs)
    state["runners"][name] = held([dict(name=f"box-{at}", isOnline=is_online, labels=["self-hosted", "box"]) for at, is_online in enumerate(runners)])


repo("pondside/api", [True], [
    ("Deploy", "build", "in_progress", 5, 9, "Build the image", "box"),
    ("Deploy", "ship", "queued", 3, 3, "", "box"),
    ("Tests", "unit", "queued", 2, 5, "", "box"),
], [("Tests", "success", 4)])
repo("pondside/web", [True, True], [
    ("Pull request", "test", "in_progress", 2, 6, "Run tests", "box"),
    ("Pull request", "lint", "in_progress", 1, 3, "ESLint", "box"),
    ("Pull request", "preview", "queued", 1, 4, "", "box"),
    ("Pull request", "e2e", "queued", 1, 7, "", "box"),
], [("Pull request", "failure", 11)])
repo("pondside/mobile", [], [
    ("Release", "ios", "in_progress", 7, 12, "Archive", "macos-15"),
    ("Release", "android", "in_progress", 7, 10, "Assemble", "ubuntu-latest"),
])
repo("pondside/docs", [], [("Publish", "pages", "waiting", 6, 2, "", "ubuntu-latest")], [("Links", "success", 18)])
state["choices"]["user/repos"] = held([dict(name=f"pondside/{name}", isArchived=False) for name in ["api", "web", "mobile", "docs", "design-tokens", "feather", "infra", "nest", "reeds", "website"]])
out = pathlib.Path(__file__).parent.parent / "docs" / "sample-state.json"
out.write_text(json.dumps(state, indent=1) + "\n")
