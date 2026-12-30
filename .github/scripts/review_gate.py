"""Trusted, non-model steps of the Lift Signal review workflow. Python stdlib + gh."""
import json
import os
import re
import subprocess
import sys
from pathlib import Path

BOT = "github-actions[bot]"
HOLD = "needs-rob"
FIX = "needs-codex"
PASS = "review-passed"
REPO = os.environ.get("GITHUB_REPOSITORY", "")
CI_PATH = ".github/workflows/ci.yml"


def api(path, *args):
    result = subprocess.check_output(["gh", "api", f"repos/{REPO}/{path}", *args])
    return json.loads(result) if result else None


def pages(path):
    return [item for page in api(f"{path}?per_page=100", "--paginate", "--slurp") for item in page]


def status(sha, state, description):
    url = f"{os.environ['GITHUB_SERVER_URL']}/{REPO}/actions/runs/{os.environ['GITHUB_RUN_ID']}"
    api(f"statuses/{sha}", "-f", f"state={state}", "-f", "context=Claude verdict",
        "-f", f"description={description}", "-f", f"target_url={url}")
    print(f"Claude verdict: {state} ({description})")


def same_repo(pr):
    return (pr["state"] == "open" and not pr["draft"]
            and pr["base"]["repo"]["full_name"] == REPO
            and (pr["head"]["repo"] or {}).get("full_name") == REPO)


def resolve(event):
    if "workflow_run" not in event:
        number = int(event["inputs"]["pr"])
        pr = api(f"pulls/{number}")
        if not same_repo(pr):
            raise ValueError("Expected an open, non-draft PR within this repository")
        return pr
    run = event["workflow_run"]
    if (run["event"] != "pull_request" or run.get("path", CI_PATH) != CI_PATH
            or (run["head_repository"] or {}).get("full_name") != REPO):
        return None
    # A commit can be contained in many branches of a stack. Only its tip counts.
    candidates = [pr for pr in pages("pulls") if same_repo(pr)
                  and pr["head"]["sha"] == run["head_sha"] and pr["head"]["ref"] == run["head_branch"]]
    if len(candidates) > 1:
        raise ValueError("Ambiguous PR head")
    return api(f"pulls/{candidates[0]['number']}") if candidates else None


def ci_run(pr):
    sha = pr["head"]["sha"]
    runs = api(f"actions/workflows/ci.yml/runs?event=pull_request&head_sha={sha}&per_page=100")
    matching = [run for run in runs["workflow_runs"] if run["head_sha"] == sha
                and run["head_branch"] == pr["head"]["ref"] and run["event"] == "pull_request"
                and run["path"] == CI_PATH and (run["head_repository"] or {}).get("full_name") == REPO]
    if not matching:
        return "", "missing"
    run = max(matching, key=lambda r: r["id"])
    key = f"{run['id']}.{run['run_attempt']}"
    if run["status"] != "completed":
        return key, "pending"
    jobs = api(f"actions/runs/{run['id']}/jobs")["jobs"]
    checks = [j["conclusion"] for j in jobs if j["name"] == "core-checks" and j["head_sha"] == sha]
    if run["conclusion"] == "success" and checks == ["success"]:
        return key, "success"
    return key, "failure"


def labels(item):
    return {label["name"] for label in item["labels"]}


def human_hold(events, present):
    """Only a bot's own hold can expire. A bot cannot release a person's hold."""
    held = applied = False
    for event in sorted(events, key=lambda e: e["id"]):
        if event["event"] not in ("labeled", "unlabeled") or (event.get("label") or {}).get("name") != HOLD:
            continue
        actor = event.get("actor") or {}
        applied = event["event"] == "labeled"
        if applied:
            if actor.get("login") != BOT or actor.get("type") != "Bot":
                held = True
        elif actor.get("type") == "User" and actor.get("login") == REPO.split("/")[0]:
            held = False
    return held or present != applied


def protected(pr, files):
    if len(files) != pr["changed_files"]:
        raise ValueError("Incomplete PR file list")
    return any(path in ("CLAUDE.md", "AGENTS.md") or path.startswith(".github/")
               for f in files for path in (f["filename"], f.get("previous_filename", "")))


def linked_issues(body):
    repo = re.escape(REPO)
    closing = rf"\b(?:close[sd]?|fix(?:es|ed)?|resolve[sd]?):?\s+(?:(?:{repo})?#|https://github\.com/{repo}/issues/)(\d+)\b"
    return sorted({int(number) for number in re.findall(closing, body or "", re.I)})


