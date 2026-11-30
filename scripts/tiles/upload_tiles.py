"""Upload one rendered tile set to the TILES bucket (never the media bucket).

usage:
  python -I upload_tiles.py <build-dir> <style-set>                    # dry run (default)
  python -I upload_tiles.py <build-dir> <style-set> --apply <style-set> # upload; repeat the set name to confirm

Credentials: ONLY the scoped tiles token (Object Read & Write on the tiles bucket), from the file
named by MUSHUKISTAN_TILES_TOKEN_FILE ("Access Key ID=..." and "Secret Access Key=..." lines;
gitignored pattern .r2-tiles.env*). The endpoint needs the account id: R2_ACCOUNT_ID from the
environment, or that one line of the repo .env (an identifier, not a credential). No production
media key is ever read. Nothing from either file is printed.

Behaviour: lists the bucket under "<style-set>/", uploads only tiles that are new or whose MD5
differs (single-part PUT, so the R2 ETag is the MD5), each with
  Content-Type: image/webp, Cache-Control: public, max-age=604800.
Never deletes. Prints counts only.
"""
import concurrent.futures as cf
import hashlib
import os
import re
import sys
from pathlib import Path

import boto3
from botocore.config import Config

BUCKET = os.environ.get("MUSHUKISTAN_TILES_BUCKET", "mushukistan-tiles")
REPO_ENV = Path(__file__).resolve().parents[2] / ".env"
CACHE_CONTROL = "public, max-age=604800"
TYPES = {".webp": "image/webp", ".png": "image/png"}


def token():
    path = os.environ.get("MUSHUKISTAN_TILES_TOKEN_FILE")
    if not path:
        sys.exit("set MUSHUKISTAN_TILES_TOKEN_FILE to the scoped tiles token file")
    text = Path(path).read_text(encoding="utf-8-sig")
    key = re.search(r"^\s*Access Key ID\s*[:=]\s*(\S+)", text, re.M | re.I)
    secret = re.search(r"^\s*Secret Access Key\s*[:=]\s*(\S+)", text, re.M | re.I)
    if not key or not secret:
        sys.exit("token file: expected 'Access Key ID' and 'Secret Access Key' lines")
    return key.group(1), secret.group(1)


def account_id():
    if os.environ.get("R2_ACCOUNT_ID"):
        return os.environ["R2_ACCOUNT_ID"].strip()
    if not REPO_ENV.is_file():
        sys.exit("set R2_ACCOUNT_ID (or keep it in the repo .env)")
    for line in REPO_ENV.read_text(encoding="utf-8").splitlines():
        m = re.match(r"^R2_ACCOUNT_ID=(.+)$", line.strip())
        if m:
            return m.group(1).strip().strip("\"'")
    sys.exit("R2_ACCOUNT_ID not found in .env")


def main():
    build, style_set = sys.argv[1], sys.argv[2]
    apply = len(sys.argv) == 5 and sys.argv[3] == "--apply" and sys.argv[4] == style_set
    root = Path(build) / style_set
    local = {}
    for p in root.rglob("*"):
        if p.is_file() and p.suffix in TYPES:
            local[f"{style_set}/{p.relative_to(root).as_posix()}"] = p
    key, secret = token()
    s3 = boto3.client(
        "s3",
        endpoint_url=f"https://{account_id()}.r2.cloudflarestorage.com",
        aws_access_key_id=key,
        aws_secret_access_key=secret,
        region_name="auto",
        config=Config(retries={"max_attempts": 5, "mode": "standard"}, max_pool_connections=32),
    )
    remote, list_calls = {}, 0
    for page in s3.get_paginator("list_objects_v2").paginate(Bucket=BUCKET, Prefix=f"{style_set}/"):
        list_calls += 1
        for obj in page.get("Contents", []):
            remote[obj["Key"]] = obj["ETag"].strip('"')

    def md5(p):
        return hashlib.md5(p.read_bytes()).hexdigest()

    todo = [k for k, p in local.items() if remote.get(k) != md5(p)]
    extra = len(set(remote) - set(local))
    print(f"bucket={BUCKET} set={style_set} local={len(local)} remote={len(remote)} "
          f"to_upload={len(todo)} remote_only(not deleted)={extra} list_calls(ClassA)={list_calls}")
    if not apply:
        print(f"DRY RUN. To upload: --apply {style_set}")
        return

    def put(k):
        p = local[k]
        s3.put_object(Bucket=BUCKET, Key=k, Body=p.read_bytes(),
                      ContentType=TYPES[p.suffix], CacheControl=CACHE_CONTROL)
        return 1

    done = 0
    with cf.ThreadPoolExecutor(16) as pool:
        for n in pool.map(put, todo):
            done += n
            if done % 2000 == 0:
                print(f"uploaded {done}/{len(todo)}", flush=True)
    print(f"UPLOADED {done} objects (Class A PUTs={done})")


if __name__ == "__main__":
    main()
