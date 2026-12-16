"""Build the three static Mushukistan homepages with Python 3.10+."""

from __future__ import annotations

import hashlib
import html
import json
import re
import shutil
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "dist"
BASE = "https://mushukistan.uz"
DEFAULT_LANG = "ru"
PATHS = {"ru": "/", "en": "/en/", "uz": "/uz/"}
PLAY_URL = "https://play.google.com/store/apps/details?id=uz.mushukistan.app"

# The demo posts of the notice board and of the statuses section. The photographs are Pexels
# photographs (website/SOURCES.md), resized by tool/prepare_photos.py: id -> (width, height of
# the largest file, the widths on disk).
PHOTOS = {
    "lost": ("11325933", 600, 900, (400, 600)),
    "help": ("1416791", 800, 533, (400, 800)),
    "home": ("1870376", 800, 533, (400, 800)),
}

CONTENT = {
    "en": {
        "title": "Mushukistan — Cats, Lost Pets & Pet Community in Uzbekistan",
        "description": "Discover cats, help lost pets, find veterinary services, and connect with animal lovers in Uzbekistan through Mushukistan.",
        "nav": [("#how", "How it works"), ("/map", "Map"), ("/forum", "Forum")],
        "open": "Open app", "open_short": "Open", "theme": "Switch color theme", "menu": "Open menu", "close_menu": "Close menu", "navigation": "Main navigation", "skip": "Skip to content",
        "eyebrow": "A notice board for the cats of Tashkent",
        "hero": ("Neighbors help ", "cats", "."),
        "intro": "Find a lost pet, help a cat by your building, find it a new home: neighbors see the post on the map and respond.",
        "play": "Download for Android", "browser": "Open in browser", "map": "Map",
        "qr_title": "Install on your phone",
        "qr_body": "Point your phone camera at the code to open the app on Google Play.",
        "qr_alt": "QR code: Mushukistan on Google Play",
        "board_label": "Example posts around the app's feed; demo data",
        "posts": {
            "lost": ("Ginger", "Red collar with a bell, answers to his name.", "Chilanzar",
                     "Very friendly, answers to his name. Red collar with a bell.",
                     "Ginger, a ginger cat on a street; demo data"),
            "help": ("Coal", "Limping on a front paw, needs a vet.", "Mirabad",
                     "Limping on a front paw, needs a vet. Who can drive him there?",
                     "Coal, a black cat on a concrete ledge; demo data"),
            "home": ("Peach", "Kitten, 3 months old, litter-trained.", "Yunusabad",
                     "Kitten, 3 months old, litter-trained. Looking for a caring family.",
                     "Peach, a ginger and white kitten; demo data"),
        },
        "statuses_title": "Who needs help right now",
        "statuses_sub": "Three kinds of posts. A color always comes with its word, so the urgent ones stand out.",
        "statuses": [
            ("lost", "Lost", "A listing with photos and the place the pet was last seen. Neighbors can contact the owner.", "/map", "See on the map"),
            ("help", "Needs help", "A post about a cat that needs food or a vet. People nearby will see it.", "/feed", "Open the feed"),
            ("home", "Looking for a home", "A listing for a pet that needs a new home. Reply if you can take it in.", "/feed", "Browse listings"),
        ],
        "seen": "Last seen",
        "live_open": "Open post", "unnamed": "Unnamed cat",
        "how_title": "How it works",
        "how_sub": "One post, and the whole courtyard knows the cat.",
        "steps": [
            ("Mark a cat", "A photo and a point on the map. Neighbors will know the cat by its name and its place."),
            ("Neighbors respond", "Comments, replies and lost pets nearby come to you as notifications."),
            ("The cat finds its people", "The owner who is looking for it, or a family ready to take it in."),
        ],
        "chat": (("Kamila", "What a handsome cat! Thank you for feeding him."), "Thank you! Come and visit."),
        "notes": [
            ("comment", "Malika commented on your post", "“Can I come and see Peach on Saturday?”", "Mon, Dec 14, 5:17 PM"),
            ("lost", "Lost pet nearby", "", "Mon, Dec 14, 6:02 PM"),
        ],
        "forum_title": "Ask the neighbors",
        "forum_body": "On the forum, cat people ask questions and share what helped: which vet to see, what to feed, how to help a street cat.",
        "forum_action": "Open the forum",
        "forum_sections": ("Health and vets", "Food and care", "Behaviour and training", "Street cats"),
        "forum_topic": "How often should a cat see a vet?",
        "forum_replies": "Replies",
        "forum_reply": ("Jasur", "We go once a year for vaccines. I can recommend a clinic nearby."),
        "closing_title": "Who lives in your courtyard?",
        "closing_body": "Open the map in your browser. You don't need to install anything to start.",
        "map_action": "Open the map",
        "card_title": "The app for Android",
        "card_body": "Turn on lost pets nearby alerts, and the app tells you when a pet goes missing within 500 m of you.",
        "screens": {
            "feed": "Mushukistan feed with a cat post, its actions and the filter chips; demo data",
            "map_detail": "Part of the Mushukistan map: photo pins with cat ears, some with a red or amber status ring; demo data",
        },
        "footer_tag": "A community for cats and the people who care for them.", "country": "Uzbekistan", "home": "Home", "app": "Application", "privacy": "Privacy policy", "terms": "Terms of service", "deletion": "Account deletion", "contact": "Contact", "language": "Language",
    },
    "ru": {
        "title": "Mushukistan — кошки, потерявшиеся питомцы и сообщество в Узбекистане",
        "description": "Находите кошек поблизости, помогайте искать потерявшихся питомцев, находите ветеринарные услуги и общайтесь с любителями животных в Узбекистане.",
        "nav": [("#how", "Как это работает"), ("/map", "Карта"), ("/forum", "Форум")],
        "open": "Открыть приложение", "open_short": "Открыть", "theme": "Сменить тему", "menu": "Открыть меню", "close_menu": "Закрыть меню", "navigation": "Основная навигация", "skip": "Перейти к содержимому",
        "eyebrow": "Доска объявлений о кошках Ташкента",
        "hero": ("Соседи помогают ", "кошкам", "."),
        "intro": "Найти потерявшегося питомца, помочь кошке у подъезда, найти ей новый дом — соседи увидят пост на карте и откликнутся.",
        "play": "Скачать для Android", "browser": "Открыть в браузере", "map": "Карта",
        "qr_title": "Установите на телефон",
        "qr_body": "Наведите камеру телефона на код, чтобы открыть приложение в Google Play.",
        "qr_alt": "QR-код: Mushukistan в Google Play",
        "board_label": "Примеры объявлений вокруг ленты приложения; демонстрационные данные",
        "posts": {
            "lost": ("Рыжик", "Красный ошейник с бубенчиком, отзывается на имя.", "Чиланзар",
                     "Очень ласковый, отзывается на имя. Красный ошейник с бубенчиком.",
                     "Рыжик, рыжий кот на улице; демонстрационные данные"),
            "help": ("Уголёк", "Хромает на переднюю лапу, нужен ветеринар.", "Мирабад",
                     "Хромает на переднюю лапу, нужен ветеринар. Кто может отвезти?",
                     "Уголёк, чёрная кошка на бетонном выступе; демонстрационные данные"),
            "home": ("Персик", "Котёнок, 3 месяца, приучен к лотку.", "Юнусабад",
                     "Котёнок, 3 месяца, приучен к лотку. Ищем заботливую семью.",
                     "Персик, рыже-белый котёнок; демонстрационные данные"),
        },
        "statuses_title": "Кому нужна помощь прямо сейчас",
        "statuses_sub": "Три вида объявлений. Цвет всегда идёт вместе со словом, чтобы срочное было видно сразу.",
        "statuses": [
            ("lost", "Потерялся", "Объявление с фото и местом, где питомца видели в последний раз. Соседи смогут связаться с владельцем.", "/map", "Смотреть на карте"),
            ("help", "Нужна помощь", "Пост о кошке, которой нужен корм или врач. Его увидят люди рядом.", "/feed", "Открыть ленту"),
            ("home", "Ищет дом", "Объявление о питомце, которому ищут дом. Откликнитесь, если готовы его взять.", "/feed", "Смотреть объявления"),
        ],
        "seen": "Где видели в последний раз",
        "live_open": "Открыть пост", "unnamed": "Кошка без имени",
        "how_title": "Как это работает",
        "how_sub": "Один пост — и о кошке знает весь двор.",
        "steps": [
            ("Отметьте кошку", "Фото и точка на карте. Соседи узнают кошку по имени и по месту."),
            ("Соседи откликнутся", "Комментарии, ответы и пропавшие питомцы рядом приходят в уведомления."),
            ("Кошка находит своих", "Хозяина, который её ищет, или семью, которая готова её взять."),
        ],
        "chat": (("Камила", "Какой красавец! Спасибо, что кормите."), "Спасибо! Заходите в гости."),
        "notes": [
            ("comment", "Малика: комментарий к вашей публикации", "«Можно приехать посмотреть Персика в субботу?»", "пн, 14 дек. 17:17"),
            ("lost", "Рядом пропал питомец", "", "пн, 14 дек. 18:02"),
        ],
        "forum_title": "Спросите соседей",
        "forum_body": "На форуме кошатники спрашивают и делятся опытом: к какому ветеринару пойти, чем кормить, как помочь уличной кошке.",
        "forum_action": "Открыть форум",
        "forum_sections": ("Здоровье и ветеринары", "Питание и уход", "Поведение и воспитание", "Уличные кошки"),
        "forum_topic": "Как часто водить кошку к ветеринару?",
        "forum_replies": "Ответы",
        "forum_reply": ("Жасур", "Мы ходим раз в год, на прививки. Могу подсказать клинику рядом."),
        "closing_title": "Кто живёт в вашем дворе?",
        "closing_body": "Откройте карту в браузере. Чтобы начать, ничего устанавливать не нужно.",
        "map_action": "Открыть карту",
        "card_title": "Приложение для Android",
        "card_body": "Включите оповещения о пропавших питомцах рядом — приложение сообщит, если в 500 м от вас потеряется питомец.",
        "screens": {
            "feed": "Лента Mushukistan с постом о кошке, действиями и фильтрами; демонстрационные данные",
            "map_detail": "Фрагмент карты Mushukistan: фото-метки с кошачьими ушками, часть с красным или жёлтым кольцом статуса; демонстрационные данные",
        },
        "footer_tag": "Сообщество для кошек и людей, которым они небезразличны.", "country": "Узбекистан", "home": "Главная", "app": "Приложение", "privacy": "Политика конфиденциальности", "terms": "Условия использования", "deletion": "Удаление аккаунта", "contact": "Связаться", "language": "Язык",
    },
    "uz": {
        "title": "Mushukistan — Oʻzbekistondagi mushuklar, yoʻqolgan uy hayvonlari va hamjamiyat",
        "description": "Mushukistan orqali yaqin atrofdagi mushuklarni toping, yoʻqolgan hayvonlarga yordam bering, veterinariya xizmatlarini izlang va Oʻzbekistondagi hamjamiyatga qoʻshiling.",
        "nav": [("#how", "Qanday ishlaydi"), ("/map", "Xarita"), ("/forum", "Forum")],
        "open": "Ilovani ochish", "open_short": "Ochish", "theme": "Rang mavzusini almashtirish", "menu": "Menyuni ochish", "close_menu": "Menyuni yopish", "navigation": "Asosiy navigatsiya", "skip": "Asosiy mazmunga oʻtish",
        "eyebrow": "Toshkent mushuklari haqida eʼlonlar taxtasi",
        "hero": ("Qoʻshnilar ", "mushuklarga", " yordam beradi."),
        "intro": "Yoʻqolgan jonivorni topish, uy yonidagi mushukka yordam berish, unga yangi uy topish: qoʻshnilar postni xaritada koʻrib, javob yozadi.",
        "play": "Android uchun yuklab olish", "browser": "Brauzerda ochish", "map": "Xarita",
        "qr_title": "Telefonga oʻrnating",
        "qr_body": "Ilovani Google Play doʻkonida ochish uchun telefon kamerasini kodga qarating.",
        "qr_alt": "QR-kod: Google Play doʻkonidagi Mushukistan",
        "board_label": "Ilova tasmasi atrofidagi eʼlon misollari; namunaviy maʼlumotlar",
        "posts": {
            "lost": ("Malla", "Qoʻngʻiroqchali qizil boʻyinbogʻi bor, ismini aytsangiz keladi.", "Chilonzor",
                     "Juda erkatoy, ismini aytsangiz keladi. Qoʻngʻiroqchali qizil boʻyinbogʻi bor.",
                     "Malla, koʻchadagi malla mushuk; namunaviy maʼlumotlar"),
            "help": ("Qoravoy", "Old oyogʻida oqsoqlanyapti, veterinar kerak.", "Mirobod",
                     "Old oyogʻida oqsoqlanyapti, veterinar kerak. Kim olib bora oladi?",
                     "Qoravoy, beton toʻsiq ustidagi qora mushuk; namunaviy maʼlumotlar"),
            "home": ("Shaftoli", "Mushukcha, 3 oylik, lotokka oʻrgatilgan.", "Yunusobod",
                     "Mushukcha, 3 oylik, lotokka oʻrgatilgan. Gʻamxoʻr oila izlayapmiz.",
                     "Shaftoli, malla-oq mushukcha; namunaviy maʼlumotlar"),
        },
        "statuses_title": "Hozir kimga yordam kerak",
        "statuses_sub": "Uch xil eʼlon. Rang doim soʻz bilan birga keladi, shunda shoshilinch eʼlon darhol koʻzga tashlanadi.",
        "statuses": [
            ("lost", "Yoʻqolgan", "Surat va jonivor oxirgi marta koʻrilgan joy koʻrsatilgan eʼlon. Qoʻshnilar egasi bilan bogʻlana oladi.", "/map", "Xaritada koʻrish"),
            ("help", "Yordam kerak", "Yem yoki veterinar kerak boʻlgan mushuk haqidagi post. Uni yaqin atrofdagilar koʻradi.", "/feed", "Tasmani ochish"),
            ("home", "Uy izlayapti", "Yangi uy izlayotgan jonivor haqidagi eʼlon. Uni olishga tayyor boʻlsangiz, javob yozing.", "/feed", "Eʼlonlarni koʻrish"),
        ],
        "seen": "Oxirgi marta koʻrilgan joy",
        "live_open": "Postni ochish", "unnamed": "Nomsiz mushuk",
        "how_title": "Bu qanday ishlaydi",
        "how_sub": "Bitta post — va mushuk haqida butun hovli biladi.",
        "steps": [
            ("Mushukni belgilang", "Surat va xaritadagi nuqta. Qoʻshnilar mushukni ismi va joyidan taniydi."),
            ("Qoʻshnilar javob beradi", "Izohlar, javoblar va yaqindagi yoʻqolgan jonivorlar bildirishnoma boʻlib keladi."),
            ("Mushuk oʻz odamlarini topadi", "Uni izlayotgan egasini yoki uni olishga tayyor oilani."),
        ],
        "chat": (("Kamila", "Qanday chiroyli! Boqayotganingiz uchun rahmat."), "Rahmat! Mehmonga keling."),
        "notes": [
            ("comment", "Malika postingizga izoh yozdi", "«Shanba kuni Shaftolini koʻrgani borsam boʻladimi?»", "Du, 14-dek. 17:17"),
            ("lost", "Yaqinda jonivor yoʻqoldi", "", "Du, 14-dek. 18:02"),
        ],
        "forum_title": "Qoʻshnilardan soʻrang",
        "forum_body": "Forumda mushuksevarlar savol beradi va tajriba ulashadi: qaysi veterinarga borish, nima bilan boqish, koʻcha mushukiga qanday yordam berish.",
        "forum_action": "Forumni ochish",
        "forum_sections": ("Salomatlik va veterinarlar", "Ovqatlanish va parvarish", "Xulq-atvor va tarbiya", "Koʻcha mushuklari"),
        "forum_topic": "Mushukni veterinarga qanchalik tez-tez olib borish kerak?",
        "forum_replies": "Javoblar",
        "forum_reply": ("Jasur", "Biz yiliga bir marta emlashga boramiz. Yaqindagi klinikani aytib bera olaman."),
        "closing_title": "Hovlingizda kim yashaydi?",
        "closing_body": "Xaritani brauzerda oching. Boshlash uchun hech narsa oʻrnatish shart emas.",
        "map_action": "Xaritani ochish",
        "card_title": "Android uchun ilova",
        "card_body": "Yaqindagi yoʻqolgan jonivorlar haqidagi bildirishnomalarni yoqing: sizdan 500 m ichida jonivor yoʻqolsa, ilova xabar beradi.",
        "screens": {
            "feed": "Mushukistan tasmasida mushuk posti, amallar va filtrlar; namunaviy maʼlumotlar",
            "map_detail": "Mushukistan xaritasining bir qismi: mushuk quloqchalari bor suratli belgilar, baʼzilarida qizil yoki sariq holat halqasi; namunaviy maʼlumotlar",
        },
        "footer_tag": "Mushuklar va ularga befarq boʻlmagan insonlar hamjamiyati.", "country": "Oʻzbekiston", "home": "Bosh sahifa", "app": "Ilova", "privacy": "Maxfiylik siyosati", "terms": "Foydalanish shartlari", "deletion": "Hisobni oʻchirish", "contact": "Bogʻlanish", "language": "Til",
    },
}

