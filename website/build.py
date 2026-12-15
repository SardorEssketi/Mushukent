"""Build the three static Mushukistan homepages with Python 3.10+."""

from __future__ import annotations

import hashlib
import html
import json
import shutil
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "dist"
BASE = "https://mushukistan.uz"
DEFAULT_LANG = "ru"
PATHS = {"ru": "/", "en": "/en/", "uz": "/uz/"}
PLAY_URL = "https://play.google.com/store/apps/details?id=uz.mushukistan.app"

CONTENT = {
    "en": {
        "title": "Mushukistan — Cats, Lost Pets & Pet Community in Uzbekistan",
        "description": "Discover cats, help lost pets, find veterinary services, and connect with animal lovers in Uzbekistan through Mushukistan.",
        "nav": ["How it works", "Map", "Community"], "open": "Open app", "open_short": "Open", "theme": "Switch color theme", "menu": "Open menu", "close_menu": "Close menu", "navigation": "Main navigation", "skip": "Skip to content",
        "hero": "The cats of Tashkent.", "hero_second": "On one map.",
        "intro": "A feed and a map of the street cats in your neighborhood. Help them, look for lost pets, find them a home.",
        "play": "Download for Android", "browser": "Open in browser", "map": "Explore map",
        "chips": [("lost", "Lost"), ("help", "Needs help"), ("home", "Looking for a home"), ("place", "Vet clinic nearby")],
        "statuses_title": "Who needs help right now",
        "statuses": [
            ("lost", "Lost", "A listing with photos and the place the pet was last seen. Neighbors can contact the owner.", "/map", "See on the map"),
            ("help", "Needs help", "A post about a cat that needs food or a vet. People nearby will see it.", "/feed", "Open the feed"),
            ("home", "Looking for a home", "A listing for a pet that needs a new home. Reply if you can take it in.", "/feed", "Browse listings"),
        ],
        "how_title": "How it works",
        "steps": [
            ("Mark", "A photo of the cat and a point on the map. Neighbors will know it by name."),
            ("Help", "Need food or a vet? People nearby will see the post."),
            ("Find", "Lost pets, and cats looking for a home."),
        ],
        "map_title": "Your whole neighborhood on one map",
        "map_body": "Cats, listings and pet care places near you.",
        "legend": [
            ("photo", "Photo pin: a cat from the feed"),
            ("lost", "Red ring: a lost pet"),
            ("help", "Amber ring: a cat that needs help"),
            ("cluster", "Black circle: several pins close together"),
            ("place", "Grey dot: a vet clinic, vet pharmacy or pet shop"),
        ],
        "map_action": "Open the map",
        "community_title": "A community close to home",
        "community": [
            ("Feed", "Posts about the cats in your neighborhood: likes, comments, saved posts.", "/feed", "Open the feed"),
            ("Forum", "Questions about health, food and care. The forum also links to a shared Telegram chat.", "/forum", "Open the forum"),
            ("Leaderboard", "The most active members by day, week and month.", "/leaderboards", "See the leaderboard"),
        ],
        "mission_title": "Care begins close to home.",
        "mission_body": "Mushukistan makes caring for animals in Uzbekistan more visible. A post, a timely reply or a lost pet listing helps neighbors act together.",
        "icon_alt": "Mushukistan app icon",
        "closing_title": "See who lives in your yard.",
        "closing_body": "Open the feed and the map in your browser, or install the app on Android.",
        "screens": {
            "map": "Mushukistan map of Tashkent with photo pins of cats, a lost-pet pin and layer filters; demo data",
            "feed": "Mushukistan feed with a cat post, its actions and the filter chips; demo data",
            "map_detail": "Part of the map: photo pins of cats, some with a red or amber status ring, and two cluster circles; demo data",
            "leaderboard": "Mushukistan leaderboard with period filters and post counts; demo accounts",
            "profile": "Mushukistan profile with activity counts, a photo grid of posts and account links; demo account",
        },
        "footer_tag": "A community for cats and the people who care for them.", "country": "Uzbekistan", "home": "Home", "app": "Application", "privacy": "Privacy policy", "terms": "Terms of service", "deletion": "Account deletion", "contact": "Contact", "language": "Language",
    },
    "ru": {
        "title": "Mushukistan — кошки, потерявшиеся питомцы и сообщество в Узбекистане",
        "description": "Находите кошек поблизости, помогайте искать потерявшихся питомцев, находите ветеринарные услуги и общайтесь с любителями животных в Узбекистане.",
        "nav": ["Как это работает", "Карта", "Сообщество"], "open": "Открыть приложение", "open_short": "Открыть", "theme": "Сменить тему", "menu": "Открыть меню", "close_menu": "Закрыть меню", "navigation": "Основная навигация", "skip": "Перейти к содержимому",
        "hero": "Коты Ташкента.", "hero_second": "На одной карте.",
        "intro": "Лента и карта уличных котов вашего района. Помогайте, ищите потерявшихся, пристраивайте.",
        "play": "Скачать для Android", "browser": "Открыть в браузере", "map": "Открыть карту",
        "chips": [("lost", "Потерялся"), ("help", "Нужна помощь"), ("home", "Ищет дом"), ("place", "Ветклиника рядом")],
        "statuses_title": "Кому нужна помощь прямо сейчас",
        "statuses": [
            ("lost", "Потерялся", "Объявление с фото и местом, где питомца видели в последний раз. Соседи смогут связаться с владельцем.", "/map", "Смотреть на карте"),
            ("help", "Нужна помощь", "Пост о кошке, которой нужен корм или врач. Его увидят люди рядом.", "/feed", "Открыть ленту"),
            ("home", "Ищет дом", "Объявление о питомце, которому ищут дом. Откликнитесь, если готовы его взять.", "/feed", "Смотреть объявления"),
        ],
        "how_title": "Как это работает",
        "steps": [
            ("Отмечайте", "Фото кота и точка на карте. Соседи узнают его по имени."),
            ("Помогайте", "Нужен корм или врач? Пост увидят люди рядом."),
            ("Находите", "Потерявшихся питомцев и котов, которые ищут дом."),
        ],
        "map_title": "Весь район на одной карте",
        "map_body": "Кошки, объявления и места для заботы о питомцах рядом с вами.",
        "legend": [
            ("photo", "Фото-метка: кошка из ленты"),
            ("lost", "Красное кольцо: питомец потерялся"),
            ("help", "Жёлтое кольцо: кошке нужна помощь"),
            ("cluster", "Чёрный круг: несколько меток рядом"),
            ("place", "Серая точка: ветклиника, ветаптека или зоомагазин"),
        ],
        "map_action": "Открыть карту",
        "community_title": "Сообщество рядом с вами",
        "community": [
            ("Лента", "Посты о кошках района: лайки, комментарии, сохранённые.", "/feed", "Открыть ленту"),
            ("Форум", "Вопросы о здоровье, корме и уходе. На форуме есть ссылка на общий чат в Telegram.", "/forum", "Открыть форум"),
            ("Лидеры", "Самые активные участники за день, неделю и месяц.", "/leaderboards", "Смотреть лидеров"),
        ],
        "mission_title": "Забота начинается рядом.",
        "mission_body": "Mushukistan делает заботу о животных в Узбекистане заметнее. Пост, вовремя написанный ответ или объявление о пропаже помогают соседям действовать вместе.",
        "icon_alt": "Значок приложения Mushukistan",
        "closing_title": "Посмотрите, кто живёт в вашем дворе.",
        "closing_body": "Откройте ленту и карту в браузере или установите приложение на Android.",
        "screens": {
            "map": "Карта Ташкента в Mushukistan с фото-метками кошек, меткой потерянного питомца и фильтрами слоёв; демонстрационные данные",
            "feed": "Лента Mushukistan с постом о кошке, действиями и фильтрами; демонстрационные данные",
            "map_detail": "Фрагмент карты: фото-метки кошек, часть с красным или жёлтым кольцом статуса, и два круга с числом меток; демонстрационные данные",
            "leaderboard": "Рейтинг Mushukistan с фильтрами периода и числом постов; демонстрационные аккаунты",
            "profile": "Профиль Mushukistan со счётчиками активности, сеткой фото постов и разделами аккаунта; демонстрационный аккаунт",
        },
        "footer_tag": "Сообщество для кошек и людей, которым они небезразличны.", "country": "Узбекистан", "home": "Главная", "app": "Приложение", "privacy": "Политика конфиденциальности", "terms": "Условия использования", "deletion": "Удаление аккаунта", "contact": "Связаться", "language": "Язык",
    },
    "uz": {
        "title": "Mushukistan — Oʻzbekistondagi mushuklar, yoʻqolgan uy hayvonlari va hamjamiyat",
        "description": "Mushukistan orqali yaqin atrofdagi mushuklarni toping, yoʻqolgan hayvonlarga yordam bering, veterinariya xizmatlarini izlang va Oʻzbekistondagi hamjamiyatga qoʻshiling.",
        "nav": ["Qanday ishlaydi", "Xarita", "Hamjamiyat"], "open": "Ilovani ochish", "open_short": "Ochish", "theme": "Rang mavzusini almashtirish", "menu": "Menyuni ochish", "close_menu": "Menyuni yopish", "navigation": "Asosiy navigatsiya", "skip": "Asosiy mazmunga oʻtish",
        "hero": "Toshkent mushuklari.", "hero_second": "Bitta xaritada.",
        "intro": "Mahallangizdagi koʻcha mushuklari tasmasi va xaritasi. Yordam bering, yoʻqolganlarni izlang, yangi uy toping.",
        "play": "Android uchun yuklab olish", "browser": "Brauzerda ochish", "map": "Xaritani ochish",
        "chips": [("lost", "Yoʻqolgan"), ("help", "Yordam kerak"), ("home", "Uy izlayapti"), ("place", "Yaqin atrofda vetklinika")],
        "statuses_title": "Hozir kimga yordam kerak",
        "statuses": [
            ("lost", "Yoʻqolgan", "Surat va jonivor oxirgi marta koʻrilgan joy koʻrsatilgan eʼlon. Qoʻshnilar egasi bilan bogʻlana oladi.", "/map", "Xaritada koʻrish"),
            ("help", "Yordam kerak", "Yem yoki veterinar kerak boʻlgan mushuk haqidagi post. Uni yaqin atrofdagilar koʻradi.", "/feed", "Tasmani ochish"),
            ("home", "Uy izlayapti", "Yangi uy izlayotgan jonivor haqidagi eʼlon. Uni olishga tayyor boʻlsangiz, javob yozing.", "/feed", "Eʼlonlarni koʻrish"),
        ],
        "how_title": "Bu qanday ishlaydi",
        "steps": [
            ("Belgilang", "Mushuk surati va xaritadagi nuqta. Qoʻshnilar uni ismidan taniydi."),
            ("Yordam bering", "Yem yoki veterinar kerakmi? Postni yaqin atrofdagilar koʻradi."),
            ("Toping", "Yoʻqolgan uy hayvonlari va uy izlayotgan mushuklar."),
        ],
        "map_title": "Butun mahalla bitta xaritada",
        "map_body": "Mushuklar, eʼlonlar va jonivorlar uchun foydali joylar yoningizda.",
        "legend": [
            ("photo", "Suratli belgi: tasmadagi mushuk"),
            ("lost", "Qizil halqa: jonivor yoʻqolgan"),
            ("help", "Sariq halqa: mushukka yordam kerak"),
            ("cluster", "Qora doira: yaqin joylashgan bir nechta belgi"),
            ("place", "Kulrang nuqta: veterinariya klinikasi, veterinariya dorixonasi yoki zoodoʻkon"),
        ],
        "map_action": "Xaritani ochish",
        "community_title": "Yoningizdagi hamjamiyat",
        "community": [
            ("Tasma", "Mahalla mushuklari haqidagi postlar: layklar, izohlar, saqlanganlar.", "/feed", "Tasmani ochish"),
            ("Forum", "Sogʻliq, ozuqa va parvarish haqidagi savollar. Forumda Telegramdagi umumiy chatga havola ham bor.", "/forum", "Forumni ochish"),
            ("Yetakchilar", "Kun, hafta va oy boʻyicha eng faol ishtirokchilar.", "/leaderboards", "Yetakchilarni koʻrish"),
        ],
        "mission_title": "Gʻamxoʻrlik yonimizdan boshlanadi.",
        "mission_body": "Mushukistan Oʻzbekistonda hayvonlarga gʻamxoʻrlikni koʻzga koʻrinadigan qiladi. Post, oʻz vaqtida yozilgan javob yoki yoʻqolgan jonivor haqidagi eʼlon qoʻshnilarga birga harakat qilishga yordam beradi.",
        "icon_alt": "Mushukistan ilovasi belgisi",
        "closing_title": "Hovlingizda kim yashashini koʻring.",
        "closing_body": "Tasma va xaritani brauzerda oching yoki ilovani Androidga oʻrnating.",
        "screens": {
            "map": "Mushukistan xaritasida Toshkent: mushuklarning suratli belgilari, yoʻqolgan jonivor belgisi va qatlam filtrlari; namunaviy maʼlumotlar",
            "feed": "Mushukistan tasmasida mushuk posti, amallar va filtrlar; namunaviy maʼlumotlar",
            "map_detail": "Xarita qismi: mushuklarning suratli belgilari, baʼzilarida qizil yoki sariq holat halqasi va belgilar soni yozilgan ikkita doira; namunaviy maʼlumotlar",
            "leaderboard": "Mushukistan reytingida davr filtrlari va postlar soni; namunaviy hisoblar",
            "profile": "Mushukistan profilida faollik hisoblagichlari, postlar suratlari toʻri va hisob boʻlimlari; namunaviy hisob",
        },
        "footer_tag": "Mushuklar va ularga befarq boʻlmagan insonlar hamjamiyati.", "country": "Oʻzbekiston", "home": "Bosh sahifa", "app": "Ilova", "privacy": "Maxfiylik siyosati", "terms": "Foydalanish shartlari", "deletion": "Hisobni oʻchirish", "contact": "Bogʻlanish", "language": "Til",
    },
}

