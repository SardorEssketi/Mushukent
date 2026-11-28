#!/usr/bin/env python3
"""Fill a LOCAL or STAGING Mushukistan backend with demo data for marketing screenshots.

Never run this against production. The script refuses any API host other than a loopback or
Android-emulator address unless you pass --staging and the host is not a production one.

What it creates (all through the public API, nothing is written to the database directly):
- 7 demo accounts with Russian/Uzbek names on @example.com addresses, cat photos as avatars,
  no real phone numbers (the two listing owners get numbers with the non-existent
  operator code 00);
- 8 cat posts (7 sightings and 1 "needs help") in Tashkent districts;
- 1 lost-cat listing near Amir Temur square and 1 rehoming listing;
- likes and comments, so the "Popular" leaderboard has 5 people with different scores.

Photos are free Pexels photos (see marketing/screenshots/ru/SOURCES.md). They are downloaded
from the Pexels CDN into a local cache folder and never committed.

Usage:
    python scripts/marketing/seed_demo_data.py --api http://127.0.0.1:18520 \\
        --password-file path/to/file-with-one-line-password
    python scripts/marketing/seed_demo_data.py --api https://staging.example --staging ...

Requires the `requests` package (`pip install requests`).
"""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path
from urllib.parse import urlparse

import requests

LOCAL_HOSTS = {"127.0.0.1", "localhost", "::1", "10.0.2.2"}
PRODUCTION_HOST_SUFFIXES = ("mushukistan.uz",)
REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_CACHE = REPO_ROOT / ".data" / "marketing-demo-photos"

# Pexels photo id -> short local name. Credits: marketing/screenshots/ru/SOURCES.md.
PHOTOS = {
    "white_rocks": 16495882,
    "grey_lying": 20396723,
    "black_kitten": 1416791,
    "tabby_square": 14648106,
    "ginger_white_car": 28826036,
    "black_scooter": 16311724,
    "tabby_table": 19719453,
    "cream_grass": 28503343,
    "ginger_walking": 11325933,
    "ginger_kitten": 1870376,
    # avatars
    "calico_night": 19382223,
    "ginger_wood": 5919735,
    "ginger_pavement": 20420177,
    "kittens_pair": 8727900,
}

USERS = {
    "kamila": (
        "demo.kamila@example.com",
        "Камила Юсупова",
        "Люблю котов Ташкента. Отмечаю всех хвостатых соседей на Мирабаде 🐾",
    ),
    "aziz": (
        "demo.aziz@example.com",
        "Азиз Каримов",
        "Фотографирую уличных котов по дороге на работу.",
    ),
    "dilnoza": (
        "demo.dilnoza@example.com",
        "Дильноза Рахимова",
        "Волонтёр, помогаю с передержкой и поиском дома.",
    ),
    "timur": ("demo.timur@example.com", "Тимур Ахмедов", "Кормлю котов у нашего дома."),
    "nigora": (
        "demo.nigora@example.com",
        "Нигора Саидова",
        "Студентка, люблю рыжих котов.",
    ),
    "jasur": ("demo.jasur@example.com", "Жасур Мирзаев", None),
    "malika": ("demo.malika@example.com", "Малика Турсунова", "Ищу дома для котят."),
}
AVATARS = {
    "kamila": "white_rocks",
    "aziz": "calico_night",
    "dilnoza": "kittens_pair",
    "timur": "ginger_wood",
    "nigora": "ginger_pavement",
    "jasur": "ginger_walking",  # the owner's own lost cat
    "malika": "ginger_kitten",  # the kitten she is rehoming
}

