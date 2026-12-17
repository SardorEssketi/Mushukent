"""Unit tests for scripts/release/release.py (pure logic; no network, no server, any OS).
    python -m unittest discover -s scripts/release/tests -p "test_release_cli.py" -v
"""
from __future__ import annotations

import json
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import release  # noqa: E402

CHAIN = {"20261202_0038": "20261125_0037", "20261206_0039": "20261202_0038", "20261208_0040": "20261206_0039",
         "20261125_0037": None}


class MigrationTests(unittest.TestCase):
    def test_head_and_two_pending_migrations(self):
        self.assertEqual(release.head_of(CHAIN), "20261208_0040")
        self.assertEqual(release.pending(CHAIN, "20261202_0038", "20261208_0040"), ["20261206_0039", "20261208_0040"])
        self.assertEqual(release.pending(CHAIN, "20261208_0040", "20261208_0040"), [])

    def test_unknown_production_revision_refused(self):
        with self.assertRaises(release.CliError):
            release.pending(CHAIN, "20991231_9999", "20261208_0040")

    def test_two_heads_refused(self):
        with self.assertRaises(release.CliError):
            release.head_of({**CHAIN, "20261209_0041": "20261206_0039"})

    def test_sql_classification(self):
        self.assertTrue(release.NON_ADDITIVE.search("ALTER TABLE users DROP COLUMN phone;"))
        self.assertTrue(release.NON_ADDITIVE.search("ALTER TABLE x ALTER COLUMN y TYPE bigint;"))
        self.assertFalse(release.NON_ADDITIVE.search("CREATE TABLE t (id uuid NOT NULL);\nCREATE INDEX i ON t (id);"))
        self.assertEqual(len(release.DATA_CHANGING.findall("UPDATE users SET a = 1;\n  UPDATE x SET b = 2;")), 2)


class PlanTests(unittest.TestCase):
    def test_env_names_ignore_comments_and_values(self):
        text = "# COMMENTED=1\nAPP_ENV=production\nexport R2_BUCKET=x\nJWT_SECRET_KEY=secret=with=equals\n"
        self.assertEqual(release.env_names(text), ["APP_ENV", "JWT_SECRET_KEY", "R2_BUCKET"])

    def test_required_env_leaves_out_optional_and_overlay_names(self):
        files = {".env.example": "APP_ENV=production\nAPP_RELEASE=dev\nFORUM_CHAT_URL=\nJWT_SECRET_KEY=x\n",
                 "scripts/release/env-optional.txt": "# comment\nFORUM_CHAT_URL\n"}
        with mock.patch.object(release, "git_show", lambda sha, path: files[path]):
            # APP_RELEASE comes from the overlay: shared/.env never has it after the bootstrap
            self.assertEqual(release.required_env("b" * 40), ["APP_ENV", "JWT_SECRET_KEY"])

    def test_plan_id_changes_with_any_field(self):
        plan = release.base_plan("b" * 40, ["backend", "web"], "batch2", ["APP_ENV"], "20261208_0040")
        a = release.plan_id(plan)
        self.assertNotEqual(a, release.plan_id({**plan, "non_additive": True}))
        self.assertNotEqual(a, release.plan_id({**plan, "env_required": ["APP_ENV", "NEW"]}))
        self.assertEqual(set(plan), set(release.PLAN_FIELDS))

    def test_facts_fill_the_plan(self):
        plan = release.base_plan("b" * 40, ["backend"], "x", [], "20261208_0040")
        facts = {"backend_dir": "/opt/r/a", "backend_image": "mushukistan-backend:aaaaaaa", "nginx_dir": "/opt/r/w",
                 "web_dir": "/opt/r/w/frontend/build/web", "served_main_js": "1" * 64, "alembic": "20261202_0038",
                 "shared_env": "absent"}
        done = release.complete_with_facts(plan, facts, CHAIN)
        self.assertTrue(done["bootstrap"])
        self.assertEqual(done["migrations"], ["20261206_0039", "20261208_0040"])
        self.assertEqual(done["base"]["backend_image"], "mushukistan-backend:aaaaaaa")

    def test_web_only_plan_has_no_migrations(self):
        plan = release.base_plan("b" * 40, ["web"], "x", [], "20261208_0040")
        done = release.complete_with_facts(plan, {"alembic": "20261202_0038", "shared_env": "present"}, CHAIN)
        self.assertEqual((done["migrations"], done["alembic_to"], done["bootstrap"]), ([], "20261202_0038", False))

    def test_facts_parsing(self):
        log = ["FACT alembic=20261202_0038", "PASS  x", "FACT web_dir=/a=b"]
        self.assertEqual(release.facts(log), {"alembic": "20261202_0038", "web_dir": "/a=b"})