# One 24 px outline icon per status (2 px stroke, as the app's Material outline set).
STATUS_ICONS = {
    "lost": '<circle cx="11" cy="11" r="6.5"/><path d="m16 16 4.5 4.5"/>',
    "help": '<path d="M12 20.3s-7.5-4.6-7.5-10.1A4.2 4.2 0 0 1 12 7.7a4.2 4.2 0 0 1 7.5 2.5c0 5.5-7.5 10.1-7.5 10.1Z"/>',
    "home": '<path d="M4 11.2 12 4.5l8 6.7"/><path d="M6.5 9.5v10h11v-10"/><path d="M10 19.5v-5h4v5"/>',
}


def e(value: str) -> str:
    return html.escape(value, quote=True)


def asset(name: str, content: bytes) -> str:
    digest = hashlib.sha256(content).hexdigest()[:12]
    filename = f"{Path(name).stem}.{digest}{Path(name).suffix}"
    (OUT / "landing-assets" / filename).write_bytes(content)
    return "/landing-assets/" + filename


def favicon_ico(png: bytes) -> bytes:
    """Wrap the existing square logo PNG in a one-image ICO container (no re-encoding).

    `/favicon.ico` is requested by crawlers and browsers regardless of the page's
    `<link rel="icon">`; serving the real icon there keeps it from falling through to
    the Flutter HTML shell. PNG-compressed ICO entries are the standard format since
    Windows Vista and are supported by browsers and Google.
    """
    if png[:8] != b"\x89PNG\r\n\x1a\n" or png[12:16] != b"IHDR":
        raise ValueError("favicon source must be a PNG")
    width, height = struct.unpack(">II", png[16:24])
    if width != height or not 16 <= width <= 256:
        raise ValueError(f"favicon source must be square and 16-256 px, got {width}x{height}")
    size = width % 256  # 0 means 256 in an ICO directory entry
    header = struct.pack("<HHH", 0, 1, 1)
    entry = struct.pack("<BBBBHHII", size, size, 0, 0, 1, 32, len(png), 6 + 16)
    return header + entry + png


