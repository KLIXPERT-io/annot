# ANNOT

**Double-tap ⌥** (or press ⌥⌘O) anywhere on your Mac, click what you mean, type. Figma-style comments, saved locally with the page URL, the element and a screenshot. You'll find them all under **Comments…** in the menu bar.

![Pins on a web page, one thread open with replies from a teammate and an agent](docs/screenshots/thread.png)

- **In Chrome, Arc and Safari:** pins and threads right on the page. Hover a pin to preview, click to open the thread, reply, resolve.
- **Anywhere else:** comment mode highlights the element under the mouse (Accessibility), click to drop a pin, type. Saves app, window and AX element (plus a cropped screenshot if enabled).
- **For developers:** web comments store the element itself: id, classes, `data-*`/`aria-*` attributes, an HTML snippet, the DOM path, CSS selector, size, font and colors. **Copy for Developer** puts all of it, plus the screenshot path, on the clipboard as Markdown.
- **Screenshot to the clipboard (⌥⇧⌘4):** the screens freeze; drag over an area or click a window. The editor below opens on it: draw, say what it shows (printed under the image), **Copy** (⌘C). ANNOT goes back to the app you were in, so ⌘V pastes it. Nothing is saved or sent.
- **Annotate screenshots:** click a screenshot in the Comments window (or **Annotate**) to draw arrows, boxes, text and freehand lines, each with a label. The original is kept; the drawing is saved next to it and can be edited again.
- **Comments window (⌘K from the menu):** every comment with screenshot, thread and context. Filter Open / Resolved / All and by project, search, reply, resolve, reopen the page in the browser it came from, copy one as Markdown or JSON, delete.
- **Local projects:** collect comments under a name on this Mac, no account needed, then hand them all to an agent with **Copy All for Agent** (⇧⌘C) and delete the project when it's done.

![Comment mode: the clicked element is highlighted and the comment box picks the project for the site](docs/screenshots/compose.png)

