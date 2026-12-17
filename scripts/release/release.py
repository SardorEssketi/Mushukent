"""One command per Mushukistan release (runs on the operator machine; docs/DEPLOYMENT.md).

    release plan    --sha SHA [--backend] [--web] --label LABEL [--allow-non-additive]
                    [--client-id-from-live] [--skip-build --worktree DIR]
    release inspect --sha SHA [--backend] [--web]      read-only dry run without building anything
    release dry-run PLAN_ID                            read-only dry run of a saved plan
    release show    PLAN_ID
    release approve PLAN_ID                            OWNER, own terminal (signed approval, option A)
    release run     PLAN_ID [--via root|deploy]        executes the whole plan on the server
    release status | rollback RELEASE [--via root|deploy] | approve-rollback RELEASE (OWNER)
    release fetch-backup PLAN_ID                       copies the release's dump to release/backups (root)
    release record  PLAN_ID                            (re)writes docs/releases/<date>-<sha7>.md

PowerShell entry point: scripts/release.ps1. Settings: scripts/deploy/local.env (gitignored):
MUSHUKISTAN_SSH_TARGET + MUSHUKISTAN_ROOT_KEY for `--via root` (option C: the owner runs `run`),
MUSHUKISTAN_DEPLOY_TARGET + MUSHUKISTAN_DEPLOY_KEY for `--via deploy` (option A: the broker runs
the plan after the owner's signed approval). MUSHUKISTAN_RELEASE_VIA sets the default.

A plan is one canonical JSON file in release/plans/. Its SHA-256 is the plan id; the first 12 hex
characters are what the owner approves ("approve release <id>"). Every value that matters (commit,
artifacts, migrations, .env names, the live state it was made against) is inside, so any change
gives a new id.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import re
import secrets
import shlex
import subprocess
import tempfile
import sys
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
DEPLOY = REPO / "scripts" / "deploy"
sys.path[:0] = [str(DEPLOY), str(DEPLOY / "automation")]
import approval_schema as schema  # noqa: E402
import release_web as rw  # noqa: E402

REL_ROOT = "/opt/mushukistan-releases"
RELEASE_SH = HERE / "release.sh"
TEMPLATE = REPO / "infrastructure" / "docker-compose.notification-release.example.yml"
PLAN_FIELDS = ("format", "release", "commit", "environment", "scope", "artifact_sha256", "image_sha256",
               "main_dart_js_sha256", "alembic_from", "alembic_to", "migrations", "non_additive",
               "env_required", "bootstrap", "base", "created_at")
# Statements a code rollback cannot survive (the old backend would break or data is gone).
NON_ADDITIVE = re.compile(r"DROP TABLE|DROP COLUMN|RENAME|ALTER COLUMN [^;]* TYPE|SET NOT NULL|TRUNCATE|DELETE FROM|DROP TYPE",
                          re.IGNORECASE)
DATA_CHANGING = re.compile(r"^\s*(UPDATE|INSERT INTO)\b", re.IGNORECASE | re.MULTILINE)
FAKE_SHA = "0" * 64


class CliError(Exception):
    pass


def canonical(doc: dict) -> bytes:
    return json.dumps(doc, sort_keys=True, separators=(",", ":"), ensure_ascii=True).encode("ascii")


def plan_id(plan: dict) -> str:
    return hashlib.sha256(canonical(plan)).hexdigest()


def plans_dir() -> Path:
    d = REPO / "release" / "plans"
    d.mkdir(parents=True, exist_ok=True)
    return d


def load_plan(pid: str) -> tuple[dict, Path]:
    if not re.fullmatch(r"[0-9a-f]{12,64}", pid):
        raise CliError("plan id: 12-64 lowercase hex characters")
    hits = [p for p in plans_dir().glob("*.plan.json") if p.name.startswith(pid[:12])]
    if len(hits) != 1:
        raise CliError(f"{'no' if not hits else 'several'} saved plan(s) match {pid}")
    raw = hits[0].read_bytes()
    plan = json.loads(raw)
    if canonical(plan) != raw or not plan_id(plan).startswith(pid):
        raise CliError(f"{hits[0].name} was modified after it was written")
    return plan, hits[0]


def artifacts_of(plan: dict, meta: dict) -> list[tuple[str, Path, str]]:
    out = [("artifact", Path(meta["artifact"]), plan["artifact_sha256"])]
    if plan["image_sha256"]:
        out.append(("image", Path(meta["image"]), plan["image_sha256"]))
    for kind, path, want in out:
        if not path.is_file() or rw.sha256_file(path) != want:
            raise CliError(f"{kind} {path} is missing or changed since the plan; make a new plan")
    return out


# --------------------------------------------------------------------------- git, migrations, env
def on_main_and_green(sha: str, settings: dict) -> tuple[str, list[str]]:
    rw.git("fetch", "--quiet", "origin", "main")
    full = rw.git("rev-parse", "--verify", f"{sha}^{{commit}}")
    remote_main = rw.git("ls-remote", "origin", "refs/heads/main").split()[0]
    if subprocess.run(["git", "merge-base", "--is-ancestor", full, remote_main], cwd=REPO).returncode != 0:
        raise CliError(f"{full[:7]} is not on origin/main ({remote_main[:7]})")
    required = tuple(s.strip() for s in settings.get("MUSHUKISTAN_REQUIRED_CHECKS", "").split(",") if s.strip()) \
        or rw.DEFAULT_REQUIRED_CHECKS
    return full, rw.check_ci(full, required)


def git_show(sha: str, path: str) -> str:
    return rw.git("show", f"{sha}:{path}")


def alembic_chain(sha: str) -> dict[str, str | None]:
    """revision -> down_revision for every migration file of the commit."""
    files = rw.git("ls-tree", "--name-only", f"{sha}:backend/alembic/versions").splitlines()
    chain: dict[str, str | None] = {}
    for name in files:
        if not name.endswith(".py"):
            continue
        text = git_show(sha, f"backend/alembic/versions/{name}")
        rev = re.search(r'^revision(?:: str)?\s*=\s*["\']([^"\']+)["\']', text, re.M)
        down = re.search(r'^down_revision(?:: [^=]+)?\s*=\s*(?:["\']([^"\']+)["\']|None)', text, re.M)
        if rev:
            chain[rev.group(1)] = down.group(1) if down else None
    return chain


def head_of(chain: dict[str, str | None]) -> str:
    downs = {d for d in chain.values() if d}
    heads = [r for r in chain if r not in downs]
    if len(heads) != 1:
        raise CliError(f"expected exactly one Alembic head, found {heads}")
    return heads[0]


def pending(chain: dict[str, str | None], current: str, head: str) -> list[str]:
    out, rev = [], head
    while rev and rev != current:
        out.append(rev)
        rev = chain.get(rev)
        if rev is None and current:
            raise CliError(f"production revision {current} is not an ancestor of {head}")
    return list(reversed(out))


def env_names(text: str) -> list[str]:
    return sorted({m.group(1) for m in re.finditer(r"^(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)=", text, re.M)})


# Set per release by the overlay, never in shared/.env (bootstrap drops it from the copy).
OVERLAY_ENV = frozenset({"APP_RELEASE"})


def required_env(sha: str) -> list[str]:
    try:
        text = git_show(sha, "scripts/release/env-optional.txt")
    except subprocess.CalledProcessError:   # commits from before the release command
        text = (HERE / "env-optional.txt").read_text(encoding="utf-8")
    optional = {l.strip() for l in text.splitlines() if l.strip() and not l.startswith("#")}
    return [n for n in env_names(git_show(sha, ".env.example")) if n not in optional and n not in OVERLAY_ENV]


# --------------------------------------------------------------------------- remote
def via_of(args, settings) -> str:
    via = getattr(args, "via", None) or settings.get("MUSHUKISTAN_RELEASE_VIA", "root")
    if via not in ("root", "deploy"):
        raise CliError("--via must be root or deploy")
    return via


def root_ssh(settings: dict, *remote: str) -> list[str]:
    """Owner's root identity (option C). The key has a passphrase: ssh asks for it in the owner's
    terminal, or uses the owner's ssh-agent (`ssh-add -t 3600 <key>` once before a release)."""
    target = rw.setting(settings, "MUSHUKISTAN_SSH_TARGET")
    key = rw.setting(settings, "MUSHUKISTAN_ROOT_KEY")
    return ["ssh", "-i", key, "-o", "IdentitiesOnly=yes", "-o", "StrictHostKeyChecking=yes", "-o", "ConnectTimeout=20",
            "-o", "ServerAliveInterval=30", "-o", "ServerAliveCountMax=6", target, remote_command(*remote)]