# Created in this order, so the last one is the newest in the "Новые" feed. Exception: the
# feed top is the rehoming listing, then SECOND_IN_FEED (its cat shows in the top part of a
# photo, which is all a phone screen shows of the second card).
SECOND_IN_FEED = "p_grey"
POSTS = [
    (
        "p_cream",
        "nigora",
        "cream_grass",
        "Ириска",
        "healthy",
        "observation",
        "Кремовая кошка греется на солнце у арыка в Алмазаре. Спокойная, даёт себя погладить.",
        (41.3445, 69.2195),
    ),
    (
        "p_table",
        "timur",
        "tabby_table",
        "Тигр",
        "healthy",
        "observation",
        "Полосатый кот каждый вечер сидит на столике у чайханы в Яккасарае. Сытый и ухоженный.",
        (41.2905, 69.2560),
    ),
    (
        "p_car",
        "aziz",
        "ginger_white_car",
        "Апельсинка",
        "healthy",
        "observation",
        "Рыже-белая кошка спит на капоте у дома в Мирзо-Улугбеке. Жители подкармливают её.",
        (41.3255, 69.3305),
    ),
    (
        "p_grey",
        "kamila",
        "grey_lying",
        "Дымка",
        "healthy",
        "observation",
        "Серая красавица отдыхает у входа в магазин на Чиланзаре. Очень ласковая.",
        (41.2860, 69.2050),
    ),
    (
        "p_scooter",
        "dilnoza",
        "black_scooter",
        "Багира",
        "healthy",
        "observation",
        "Чёрная кошка охраняет мопед во дворе на Шайхантахуре 😄 Здорова, стерилизована.",
        (41.3262, 69.2415),
    ),
    (
        "p_help",
        "kamila",
        "black_kitten",
        "Уголёк",
        "needs_help",
        "needs_help",
        "Котёнок один у остановки в Юнусабаде, мамы рядом нет. Нужна передержка "
        "и осмотр ветеринара. Сегодня покормили.",
        (41.3640, 69.2868),
    ),
    (
        "p_square",
        "aziz",
        "tabby_square",
        "Полосатик",
        "healthy",
        "observation",
        "Серьёзный кот на площади у Чорсу. Встречает всех прохожих, выглядит здоровым.",
        (41.3265, 69.2350),
    ),
    (
        "p_white",
        "kamila",
        "white_rocks",
        "Снежок",
        "healthy",
        "observation",
        "Белый кот гуляет по камням у канала Анхор на Мирабаде. Пушистый и очень спокойный.",
        (41.3005, 69.2790),
    ),
]

LIKES = {
    "p_white": ["aziz", "dilnoza", "timur", "nigora", "jasur", "malika"],
    "p_grey": ["aziz", "dilnoza", "timur", "nigora", "jasur"],
    "p_help": ["aziz", "dilnoza", "timur", "jasur", "malika"],
    "p_square": ["kamila", "dilnoza", "timur", "nigora", "jasur", "malika"],
    "p_car": ["kamila", "dilnoza", "nigora", "malika"],
    "p_scooter": ["kamila", "aziz", "timur", "nigora", "jasur", "malika"],
    "p_table": ["kamila", "aziz", "dilnoza", "nigora"],
    "p_cream": ["kamila", "dilnoza"],
}

COMMENTS = [
    ("p_white", "aziz", "Какой красавец! Видел его вчера у моста."),
    ("p_white", "kamila", "Да, он там почти каждое утро 🙂"),
    ("p_help", "dilnoza", "Могу взять на передержку на неделю, напишите мне."),
    ("p_help", "timur", "Отвезу к ветеринару в субботу."),
    ("p_square", "nigora", "Какой серьёзный взгляд 😄"),
    ("p_scooter", "malika", "Настоящая хозяйка двора!"),
]

LOST = {
    "owner": "jasur",
    "photo": "ginger_walking",
    "pet_name": "Рыжик",
    "info": "Рыжий кот, 2 года, очень ласковый, отзывается на имя. Пропал вечером "
    "возле сквера Амира Темура. Пожалуйста, свяжитесь со мной, если увидите!",
    "location": (41.3135, 69.2830),
}
# Lost-pet and rehoming listings need the owner's phone on the profile. Operator code 00 does
# not exist in Uzbekistan, so these numbers cannot reach anyone.
FAKE_PHONES = {"jasur": "+998 00 000 0001", "malika": "+998 00 000 0002"}
ADOPTION = {
    "owner": "malika",
    "photo": "ginger_kitten",
    "pet_name": "Персик",
    "info": "Рыжий котёнок, 3 месяца. Здоров, привит, приучен к лотку. Очень игривый "
    "и ласковый. Ищем заботливую семью в Ташкенте.",
}