# 24 px outline icons (2 px stroke, as the app's Material outline set).
ICONS = {
    "lost": '<circle cx="10.5" cy="10.5" r="6.5"/><path d="m15.5 15.5 5 5"/>',
    "help": '<path d="M12 20s-7.6-4.7-9.3-9.3C1.6 7.5 3.7 4.5 7 4.5c2.1 0 3.8 1.2 5 3 1.2-1.8 2.9-3 5-3 3.3 0 5.4 3 4.3 6.2C19.6 15.3 12 20 12 20z"/>',
    "home": '<path d="M3.5 10.5 12 3.5l8.5 7V19a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5 0 0 1 3.5 19z"/><path d="M9.5 20.5v-5.5h5v5.5"/>',
    "place": '<path d="M12 21s-7-6.2-7-11.5a7 7 0 0 1 14 0C19 14.8 12 21 12 21z"/><circle cx="12" cy="9.5" r="2.5"/>',
    "download": '<path d="M12 3.5v11M7.5 10 12 14.5 16.5 10M5 16v2.5A1.5 1.5 0 0 0 6.5 20h11a1.5 1.5 0 0 0 1.5-1.5V16"/>',
    "comment": '<path d="M4.5 5h15v11H9.5l-5 4z"/>',
    "map": '<path d="M9 4 3.5 6v14L9 18l6 2 5.5-2V4L15 6z"/><path d="M9 4v14M15 6v14"/>',
}