def remote_command(*argv: str) -> str:
    """ssh joins its arguments with spaces and the server's shell parses them again, so every word is
    quoted here: the server then runs exactly these arguments. Unquoted, `sed -i s/\\r$//` reached the
    server as `s/r$//` and cut a final "r" from every line of release.sh (the 2026-12-16 rollback)."""
    return " ".join(shlex.quote(a) for a in argv)


def lf_copy(src: Path, dest_dir: Path) -> Path:
    """The file with LF line ends, under its own name in dest_dir (what is uploaded to the server)."""
    out = dest_dir / src.name
    out.write_bytes(src.read_bytes().replace(b"\r\n", b"\n"))
    return out


def remote_run_argv(inc: str, plan_name: str, pid: str, artifact: str, image: str | None) -> list[str]:
    """The server command that starts the uploaded release.sh (it detaches the release itself)."""
    argv = ["bash", f"{inc}/release.sh", "run", "--plan", f"{inc}/{plan_name}", "--plan-id", pid,
            "--artifact", f"{inc}/{artifact}"]
    if image:
        argv += ["--image", f"{inc}/{image}"]
    return argv


def stream(argv: list[str], *, stdin_bytes: bytes | None = None, log: list[str] | None = None) -> int:
    proc = subprocess.Popen(argv, stdin=subprocess.PIPE if stdin_bytes is not None else subprocess.DEVNULL,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if stdin_bytes is not None:
        try:
            proc.stdin.write(stdin_bytes)
            proc.stdin.close()
        except (BrokenPipeError, OSError):
            pass   # ssh exited early; its own message follows on stdout
    for raw in proc.stdout:
        line = raw.decode("utf-8", "replace").rstrip()
        if line == rw.SSHD_NOISE:
            continue
        print(line, flush=True)
        if log is not None:
            log.append(line)
    return proc.wait()


def remote_dry_run(plan: dict, settings: dict, via: str, log: list[str]) -> int:
    plan_b64 = base64.b64encode(canonical(plan)).decode()
    tpl_b64 = base64.b64encode(TEMPLATE.read_bytes().replace(b"\r\n", b"\n")).decode()
    if via == "root":
        script = RELEASE_SH.read_bytes().replace(b"\r\n", b"\n")
        return stream(root_ssh(settings, "bash", "-s", "--", "dry-run", "--plan-b64", plan_b64, "--template-b64", tpl_b64),
                      stdin_bytes=script, log=log)
    payload = json.dumps({"plan_b64": plan_b64, "template_b64": tpl_b64}).encode()
    return rw.remote(settings, "release-dry-run", stdin_bytes=payload, log=log)


def facts(log: list[str]) -> dict[str, str]:
    return dict(l[5:].split("=", 1) for l in log if l.startswith("FACT ") and "=" in l)


# --------------------------------------------------------------------------- building
def build(sha: str, args, settings: dict, scope: list[str]) -> tuple[Path, dict]:
    wt = Path(args.worktree).resolve() if args.worktree else REPO.parent / f"{REPO.name}-release-{sha[:7]}"
    if not wt.exists():
        if args.worktree:
            raise CliError(f"--worktree {wt} does not exist")
        rw.git("worktree", "add", "--detach", str(wt), sha)
    if rw.git("rev-parse", "HEAD", cwd=wt) != sha or rw.git("status", "--porcelain", "--untracked-files=no", cwd=wt):
        raise CliError(f"{wt} is not a clean checkout of {sha[:7]}")
    bash = rw.find_bash(settings)
    meta: dict = {"worktree": str(wt)}
    rel_dir = wt / "release"
    # one heavy step at a time: the operator machine has little memory
    if "backend" in scope:
        image = rel_dir / f"mushukistan-backend-{sha[:7]}.tar.gz"
        if not image.is_file():
            if args.skip_build:
                raise CliError(f"{image} missing; run without --skip-build")
            subprocess.run([bash, "scripts/deploy/build-backend-image.sh", "--sha", sha], cwd=wt, check=True)
        meta["image"] = str(image)
    if "web" in scope:
        if not args.skip_build:
            free = rw.free_memory_mb()
            if free < rw.MIN_FREE_MB_FOR_BUILD:
                raise CliError(f"only {free} MB RAM free; close heavy apps (need {rw.MIN_FREE_MB_FOR_BUILD} MB)")
            env = dict(os.environ)
            if args.client_id_from_live:
                env["MUSHUKISTAN_GOOGLE_WEB_CLIENT_ID"] = rw.live_client_id()
            if not env.get("MUSHUKISTAN_GOOGLE_WEB_CLIENT_ID"):
                raise CliError("set MUSHUKISTAN_GOOGLE_WEB_CLIENT_ID or pass --client-id-from-live")
            subprocess.run(["flutter", "clean"], cwd=wt / "frontend", check=True, shell=os.name == "nt", stdout=subprocess.DEVNULL)
            subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                            str(wt / "frontend/tool/build_production.ps1"), "-Target", "Web"], cwd=wt, env=env, check=True)
            py = sys.executable
            for step in ([py, "website/build.py"], [py, "-m", "unittest", "discover", "-s", "website", "-p", "test_*.py"],
                         ["node", "website/test_interactions.js"], [py, "website/tool/check_flutter_bundle.py", "frontend/build/web"]):
                subprocess.run(step, cwd=wt, check=True)
        for p in ("frontend/build/web/main.dart.js", "website/dist/index.html"):
            if not (wt / p).is_file():
                raise CliError(f"missing build output {p}; run without --skip-build")
        meta["main_dart_js_sha256"] = rw.sha256_file(wt / "frontend/build/web/main.dart.js")
    suffix = f"-{sha[:7]}-{args.label}.tar.gz"
    tars = sorted(rel_dir.glob(f"*{suffix}")) if rel_dir.is_dir() else []
    if not tars:
        cmd = [bash, "scripts/deploy/package-release.sh", "--label", args.label, "--sha", sha]
        if "web" not in scope:
            cmd.append("--source-only")
        subprocess.run(cmd, cwd=wt, check=True)
        tars = sorted(rel_dir.glob(f"*{suffix}"))
    meta["artifact"] = str(tars[-1])
    return wt, meta


