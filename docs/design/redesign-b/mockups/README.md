# Redesign B mockups (reference only)

Static HTML exports of the approved direction **B · Чистый город** (clean & modern), chosen by the owner on 2026-12-13.
They are a visual spec, not production code. Read the inline styles for exact sizes, colours, radii and spacing.

| File | Screen |
| --- | --- |
| `B-System.html` | Tokens: colours, type scale, components, radii, spacing |
| `B-Feed.html` | Feed |
| `B-Map.html` | Map with photo pins and preview card |
| `B-Lost.html` | Lost pet detail |
| `B-Post.html` | Post detail with comments |
| `B-Profile.html` | Own profile |
| `B-Create.html` | Add: choose post type |
| `B-Forum.html` | Forum thread list |
| `B-Landing.html` | Public homepage (`website/`) |
| `B-V4.html` | Dark theme reference (feed) |

Notes:

- Photos point at `/_blob/...` URLs from the design canvas and will not load here. They are demo cat photos; use real post images in the app.
- `<x-dc>`, `<helmet>` and the `data-dc-script` block are design-tool wrappers. Ignore them.
- Names, counts and forum topics are demo content.