![The Comments window: every comment with its screenshot, thread, Triage state and the element's details](docs/screenshots/comments.png)

![Drawing a box and an arrow on a comment's screenshot](docs/screenshots/annotate.png)

## Install

Download `ANNOT-x.y.z.zip` from the [latest release](https://github.com/KLIXPERT-io/annot/releases/latest), unzip it and move **ANNOT.app** to Applications. ANNOT then updates itself: it checks once a day and shows **Update Available…** in its menu (or use **Check for Updates…**).

The app isn't notarized yet, so macOS blocks the first launch once:

- **macOS 15 and later:** open ANNOT, click **Done** on *“ANNOT” Not Opened*, then go to **System Settings › Privacy & Security**, scroll down to *“ANNOT” was blocked…*, click **Open Anyway**, confirm with your password or Touch ID, and click **Open**.
- **macOS 14:** right-click ANNOT › **Open** › **Open**.
- **Or in Terminal:** `xattr -dr com.apple.quarantine /Applications/ANNOT.app`

Updates don't ask again.

## Build it

```bash
make install                       # build.sh → build/ANNOT.app (universal, signed), then replaces and starts /Applications/ANNOT.app
make logs                          # what the browser bridge does
```

To always sign with the same certificate, put `CODESIGN_IDENTITY="…"` in `signing.env` next to `build.sh` (git-ignored).

On first launch a setup guide walks through each permission below, one step at a time: a picture of where to turn it on (in German when macOS is), a live check that turns green, and a last step to restart the browsers. It opens again from **Setup Guide…** in the menu or **Settings › Permissions**. **Settings…** (⌘, in the menu) has three tabs: **General** (name, comment and screenshot shortcuts, **Open at login**, where comments are stored, clearing the local cache), **Account** (Rome servers, see below) and **Permissions**:

| Permission | Why |
| --- | --- |
| Accessibility | identify the element you click in other apps |
| Automation → Chrome / Arc / Safari | talk to the active tab (macOS asks once per browser) |
| **Allow JavaScript from Apple Events** in each browser | Chrome: View › Developer (German UI: Darstellung › Entwickler › *JavaScript von Apple Events zulassen*), per profile. Arc: its own setting of the same name. Safari: Settings › Advanced › *Show features for web developers*, then Settings › Developer |
| Screenshots *(optional)* | for comments and ⌥⇧⌘4; off by default and never prompted for by itself; turn on in Settings. macOS calls this “Screen & System Audio Recording”; no audio is recorded |

The icon is `app/AppIcon.icon`, an Icon Composer document (Xcode 26: open it in Icon Composer to edit). `build.sh` compiles it with `actool`: Liquid Glass on macOS 26, a flat icon on 14 and 15.

## Local projects

For work that has no project in Rome, or when you don't use Rome at all: a local project is a named list of comments that stays on this Mac.

1. **Create it** while commenting: **Send to › New local project…** in any comment box, which suggests the site's or app's name. The project filter in the Comments window and **Default Project** in the menu bar can make one too.
2. **Collect.** The project becomes the default, and ANNOT remembers it for that site or app, so your next comments go there too, whether they're on a page or in another app.
3. **Copy it to an agent.** Pick the project in the Comments window's filter and click **Copy All for Agent** (⇧⌘C). That's one Markdown document with every comment in the list, oldest first: text, details and replies, the page or app, the element with its selector and HTML, and the path of the screenshot, which an agent on this Mac can open. It copies exactly what the list shows, so with *Open* chosen it leaves out what's resolved. For just a few, select them and use **Copy for Agent**.
4. **Delete it** when the work is done, in the same filter menu. Its comments, replies and screenshots go with it, and the default goes back to what it was before.

**Send to** in the Comments window moves one comment or a whole selection into a local project, out of it, or on to a Rome project's Triage queue. Once a comment is in Rome it belongs to its project there and can't be moved back.

## Tickets (Rome)

In **Settings › Account** (or **Connect to Rome…** in the menu), each person enters their Rome server's address and connects their own personal token: **Open Rome** goes to Settings › API tokens, where you create a token and copy it, and pasting it into the field connects. Rome only creates tokens from a browser session, so the app can't make one itself. The token is kept in the Keychain. Your name, picture and projects then come from the account (`GET /me`, `/me/tokens`, `/projects`), and you pick a default project. Disconnecting can also revoke the token in Rome.

**Several servers:** **Add Server…** connects another Rome, for a client or team that runs its own. Each server has its own token, account, projects and live connection, and can be replaced or disconnected on its own. Every project picker (comment boxes, **Default Project**, **Send to**, the Comments window's filter) offers the projects of all servers, each under its server's name once there are several or you have local projects. Project keys only need to be unique per server: ANNOT keeps each project as `KEY@server`, and every comment remembers which server it went to. Your name comes from the first server's account. Upgrading from 0.6 keeps the one server, its token, the default project and the picks per site. Every new comment then lands in a project's **Triage queue** as an annotation note (`POST /projects/{key}/notes`): the text and element details as Markdown, the page URL, the click context, and the screenshot plus the annotated one once you draw. The note also carries the comment as metafields, which Rome passes on to the issue it becomes and which the other Macs read (see **Shared comments**): `annot.id`, `annot.author`, `annot.text`, `annot.created`, `annot.details`, `annot.anchor` (where the pin goes: the anchor as JSON without the HTML snippet, at most 2,000 characters), `os`, `page.host` and `page.url`, plus `browser` for web comments or `app` and `app.bundle_id` for the rest.

Which project a comment goes to is decided per site, so switching between clients needs no clicks:

1. **Domains in Rome.** A project's domains (`acme.com`, `*.acme.com`, set on the project in Rome) send every comment on those sites to it. `acme.com` covers `www.acme.com` too; a wildcard covers the bare domain; the most specific domain wins, whichever server its project is on. Everyone on the team gets the same routing.
2. **Your last pick there.** On sites without a domain, and in apps outside the browser, every comment box (web and native) has a **Send to** picker, and ANNOT remembers what you picked for that site or app.
3. **The default**, for places you haven't picked anything yet: **Settings › Account** or **Default Project** in the menu bar. A pick in a comment box on a site without a domain also becomes the default.

A local project counts as a pick like any other; only a domain in Rome comes before it.

The comment box says why it chose a project ("matches acme.com", "last used on this site"). Picking another project on a site that has a domain sends just that comment elsewhere; the domain still decides the next one. Projects and their domains load again when Rome reports a project change and when comment mode starts with ones older than 10 minutes. "Keep on This Mac" sends nothing. Comments made before you connected, or ones that failed, can be sent from the Comments window (**Send to…** / **Retry**).

From then on it stays in sync both ways:

| Here | Rome, note in Triage | Rome, after triage into its own issue |
| --- | --- | --- |
| Reply | note comment (`POST /notes/{id}/comments`), and the note's comments come back as replies | issue comment (and issue comments come back as replies); the note's comments stay read-only on the note and still show |
| Details (added after posting) | part of the note body, and `annot.details` | one "Details" issue comment, edited on each change; `annot.details` and `annot.details_comment` on the issue |
| Resolve / Reopen | dismiss / restore the note | transition to a Done status / back to To Do |

A note merged into an existing issue as a comment still syncs replies, but resolving it doesn't close that issue. When both sides changed, Rome wins.

**Shared comments:** every ANNOT keeps a copy of all open ANNOT comments in the projects its accounts can browse, on every connected server, from any Mac, so everyone sees each other's pins on the page and in the Comments window. On connecting and at launch it reads each project's Triage notes and the notes already triaged (`GET /notes?project=KEY&state=new|converted`), takes those with `annot.*` metafields and an open note or issue, and builds the comment from them: the pin from `annot.anchor`, the thread from the note's comments and the issue's (plus `annot.reply.*` metafields, where replies went before notes took comments), the screenshots from the note's or issue's files. It listens to every project over the WebSocket, so new comments, replies and status changes show up right away. Your own comments sent before this get their metafields on that first run.

Other people's comments can be replied to and resolved like your own. Their details and drawings stay their author's. Replying needs only the Comment permission, in Triage and after. Resolving one in Triage dismisses the note, which Rome leaves to triagers; after triage, anyone who can move the issue can. Once resolved they stay as resolved; they go when Rome deletes them (a dismissed note after 30 days). **Remove from This Mac** hides one only until the next import (at launch, for instance) while it's still open in Rome.

**Labels:** with a project chosen, the comment box takes labels, which go along in the note's `labels` and which Rome carries into the issue it becomes. ↩ or a comma adds what's typed, and the list suggests the labels on the project's new notes and issues (`GET /notes/labels?project=KEY`, `GET /projects/KEY/labels`). Rome's labels are exact strings, so a label typed in another case takes the spelling the project already uses. They're set once, when the note is created: afterwards they're Rome's, and ANNOT doesn't read them back.

**@mentions:** typing `@` in any comment or reply box lists the people who can see the chosen project (`GET /principals?project=KEY`; ↑↓ and ↩ or Tab to pick). Mentions are written as `@handle`; the note gets a `For: @anna, @bob` line and `context.mentions`, so triage sees who should help. Rome doesn't notify from Triage notes, only from issue comments: once the note is an issue, replies with `@handle` notify those people.

Rome's changes arrive live over the WebSocket (`wss://…/ws`, subprotocol `rome.v1`, one `project:<KEY>` topic per project). Events only trigger a re-read over REST; after sleep or a dropped connection the stream resumes from the last `seq`, and a `resync` re-reads every linked comment. Each connected server has its own stream.

## Shortcuts

| | |
| --- | --- |
| double-tap ⌥ | comment mode (again to leave). Can be turned off in Settings |
| ⌥⌘O | the same as a key combo. Configurable in Settings |
| Esc, right-click or **Cancel** | leave comment mode (outside the browser Esc works even after ⌘-Tab) |
| Enter / ⇧Enter | post / new line |
| ⌘Enter or the pen button | post and draw on the screenshot |
| ⌘S / Esc in the drawing window | save / close it (Esc only while nothing is drawn). Either way ANNOT goes back to the app you were in, and switching away before drawing anything closes it too |
| Esc | cancel or close the thread |
| ⌥⇧⌘4 | screenshot to the clipboard: drag an area or click a window (Esc, right-click or the shortcut again cancels). Configurable in Settings |
| ⌘C or ↩ in the description | copy the screenshot with drawing and description, and go back |
| ⇧⌘C in the Comments window | copy every comment in the list as one Markdown document for an agent |

## Where comments live

```
~/Library/Application Support/ANNOT/
  comments.sqlite      `comments`: one row per comment; `data` holds the full JSON (anchor, replies, screenshot_path, local_project)
                       `projects`: the local projects (id, name, created_at)
  Screenshots/<id>.png
  Screenshots/<id>-annotated.png   with arrows/boxes/labels (`annotated_screenshot_path`; the marks as JSON in `annotations`)
```

Anything local, such as an agent or a script, can read it:

```bash
sqlite3 ~/Library/Application\ Support/ANNOT/comments.sqlite \
  "select json_extract(data,'$.text'), json_extract(data,'$.anchor.url'), json_extract(data,'$.anchor.selector'), json_extract(data,'$.anchor.dom.html'), coalesce(json_extract(data,'$.annotated_screenshot_path'), json_extract(data,'$.screenshot_path')) from comments where status='open'"
```

The open ones of one local project:

```bash
sqlite3 ~/Library/Application\ Support/ANNOT/comments.sqlite \
  "select c.data from comments c join projects p on p.id = json_extract(c.data,'$.local_project') where p.name='Landing page' and c.status='open'"
```

The app keeps the comments in memory. Edit them through the app; rows written to the database from outside show up after the app restarts.

### Clearing the local cache

**Settings › General › Clear Local Cache…** removes what this Mac only keeps a copy of. The row shows how much that is, and nothing changes in Rome.

| Goes | Stays |
| --- | --- |
| Colleagues' comments with their screenshots. The open ones load again right away | Your open comments: only this Mac can edit their drawings and details |
| Your resolved comments that became an issue in Rome | Your comments dismissed in Triage, because Rome deletes those after 30 days |
| Screenshots whose comment is gone | Local projects, and everything else that's only on this Mac |
| Downloaded web data | Anything Rome doesn't have yet, such as a reply or drawing that couldn't be sent |

Before one of your own comments goes, ANNOT checks that Rome still has it. If a server doesn't answer, everything from it stays, and Settings says how many comments that is. When an issue is reopened later, its comment comes back as a copy: you can reply to it and resolve it, but no longer change its drawing or details.

To get rid of what stays, delete it in the Comments window: single comments, a selection, or a whole local project.

## How it fits together

```
Mac app (Swift, menu bar)                     Browser tab
 ├─ HotKey (Carbon)                            └─ overlay.js — shadow-root UI, pins, capture,
 ├─ BrowserBridge ─ AppleScript `execute` ──►      anchor resolution, event queue
 │    poll: 1 Apple Event / 2 s idle, 0.3 s busy
 ├─ NativeCapture (AX hit test + SwiftUI composer)
 ├─ Screenshot (ScreenCaptureKit, cropped)
 ├─ SnipCapture (frozen screens → area → annotator → clipboard)
 ├─ CommentStore (SQLite) ── changes refresh the open tab
 ├─ InboxView (Comments window)
 └─ Updater (Sparkle, GitHub releases)
```

The overlay never touches the network or the disk. It only exchanges events with the app. In Chrome and Arc it runs in the AppleScript isolated world, so the page can't see `window.__annot`. Safari's `do JavaScript` runs in the page's own world: same overlay, but the page could see it.

More Chromium browsers with Chrome's AppleScript dictionary (Brave, Edge, Vivaldi) are one line each in `Browser.all` (`BrowserBridge.swift`).

## Limits

- **Shared pins need Rome:** comments kept on this Mac (no project, or a local one) aren't shared, and comments sent before metafields existed are shared only once their author's ANNOT has run this version.
- **Open tabs keep the old overlay** until reloaded, so element details and **New local project…** only appear in tabs loaded after an update.
- **Not handled:** iframes, Shadow DOM targets, `position: fixed` pins (as in the PRD).
- **Distribution:** a zip on GitHub releases, notarized only when built with a Developer ID certificate.

## Releasing

```bash
./release.sh 0.2.0
```

It bumps the version in `app/Info.plist` (`CFBundleVersion` +1, which is what Sparkle compares), builds, signs the zip with the Sparkle key, writes `appcast.xml`, commits, tags `v0.2.0` and creates the GitHub release with both files. Installed apps read `releases/latest/download/appcast.xml` (`SUFeedURL`), so the newest release is always the feed. The release notes are the commit subjects since the last tag.

- **Sparkle key:** the private EdDSA key is in the login Keychain of whoever set it up (`generate_keys --account annot`, from `app/.build/artifacts/sparkle/Sparkle/bin`). The public key is `SUPublicEDKey` in `Info.plist`. Without the private key nobody can publish an update the installed apps accept, so keep a backup: `generate_keys --account annot -x annot-sparkle.key`, stored somewhere safe, never in the repo.
- **Notarizing:** with a *Developer ID Application* certificate and `NOTARY_PROFILE` set (`xcrun notarytool store-credentials`, e.g. in `signing.env`), `release.sh` notarizes and staples. Without it, first installs need `xattr -dr com.apple.quarantine /Applications/ANNOT.app`. Updates install either way.
- **Same signature on every release:** macOS keeps Accessibility, Automation and Screen Recording permissions only while the app is signed by the same team, so switching certificates means granting them again once.