def migration_sql(image_tag: str, frm: str, to: str) -> str | None:
    """Offline SQL of the pending migrations, rendered by the release image itself (no database)."""
    env = ["-e", "APP_ENV=development", "-e", "DATABASE_URL=postgresql+psycopg://render:render@localhost:5432/render",
           "-e", "JWT_SECRET_KEY=render-only-not-a-secret-0123456789abcdef"]
    proc = subprocess.run(["docker", "run", "--rm", *env, "--entrypoint", "alembic", image_tag, "upgrade", f"{frm}:{to}", "--sql"],
                          capture_output=True, text=True)
    return proc.stdout if proc.returncode == 0 else None


# --------------------------------------------------------------------------- commands
def scope_of(args) -> list[str]:
    scope = [s for s in ("backend", "web") if getattr(args, s)]
    if not scope:
        raise CliError("choose --backend, --web or both")
    return scope


def base_plan(sha: str, scope: list[str], label: str, env_required: list[str], head: str) -> dict:
    return {"format": 1, "release": f"{datetime.now(timezone.utc):%Y%m%d}-{sha[:7]}-{label}", "commit": sha,
            "environment": "production", "scope": scope, "artifact_sha256": FAKE_SHA,
            "image_sha256": FAKE_SHA if "backend" in scope else "",
            "main_dart_js_sha256": FAKE_SHA if "web" in scope else "",
            "alembic_from": "", "alembic_to": head if "backend" in scope else "", "migrations": [],
            "non_additive": False, "env_required": env_required, "bootstrap": False, "base": {},
            "created_at": schema.format_time(schema.utc_now())}