def check_target(api: str, staging: bool) -> str:
    parsed = urlparse(api)
    host = (parsed.hostname or "").lower()
    if parsed.scheme not in {"http", "https"} or not host:
        sys.exit(f"Refusing: not an http(s) URL: {api!r}")
    if any(host == s or host.endswith("." + s) for s in PRODUCTION_HOST_SUFFIXES):
        sys.exit(
            f"Refusing: {host} is a production host. Demo data is for local/staging only."
        )
    if host not in LOCAL_HOSTS and not staging:
        sys.exit(
            f"Refusing: {host} is not a local host. Pass --staging for a staging backend."
        )
    return api.rstrip("/") + "/api/v1"


class Api:
    def __init__(self, base: str) -> None:
        self.base = base
        self.http = requests.Session()

    def call(self, method: str, path: str, token: str | None = None, **kw):
        headers = kw.pop("headers", {})
        if token:
            headers["Authorization"] = f"Bearer {token}"
        r = self.http.request(
            method, self.base + path, headers=headers, timeout=120, **kw
        )
        try:
            body = r.json()
        except ValueError:
            body = r.text
        if r.status_code >= 400:
            text = json.dumps(body, ensure_ascii=False)[:500]
            raise RuntimeError(f"{method} {path} -> {r.status_code}: {text}")
        return body.get("data", body) if isinstance(body, dict) else body


def fetch_photos(cache: Path) -> dict[str, Path]:
    cache.mkdir(parents=True, exist_ok=True)
    paths = {}
    for name, pexels_id in PHOTOS.items():
        path = cache / f"pexels-{pexels_id}.jpg"
        if not path.is_file() or path.stat().st_size == 0:
            url = (
                f"https://images.pexels.com/photos/{pexels_id}/pexels-photo-{pexels_id}.jpeg"
                "?auto=compress&cs=tinysrgb&w=1600"
            )
            r = requests.get(url, timeout=60)
            r.raise_for_status()
            if not r.content.startswith(b"\xff\xd8"):
                sys.exit(f"Pexels {pexels_id}: not a JPEG")
            path.write_bytes(r.content)
            print(f"downloaded pexels {pexels_id} -> {path.name}")
        paths[name] = path
    return paths


def ensure_user(api: Api, key: str, password: str) -> str:
    email, name, _bio = USERS[key]
    credentials = {"email": email, "password": password}
    try:  # the account may exist from an earlier run
        return api.call("POST", "/auth/login", json=credentials)["access_token"]
    except RuntimeError:
        pass
    reg = api.call(
        "POST",
        "/auth/register",
        json={
            "email": email,
            "password": password,
            "name": name,
            "preferred_language": "ru",
            "accept_terms": True,
            "accept_privacy": True,
        },
    )
    token = reg.get("dev_verification_token")
    if token:
        api.call("POST", "/auth/verify-email", json={"token": token})
    elif reg.get("verification_required"):
        sys.exit(
            f"{email}: cannot sign in, and the backend gave no dev verification token. "
            "Use a backend with APP_ENV=development, or another --password-file if the "
            "account exists with a different password."
        )
    return api.call("POST", "/auth/login", json=credentials)["access_token"]


