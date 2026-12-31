"""Offline workflow tests. No credentials or GitHub calls."""
import os
import tempfile
import unittest
from copy import deepcopy
from pathlib import Path
from unittest.mock import patch

import review_gate as gate

REPO = "owner/project"
SHA = "a" * 40
BOT = {"login": gate.BOT, "type": "Bot"}
OWNER = {"login": "owner", "type": "User"}


def event(number, actor=BOT, action="labeled"):
    return {"id": number, "actor": actor, "event": action, "label": {"name": gate.HOLD}}


def review(number, verdict="PASS", **fields):
    return dict({"id": number, "state": "COMMENTED", "user": BOT, "commit_id": SHA,
                 "body": f"**Verdict: {verdict}**\nReviewed the current change."}, **fields)


class WorkflowTests(unittest.TestCase):
    def test_review_workflow_write_permissions(self):
        # Text check of the checked-in layout, not a YAML parser. The fake
        # API cannot catch a real 403 on PR labels. Use actionlint for syntax.
        path = Path(__file__).resolve().parents[1] / "workflows" / "claude-code-review.yml"
        workflow = path.read_text()
        self.assertIn("\npermissions: {}\n", workflow)
        for job in ("prepare", "review", "verdict"):
            block = workflow.split(f"\n  {job}:\n", 1)[1].split("\n    steps:", 1)[0]
            lines = block.split("\n    permissions:\n", 1)[1].splitlines()
            grants = {line.partition("#")[0].strip() for line in lines}
            writes = {line for line in grants if line.endswith(": write")}
            expected = {"pull-requests: write"}
            if job != "review":
                expected.add("statuses: write")
            self.assertEqual(writes, expected, job)
            self.assertIn("issues: read", grants, job)


class GateTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        env = {"GITHUB_OUTPUT": str(Path(tmp.name) / "out"), "GITHUB_SERVER_URL": "https://example.org",
               "GITHUB_RUN_ID": "100", "REVIEW_RESULT": "success", "BEFORE": ""}
        mocks = [patch.dict(os.environ, env), patch.object(gate, "REPO", REPO),
                 patch.object(gate, "api", self.fake_api)]
        for mock in mocks:
            mock.start()
            self.addCleanup(mock.stop)
        repo = {"full_name": REPO}
        self.pr = {"number": 1, "state": "open", "draft": False, "mergeable": True, "body": "", "labels": [],
                   "head": {"repo": repo, "ref": "topic", "sha": SHA}, "changed_files": 1,
                   "base": {"repo": repo, "ref": "main", "sha": "b" * 40}}
        self.run = {"id": 10, "run_attempt": 1, "event": "pull_request", "head_repository": repo,
                    "path": gate.CI_PATH, "head_sha": SHA, "head_branch": "topic",
                    "status": "completed", "conclusion": "success"}
        self.jobs = [{"name": "core-checks", "head_sha": SHA, "conclusion": "success"}]
        self.files = [{"filename": "Shared/Training.swift"}]
        self.events, self.reviews, self.states, self.deleted = [], [], [], []
        self.candidates = [self.pr]
        self.issues = {}

    def fake_api(self, path, *args):
        if path.startswith("statuses/"):
            self.assertEqual(path, f"statuses/{SHA}")
            self.states.append(args[1].split("=")[1])
            return
        if path.startswith("issues/1/labels"):
            adding = args[0] == "-f"
            name = args[1].split("=")[1] if adding else path.split("/")[-1]
            if adding:
                self.pr["labels"].append({"name": name})
            else:
                self.deleted.append(name)
                self.pr["labels"].remove({"name": name})
                if name == gate.HOLD:
                    self.events.append(event(100, BOT, "unlabeled"))
            return
        if path.startswith("actions/workflows/ci.yml/runs?"):
            return {"workflow_runs": [self.run]}
        if path == "actions/runs/10/jobs":
            return {"jobs": self.jobs}
        if path == "pulls/1":
            return deepcopy(self.pr)
        if path.startswith("issues/") and path.count("/") == 1:
            return self.issues[path]
        fixtures = {"pulls": self.candidates, "pulls/1/files": self.files, "pulls/1/reviews": self.reviews,
                    "issues/1/events": self.events}
        self.assertEqual(args, ("--paginate", "--slurp"))
        rows = fixtures[path.split("?")[0]]
        return [rows[:1], rows[1:]]

    def prepare(self):
        gate.prepare({"workflow_run": self.run.copy()})
        values = dict(line.split("=", 1) for line in Path(os.environ["GITHUB_OUTPUT"]).read_text().splitlines())
        os.environ.update(PR=values["pr"], SHA=values["sha"], BASE=values["base"],
                          CI_RUN=values["run"], BEFORE=values["before"], ISSUES=values["issues"])
        self.assertEqual(self.states[-1], "pending")

    def test_bot_hold_can_clear_only_with_fresh_pass(self):
        self.events = [event(1), event(2, OWNER, "unlabeled"), event(3)]
        self.pr["labels"] = [{"name": gate.HOLD}]
        self.reviews = [review(1, "NEEDS ROB")]
        self.prepare()
        self.reviews.append(review(2))
        gate.publish()
        self.assertEqual(self.states, ["pending", "success"])
        self.assertEqual(gate.labels(self.pr), {gate.PASS})
        self.assertEqual(self.deleted, [gate.HOLD])

    def test_incomplete_review_never_releases_bot_hold_despite_pass_text(self):
        self.events = [event(1)]
        self.pr["labels"] = [{"name": gate.HOLD}]
        self.prepare()
        self.reviews.append(review(1))
        os.environ["REVIEW_RESULT"] = "failure"
        gate.publish()
        self.assertEqual(self.states[-1], "failure")
        self.assertNotIn(gate.HOLD, self.deleted)
        self.assertIn(gate.HOLD, gate.labels(self.pr))

    def test_rework_then_pass_on_rereview(self):
        self.pr["labels"] = [{"name": gate.PASS}]
        self.prepare()
        self.reviews.append(review(1, "CHANGES REQUESTED"))
        gate.publish()
        self.assertEqual(gate.labels(self.pr), {gate.FIX})
        self.prepare()
        self.reviews.append(review(2))
        gate.publish()
        self.assertEqual(self.states, ["pending", "failure", "pending", "success"])
        self.assertEqual(gate.labels(self.pr), {gate.PASS})

    def test_human_hold_during_review(self):
        self.prepare()
        self.events.append(event(1, OWNER))
        self.pr["labels"] = [{"name": gate.HOLD}]
        self.reviews.append(review(1))
        gate.publish()
        self.assertEqual(self.states[-1], "failure")
        self.assertNotIn(gate.HOLD, self.deleted)

    def test_hold_history_is_conservative(self):
        self.assertTrue(gate.human_hold([event(1, OWNER), event(2, BOT, "unlabeled")], False))
        self.assertTrue(gate.human_hold([event(1, None)], True))
        self.assertTrue(gate.human_hold([event(1, OWNER), event(2, BOT, "unlabeled"), event(3)], True))
        self.assertTrue(gate.human_hold([], True))
        self.assertTrue(gate.human_hold([event(1)], False))
        self.assertFalse(gate.human_hold([event(2, OWNER, "unlabeled"), event(1, OWNER)], False))

    def test_any_linked_issue_can_block(self):
        self.pr["body"] = "Closes #2\nFixes: owner/project#7\nResolves https://github.com/owner/project/issues/18"
        self.assertEqual(gate.linked_issues(self.pr["body"]), [2, 7, 18])
        self.issues = {f"issues/{n}": {"labels": []} for n in (2, 7, 18)}
        self.prepare()
        self.issues["issues/7"]["labels"].append({"name": gate.HOLD})
        self.reviews.append(review(1))
        gate.publish()
        self.assertEqual(self.states[-1], "failure")

    def test_changed_issue_or_base_needs_a_new_review(self):
        self.prepare()
        self.pr["body"] = "Closes #7"
        self.reviews.append(review(1))
        gate.publish()
        self.assertEqual(self.states[-1], "failure")
        self.pr["body"] = ""
        self.pr["base"]["sha"] = "new"
        gate.publish()
        self.assertEqual(self.states[-1], "failure")

    def test_conflict_or_unknown_mergeability_blocks(self):
        self.prepare()
        self.reviews.append(review(1))
        for value in (False, None):
            self.pr.update(mergeable=value, labels=[])
            gate.publish()
            self.assertEqual(self.states[-1], "failure")
            self.assertEqual(gate.labels(self.pr), {gate.FIX})

    def test_failed_build_skips_review_and_returns_to_codex(self):
        self.jobs[0]["conclusion"] = self.run["conclusion"] = "failure"
        self.prepare()
        os.environ["REVIEW_RESULT"] = "skipped"
        gate.publish()
        self.assertEqual(self.states[-1], "failure")
        self.assertEqual(gate.labels(self.pr), {gate.FIX})

    def test_protected_files_and_renames(self):
        for file in (".github/workflows/ci.yml", ".github/scripts/review_gate.py", "AGENTS.md", "CLAUDE.md"):
            self.assertTrue(gate.protected(self.pr, [{"filename": file}]))
            self.assertTrue(gate.protected(self.pr, [{"filename": "old", "previous_filename": file}]))
        with self.assertRaises(ValueError):
            gate.protected(self.pr, [])

    def test_protected_path_blocks_model_pass(self):
        self.files = [{"filename": "CLAUDE.md"}]
        self.prepare()
        self.reviews.append(review(1))
        gate.publish()
        self.assertEqual(self.states[-1], "failure")

    def test_stale_wrong_user_wrong_commit_and_dismissed_reviews_do_not_count(self):
        self.reviews = [review(1)]
        self.prepare()
        self.reviews.extend([review(2, user=OWNER), review(3, commit_id="other"), review(4, state="DISMISSED")])
        gate.publish()
        self.assertEqual(self.states[-1], "failure")

    def test_exact_verdict_and_completion(self):
        for ci, completed, reviews in [
            ("missing", True, [review(1)]), ("success", False, [review(1)]),
            ("success", True, [review(1), review(2)]), ("success", True, []),
            ("success", True, [review(1, body="**Verdict: PASS** but do not merge")])
        ]:
            self.assertEqual(gate.decision(ci, completed, "", reviews)[0], gate.FIX)
        self.assertEqual(gate.decision("success", True, "", [review(1, "NEEDS ROB")])[0], gate.HOLD)

    def test_only_latest_real_core_check(self):
        for jobs in ([], [dict(self.jobs[0], name="fake")], [dict(self.jobs[0], head_sha="old")],
                     [dict(self.jobs[0], conclusion="skipped")], self.jobs * 2):
            self.jobs = jobs
            self.assertNotEqual(gate.ci_run(self.pr)[1], "success")
        self.run["status"] = "in_progress"
        self.assertEqual(gate.ci_run(self.pr)[1], "pending")

    def test_changed_head_does_not_touch_new_labels(self):
        self.prepare()
        self.pr["head"]["sha"] = "new"
        self.reviews.append(review(1))
        gate.publish()
        self.assertEqual(self.states, ["pending"])
        self.assertEqual(gate.labels(self.pr), set())

    def test_superseded_ci_cannot_publish_success(self):
        self.prepare()
        self.run["run_attempt"] += 1
        self.reviews.append(review(1))
        gate.publish()
        self.assertEqual(self.states[-1], "failure")

    def test_stack_forks_and_manual_dispatch(self):
        self.candidates.append(dict(self.pr, number=2, head=dict(self.pr["head"], ref="other")))
        self.assertEqual(gate.resolve({"workflow_run": self.run})["number"], 1)
        self.assertEqual(gate.resolve({"inputs": {"pr": "1"}})["number"], 1)
        for changes in ({"head_repository": {"full_name": "fork/project"}}, {"head_sha": "other"},
                        {"event": "push"}, {"path": ".github/workflows/other.yml"}):
            self.assertIsNone(gate.resolve({"workflow_run": dict(self.run, **changes)}))
        self.candidates.append(dict(self.pr, number=3))
        with self.assertRaises(ValueError):
            gate.resolve({"workflow_run": self.run})
        self.pr["draft"] = True
        with self.assertRaises(ValueError):
            gate.resolve({"inputs": {"pr": "1"}})