def hold_reason(pr):
    number = pr["number"]
    if protected(pr, pages(f"pulls/{number}/files")):
        return "Protected review rules"
    if human_hold(pages(f"issues/{number}/events"), HOLD in labels(pr)):
        return "Owner hold on PR or inconsistent label history"
    for issue in linked_issues(pr["body"]):
        if HOLD in labels(api(f"issues/{issue}")):
            return f"Owner hold on issue #{issue}"
    return ""


def bot_reviews(pr):
    return [r for r in pages(f"pulls/{pr['number']}/reviews")
            if r["commit_id"] == pr["head"]["sha"] and r["user"]["login"] == BOT
            and r["user"]["type"] == "Bot" and r["state"] == "COMMENTED"]


def decision(ci, completed, hold, reviews):
    if hold:
        return HOLD, hold
    if ci != "success":
        return FIX, f"Core checks: {ci}"
    if not completed or len(reviews) != 1:
        return FIX, "Expected one fresh, completed Claude review"
    line = (reviews[0]["body"] or "").partition("\n")[0].rstrip("\r")
    return {
        "**Verdict: PASS**": (PASS, "Independent review passed"),
        "**Verdict: CHANGES REQUESTED**": (FIX, "Changes requested"),
        "**Verdict: NEEDS ROB**": (HOLD, "Reserved decision"),
    }.get(line, (FIX, "No exact verdict on this commit"))


def prepare(event):
    pr = resolve(event)
    if not pr:
        print("No current same-repository PR for this CI run")
        return
    number, sha = pr["number"], pr["head"]["sha"]
    run = event.get("workflow_run")
    key, ci = ci_run(pr)
    if run and (not same_repo(pr) or sha != run["head_sha"] or pr["head"]["ref"] != run["head_branch"]
                or key != f"{run['id']}.{run['run_attempt']}"):
        print("CI run superseded")
        return
    status(sha, "pending", "Checking CI and independent review")
    for label in labels(pr) & {FIX, PASS}:
        api(f"issues/{number}/labels/{label}", "-X", "DELETE")
    outputs = dict(pr=number, sha=sha, base=pr["base"]["sha"], ci=ci, run=key,
                   issues=json.dumps(linked_issues(pr["body"])),
                   hold=hold_reason(pr) or "none", before=",".join(str(r["id"]) for r in bot_reviews(pr)))
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        for name, value in outputs.items():
            print(f"{name}={value}", file=output)


def publish():
    number, sha = int(os.environ["PR"]), os.environ["SHA"]
    pr = api(f"pulls/{number}")
    if not same_repo(pr) or pr["head"]["sha"] != sha:
        print("PR closed or superseded, leaving its current labels alone")
        return
    key, ci = ci_run(pr)
    if (key != os.environ["CI_RUN"] or pr["base"]["sha"] != os.environ["BASE"]
            or linked_issues(pr["body"]) != json.loads(os.environ["ISSUES"])):
        status(sha, "failure", "CI, base or linked issues changed, review again")
        return
    before = os.environ["BEFORE"].split(",")
    reviews = [r for r in bot_reviews(pr) if str(r["id"]) not in before]
    outcome, reason = decision(ci, os.environ["REVIEW_RESULT"] == "success", hold_reason(pr), reviews)
    if outcome == PASS and pr.get("mergeable") is not True:
        outcome, reason = FIX, "Resolve conflicts or wait for GitHub to confirm mergeability"
    if outcome == PASS and FIX in labels(pr):
        outcome, reason = FIX, "Changes requested during review"
    if outcome == PASS and HOLD in labels(pr):
        # Only after a fresh PASS and a live check that this was our own label.
        api(f"issues/{number}/labels/{HOLD}", "-X", "DELETE")
    api(f"issues/{number}/labels", "-f", f"labels[]={outcome}")
    state = "failure"
    if outcome == PASS:
        current = api(f"pulls/{number}")
        if (same_repo(current) and current.get("mergeable") is True
                and current["head"]["sha"] == sha and current["base"]["sha"] == os.environ["BASE"]
                and linked_issues(current["body"]) == linked_issues(pr["body"])
                and not labels(current) & {HOLD, FIX} and PASS in labels(current) and not hold_reason(current)):
            state = "success"
        else:
            reason = "PR or holds changed, review again"
    status(sha, state, reason)


if __name__ == "__main__":
    if sys.argv[1] == "prepare":
        prepare(json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text()))
    elif sys.argv[1] == "publish":
        publish()
    else:
        raise SystemExit("Expected prepare or publish")