# Die-cut stickers (chrome only, never on or next to a lost or help post): one shape drawn twice,
# a white outline under the colour. Colours are decoration only, never a status colour.
STICKER_SHAPES = {
    "paw": '<ellipse cx="24" cy="31" rx="10.5" ry="9"/><circle cx="11.5" cy="20" r="4.6"/><circle cx="19" cy="12.5" r="4.8"/><circle cx="29" cy="12.5" r="4.8"/><circle cx="36.5" cy="20" r="4.6"/>',
    "heart": '<path d="M24 41C11 32 5 25 5 17.5 5 12 9.3 8 14.5 8c4 0 7.3 2.2 9.5 5.6C26.2 10.2 29.5 8 33.5 8 38.7 8 43 12 43 17.5 43 25 37 32 24 41z"/>',
    "pin": '<path d="M24 43c-9-10-14-17-14-24a14 14 0 0 1 28 0c0 7-5 14-14 24z"/>',
    "bubble": '<path d="M11 9h26a6 6 0 0 1 6 6v13a6 6 0 0 1-6 6H23l-9 7v-7h-3a6 6 0 0 1-6-6V15a6 6 0 0 1 6-6z"/>',
    "house": '<path d="M7 23 24 8l17 15v15a3 3 0 0 1-3 3H10a3 3 0 0 1-3-3z"/>',
}
STICKER_FILLS = {"paw": "#FF6A3D", "heart": "#F2A2B1", "pin": "#FF6A3D", "bubble": "#7DB7DA", "house": "#FFB38A"}
STICKER_DETAILS = {
    "heart": '<path d="M12.5 15.5a5 5 0 0 1 5-4.2" stroke="#fff" stroke-width="2.6" fill="none" stroke-linecap="round" opacity=".75"/>',
    "pin": '<circle cx="24" cy="19" r="5.5" fill="#fff"/>',
    "bubble": '<circle cx="16" cy="21.5" r="2.5" fill="#fff"/><circle cx="24" cy="21.5" r="2.5" fill="#fff"/><circle cx="32" cy="21.5" r="2.5" fill="#fff"/>',
    "house": '<rect x="19.5" y="27" width="9" height="14" rx="2" fill="#fff"/>',
}
# The cat-head card of the closing call to action (from the «Кошачий квартал» direction).
CAT_HEAD = ("M50 17C61 17 69 18 75 20L86 4.5C88 2 91.5 3 91.8 6.2L93.5 27C97.5 33 100 41 100 53V72C100 90 "
            "90 100 72 100H28C10 100 0 90 0 72V53C0 41 2.5 33 6.5 27L8.2 6.2C8.5 3 12 2 14 4.5L25 20C31 18 "
            "39 17 50 17Z")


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