def jpeg(path: Path):
    return (path.name, path.read_bytes(), "image/jpeg")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument(
        "--api", required=True, help="backend base URL, e.g. http://127.0.0.1:18520"
    )
    ap.add_argument(
        "--password-file",
        required=True,
        type=Path,
        help="file whose first line is the password for all demo accounts",
    )
    ap.add_argument(
        "--staging", action="store_true", help="allow a non-local staging host"
    )
    ap.add_argument("--photo-cache", type=Path, default=DEFAULT_CACHE)
    args = ap.parse_args()

    api = Api(check_target(args.api, args.staging))
    password = args.password_file.read_text(encoding="utf-8").splitlines()[0].strip()
    if len(password) < 8:
        sys.exit("The demo password must be at least 8 characters.")
    photos = fetch_photos(args.photo_cache)

    tokens = {key: ensure_user(api, key, password) for key in USERS}
    mine = api.call("GET", "/users/me", tokens["kamila"])
    if mine.get("observation_count"):
        sys.exit(
            "Demo content already exists (demo.kamila has posts). Start from an empty DB."
        )

    for key, (_email, _name, bio) in USERS.items():
        fields = {"preferred_language": "ru", "allow_public_activity_view": True}
        if bio:
            fields["bio"] = bio
        if key in FAKE_PHONES:
            fields["phone_number"] = FAKE_PHONES[key]
        api.call("PATCH", "/users/me", tokens[key], json=fields)
    for key, photo in AVATARS.items():
        api.call(
            "POST",
            "/users/me/avatar",
            tokens[key],
            files={"avatar": jpeg(photos[photo])},
        )

    post_ids: dict[str, str] = {}

    def create_post(pid, author, photo, cat_name, status, kind, text, latlon):
        lat, lon = latlon
        data = {
            "description": text,
            "kind": kind,
            "new_cat_name": cat_name,
            "new_cat_status": status,
            "location": json.dumps({"latitude": lat, "longitude": lon}),
        }
        created = api.call(
            "POST",
            "/posts",
            tokens[author],
            data=data,
            files={"photos": jpeg(photos[photo])},
        )
        post_ids[pid] = created["id"]
        print(f"post {pid}: {cat_name} by {author}")
        time.sleep(1.1)  # distinct created_at, so the feed order is stable

    for row in POSTS:
        if row[0] != SECOND_IN_FEED:
            create_post(*row)

    lost_lat, lost_lon = LOST["location"]
    lost = api.call(
        "POST",
        "/lost-pets",
        tokens[LOST["owner"]],
        data={
            "pet_name": LOST["pet_name"],
            "additional_info": LOST["info"],
            "last_seen_location": json.dumps(
                {"latitude": lost_lat, "longitude": lost_lon}
            ),
            "owner_phone_publication_consent": "true",
        },
        files={"photos": jpeg(photos[LOST["photo"]])},
    )
    print("lost pet:", LOST["pet_name"])
    time.sleep(1.1)
    create_post(*next(row for row in POSTS if row[0] == SECOND_IN_FEED))
    adoption = api.call(
        "POST",
        "/adoption-posts",
        tokens[ADOPTION["owner"]],
        data={
            "pet_name": ADOPTION["pet_name"],
            "additional_info": ADOPTION["info"],
            "owner_contact_consent": "true",
        },
        files={"photos": jpeg(photos[ADOPTION["photo"]])},
    )
    print("adoption:", ADOPTION["pet_name"])

    for pid, likers in LIKES.items():
        for key in likers:
            api.call("POST", f"/posts/{post_ids[pid]}/likes", tokens[key])
    for pid, key, text in COMMENTS:
        api.call(
            "POST",
            f"/posts/{post_ids[pid]}/comments",
            tokens[key],
            json={"content": text},
        )
    api.call(
        "POST",
        f"/lost-pets/{lost['id']}/comments",
        tokens["aziz"],
        json={"content": "Разослал в чат нашей махалли, будем смотреть во дворах."},
    )
    api.call(
        "POST",
        f"/adoption-posts/{adoption['id']}/comments",
        tokens["nigora"],
        json={"content": "Какой милый! Можно приехать познакомиться в выходные?"},
    )

    # Clean screenshots: no unread badge from the demo likes and comments.
    for key in USERS:
        api.call("POST", "/notifications/read-all", tokens[key])

    print(
        json.dumps(
            {"posts": post_ids, "lost_pet": lost["id"], "adoption": adoption["id"]},
            indent=1,
        )
    )
    print("Done. Sign in on the device as", USERS["kamila"][0])


if __name__ == "__main__":
    main()