def screenshot_assets() -> dict:
    source = ROOT / "src/screenshots"
    reviewed = json.loads((source / "publication.json").read_text(encoding="utf-8"))
    names = ("map", "feed", "leaderboard", "profile")
    expected = {f"app-{lang}-{name}-{width}.{ext}" for lang in CONTENT for name in names
                for width in (270, 540) for ext in ("webp", "jpg")}
    assert set(reviewed["variants"]) == expected, "Screenshot allowlist changed; review required"
    # One set per page language: each page shows the app in its own language.
    result = {}
    for lang in CONTENT:
        result[lang] = {}
        for name in names:
            result[lang][name] = {}
            for extension in ("webp", "jpg"):
                result[lang][name][extension] = {}
                for width in (270, 540):
                    filename = f"app-{lang}-{name}-{width}.{extension}"
                    data = (source / filename).read_bytes()
                    assert hashlib.sha256(data).hexdigest() == reviewed["variants"][filename]["sha256"], filename
                    result[lang][name][extension][width] = asset(filename, data)
    return result


def app_choices(c: dict) -> str:
    """Two ways in: the Android app from Google Play (ink pill) or the web app (outline pill)."""
    return (f'<div class="app-choices"><a class="button button-primary" href="{PLAY_URL}">{e(c["play"])}</a>'
            f'<a class="button button-outline" href="/feed">{e(c["browser"])}</a></div>')


