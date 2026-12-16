# Photo sources on the homepage

The cat photographs visible in the app screenshots on the homepage
(`src/screenshots/app-*`) come from [Pexels](https://www.pexels.com/). Each page
is marked free to use (License: Free). Terms: the
[Pexels License](https://www.pexels.com/license/) allows commercial use and does
not require attribution. Limits: the photographs may not be sold unchanged, may
not be put on other stock sites, and people or brands shown may not be presented
as endorsing the product. No people appear in these photographs.

Since the warmth recapture (2026-12-15) the map screenshot shows every demo post as a photo
pin, so all the photographs on the map are listed. The pages were checked on 2026-11-28 for the marketing screenshots
(`marketing/screenshots/ru/SOURCES.md` on the `marketing/screenshots-ru`
branch); the same files are used here. The photographs themselves are not in the
repository: they appear only inside the resized screenshots.

| Pexels ID | Where it shows | Author | Page |
|---|---|---|---|
| 8727900 | Feed screenshot (first post), profile grid, map pin | Archibald Marajas | https://www.pexels.com/photo/kittens-in-close-up-photography-8727900/ |
| 5919735 | Feed screenshot (second post, top edge), profile grid, map pin | Andre Taissin | https://www.pexels.com/photo/a-cat-sitting-on-wood-5919735/ |
| 28826036 | Profile grid, map pin | Orange Ocean | https://www.pexels.com/photo/serene-ginger-and-white-cat-relaxing-outdoors-28826036/ |
| 16495882 | Map pin | Barış Karagöz | https://www.pexels.com/photo/a-furry-white-cat-walking-on-rocks-outside-16495882/ |
| 20396723 | Map pin | Cristian Loayza | https://www.pexels.com/photo/gray-cat-lying-down-20396723/ |
| 14648106 | Map pin | Mohammed Abubakr | https://www.pexels.com/photo/close-up-photograph-of-a-tabby-cat-14648106/ |
| 16311724 | Map pin | iam hogir | https://www.pexels.com/photo/black-cat-sitting-on-motorcycle-16311724/ |
| 19719453 | Map pin | mydenklanşör | https://www.pexels.com/photo/little-cat-sitting-on-a-street-19719453/ |
| 28503343 | Map pin | Orange Ocean | https://www.pexels.com/photo/charming-ginger-cat-outdoors-in-sunny-rural-setting-28503343/ |
| 19382223 | Map pin (lost, red ring) | Orhan Pergel | https://www.pexels.com/photo/cat-on-ground-19382223/ |
| 11325933 | Map pin (lost, red ring) | Sami Aksu | https://www.pexels.com/photo/orange-tabby-cat-walking-on-street-11325933/ |
| 1416791 | Map pin (needs help, amber ring) | EVG Kowalievska | https://www.pexels.com/photo/black-cat-sitting-on-gray-concrete-ledge-1416791/ |

## Demo posts on the homepage

The three demo posts (on the hero notice board and in "Who needs help right now") show three more
Pexels photographs (same licence and limits as above). These files are in the repository as small
derivatives, `src/photos/pexels-<id>-<width>.webp|jpg`, made by `tool/prepare_photos.py` from the
900 px downloads of the warmth design pass; the `pexels-<id>` name keeps each one traceable. Authors
and pages as checked on 2026-11-28 for `marketing/screenshots/ru/SOURCES.md`.

| Pexels ID | Where it shows | Author | Page |
|---|---|---|---|
| 11325933 | Lost post (Рыжик / Ginger / Malla) | Sami Aksu | https://www.pexels.com/photo/orange-tabby-cat-walking-on-street-11325933/ |
| 1416791 | Needs help post (Уголёк / Coal / Qoravoy) | EVG Kowalievska | https://www.pexels.com/photo/black-cat-sitting-on-gray-concrete-ledge-1416791/ |
| 1870376 | Looking for a home post (Персик / Peach / Shaftoli) | Larissa Barbosa | https://www.pexels.com/photo/close-up-photography-of-brown-and-white-kitten-1870376/ |

## Map

The basemap in the map screenshot is the application's own tile set, built from
OpenStreetMap data with the OpenMapTiles schema. Map data (c) OpenStreetMap
contributors, ODbL. In the app the attribution opens from the button in the
bottom corner of the map, which is visible in the screenshot.