# The reviewed app captures the page shows: the feed (hero phone) and the map (a fragment in
# "How it works"). The other reviewed captures stay in src/screenshots and are not published.
SCREENS = ("map", "feed")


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
        for name in SCREENS:
            result[lang][name] = {}
            for extension in ("webp", "jpg"):
                result[lang][name][extension] = {}
                for width in (270, 540):
                    filename = f"app-{lang}-{name}-{width}.{extension}"
                    data = (source / filename).read_bytes()
                    assert hashlib.sha256(data).hexdigest() == reviewed["variants"][filename]["sha256"], filename
                    result[lang][name][extension][width] = asset(filename, data)
    return result


def photo_assets() -> dict:
    result = {}
    for kind, (photo, _width, _height, widths) in PHOTOS.items():
        result[kind] = {ext: {w: asset(f"pexels-{photo}-{w}.{ext}", (ROOT / f"src/photos/pexels-{photo}-{w}.{ext}").read_bytes())
                              for w in widths} for ext in ("webp", "jpg")}
    return result


# The app's offline Tashkent district boundaries (OpenStreetMap, ODbL 1.0). site.js names the
# district where a real lost pet was last seen with them, the same way the app does, and never
# shows the coordinates. Read from the app's source so the two cannot drift apart.
DISTRICTS = ROOT.parent / "frontend/lib/core/location/tashkent_districts_data.dart"


