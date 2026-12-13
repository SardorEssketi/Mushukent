#!/usr/bin/env python3
"""Stub `curl` for the release.sh tests: answers -w '%{http_code}' from a small route table.
Flag file bad-feed-<sha7>: GET /feed answers 500 while the backend runs that image (a failed
post-switch check). A Telegram call (-K -) is recorded in $STUB_FLAGS/telegram.txt (text only)."""
import json, os, sys

flags = os.environ["STUB_FLAGS"]
a = sys.argv[1:]
if "-K" in a:
    cfg = sys.stdin.read()
    text = next((x.split("=", 1)[1] for x in a if x.startswith("text=")), "")
    with open(os.path.join(flags, "telegram.txt"), "a") as fh:
        fh.write(text + "\n---\n")
        fh.write("token-in-config\n" if "/botTESTTOKEN/" in cfg else "token-missing\n")
    print("200", end="")
    sys.exit(0)
url = next((x for x in reversed(a) if x.startswith("http")), "")
state = json.load(open(os.environ["STUB_STATE"]))
image = state["containers"]["mushukistan-backend"]["image"]
code = "200"
if "/notifications" in url:
    code = "401"
if "/feed?" in url and os.path.exists(os.path.join(flags, "bad-feed-" + image.split(":")[1])):
    code = "500"
if "/health" in url and not state["containers"]["mushukistan-backend"]["running"]:
    code = "502"
print(code, end="")
