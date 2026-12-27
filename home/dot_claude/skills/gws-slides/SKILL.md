---
name: gws-slides
description: "Google Slides: Reads and writes presentations using gws CLI."
allowed-tools: Bash(gws schema *)
argument-hint: "[presentation ID or action description]"
license: Apache-2.0, modified from https://github.com/googleworkspace/cli/tree/main/skills/gws-slides
---

# slides (v1)

Before the first gws command, read the `gws-shared` skill (`../gws-shared/SKILL.md`) for auth, global flags, and when to confirm sends and writes.

```bash
gws slides <resource> [<sub-resource>] <method> [flags]
```

## Key Resources

### presentations
- `get` — Get the latest version of a presentation.
- `create` — Create a blank presentation with a title.
- `batchUpdate` — Apply updates (add slides, insert text, images, etc.).
- `pages` — Get page/slide details (get, getThumbnail).

## Writing Content

- Keep decks short: one message per slide and as few slides as the content needs; move detail tables and architecture diagrams to appendix slides.
- Convert Markdown to native text styles via `presentations.batchUpdate`; never paste Markdown syntax (`#`, `**`, `|`) as slide text.
- Within the deck's template, use the slide area fully with the largest text that fits, keep frames and fills for the one message or figure to emphasize, do not repeat the title in the body, and break a line at a phrase boundary instead of letting it wrap inside a word.

## Checking the Result

After writing, check each page you changed (every page of a new deck, or after a theme or layout change) the way a viewer sees it. `presentations.pages getThumbnail` returns a `contentUrl` (valid for about 30 minutes, readable without signing in), not the image, so open that URL in a browser tool and read a screenshot of it for overflow, unintended wraps and misaligned elements. An exported PDF can set text tighter than the screen, so it does not show that the text fits. When the images cannot be fetched, leave room for one more line and character in each box and report the layout as not checked on screen.

## Discovering Commands

```bash
gws slides --help
gws schema slides.<resource>[.<sub-resource>].<method>
```