def districts_json() -> bytes:
    districts = []
    for block in DISTRICTS.read_text(encoding="utf-8").split("TashkentDistrict(")[1:]:
        names = dict(re.findall(r"\b(uz|ru|en): '([^'\\]+)'", block))
        rings = [[float(value) for value in ring.split(",") if value.strip()]
                 for ring in re.findall(r"\[([-0-9., \n]+)\]", block)]
        assert set(names) == {"uz", "ru", "en"} and rings and all(len(r) % 2 == 0 and len(r) >= 6 for r in rings), names
        districts.append({**names, "rings": rings})
    assert len(districts) >= 12, "Tashkent district boundaries not found"
    data = {"attribution": "Data © OpenStreetMap contributors, ODbL 1.0 (openstreetmap.org/copyright)",
            "districts": districts}
    return json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


def icon(name: str, cls: str = "icon") -> str:
    return (f'<svg class="{cls}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" '
            f'stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" focusable="false">{ICONS[name]}</svg>')


def sticker(name: str, place: str) -> str:
    return (f'<svg class="sticker sticker-{place}" viewBox="0 0 48 48" aria-hidden="true" focusable="false">'
            f'<use href="#s-{name}" class="sticker-cut"/><use href="#s-{name}" fill="{STICKER_FILLS[name]}"/>'
            f'{STICKER_DETAILS.get(name, "")}</svg>')


def badge(kind: str, word: str) -> str:
    return f'<span class="badge badge-{kind}">{icon(kind, "badge-icon")}{e(word)}</span>'


def app_choices(c: dict) -> str:
    """Two ways in: the Android app from Google Play (ink pill) or the web app (outline pill)."""
    return (f'<div class="app-choices"><a class="button button-primary" href="{PLAY_URL}">{icon("download")}{e(c["play"])}</a>'
            f'<a class="button button-outline" href="/feed">{e(c["browser"])}</a></div>')


def picture(files: dict, alt: str, sizes: str, eager: bool = False) -> str:
    """A reviewed app capture: WebP with a JPEG fallback, reserved dimensions, native ratio."""
    webp = ", ".join(f"{files['webp'][width]} {width}w" for width in (270, 540))
    jpeg = ", ".join(f"{files['jpg'][width]} {width}w" for width in (270, 540))
    loading = 'loading="eager" fetchpriority="high"' if eager else 'loading="lazy"'
    return (f'<picture><source type="image/webp" srcset="{webp}" sizes="{sizes}">'
            f'<img src="{files["jpg"][540]}" srcset="{jpeg}" sizes="{sizes}" width="540" height="1106" '
            f'alt="{e(alt)}" {loading} decoding="async"></picture>')