def complete_with_facts(plan: dict, f: dict[str, str], chain: dict) -> dict:
    plan = dict(plan)
    plan["base"] = {"backend_dir": f.get("backend_dir", ""), "backend_image": f.get("backend_image", ""),
                    "nginx_dir": f.get("nginx_dir", ""), "web_dir": f.get("web_dir", ""),
                    "served_main_js": f.get("served_main_js", "")}
    plan["bootstrap"] = f.get("shared_env") != "present"
    if "backend" in plan["scope"]:
        plan["alembic_from"] = f.get("alembic", "")
        plan["migrations"] = pending(chain, plan["alembic_from"], plan["alembic_to"])
    else:
        plan["alembic_from"] = plan["alembic_to"] = f.get("alembic", "")
    return plan


def cmd_inspect(args, settings) -> int:
    """The read-only dry run with placeholder artifact hashes: shows production's state and every check."""
    scope = scope_of(args)
    sha = rw.git("rev-parse", "--verify", f"{args.sha}^{{commit}}")
    chain = alembic_chain(sha)
    plan = base_plan(sha, scope, "inspect", required_env(sha), head_of(chain))
    log: list[str] = []
    rc = remote_dry_run(plan, settings, via_of(args, settings), log)
    f = facts(log)
    if "backend" in scope and f.get("alembic"):
        print(f"\npending migrations for {sha[:7]}: {', '.join(pending(chain, f['alembic'], head_of(chain))) or 'none'}")
    out = plans_dir() / f"inspect-{datetime.now(timezone.utc):%Y%m%d-%H%M%S}-{sha[:7]}.txt"
    out.write_text("\n".join(log) + "\n", encoding="utf-8")
    print(f"(inspect uses placeholder artifact hashes: it never makes an approvable plan)\nsaved: {out}")
    return rc