def picture(files: dict, alt: str, sizes: str, eager: bool = False) -> str:
    """A reviewed app capture: WebP with a JPEG fallback, reserved dimensions, native ratio."""
    webp = ", ".join(f"{files['webp'][width]} {width}w" for width in (270, 540))
    jpeg = ", ".join(f"{files['jpg'][width]} {width}w" for width in (270, 540))
    loading = 'loading="eager" fetchpriority="high"' if eager else 'loading="lazy"'
    return (f'<picture><source type="image/webp" srcset="{webp}" sizes="{sizes}">'
            f'<img src="{files["jpg"][540]}" srcset="{jpeg}" sizes="{sizes}" width="540" height="1106" '
            f'alt="{e(alt)}" {loading} decoding="async"></picture>')


def phone(files: dict, alt: str, sizes: str, name: str, eager: bool = False) -> str:
    return f'<div class="phone phone-{name}">{picture(files, alt, sizes, eager)}</div>'


def page(lang: str, c: dict, assets: dict[str, str]) -> str:
    path = PATHS[lang]
    shots, alts = assets["screens"][lang], c["screens"]
    hreflang = "\n".join(f'<link rel="alternate" hreflang="{code}" href="{BASE}{url}">' for code, url in [("ru", "/"), ("en", "/en/"), ("uz", "/uz/"), ("x-default", "/")])
    links = "".join(f'<a href="{url}" hreflang="{code}" lang="{code}" aria-current="{"page" if code == lang else "false"}">{label}</a>' for code, url, label in [("ru", "/", "RU"), ("en", "/en/", "EN"), ("uz", "/uz/", "UZ")])
    anchors = "".join(f'<a href="#{target}">{e(label)}</a>' for target, label in zip(("how", "map", "community"), c["nav"]))
    # Decorative: the same three status words follow as headings in the next section.
    chips = "".join(f'<li class="chip chip-{kind}"><span class="chip-dot"></span>{e(label)}</li>' for kind, label in c["chips"])
    statuses = "\n".join(
        f'<li class="status-card status-{kind}"><span class="status-icon" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">{STATUS_ICONS[kind]}</svg></span>'
        f'<h3>{e(word)}</h3><p>{e(body)}</p><a class="pill-link" href="{url}">{e(action)}</a></li>'
        for kind, word, body, url, action in c["statuses"])
    steps = "\n".join(f'<li><span class="step-number" aria-hidden="true">0{i}</span><div><h3>{e(title)}</h3><p>{e(body)}</p></div></li>' for i, (title, body) in enumerate(c["steps"], 1))
    legend = "".join(f'<li><span class="glyph glyph-{kind}" aria-hidden="true">{"2" if kind == "cluster" else ""}</span>{e(label)}</li>' for kind, label in c["legend"])
    community = "\n".join(f'<li><div><h3>{e(title)}</h3><p>{e(body)}</p></div><a class="pill-link" href="{url}">{e(action)}</a></li>' for title, body, url, action in c["community"])
    structured = json.dumps([
        {"@context": "https://schema.org", "@type": "Organization", "name": "Mushukistan", "url": BASE, "logo": BASE + assets["logo"]},
        {"@context": "https://schema.org", "@type": "WebSite", "name": "Mushukistan", "url": BASE, "inLanguage": ["en", "ru", "uz"]},
    ], ensure_ascii=False).replace("<", "\\u003c")
    return f'''<!doctype html>
<html lang="{lang}" data-theme="auto">
<head>
  <meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="color-scheme" content="light dark"><meta name="theme-color" content="#ffffff" media="(prefers-color-scheme: light)"><meta name="theme-color" content="#0f0f10" media="(prefers-color-scheme: dark)">
  <title>{e(c['title'])}</title><meta name="description" content="{e(c['description'])}">
  <link rel="canonical" href="{BASE}{path}">
  {hreflang}
  <meta property="og:type" content="website"><meta property="og:site_name" content="Mushukistan"><meta property="og:locale" content="{'en_US' if lang == 'en' else 'ru_RU' if lang == 'ru' else 'uz_UZ'}">
  <meta property="og:title" content="{e(c['title'])}"><meta property="og:description" content="{e(c['description'])}"><meta property="og:url" content="{BASE}{path}"><meta property="og:image" content="{BASE}{assets['social'][lang]}"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta property="og:image:alt" content="{e(c['footer_tag'])}">
  <meta name="twitter:card" content="summary_large_image"><meta name="twitter:title" content="{e(c['title'])}"><meta name="twitter:description" content="{e(c['description'])}"><meta name="twitter:image" content="{BASE}{assets['social'][lang]}">
  <link rel="icon" type="image/png" href="{assets['logo']}"><link rel="preload" as="font" type="font/ttf" href="{assets['font']}" crossorigin>
  <link rel="stylesheet" href="{assets['css']}"><script src="{assets['js']}" defer></script>
  <script type="application/ld+json">{structured}</script>
  <noscript><style>.theme-toggle,.menu-toggle{{display:none!important}}@media(max-width:900px){{.mobile-nav[hidden]{{display:flex!important}}}}</style></noscript>
</head>
<body>
  <a class="skip-link" href="#main">{e(c['skip'])}</a>
  <header class="site-header"><div class="container header-inner">
    <a class="brand" href="{path}" aria-label="Mushukistan — {e(c['home'])}">Mushukistan<span class="brand-dot" aria-hidden="true">.</span></a>
    <nav class="desktop-nav" aria-label="{e(c['navigation'])}">{anchors}</nav>
    <div class="header-actions"><div class="language" role="group" aria-label="{e(c['language'])}">{links}</div><button class="theme-toggle" type="button" aria-pressed="false" aria-label="{e(c['theme'])}" title="{e(c['theme'])}"><svg viewBox="0 0 24 24" fill="none" aria-hidden="true"><path d="M12 2.5v2m0 15v2m9.5-9.5h-2m-15 0h-2m16.22-6.72-1.42 1.42M6.7 17.3l-1.42 1.42m13.44 0-1.42-1.42M6.7 6.7 5.28 5.28M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0Z" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/></svg></button><a class="button button-small header-cta header-open" href="/feed" aria-label="{e(c['open'])}">{e(c['open_short'])}</a><button class="menu-toggle" type="button" aria-label="{e(c['menu'])}" data-open-label="{e(c['menu'])}" data-close-label="{e(c['close_menu'])}" aria-expanded="false" aria-controls="mobile-nav"><span></span><span></span></button></div>
  </div><nav id="mobile-nav" class="mobile-nav container" aria-label="{e(c['navigation'])}" hidden>{anchors}<div class="mobile-languages" role="group" aria-label="{e(c['language'])}">{links}</div>{app_choices(c)}</nav></header>
  <main id="main"><section class="hero"><div class="container hero-grid"><div class="hero-copy"><h1>{e(c['hero'])}<br><span class="hero-second">{e(c['hero_second'])}</span></h1><p class="hero-intro">{e(c['intro'])}</p><div class="hero-actions">{app_choices(c)}</div></div><div class="hero-visual">{phone(shots['map'], alts['map'], "(max-width: 560px) 218px, 284px", "hero", eager=True)}<ul class="hero-chips" aria-hidden="true">{chips}</ul></div></div></section>
  <section id="statuses" class="statuses section" aria-labelledby="statuses-title"><div class="container"><h2 id="statuses-title">{e(c['statuses_title'])}</h2><ul class="status-grid">{statuses}</ul></div></section>
  <section id="how" class="how section" aria-labelledby="how-title"><div class="container how-grid"><div class="how-copy"><h2 id="how-title">{e(c['how_title'])}</h2><ol class="steps">{steps}</ol></div>{phone(shots['feed'], alts['feed'], "(max-width: 560px) 218px, 264px", "feed")}</div></section>
  <section id="map" class="map section" aria-labelledby="map-title"><div class="container"><div class="map-panel"><div class="map-copy"><h2 id="map-title">{e(c['map_title'])}</h2><p>{e(c['map_body'])}</p><ul class="legend">{legend}</ul><a class="button button-primary button-medium" href="/map">{e(c['map_action'])}</a></div><div class="map-window">{picture(shots['map'], alts['map_detail'], "(max-width: 900px) 100vw, 600px")}</div></div></div></section>
  <section id="community" class="community section" aria-labelledby="community-title"><div class="container community-grid"><div class="community-copy"><h2 id="community-title">{e(c['community_title'])}</h2><ul class="community-list">{community}</ul></div><div class="phone-pair">{phone(shots['leaderboard'], alts['leaderboard'], "(max-width: 560px) 40vw, 224px", "leaderboard")}{phone(shots['profile'], alts['profile'], "(max-width: 560px) 40vw, 224px", "profile")}</div></div></section>
  <section id="mission" class="mission section" aria-labelledby="mission-title"><div class="container mission-panel"><img class="app-icon" src="{assets['logo']}" width="192" height="192" alt="{e(c['icon_alt'])}" loading="lazy" decoding="async"><div><h2 id="mission-title">{e(c['mission_title'])}</h2><p>{e(c['mission_body'])}</p></div></div></section>
  <section class="final-cta section" aria-labelledby="closing-title"><div class="container"><h2 id="closing-title">{e(c['closing_title'])}</h2><p>{e(c['closing_body'])}</p>{app_choices(c)}</div></section></main>
  <footer class="site-footer"><div class="container footer-top"><div><a class="brand" href="{path}">Mushukistan<span class="brand-dot" aria-hidden="true">.</span></a><p>{e(c['footer_tag'])}</p><div class="footer-languages" role="group" aria-label="{e(c['language'])}">{links}</div></div><nav aria-label="{e(c['navigation'])}"><a href="{path}">{e(c['home'])}</a><a href="/feed">{e(c['app'])}</a><a href="/map">{e(c['map'])}</a><a href="/privacy">{e(c['privacy'])}</a><a href="/legal/terms">{e(c['terms'])}</a><a href="/delete-account">{e(c['deletion'])}</a><a href="mailto:sardor.datascience@gmail.com">{e(c['contact'])}</a></nav></div><div class="container footer-bottom"><span>© Mushukistan</span><span>{e(c['country'])}</span></div></footer>
</body></html>'''