def photo(files: dict, kind: str, alt: str, sizes: str, eager: bool = False) -> str:
    """A demo-post photograph: WebP with a JPEG fallback, cropped by CSS (object-fit)."""
    _id, width, height, widths = PHOTOS[kind]
    webp = ", ".join(f"{files['webp'][w]} {w}w" for w in widths)
    jpeg = ", ".join(f"{files['jpg'][w]} {w}w" for w in widths)
    loading = 'loading="eager"' if eager else 'loading="lazy"'
    return (f'<picture class="photo photo-{kind}"><source type="image/webp" srcset="{webp}" sizes="{sizes}">'
            f'<img src="{files["jpg"][widths[-1]]}" srcset="{jpeg}" sizes="{sizes}" width="{width}" height="{height}" '
            f'alt="{e(alt)}" {loading} decoding="async"></picture>')


def board(c: dict, assets: dict, lang: str) -> str:
    """The hero notice board: the app's feed in a phone, three demo posts pinned around it.

    The lost post is pinned with a plain tack and kept straight, with no sticker near it.
    """
    status_words = {kind: word for kind, word, *_ in c["statuses"]}
    cards = []
    for kind in ("lost", "help", "home"):
        name, short, district, _long, alt = c["posts"][kind]
        extra = '<span class="tack" aria-hidden="true"></span>' if kind == "lost" else sticker("house", "home-card") if kind == "home" else ""
        cards.append(
            f'<div class="pc pc-{kind}">{extra}{photo(assets["photos"][kind], kind, alt, "(max-width: 860px) 150px, 200px", eager=True)}'
            f'<div class="pc-text">{badge(kind, status_words[kind])}<p class="pc-name">{e(name)}</p><p class="pc-body">{e(short)}</p>'
            f'<p class="pc-place">{icon("place")}{e(district)}</p></div></div>')
    return (f'<div class="board" role="group" aria-label="{e(c["board_label"])}">'
            f'<img class="peek" src="{assets["mascot"]}" width="314" height="360" alt="" loading="eager" decoding="async">'
            f'<div class="phone phone-hero">{picture(assets["screens"][lang]["feed"], c["screens"]["feed"], "(max-width: 860px) 192px, 232px", eager=True)}</div>'
            f'{"".join(cards)}{sticker("paw", "board")}</div>')


def statuses(c: dict, assets: dict) -> str:
    tiles = []
    for kind, word, body, url, action in c["statuses"]:
        name, _short, district, long, alt = c["posts"][kind]
        if kind == "lost":
            # Serious mode: no sticker, no rotation; the place it was last seen and one ink button.
            actions = (f'<p class="post-seen"><span>{e(c["seen"])}</span><b>{icon("place")}{e(district)}</b></p>'
                       f'<a class="button button-primary button-block" href="{url}">{icon("map")}{e(action)}</a>')
            sizes = "(max-width: 860px) calc(100vw - 48px), 620px"
        else:
            actions = f'<a class="pill-link" href="{url}">{e(action)}</a>'
            sizes = "(max-width: 860px) 128px, 180px"
        tiles.append(
            f'<li class="status-tile status-{kind}"><p class="status-what">{badge(kind, word)}<span>{e(body)}</span></p>'
            f'<div class="post post-{kind}">{photo(assets["photos"][kind], kind, alt, sizes)}'
            f'<div class="post-body"><h3>{e(name)}</h3><p>{e(long)}</p>{actions}</div></div></li>')
    return "\n".join(tiles)


def steps(c: dict, assets: dict, lang: str) -> str:
    (author, comment), reply = c["chat"]
    notes = []
    for kind, title, quote, time in c["notes"]:
        quote_html = f"<span>{e(quote)}</span>" if quote else ""
        unread = '<span class="note-unread" aria-hidden="true"></span>' if kind == "comment" else ""
        notes.append(f'<li class="note note-{kind}"><span class="note-icon">{icon("comment" if kind == "comment" else "lost")}</span>'
                     f'<span class="note-text"><b>{e(title)}</b>{quote_html}<small>{e(time)}</small></span>{unread}</li>')
    notes = "".join(notes)
    vignettes = [
        f'<div class="vig vig-map">{picture(assets["screens"][lang]["map"], c["screens"]["map_detail"], "(max-width: 860px) calc(100vw - 52px), 360px")}</div>',
        f'<div class="vig vig-chat"><p class="bubble"><b>{e(author)}</b>{e(comment)}</p><p class="bubble bubble-me">{e(reply)}</p>{sticker("heart", "chat")}</div>',
        f'<ul class="vig vig-notes">{notes}</ul>',
    ]
    return "\n".join(
        f'<li class="step">{vignette}<h3><span class="step-number" aria-hidden="true">{i}</span>{e(title)}</h3><p>{e(body)}</p></li>'
        for i, (vignette, (title, body)) in enumerate(zip(vignettes, c["steps"]), 1))