def cmd_plan(args, settings) -> int:
    scope = scope_of(args)
    if not re.fullmatch(r"[A-Za-z0-9._-]{1,40}", args.label):
        raise CliError("--label: letters, digits, . _ - only")
    sha, checks = on_main_and_green(args.sha, settings)
    print(f"commit {sha} is on origin/main; CI:\n  " + "\n  ".join(checks))
    chain = alembic_chain(sha)
    plan = base_plan(sha, scope, args.label, required_env(sha), head_of(chain))
    wt, meta = build(sha, args, settings, scope)
    plan["release"] = Path(meta["artifact"]).name[: -len(".tar.gz")]
    plan["artifact_sha256"] = rw.sha256_file(Path(meta["artifact"]))
    if "backend" in scope:
        plan["image_sha256"] = rw.sha256_file(Path(meta["image"]))
    if "web" in scope:
        plan["main_dart_js_sha256"] = meta["main_dart_js_sha256"]
    via = via_of(args, settings)
    print("\n### reading production (read-only)")
    log: list[str] = []
    remote_dry_run(plan, settings, via, log)
    f = facts(log)
    if not f:
        raise CliError("the read-only dry run returned no facts; see the output above")
    plan = complete_with_facts(plan, f, chain)
    sql = None
    if plan["migrations"]:
        sql = migration_sql(f"mushukistan-backend:{sha[:7]}", plan["alembic_from"], plan["alembic_to"])
        if sql is None:
            print("NOTE: offline SQL could not be rendered locally; the server renders and checks it before migrating")
        else:
            (plans_dir() / f"{plan['release']}.sql").write_text(sql, encoding="utf-8")
            hits = sorted({m.group(0).upper() for m in NON_ADDITIVE.finditer(sql)})
            if hits and not args.allow_non_additive:
                raise CliError(f"the migrations are NON-ADDITIVE ({', '.join(hits)}): a code rollback may break. "
                               "Re-plan with --allow-non-additive only if that is intended; the flag becomes part of the approval.")
            meta["sql_flags"] = hits
            meta["data_changes"] = len(DATA_CHANGING.findall(sql))
    plan["non_additive"] = bool(args.allow_non_additive)
    pid = plan_id(plan)
    path = plans_dir() / f"{pid[:12]}-{plan['release']}.plan.json"
    path.write_bytes(canonical(plan))
    meta.update({"plan_file": str(path), "ci": checks})
    (plans_dir() / f"{pid[:12]}.meta.json").write_text(json.dumps(meta, indent=1), encoding="utf-8")
    print("\n### final read-only dry run of the plan")
    dry: list[str] = []
    rc = remote_dry_run(plan, settings, via, dry)
    (plans_dir() / f"{pid[:12]}.dryrun.txt").write_text("\n".join(dry), encoding="utf-8")
    summary = render_summary(plan, pid, meta, dry, rc)
    (plans_dir() / f"{pid[:12]}.md").write_text(summary, encoding="utf-8")
    print("\n" + summary)
    return 0 if rc == 0 else 1


def render_summary(plan: dict, pid: str, meta: dict, dry: list[str], rc: int) -> str:
    b = plan["base"]
    lines = [f"# Release plan {pid[:12]}", "",
             f"- release `{plan['release']}`, commit `{plan['commit']}` (on origin/main, CI green)",
             f"- scope: **{' + '.join(plan['scope'])}**",
             f"- artifact SHA-256 `{plan['artifact_sha256'][:16]}...`"
             + (f", backend image `{plan['image_sha256'][:16]}...`" if plan["image_sha256"] else "")
             + (f", main.dart.js `{plan['main_dart_js_sha256'][:16]}...`" if plan["main_dart_js_sha256"] else ""),
             f"- live now: backend `{Path(b.get('backend_dir', '')).name}` ({b.get('backend_image', '')}), "
             f"Nginx `{Path(b.get('nginx_dir', '')).name}`",
             f"- migrations: {plan['alembic_from']} -> {plan['alembic_to']}: "
             f"{', '.join(plan['migrations']) or 'none'} (one transaction, old backend serving)"
             + (f"; data-changing statements: {meta.get('data_changes')}" if meta.get("data_changes") else "")
             + ("; **NON-ADDITIVE (approved explicitly)**" if plan["non_additive"] else ""),
             f"- .env: {len(plan['env_required'])} required names checked by name only"
             + ("; **bootstrap**: shared/.env is created from the live backend .env, current/previous links added" if plan["bootstrap"] else ""),
             "- backup: fresh pg_dump before anything changes; copied to this PC after the run",
             "- rollback: automatic for the code if any check fails after the switch (previous dirs recorded); "
             "the database is never downgraded; a restore is an owner decision",
             f"- dry run: **{'OK' if rc == 0 else 'PROBLEMS FOUND'}**"]
    lines += [f"  - {l}" for l in dry if l.startswith(("FAIL", "WARN"))]
    lines += ["", f"Approve with: `approve release {pid[:12]}`",
              f"Run (option C, owner): `.\\scripts\\release.ps1 run {pid[:12]} --via root`",
              f"Run (option A): owner `.\\scripts\\release.ps1 approve {pid[:12]}`, then `.\\scripts\\release.ps1 run {pid[:12]} --via deploy`"]
    return "\n".join(lines) + "\n"


def cmd_dry_run(args, settings) -> int:
    plan, _ = load_plan(args.plan_id)
    log: list[str] = []
    return remote_dry_run(plan, settings, via_of(args, settings), log)


def cmd_show(args, settings) -> int:
    plan, path = load_plan(args.plan_id)
    md = plans_dir() / f"{plan_id(plan)[:12]}.md"
    print(md.read_text(encoding="utf-8") if md.is_file() else json.dumps(plan, indent=1))
    return 0