def main() -> None:
    if OUT.exists():
        shutil.rmtree(OUT)
    (OUT / "landing-assets").mkdir(parents=True)
    font_url = asset("onest.ttf", (ROOT / "src/onest.ttf").read_bytes())
    assets = {
        "font": font_url,
        "css": asset("site.css", (ROOT / "src/site.css").read_text(encoding="utf-8").replace("__FONT__", font_url).encode("utf-8")),
        "js": asset("site.js", (ROOT / "src/site.js").read_bytes()),
        "social": {lang: asset(f"social-{lang}.png", (ROOT / f"src/social-{lang}.png").read_bytes()) for lang in CONTENT},
        "logo": asset("logo.png", (ROOT / "src/logo.png").read_bytes()),
        "screens": screenshot_assets(),
    }
    for lang, content in CONTENT.items():
        target = OUT if lang == DEFAULT_LANG else OUT / lang
        target.mkdir(parents=True, exist_ok=True)
        (target / "index.html").write_text(page(lang, content, assets), encoding="utf-8")
    # Stable, unhashed URL: Nginx serves it at /favicon.ico (see infrastructure/nginx).
    (OUT / "favicon.ico").write_bytes(favicon_ico((ROOT / "src/logo.png").read_bytes()))
    (OUT / "robots.txt").write_text("User-agent: *\nAllow: /\nSitemap: https://mushukistan.uz/sitemap.xml\n", encoding="utf-8")
    urls = "".join(f"<url><loc>{BASE}{path}</loc></url>" for path in ["/", "/en/", "/uz/"])
    (OUT / "sitemap.xml").write_text(f'<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">{urls}</urlset>', encoding="utf-8")
    print(f"Built {OUT}")


if __name__ == "__main__":
    main()