class RecordTests(unittest.TestCase):
    def test_public_record_holds_no_private_details(self):
        plan = release.base_plan("b" * 40, ["backend", "web"], "batch2", ["APP_ENV"], "20261208_0040")
        plan.update(alembic_from="20261202_0038", migrations=["20261206_0039", "20261208_0040"])
        rec = {"result": "RELEASED 20261211-bbbbbbb-batch2", "started_utc": "2026-12-11T10:00:00Z",
               "finished_utc": "2026-12-11T10:09:00Z", "alembic_before": "20261202_0038", "alembic_after": "20261208_0040",
               "backup": {"file": "/root/mushukistan-backups/mushukistan-20261211-100001-pre-release-bbbbbbb.dump",
                          "sha256": "f" * 64, "entries": "290"},
               "previous": {"backend_dir": "/opt/mushukistan-releases/20261206-9923542-batch1-az01-backend",
                            "nginx_dir": "/opt/mushukistan-releases/20261208-9923542-batch1-az01-web",
                            "backend_image": "mushukistan-backend:9923542", "served_main_js": "c" * 64},
               "served_main_js": "d" * 64, "containers_before": ["mushukistan-db abec3ea78cd5"],
               "containers_after": ["mushukistan-db abec3ea78cd5"], "log": "/root/mushukistan-release-logs/x.log",
               "checks": [{"status": "PASS", "name": "API health", "detail": ""},
                          {"status": "WARN", "name": "memory available", "detail": "200 MB (low)"}]}
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(release, "REPO", Path(tmp)):
            release.write_docs(plan, "a" * 64, rec, {})
            public = next((Path(tmp) / "docs" / "releases").glob("*.md")).read_text(encoding="utf-8")
            private = next((Path(tmp) / "release" / "plans").glob("*.private.md")).read_text(encoding="utf-8")
        for secret in ("abec3ea78cd5", "/root/", "/opt/", "mushukistan-backups", "f" * 64, "290"):
            self.assertNotIn(secret, public)
        self.assertIn("VERIFIED: API health", public)
        self.assertIn("20261202_0038 -> 20261208_0040", public)
        self.assertIn("abec3ea78cd5", private)   # container ids and paths stay in the gitignored notes

    def test_record_extraction_from_broker_output(self):
        log = ["x", "RECORD-BEGIN", json.dumps({"result": "RELEASED x"}), "RECORD-END", "RESULT: RELEASED x"]
        self.assertEqual(release.extract_record(log)["result"], "RELEASED x")
        self.assertIsNone(release.extract_record(["RESULT: x"]))


class RemoteCommandTests(unittest.TestCase):
    """The server's shell parses what ssh sends: every argument must arrive unchanged (2026-12-16 rollback:
    an unquoted `s/\r$//` arrived as `s/r$//` and cut the final "r" of `notification-worker`)."""

    WORDS = ["s/\\r$//", "notification-worker", "a b", "it's", "$HOME", "&&", "x;y", "*", ""]

    def test_round_trip_through_shell_parsing(self):
        self.assertEqual(shlex.split(release.remote_command(*self.WORDS)), self.WORDS)

    @unittest.skipUnless(shutil.which("sh"), "needs a POSIX sh")
    def test_round_trip_through_a_real_shell(self):
        out = subprocess.run(["sh", "-c", release.remote_command("printf", "%s\\n", *self.WORDS[:-1])],
                             capture_output=True, check=True).stdout.decode()
        self.assertEqual(out.split("\n")[:-1], self.WORDS[:-1])

    def test_root_ssh_sends_one_quoted_command(self):
        settings = {"MUSHUKISTAN_SSH_TARGET": "root@example.invalid", "MUSHUKISTAN_ROOT_KEY": "k"}
        argv = release.root_ssh(settings, "sed", "-i", "s/\\r$//", "f")
        self.assertEqual(argv[-2], "root@example.invalid")
        self.assertEqual(shlex.split(argv[-1]), ["sed", "-i", "s/\\r$//", "f"])

    def test_run_command_is_plain_arguments(self):
        argv = release.remote_run_argv("/in/r", "p.plan.json", "ab" * 32, "r.tar.gz", "img.tar.gz")
        self.assertEqual(argv[:3], ["bash", "/in/r/release.sh", "run"])
        self.assertNotIn("&&", argv)
        self.assertNotIn("sed", argv)
        self.assertEqual(argv[-2:], ["--image", "/in/r/img.tar.gz"])
        self.assertNotIn("--image", release.remote_run_argv("/in/r", "p", "ab" * 32, "r.tar.gz", None))

    def test_uploaded_release_sh_has_lf_line_ends(self):
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / "src"; src.mkdir()
            (src / "release.sh").write_bytes(b"a notification-worker\r\nb\r\n")
            out = release.lf_copy(src / "release.sh", Path(tmp))
            self.assertEqual(out.name, "release.sh")
            self.assertEqual(out.read_bytes(), b"a notification-worker\nb\n")


if __name__ == "__main__":
    unittest.main()