def forum(c: dict) -> str:
    """The forum card: what neighbours talk about there, one button into the app's forum, and an
    example topic drawn in HTML: the forum's own section names (`forum_strings.dart`), the topic
    title its form suggests, one reply. No counts, no real posts."""
    author, reply = c["forum_reply"]
    sections = "".join(f"<li>{e(name)}</li>" for name in c["forum_sections"])
    return (f'<div class="forum-card"><div class="forum-copy"><div class="section-head">{sticker("heart", "head")}'
            f'<h2 id="forum-title">{e(c["forum_title"])}</h2></div><p>{e(c["forum_body"])}</p>'
            f'<a class="button button-primary" href="/forum">{icon("comment")}{e(c["forum_action"])}</a></div>'
            f'<div class="forum-topic"><ul class="forum-sections">{sections}</ul>'
            f'<p class="topic-title">{e(c["forum_topic"])}</p><p class="topic-replies">{e(c["forum_replies"])}</p>'
            f'<p class="bubble"><b>{e(author)}</b>{e(reply)}</p></div></div>')


def page(lang: str, c: dict, assets: dict) -> str:
    path = PATHS[lang]
    hreflang = "\n".join(f'<link rel="alternate" hreflang="{code}" href="{BASE}{url}">' for code, url in [("ru", "/"), ("en", "/en/"), ("uz", "/uz/"), ("x-default", "/")])
    links = "".join(f'<a href="{url}" hreflang="{code}" lang="{code}" aria-current="{"page" if code == lang else "false"}">{label}</a>' for code, url, label in [("ru", "/", "RU"), ("en", "/en/", "EN"), ("uz", "/uz/", "UZ")])
    anchors = "".join(f'<a href="{href}">{e(label)}</a>' for href, label in c["nav"])
    before, highlight, after = c["hero"]
    sprite = "".join(f'<symbol id="s-{name}" viewBox="0 0 48 48">{shape}</symbol>' for name, shape in STICKER_SHAPES.items())
    qr = f'<img class="qr-code" src="{assets["qr"]}" width="92" height="92" alt="{e(c["qr_alt"])}" loading="lazy" decoding="async">'
    structured = json.dumps([
        {"@context": "https://schema.org", "@type": "Organization", "name": "Mushukistan", "url": BASE, "logo": BASE + assets["logo"]},
        {"@context": "https://schema.org", "@type": "WebSite", "name": "Mushukistan", "url": BASE, "inLanguage": ["en", "ru", "uz"]},
    ], ensure_ascii=False).replace("<", "\\u003c")
    return f'''<!doctype html>
<html lang="{lang}" data-theme="auto">
<head>
  <meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="color-scheme" content="light dark"><meta name="theme-color" content="#fffcf7" media="(prefers-color-scheme: light)"><meta name="theme-color" content="#17120f" media="(prefers-color-scheme: dark)">
  <title>{e(c['title'])}</title><meta name="description" content="{e(c['description'])}">
  <link rel="canonical" href="{BASE}{path}">
  {hreflang}
  <meta property="og:type" content="website"><meta property="og:site_name" content="Mushukistan"><meta property="og:locale" content="{'en_US' if lang == 'en' else 'ru_RU' if lang == 'ru' else 'uz_UZ'}">
  <meta property="og:title" content="{e(c['title'])}"><meta property="og:description" content="{e(c['description'])}"><meta property="og:url" content="{BASE}{path}"><meta property="og:image" content="{BASE}{assets['social'][lang]}"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta property="og:image:alt" content="{e(c['footer_tag'])}">
  <meta name="twitter:card" content="summary_large_image"><meta name="twitter:title" content="{e(c['title'])}"><meta name="twitter:description" content="{e(c['description'])}"><meta name="twitter:image" content="{BASE}{assets['social'][lang]}">
  <link rel="icon" type="image/png" href="{assets['logo']}"><link rel="preload" as="font" type="font/ttf" href="{assets['nunito']}" crossorigin><link rel="preload" as="font" type="font/ttf" href="{assets['onest']}" crossorigin>
  <link rel="stylesheet" href="{assets['css']}"><script src="{assets['js']}" defer></script>
  <script type="application/ld+json">{structured}</script>
  <noscript><style>.theme-toggle,.menu-toggle{{display:none!important}}@media(max-width:900px){{.mobile-nav[hidden]{{display:flex!important}}}}</style></noscript>
</head>
<body>
  <svg class="sprite" aria-hidden="true" focusable="false"><defs>{sprite}</defs></svg>
  <a class="skip-link" href="#main">{e(c['skip'])}</a>
  <header class="site-header"><div class="container header-inner">
    <a class="brand" href="{path}" aria-label="Mushukistan — {e(c['home'])}"><img class="brand-logo" src="{assets['logo']}" width="34" height="34" alt=""><span>Mushukistan<span class="brand-dot" aria-hidden="true">.</span></span></a>
    <nav class="desktop-nav" aria-label="{e(c['navigation'])}">{anchors}</nav>
    <div class="header-actions"><div class="language" role="group" aria-label="{e(c['language'])}">{links}</div><button class="theme-toggle" type="button" aria-pressed="false" aria-label="{e(c['theme'])}" title="{e(c['theme'])}"><svg viewBox="0 0 24 24" fill="none" aria-hidden="true"><path d="M12 2.5v2m0 15v2m9.5-9.5h-2m-15 0h-2m16.22-6.72-1.42 1.42M6.7 17.3l-1.42 1.42m13.44 0-1.42-1.42M6.7 6.7 5.28 5.28M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0Z" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/></svg></button><a class="button button-small header-cta header-open" href="/feed" aria-label="{e(c['open'])}">{e(c['open_short'])}</a><button class="menu-toggle" type="button" aria-label="{e(c['menu'])}" data-open-label="{e(c['menu'])}" data-close-label="{e(c['close_menu'])}" aria-expanded="false" aria-controls="mobile-nav"><span></span><span></span></button></div>
  </div><nav id="mobile-nav" class="mobile-nav container" aria-label="{e(c['navigation'])}" hidden>{anchors}<div class="mobile-languages" role="group" aria-label="{e(c['language'])}">{links}</div>{app_choices(c)}</nav></header>
  <main id="main"><section class="hero"><div class="container hero-grid"><div class="hero-copy"><p class="eyebrow">{sticker("paw", "eyebrow")}{e(c['eyebrow'])}</p><h1>{e(before)}<em>{e(highlight)}</em>{e(after)}</h1><p class="hero-intro">{e(c['intro'])}</p><div class="hero-actions">{app_choices(c)}</div><div class="hero-qr"><span class="qr-plate">{qr}</span><p><b>{e(c['qr_title'])}</b>{e(c['qr_body'])}</p></div></div>{board(c, assets, lang)}</div></section>
  <section id="statuses" class="statuses band" aria-labelledby="statuses-title"><div class="container"><div class="section-head">{sticker("pin", "head")}<h2 id="statuses-title">{e(c['statuses_title'])}</h2></div><p class="section-sub">{e(c['statuses_sub'])}</p><ul class="status-grid" data-live-open="{e(c['live_open'])}" data-live-unnamed="{e(c['unnamed'])}" data-live-districts="{assets['districts']}">{statuses(c, assets)}</ul></div></section>
  <section id="how" class="how section" aria-labelledby="how-title"><div class="container"><div class="section-head">{sticker("bubble", "head")}<h2 id="how-title">{e(c['how_title'])}</h2></div><p class="section-sub">{e(c['how_sub'])}</p><ol class="steps">{steps(c, assets, lang)}</ol></div></section>
  <section id="forum" class="forum band" aria-labelledby="forum-title"><div class="container">{forum(c)}</div></section>
  <section id="get" class="final-cta" aria-labelledby="closing-title"><div class="container cta-grid"><div class="cta-copy"><h2 id="closing-title">{e(c['closing_title'])}</h2><p>{e(c['closing_body'])}</p><a class="button button-light" href="/map">{icon("map")}{e(c['map_action'])}</a></div><div class="get-card"><svg class="get-shape" viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true" focusable="false"><path d="{CAT_HEAD}"/></svg><h3>{e(c['card_title'])}</h3><div class="get-row"><span class="qr-plate">{qr}</span><p>{e(c['card_body'])}</p></div><a class="button button-ink" href="{PLAY_URL}">{icon("download")}{e(c['play'])}</a></div></div></section></main>
  <footer class="site-footer"><div class="container footer-top"><div><a class="brand" href="{path}"><span>Mushukistan<span class="brand-dot" aria-hidden="true">.</span></span></a><p>{e(c['footer_tag'])}</p><div class="footer-languages" role="group" aria-label="{e(c['language'])}">{links}</div></div><nav aria-label="{e(c['navigation'])}"><a href="{path}">{e(c['home'])}</a><a href="/feed">{e(c['app'])}</a><a href="/map">{e(c['map'])}</a><a href="/privacy">{e(c['privacy'])}</a><a href="/legal/terms">{e(c['terms'])}</a><a href="/delete-account">{e(c['deletion'])}</a><a href="mailto:sardor.datascience@gmail.com">{e(c['contact'])}</a></nav></div><div class="container footer-bottom"><span>© Mushukistan</span><span>{e(c['country'])}</span></div></footer>
</body></html>'''


def main() -> None:
    if OUT.exists():
        shutil.rmtree(OUT)
    (OUT / "landing-assets").mkdir(parents=True)
    nunito_url = asset("nunito.ttf", (ROOT / "src/nunito.ttf").read_bytes())
    onest_url = asset("onest.ttf", (ROOT / "src/onest.ttf").read_bytes())
    css = (ROOT / "src/site.css").read_text(encoding="utf-8").replace("__NUNITO__", nunito_url).replace("__ONEST__", onest_url)
    assets = {
        "nunito": nunito_url,
        "onest": onest_url,
        "css": asset("site.css", css.encode("utf-8")),
        "js": asset("site.js", (ROOT / "src/site.js").read_bytes()),
        "social": {lang: asset(f"social-{lang}.png", (ROOT / f"src/social-{lang}.png").read_bytes()) for lang in CONTENT},
        "logo": asset("logo.png", (ROOT / "src/logo.png").read_bytes()),
        "mascot": asset("mascot.png", (ROOT / "src/mascot.png").read_bytes()),
        "qr": asset("qr-play.svg", (ROOT / "src/qr-play.svg").read_bytes()),
        "screens": screenshot_assets(),
        "photos": photo_assets(),
        "districts": asset("districts.json", districts_json()),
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
