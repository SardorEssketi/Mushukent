#!/usr/bin/env python3
"""Stub `docker` for the offline release.sh tests: a tiny JSON model of the production host.

State ($STUB_STATE): containers (labels, image, health, mounts, env), loaded images, the Alembic
revision, push jobs. `compose ... up SERVICE` run in a release directory recreates that service
from the directory's overlay (image + APP_RELEASE) like the real Compose project would. Behaviour
switches are flag files in $STUB_FLAGS. Every call is appended to $STUB_STATE.log.
"""
import hashlib, json, os, re, sys

state_path = os.environ["STUB_STATE"]
flags = os.environ["STUB_FLAGS"]
s = json.load(open(state_path))
a = sys.argv[1:]
with open(state_path + ".log", "a") as log:
    log.write(" ".join(a) + "\n")


def flag(name):
    return os.path.exists(os.path.join(flags, name))


def save():
    json.dump(s, open(state_path, "w"), indent=1)


def new_id(old):
    return format(int(old, 16) + 1, "012x")


def overlay(cwd):
    text = open(os.path.join(cwd, "docker-compose.notification-release.yml")).read()
    image = re.search(r"image:\s*(mushukistan-backend:\S+)", text).group(1)
    rel = re.search(r'APP_RELEASE:\s*"?([0-9a-f]+)"?', text)
    return image, rel.group(1) if rel else ""


def worker():
    return next((n for n, c in s["containers"].items() if c.get("service") == "notification-worker" and c["running"]), "")


C = s["containers"]
if a[0] == "inspect":
    fmt = a[a.index("-f") + 1]
    c = C.get(a[-1])
    if c is None or not c["running"] and "State" not in fmt:
        sys.exit(1)
    if "working_dir" in fmt: print(c["workdir"])
    elif "config_files" in fmt: print(",".join(os.path.join(c["workdir"], f) for f in c["files"]))
    elif "Config.Image" in fmt: print(c["image"])
    elif "{{.Id}}" in fmt: print(c["id"] + "f" * 52)
    elif "State.Health" in fmt: print(c["health"] if c["running"] else "exited")
    elif "Mounts" in fmt:
        for k, v in c.get("mounts", {}).items():
            print(f"{k}={v}")
    elif "Networks" in fmt: print("mushukistan_default ")
    sys.exit(0)
if a[0] == "image" and a[1] == "inspect":
    sys.exit(0 if a[2] in s["images"] else 1)
if a[0] == "load":
    tag = sys.stdin.read().strip()
    s["images"].append(tag); save(); print(f"Loaded image: {tag}"); sys.exit(0)
if a[0] == "ps":
    if "label=com.docker.compose.service=notification-worker" in a:
        print(worker()); sys.exit(0)
    for n, c in sorted(C.items()):
        if c["running"]:
            print(f"{n} {c['id']}")
    sys.exit(0)
if a[0] == "logs":
    if flag("backend-log-error"):
        print("ERROR something broke")
    sys.exit(0)
if a[0] == "run":   # docker run --rm ... IMAGE cmd  (alembic heads | nginx -t)
    if "heads" in a:
        img = a[a.index("--entrypoint") + 2]
        print(f"{s['heads'].get(img, '?')} (head)"); sys.exit(0)
    if "nginx" in a and "-t" in a:
        sys.exit(1 if flag("nginx-t-fail") else 0)
    sys.exit(0)
if a[0] == "exec":
    args = [x for x in a[1:] if x != "-i"]
    name, cmd = args[0], args[1:]
    joined = " ".join(cmd)
    if name == "mushukistan-db":
        if "pg_dump" in joined:
            sys.stdout.write("PGDMP-fake-dump\n"); sys.exit(0)
        if cmd[0] == "pg_restore":
            sys.stdin.read(); print("\n".join(f";{i}" for i in range(40))); sys.exit(0)
        sql = cmd[-1]
        if "version_num" in sql: print(s["alembic"])
        elif "pg_database_size" in sql: print(1048576)
        elif "sending" in sql: print(0)
        sys.exit(0)
    if name == "mushukistan-nginx":
        if cmd[0] == "sha256sum":
            path = os.path.join(C[name]["mounts"]["/usr/share/nginx/html"], "main.dart.js")
            print(hashlib.sha256(open(path, "rb").read()).hexdigest() + "  " + cmd[1]); sys.exit(0)
        sys.exit(0)  # nginx -t, nginx -s reload
    if cmd[:1] == ["printenv"]:
        print(C[name].get("env", {}).get(cmd[1], "")); sys.exit(0)
    sys.exit(0)
if a[0] == "compose":
    cwd = os.getcwd()
    rest = [x for i, x in enumerate(a[1:]) if x not in ("-f", "--profile") and a[i] not in ("-f", "--profile")]
    verb = rest[0]
    if verb == "config":
        sys.exit(0)
    if verb == "run":
        j = " ".join(rest)
        if "prod_preflight.py" in j:
            if flag("preflight-fail"):
                print("FAIL application validation: JWT_SECRET_KEY"); sys.exit(1)
            print("PASS application production validation"); print("14 checks, 0 failed"); sys.exit(0)
        if "--sql" in j:
            sql_file = os.path.join(flags, "migration.sql")
            print(open(sql_file).read() if os.path.exists(sql_file) else "CREATE TABLE password_reset_tokens (id uuid NOT NULL);")
            sys.exit(0)
        if "upgrade" in j and "head" in j:
            if flag("migrate-fail"):
                print("sqlalchemy.exc.ProgrammingError: boom"); sys.exit(1)
            image, _ = overlay(cwd)
            s["alembic"] = s["heads"][image]; save(); sys.exit(0)
        sys.exit(0)
    if verb == "stop":
        w = worker()
        if w:
            C[w]["running"] = False
        save(); sys.exit(0)
    if verb == "up":
        svc = rest[-1]
        if flag(f"up-fail-{svc}"):   # content: a directory substring; empty = every directory
            where = open(os.path.join(flags, f"up-fail-{svc}")).read().strip()
            if where in cwd:
                sys.exit(1)
        files = ["docker-compose.yml", "docker-compose.prod.yml", "docker-compose.notifications.yml",
                 "docker-compose.notification-release.yml"]
        if svc in ("backend", "notification-worker"):
            image, rel = overlay(cwd)
            if svc == "backend":
                c = C["mushukistan-backend"]
            else:
                c = C["mushukistan-notification-worker-1"]
            c.update(image=image, workdir=cwd, files=files, id=new_id(c["id"]), running=True,
                     health="unhealthy" if (svc == "backend" and flag("unhealthy-" + image.split(":")[1])) else "healthy",
                     env={"APP_RELEASE": rel})
        elif svc == "nginx":
            c = C["mushukistan-nginx"]
            c.update(workdir=cwd, files=files, id=new_id(c["id"]), running=True,
                     mounts={"/usr/share/nginx/html": os.path.realpath(os.path.join(cwd, "frontend/build/web")),
                             "/var/www/landing": os.path.realpath(os.path.join(cwd, "website/dist"))})
        save(); sys.exit(0)
    sys.exit(0)
sys.exit(0)