def cmd_approve(args, settings) -> int:
    rw.require_owner_terminal()
    plan, _ = load_plan(args.plan_id)
    pid = plan_id(plan)
    print((plans_dir() / f"{pid[:12]}.md").read_text(encoding="utf-8"))
    rw.confirm(f"APPROVE RELEASE {pid[:12]}")
    doc = schema.new_full_release_document(
        approval_id=secrets.token_hex(16), environment=settings.get("MUSHUKISTAN_ENVIRONMENT", "production"),
        release=plan["release"], commit=plan["commit"], plan_sha256=pid, artifact_sha256=plan["artifact_sha256"],
        image_sha256=plan["image_sha256"], non_additive=plan["non_additive"], issued_at=schema.utc_now(),
        ttl_minutes=args.ttl_minutes)
    rw.sign(doc, settings, plan["release"])
    print(f"NEXT: .\\scripts\\release.ps1 run {pid[:12]} --via deploy")
    return 0


def cmd_approve_rollback(args, settings) -> int:
    rw.require_owner_terminal()
    schema.validate_release_name(args.release)
    print(f"Rollback approval: the services {args.release} replaced go back to the directories recorded in its "
          "PREVIOUS_STATE.json (only while it is current). The database is not touched.")
    rw.confirm(f"ROLLBACK {args.release}")
    doc = schema.new_release_rollback_document(
        approval_id=secrets.token_hex(16), environment=settings.get("MUSHUKISTAN_ENVIRONMENT", "production"),
        release=args.release, issued_at=schema.utc_now(), ttl_minutes=args.ttl_minutes)
    rw.sign(doc, settings, f"release-rollback-{args.release}")
    print(f"NEXT: .\\scripts\\release.ps1 rollback {args.release} --via deploy")
    return 0


def cmd_run(args, settings) -> int:
    plan, path = load_plan(args.plan_id)
    pid = plan_id(plan)
    meta = json.loads((plans_dir() / f"{pid[:12]}.meta.json").read_text(encoding="utf-8"))
    arts = artifacts_of(plan, meta)
    via = via_of(args, settings)
    log: list[str] = []
    if via == "root":
        inc = f"{REL_ROOT}/incoming/{plan['release']}"
        print(f"### upload to {inc} (plan, release.sh, {len(arts)} artifact(s))")
        if stream(root_ssh(settings, "install", "-d", "-m", "700", f"{REL_ROOT}/incoming", inc)) != 0:
            raise CliError("could not create the upload directory")
        target = rw.setting(settings, "MUSHUKISTAN_SSH_TARGET")
        with tempfile.TemporaryDirectory() as tmp:
            files = [str(path), str(lf_copy(RELEASE_SH, Path(tmp)))] + [str(p) for _, p, _ in arts]
            scp = ["scp", "-i", rw.setting(settings, "MUSHUKISTAN_ROOT_KEY"), "-o", "IdentitiesOnly=yes", *files,
                   f"{target}:{inc}/"]
            if subprocess.run(scp).returncode != 0:
                raise CliError("upload failed; nothing was changed on the server (re-run run)")
        cmd = remote_run_argv(inc, path.name, pid, Path(meta["artifact"]).name,
                              Path(meta["image"]).name if plan["image_sha256"] else None)
        print("### run (the server detaches the release; a dropped connection does not stop it)")
        rc = stream(root_ssh(settings, *cmd), log=log)
    else:
        doc_path = rw.latest_approval(plan["release"])
        doc = schema.parse_document(doc_path.read_bytes())
        if doc.get("type") != "release" or doc["plan_sha256"] != pid:
            raise CliError("the newest signed approval is not for this plan; the owner runs approve first")
        steps = [("submit approval", lambda: rw.submit(doc_path, settings, log)),
                 ("upload plan", lambda: rw.remote(settings, "upload-plan", plan["release"], stdin_bytes=canonical(plan), log=log)),
                 ("upload artifact", lambda: rw.remote(settings, "upload", plan["release"], stdin_path=arts[0][1], log=log))]
        if plan["image_sha256"]:
            steps.append(("upload image", lambda: rw.remote(settings, "upload-image", plan["release"], stdin_path=arts[1][1], log=log)))
        steps.append(("release", lambda: rw.remote(settings, "release", doc["approval_id"], log=log)))
        rc = 0
        for title, action in steps:
            print(f"\n### {title}")
            rc = action()
            if rc != 0:
                print(f"STOPPED: {title} failed (exit {rc})")
                break
    result = next((l.split("RESULT:", 1)[1].strip() for l in reversed(log) if "RESULT:" in l), "NOT COMPLETED")
    (plans_dir() / f"{pid[:12]}.run.log").write_text("\n".join(log), encoding="utf-8")
    record = extract_record(log)
    if record is None and via == "root":
        record = fetch_record(plan, settings)
    if record is not None:
        (plans_dir() / f"{pid[:12]}.record.json").write_text(json.dumps(record, indent=1), encoding="utf-8")
        write_docs(plan, pid, record, meta)
    backup = next((l.split("=", 1)[1].strip() for l in log if l.startswith("BACKUP_FILE=")), "")
    if backup and via == "root":
        fetch_backup_file(backup, settings)
    elif backup:
        print(f"backup on the server: {backup}. Copy it to this PC (owner, root): .\\scripts\\release.ps1 fetch-backup {pid[:12]}")
    print(f"\nRESULT: {result}")
    return 0 if rc == 0 and result.startswith(("RELEASED", "ALREADY RELEASED")) else 1


def extract_record(log: list[str]) -> dict | None:
    if "RECORD-BEGIN" not in log or "RECORD-END" not in log:
        return None
    body = log[log.index("RECORD-BEGIN") + 1: log.index("RECORD-END")]
    return json.loads("\n".join(body))


def fetch_record(plan: dict, settings: dict) -> dict | None:
    p = subprocess.run(root_ssh(settings, "cat", f"{REL_ROOT}/{plan['release']}/RELEASE_RECORD.json"),
                       capture_output=True, text=True)
    return json.loads(p.stdout) if p.returncode == 0 and p.stdout.strip() else None


def fetch_backup_file(remote_path: str, settings: dict) -> None:
    if not re.fullmatch(r"/root/mushukistan-backups/mushukistan-[0-9]{8}-[0-9]{6}-[A-Za-z0-9._-]+\.dump", remote_path):
        raise CliError(f"unexpected backup path {remote_path}")
    dest = REPO / "release" / "backups"
    dest.mkdir(parents=True, exist_ok=True)
    target = rw.setting(settings, "MUSHUKISTAN_SSH_TARGET")
    scp = ["scp", "-i", rw.setting(settings, "MUSHUKISTAN_ROOT_KEY"), "-o", "IdentitiesOnly=yes",
           f"{target}:{remote_path}", f"{target}:{remote_path}.sha256", str(dest)]
    if subprocess.run(scp).returncode != 0:
        print("WARN: could not copy the backup; run fetch-backup later")
        return
    name = Path(remote_path).name
    want = (dest / f"{name}.sha256").read_text().split()[0]
    got = rw.sha256_file(dest / name)
    print(f"backup copied to {dest / name}: checksum {'OK' if got == want else 'MISMATCH'}")


def cmd_fetch_backup(args, settings) -> int:
    plan, _ = load_plan(args.plan_id)
    rec = json.loads((plans_dir() / f"{plan_id(plan)[:12]}.record.json").read_text(encoding="utf-8"))
    fetch_backup_file(rec["backup"]["file"], settings)
    return 0


def status_word(status: str) -> str:
    return {"PASS": "VERIFIED", "FAIL": "FAILED", "WARN": "WARNING"}.get(status, status)


def write_docs(plan: dict, pid: str, rec: dict, meta: dict) -> None:
    """Public record (no hosts, ids, counts or file names) + private notes for PRODUCTION_STATE.md."""
    sha7 = plan["commit"][:7]
    date = rec.get("finished_utc", "")[:10] or datetime.now(timezone.utc).strftime("%Y-%m-%d")
    ok = rec["result"].startswith("RELEASED")
    pub = [f"# Release {plan['release']}", "",
           "| Field | Value |", "| --- | --- |",
           f"| Date (UTC) | {rec.get('started_utc', '')} - {rec.get('finished_utc', '')} |",
           f"| Commit | `{plan['commit']}` (origin/main, CI green) |",
           f"| Scope | {' + '.join(plan['scope'])} |",
           f"| Plan | `{pid[:12]}` (approved by the owner) |",
           f"| Migrations | {plan['alembic_from'] or '-'} -> {plan['alembic_to'] or '-'}: {', '.join(plan['migrations']) or 'none'}"
           + (" (non-additive, approved explicitly)" if plan["non_additive"] else "") + " |",
           f"| .env | {len(plan['env_required'])} required names present (names only)"
           + ("; shared .env created (first release under the new process)" if plan["bootstrap"] else "") + " |",
           # the restore entry count stays in the private notes: the repository is public (no backup inventories)
           "| Backup | taken and verified before any change; copy on the operator machine |",
           f"| Result | **{'VERIFIED' if ok else 'FAILED'}**: {rec['result']} |",
           f"| Rollback target | backend `{Path(rec['previous']['backend_dir']).name}`, Nginx `{Path(rec['previous']['nginx_dir']).name}` "
           "(`release.sh rollback`; never alembic downgrade) |", "",
           "## Checks", ""]
    pub += [f"- {status_word(c['status'])}: {c['name']}" + (f" ({c['detail']})" if c.get("detail") and c["status"] != "PASS" else "")
            for c in rec.get("checks", [])]
    pub += ["", "## Not verified by the script", "",
            "- NOT VERIFIED: signed-in flows in a browser and on a device (owner).",
            "- NOT VERIFIED: Android (separate build; see docs/DEPLOYMENT.md, Android)."]
    out = REPO / "docs" / "releases" / f"{date}-{sha7}.md"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(pub) + "\n", encoding="utf-8")
    print(f"public release record: {out}")
    priv = [f"## {date} {plan['release']} ({' + '.join(plan['scope'])}) - {rec['result']}",
            f"- plan {pid[:12]}, commit {plan['commit']}; log on the server {rec.get('log', '')}",
            f"- backup {rec.get('backup', {}).get('file', '')} (sha256 {rec.get('backup', {}).get('sha256', '')[:16]}..., "
            f"{rec.get('backup', {}).get('entries', '')} entries)",
            f"- alembic {rec.get('alembic_before')} -> {rec.get('alembic_after')}; served main.dart.js {rec.get('served_main_js', '')[:16]}...",
            f"- containers before: {'; '.join(rec.get('containers_before', []))}",
            f"- containers after: {'; '.join(rec.get('containers_after', []))}",
            f"- previous: backend {rec['previous']['backend_dir']} ({rec['previous']['backend_image']}), nginx {rec['previous']['nginx_dir']}"]
    state = REPO / "docs" / "private" / "PRODUCTION_STATE.md"
    target = state if state.is_file() else plans_dir() / f"{pid[:12]}.private.md"
    with open(target, "a", encoding="utf-8") as fh:
        fh.write("\n" + "\n".join(priv) + "\n")
    print(f"private notes appended to {target}")


def cmd_record(args, settings) -> int:
    plan, _ = load_plan(args.plan_id)
    pid = plan_id(plan)
    rec = json.loads((plans_dir() / f"{pid[:12]}.record.json").read_text(encoding="utf-8"))
    meta = json.loads((plans_dir() / f"{pid[:12]}.meta.json").read_text(encoding="utf-8"))
    write_docs(plan, pid, rec, meta)
    return 0


def cmd_status(args, settings) -> int:
    if via_of(args, settings) == "root":
        return stream(root_ssh(settings, "bash", "-s", "--", "status"), stdin_bytes=RELEASE_SH.read_bytes().replace(b"\r\n", b"\n"))
    return rw.remote(settings, "status")


def cmd_rollback(args, settings) -> int:
    schema.validate_release_name(args.release)
    if via_of(args, settings) == "root":
        return stream(root_ssh(settings, "bash", f"{REL_ROOT}/{args.release}/scripts/release/release.sh",
                               "rollback", "--release", args.release))
    doc_path = rw.latest_approval(f"release-rollback-{args.release}")
    doc = schema.parse_document(doc_path.read_bytes())
    if rw.submit(doc_path, settings) != 0:
        return 1
    return rw.remote(settings, "release-rollback", doc["approval_id"])


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="release", description=__doc__.split("\n\n")[0])
    sub = parser.add_subparsers(dest="cmd", required=True)
    for name in ("plan", "inspect"):
        p = sub.add_parser(name)
        p.add_argument("--sha", required=True)
        p.add_argument("--backend", action="store_true")
        p.add_argument("--web", action="store_true")
        p.add_argument("--via", choices=("root", "deploy"))
        if name == "plan":
            p.add_argument("--label", required=True)
            p.add_argument("--allow-non-additive", action="store_true")
            p.add_argument("--client-id-from-live", action="store_true")
            p.add_argument("--skip-build", action="store_true")
            p.add_argument("--worktree")
    for name in ("dry-run", "show", "approve", "run", "fetch-backup", "record"):
        p = sub.add_parser(name)
        p.add_argument("plan_id")
        if name in ("dry-run", "run"):
            p.add_argument("--via", choices=("root", "deploy"))
        if name == "approve":
            p.add_argument("--ttl-minutes", type=int, default=120)
    sub.add_parser("status").add_argument("--via", choices=("root", "deploy"))
    p = sub.add_parser("rollback")
    p.add_argument("release")
    p.add_argument("--via", choices=("root", "deploy"))
    p = sub.add_parser("approve-rollback")
    p.add_argument("release")
    p.add_argument("--ttl-minutes", type=int, default=30)
    args = parser.parse_args(argv)
    settings = rw.load_settings()
    for key in ("MUSHUKISTAN_ROOT_KEY", "MUSHUKISTAN_RELEASE_VIA"):
        if os.environ.get(key):
            settings[key] = os.environ[key]
    handlers = {"plan": cmd_plan, "inspect": cmd_inspect, "dry-run": cmd_dry_run, "show": cmd_show,
                "approve": cmd_approve, "approve-rollback": cmd_approve_rollback, "run": cmd_run,
                "fetch-backup": cmd_fetch_backup, "record": cmd_record, "status": cmd_status, "rollback": cmd_rollback}
    try:
        return handlers[args.cmd](args, settings)
    except (CliError, rw.CliError, schema.ApprovalError, subprocess.CalledProcessError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
