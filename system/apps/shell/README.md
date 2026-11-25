# <img src="./assets/rebos_shell/rebos_shell-logo-color.svg" alt="" width="40" height="40"> rebos_shell

**rebos_shell** is a Niri-first Wayland desktop shell built with
[Quickshell](https://quickshell.org).

## Hard fork

This project is a **hard fork** of
[Ambxst](https://github.com/Axenide/Ambxst) by
[Axenide](https://github.com/Axenide).

It is not Ambxst, does not track Ambxst as an upstream merge target for
day-to-day work, and ships under its own name, branding, config paths, and
release process. The fork keeps a lean runtime focus:

- wallpaper
- one unified bar
- floating run menu
- lockscreen
- reactive JSON configuration

Multi-monitor support uses Quickshell `Variants` on `Quickshell.screens`.

## Features

Version **1.1.6** adds the redesigned clock dashboard, edge window navigation,
desktop shortcut creation and adjustable window corners. It also updates shell
outlines, media handling, blur and idle network resource use.

Published source and the complete Arch desktop are maintained in the
[rebos_enclosure installer](https://github.com/Rebo-NS4U/rebos_enclosure).

- Runs directly on [Niri](https://github.com/YaLTeR/niri) via its JSON event stream
- Normalized monitor, workspace, and window state for multi-monitor setups
- Unified bar with workspaces/taskbar, clock, system status, and systray
- Floating run menu and power menu
- Wallpaper picker and secure `WlSessionLock` session lock
- Isolated `rebos_shell` config, state, cache, data, and IPC paths
- [Persistent assistant](scripts/ai_bridge.md) that keeps working across shell reloads

## Direct commands

The shell exposes lightweight commands through its IPC runner. For example,
`rebos_shell run wallpapers` opens the wallpaper picker on the focused monitor
and toggles it closed when invoked again. This can be bound from Niri with:

```kdl
Mod+Shift+W hotkey-overlay-title="Open Wallpapers" { spawn "rebos_shell" "run" "wallpapers"; }
```

## Run the development tree

Install Quickshell and the runtime tools needed by the shell. Install fonts once,
then run from a checkout:

```bash
./scripts/install-fonts.sh
qs -p /path/to/rebos_shell
```

Or use the CLI wrapper:

```bash
./cli.sh
```

## Updater

Use the [rebos_enclosure updater](https://github.com/Rebo-NS4U/rebos_enclosure/blob/main/update.sh)
from your enclosure checkout to update the bundled desktop while keeping saved
preferences:

```bash
cd /path/to/rebos_enclosure
./update.sh --dry-run     # Fetch and verify without changing installed files
./update.sh --files-only  # Apply desktop files without upgrading packages
```

The updater fetches the remote default branch, verifies the payload, and creates
a recovery backup under `~/.local/state/rebos-desktop/backups`. Git and Python 3
are required; run it as your normal user. Standard XDG paths under HOME are required.
Existing preferences and wallpapers are retained. Without `--files-only`, the
updater also upgrades installed packages. Log out and back in after applying an
update to load the updated desktop.

The installer and Nix package are still inherited scaffolding and may need
adjustment for this fork.

## Attribution and license

rebos_shell is a customized desktop shell derived from Ambxst by Axenide and contributions by jR4dh3y. Full copyright and
contributor history from that lineage is preserved in this repository’s Git
history.

This project is licensed under the GNU Affero General Public License v3.0 or
later. See [LICENSE](./LICENSE).

### Continuous typing dropdown

Fullscreen typing uses the original animated glyphs, row highlight and smooth
cursor, with visible lines expanding to fill the available height. Compact
typing keeps seven rows. Text scrolls continuously and bounded loading retains
visible context through window handoffs. Both activities use the shell font
and a centered 720px column. Ctrl+Tab switches typing and reading while the
passage is active (not while editing notes). F11 switches sizes; Escape leaves
fullscreen while keeping the activity. Appearance motion controls typing
animations in both sizes.

Typing preserves paragraph indentation and blank rows from the reader. Press
Tab at ⇥ and Return at each ↵ (two Returns between paragraphs), then Tab for
the next indent. Tab and Return have outlined key markers. Correct Tab presses slide forward;
Return presses dip down and left, with a brief press and glow. These effects
share the bounded key-animation budget and stop when Appearance motion is off. Wrong keys, including
spaces at these markers or Tab/Return at a letter, advance and count as errors;
Backspace lets you correct them. Existing bookmarks
and partial input are mapped to the formatted target without changing book
identity or source positions. Backspace edits text and does not jump to an
earlier window. Saved-progress revisions reject writes from an outdated view;
a conflict asks you to reopen the book instead of overwriting newer progress.
The invisible typing input ignores Select All. Printable keys, including
Shift+A, preserve existing text even if an old keyboard selection remains;
Backspace cannot delete that entire hidden selection.

Open typing with its keyboard shortcut or `qs ipc call typing toggle`. Typing
replaces the expanded bar contents, using the same input and dismissal behavior
as its other panels. The compact typing surface uses a faint glass fill, soft blur and a subtle rim;
controls are text only. The typing panel fits around seven rows total, including blank rows above and below the text, with only
Library, Import and Close in the header. Setup controls stay hidden while typing. Panel
resizing, passage reveals and typed characters animate smoothly, respecting the
Appearance motion setting (zero disables animations). Upcoming characters are faint, and typed characters become opaque
(errors use the error color). Type directly over the passage. Backspace to correct.
Paste text or import documents, then select **Start practice**. Completed passages
advance and the document loops forever, without a timer or failure state. **Library** opens book management; **Back** returns to the typing field.
Escape moves between typing and the library; **Close** collapses the bar. Clicking outside collapses the bar.
Imported books, pasted text, and progress are now cached locally under
`$XDG_DATA_HOME/rebos_shell/typing-books/library.sqlite3` (normally
`~/.local/share/rebos_shell/typing-books/`). Nothing is uploaded. Choose a saved
book and **Resume** to continue, including a partially typed passage. Progress
saves after a short pause, every five seconds during typing, when a passage is
completed, and when the view is closed. Re-importing identical text resumes its
existing location instead of duplicating the book.

Book mode supports EPUB and MOBI as well as the existing document formats, up to 100 MB
and 20 million extracted characters. EPUB chapters follow the book's spine;
chapter/part/book/section headings, prologues and epilogues, isolated numbered or
Roman-numeral headings, and Markdown headings are detected in other formats
when their structure is available. Use **Library** for chapter navigation and a
position slider. Scanned PDFs still need OCR first; legacy DOC and RTF are not
supported. PDF extraction uses Poppler's `pdftotext`.

Only the current passage (at most 90 Unicode code points) enters the practice
renderer. The backend caches one active book in memory and stores books in
SQLite, with bookmark records separate from immutable content; it does not send a whole book through the text editor on every page.
Letter lifts, color shimmers, and staggered passage entrances remain bounded to
this small window and respect the Appearance motion setting. Chapter and overall
progress stay visible in a quiet footer. IPC:
`qs -p ~/.config/quickshell/shell.qml ipc call typing toggle`.

The secondary **Practice samples** section includes six original CC0 passages: a lowercase
warmup, two short stories, a reflective passage, dialogue and punctuation, and
numbers and everyday details. Expand the section, select one, then choose **Start practice**. These
passages may be copied, changed and shared freely. Choosing a passage replaces
the text in the editor; pasting and document import remain available.

Open typing practice with `t` in a terminal. The shell IPC
command `rebos_shell run t` also opens it. Repeating `t` closes the panel; reopening resumes the saved book.
Choose **Import** while typing, or **Import EPUB / MOBI / PDF** in the library, to open
the native file chooser. The bar temporarily releases keyboard and pointer input
until you select a document or cancel. EPUB and other document formats are
included in the Books filter. Niri focuses this import dialog automatically.

Press **Mod+T** to open book typing practice directly from the desktop. The top
bar keeps the book title and **Notes** visible; **⋯** groups Reading mode (F11),
Book library and Import book actions. Each library card has **Remove**, followed
by confirmation. Removal clears only that book's local text, progress and notes;
the original imported file stays on disk.

F11 opens a fullscreen **reading mode** with plain, selectable book text and
no typing input, accuracy effects, caret or WPM. The fullscreen page uses a
centered 720-pixel reading column, centered 20px text in your configured theme font,
and the same glass surface, opacity and palette as typing mode. Subtle directional
page slides and fades follow the shared motion setting, including reduced motion.
Use Left/Right arrows, Page Up/Page Down, Space/Shift+Space to turn pages; [ and ]
change chapters. Vim keys **h/l** turn pages and **k/j** change chapters.
N opens book notes, and **?** shows the keyboard guide.
Escape or F11 returns to typing at the current
reading position. Switching modes without navigating preserves partial typing.
Right-click a word or select it and press Ctrl+Space for definitions and notes.

Press **Ctrl+Space** while typing to open definitions and notes for the current
word. Definitions, word notes and the notebook open directly below the typing
panel, aligned to its left edge and matching its width and height. Both menus
reveal downward from the panel edge when opened and retract upward when closed;
reopening during a close reverses the motion, and reduced motion is respected.
The fullscreen notebook has a book header, highlighted section tabs, note counts,
a responsive two-column card grid, and a larger editor with pinned save controls. Press it again (or Escape) to close the panel and return to
typing after saving or discarding edits. The word panel uses the same themed
background, accent border and reading font as the typing panel. Right-click a
word to inspect it. Use **Notes** to open this book's notebook, browse **People**,
**Settings**, **Mysteries**, **Plot**, or **General**, and create a titled note.
Search filters titles and content without creating notes. Choose **New note**,
enter its title and section, then **Create note** to start writing. Navigation
and save/cancel actions stay visible while the contents scroll. **Cancel**
restores the saved note. Each note can be moved between sections;
**Insert outline** supplies an editable outline for characters, places, clues, or
plot connections. Existing word notes stay in **General** until you categorize
them, and word-popup notes appear in the same notebook. Definitions appear inside the reader
using the [Free Dictionary API](https://dictionaryapi.dev/) (English, internet
required). **Online definitions: On/Off** is saved across reader sessions; turning
it off cancels lookup and keeps notes available offline. Only the selected term
is sent to the dictionary service.

The word menu shows the selected word, its definition and any saved note.
**Add note** or **Edit note** opens the editor; **Options** reveals search, saved
words and the online dictionary switch.

Notes are stored locally per book and case-insensitive word/name. Choose **Save
note** to keep a reminder, select a saved term to reopen it, or clear its note and
save to remove it. Unsaved edits must be saved or discarded before changing terms
or closing the panel. Notes survive reader restarts and re-importing identical
book text without changing reading progress.

The active typing cursor is a slim rounded accent caret with a soft halo and
a subtle current-character highlight. It glides between letters on the same
line, snaps cleanly at line wraps, and gently breathes while idle. It follows the editing position, including
arrow keys, and remains visible during passage animations. Chapter selectors,
scrollbars and the position slider use the same semantic palette as the shell.
A large title card marks the opening page of each chapter, including chapter
jumps. It stays above the passage until that page is completed; reading windows
stop at chapter boundaries so the next chapter begins on a fresh page.
The chapter menu is scrollable, shows the current section, and provides previous
and next controls. Selecting an entry jumps to that exact section and resumes
typing. EPUB navigation follows NCX/EPUB3 file and anchor targets, including
multiple chapters within one file and chapters spanning file boundaries, with image
heading alternatives as a fallback. Re-importing identical book text refreshes
its title and chapter labels without resetting saved progress.

Opening typing practice with Mod+T or the control panel automatically resumes
the last opened book, including a partially typed passage. The last-book selection
and bookmarks survive shell restarts. The library uses scrollable book cards
with completion percentages and progress bars; selecting a card resumes that
book. Completed books retain 100% completion when continuous practice loops.
Built-in samples are kept out of book cards and live in a collapsed secondary
section.

The live WPM counter uses net correct characters and five characters per word.
It updates twice a second, starts after one second of activity, and pauses its
clock after five idle seconds. Restored text and chapter jumps do not earn WPM;
opening the library, hiding typing, or switching books starts a fresh session.

Mod+T toggles typing open and closed. Passages are fitted to the available viewport (at most 36 measured lines)
instead of a fixed character count. Completing the final character advances
automatically, fading only the passage while the header and WPM stay steady.
Keystrokes received during the short page fetch are queued for the next passage.
Existing saved partial passages remain intact when switching to the new layout.
Continuous practice advances after the visible page is typed, even
if some characters differ; errors stay highlighted and WPM counts only correct
characters. Saved windows from older layouts are carried into the new pages
without changing the absolute position in the book.

Reading mode displays the imported paragraph breaks with a full empty line between paragraphs and an indented first line.
Bookmarks and typing positions continue to use the original normalized text.

Typing IPC status includes the latest animation frame timing sample (up to 120
frames), live glyph/word counts, layout-fit count, loaded text size, and motion
duration for investigating slow sessions. Sampling runs only during active typing
effects; it keeps one sample in memory and does not log keystrokes or text.

The typing workspace stays open on outside clicks; use Close, Escape, or the
typing shortcut to leave it. Reopening an already loaded session reuses its text
and layout; resizing or switching reading mode still refits the page.

In the small typing menu, the chapter card appears at the chapter opening and
hides as soon as typing begins. It stays hidden mid-chapter and returns at the
next chapter opening. Fullscreen keeps the current chapter title visible. Its surfaces and the typing panel follow
the selected shell theme. Reading mode keeps its chapter-opening title layout.

Select a word and choose **Definition & context** to show its surrounding
passage and fetch English definitions directly from the Free Dictionary API.
No AI agent or assistant connection is required. Only the selected word is sent
to the dictionary service; the passage stays local and remains readable if the
network lookup fails. This explicit lookup works independently of the automatic
online dictionary switch. Selecting another word clears the previous results;
closing the popup cancels the dictionary request.

Word lookups use a content-sized popup capped at 520px wide; longer results scroll.
Notes use a compact browser (up to 640px wide, 900px in fullscreen) with search
and section filters pinned above the results. Cards show title, category, and a
two-line preview. The editor gives the note more room while keeping Save and
Cancel visible; Ctrl+S or Ctrl+Enter saves. Popup sizes stay within the typing
workspace, and long lists scroll.

Typing begins near the top. Once the active row reaches the midpoint, the
viewport keeps it centered as typing moves between rows. The chapter-opening card sits
above the compact passage until typing starts. Rapid keys, Tab, Return, and
Backspace are buffered during page handoffs; glyph updates avoid duplicate work
and use a native prefix check for appended input.

Chapter selection shows durable completion percentages and progress bars. Completion tracks the union of typed text ranges from this version onward; chapter jumps and reading mode do not mark skipped text complete. Older bookmarks are preserved but cannot reconstruct historical typing coverage.

MOBI import uses Calibre’s `ebook-convert` locally to preserve book metadata and chapter navigation through the EPUB importer. Install `calibre` (included in the core package selection). DRM-protected books are unsupported. Conversion uses temporary files, cleaned up after import, and has a two-minute timeout.

The typer adapts to each output’s logical resolution (Qt handles DPI scaling). Compact and fullscreen panel widths scale within screen bounds; compact row counts shrink on short displays, fullscreen passage text grows up to 1.5×, and narrow-window actions wrap. Pinned reader defaults and minimum sizes are capped to the output. Resizing reflows the passage without navigating or changing its bookmark.

## Music library

Open **Enclosure Music** from the application launcher, or use **Music library**
inside the media center. `bash ~/.config/quickshell/scripts/open_music.sh` opens
or raises the same window on the **Playlists** menu without interrupting its queue. Music runs in its own
Quickshell instance, so it does not require a panel restart and keeps playing
when the window is hidden. It uses the shared shell theme, including palette,
font, density, corner radius and surface style.

Play, Play all, and album or playlist Play start with a random song. Selecting a specific song starts that song; Shuffle controls subsequent track selection.

Open the **Previews** tab to choose from playlists already imported into the
library, including folder playlists, downloaded mixes and playlists saved from
the queue. **Preview random** and **Next preview** avoid repeating the last song
when another is available. **View tracks** lets you pick a song. Imported songs
play from their existing local files; the **Spotify** and **Saved** selectors
reuse previously loaded Spotify lists without pasting their links again.

Open **Spotify playlists**, paste a Spotify playlist link (or playlist URI),
then choose **Load playlist**. Use **Preview random** or **View tracks** to hear
individual songs. Spotify must be signed in and able to access that playlist;
private playlists work when the signed-in account has access. Unavailable/local
tracks and episodes are omitted. Playlists up to 10,000 entries are supported.
Daily Mixes remain available in the same section. Playlist loading uses the
bundled local Spotify adapter; after updating it, Spotify loads it on its next
launch (the updater does not restart active playback).

Opening Music and browsing local playlists leave Spotify closed. Explicit Spotify
actions (streamed previews, loading or refreshing Spotify playlists, refreshing
suggestions, and updating Spotify playlists) start Spotify on demand and wait for
it to become ready. Use **Refresh** to load suggestions for a local playlist.
Once started, Spotify stays running to preserve playback.
On Niri, Spotify opens without focus on its dedicated **Spotify** workspace; switch
to that workspace when you need to sign in or use Spotify directly. If Spotify
is in the tray, use **Show Spotify** from its tray menu first.
Spotify playlist previews stream through the running Spotify desktop app. On Niri,
previews return focus to the music window if Spotify activates itself, so Spotify
can stay in the background. Sign in to Spotify first; previews do not download
tracks or restart either player. Playlist suggestions fetch further batches from Spotify as you reach the bottom,
without a total song limit. Previously returned tracks are excluded and duplicate
results are removed. Loading stops when Spotify returns no new tracks, with a
visible status. The list has a total count and continuous scrolling.
Rows load as they enter the list viewport; there are no page buttons. While a suggested song plays, the fullscreen view
shows Spotify artwork, song details and lyrics, with play/pause, previous/next,
seek, volume, shuffle and repeat controls. Controls follow Spotify's supported
capabilities. Starting a local song pauses the Spotify preview.

The library initially reads the XDG Music directory. **Add folder** includes
other music directories without copying or modifying audio files. Albums,
artists, search, favorites, saved queue playlists, shuffle, repeat, seeking,
volume and embedded or adjacent `.lrc` lyrics are supported. Use **Now playing**
for the queue and lyrics on narrow windows. Scan again after changing files.
The heart beside the current song title toggles favorites. The bottom-bar repeat
button cycles through Repeat off, Repeat all, and Repeat song.
Lyrics without timestamps follow playback using evenly spaced line estimates,
labelled **Estimated timing** in Music and **≈** in the desktop lyrics strip.
The strip advances both current and next lines, including after seeks or pauses.
Long plain-text rows joined at a new capitalized phrase or an explicit clause
boundary are split into separate estimated lines in both readers. Short rows
and supplied timestamped lines keep their original breaks.
These may differ from the vocals;
embedded or downloaded timed lyrics take precedence. Estimates are not exported
as timestamps to other players or the desktop lyrics service.
Metadata and artwork use the existing FFmpeg dependency. `python-dbus` and
`python-gobject` expose local playback through MPRIS to the shell and media keys.
No player is started until the user opens Music; playback starts only on request.

Library folders, favorites and playlists are private user state under
`$XDG_STATE_HOME/enclosure/music` (default `~/.local/state/enclosure/music`).
The metadata/artwork cache is under `$XDG_CACHE_HOME/enclosure/music`.
The downloaded reference's online search/download service and tag editor are
not part of this local-library adaptation; audio files are never rewritten.

Maintainer checks: `python3 -m unittest discover -s desktop/tests -p test_music_library.py`
and `python3 desktop/tests/check_music_window.py` from the repository root. The
second check uses a private software-rendered Wayland session and silent audio
fixtures; it exercises playback, seeking, queue navigation, lyrics and saved
collections without using the active desktop or library.

Screen text extraction enlarges selected text, normalizes light/dark backgrounds,
and adds padding before recognition. Tesseract uses block segmentation with word
dictionaries disabled to better retain numbers, codes and punctuation. Lower-confidence
selections also get a larger, thresholded rendering; it is used only when word
confidence improves and at least 90% of the alphanumeric content remains. This
can recover tiny filename characters without guessing extensions or identifiers.
Prose gets
a second pass with English word dictionaries and automatic multiline layout
analysis; the initial result is retained if that pass drops substantial content. English
OCR can still confuse similar glyphs and does not parse mathematical notation.

## Settings navigation

Settings has four main categories: Theme & appearance, Desktop & system, Devices & connections, and Assistant & GitHub. Each category combines its panels on one scrollable page. Appearance, panel and wallpaper controls appear directly without subsection menus. Search keeps the existing section links and scrolls to the matching controls. Device and shortcut lists retain bounded scrolling.

Theme style and basic palette controls stay visible at the top of Appearance. Advanced theme controls and wallpaper tools expand in place; search automatically expands matching theme groups.

Appearance uses compact theme previews, direct palette controls and a responsive two-column grid for advanced options. Expanded advanced groups span the full row; narrow windows use one column. Theme descriptions are available on hover.

Shell settings use compact expandable groups for the desktop bar, assistant panel, lock screen, weather, storage and About. Search opens the matching group automatically.

Theme and Shell dropdowns share one grid below the theme previews. Wallpaper colors contains the palette, wallpaper color picker, saved appearances, wallpaper library and app appearance controls.

Wide Settings windows show up to six theme previews in one row and four columns of dropdowns. Expanded dropdowns use up to two columns, leaving other settings visible. Narrow windows return to a single column.

### Starwake

Starwake (formerly MouseDash) is a native, theme-aware 540×540 cosmic cursor game. Launch **Starwake** or run `rebos_shell starwake` (`mousedash` remains compatible). Move the pointer to dodge formations and collect solid, shaded star crystals. Pickups use a bright semantic success rim, luminous core and optional arrival glow; Quiet FX hides decorative glow. Scores and personal bests remain visible without a flight log, career achievements or medals. During gameplay the Wayland compositor confines the pointer to the game window. Mouse and stylus hover use a blank cursor, backed by a native Qt cursor override while playing; pause, focus loss and game over restore the previous cursor override. Escape, Pause, focus loss and game over release it; click a safe route back to resume. The ship stays at least 12px inside the arena. A pointer-exit pause remains as a fallback if confinement is unavailable. Deep Space is endless; Warp Run lasts 60 seconds. Each difficulty has distinct rules: Easy ramps from small mixed volleys into denser, faster bursts with more aimed shots, while keeping slower stars; Normal uses irregular aimed meteor bursts; Hard uses irregular mixed-angle crossfire with changing border entries and burst sizes. Extreme overrides either mode’s time limit with an endless boss gauntlet. Every 36-second encounter gives a three-second warning, three nine-second attack phases, then six seconds of recovery. Survive the attacks to earn 1,000 points. Boss identities bias randomized attacks: the Hunter favors aimed shots, Twin Sentinels mix aimed and scattered fire, and the Weaver mixes loose sweeps with scattered shots. Each volley varies its size, spacing, angles and firing delay; boss phases retain their warning and recovery windows. Bosses cycle forever with increasing speed and firing frequency, capped for reaction time. The HUD names each boss and phase. New difficulty rules use separate records; Extreme shares one record across mode selections. Enemies use solid shaded danger colors, a bright collision rim and luminous cores, with a subdued backdrop and static layered bloom to improve visibility. Quiet FX keeps the solid high-contrast enemy bodies and disables bloom/trails while using a simple fading spawn rim.

Easy starts with one or two meteors every 0.80–0.98 seconds at a base speed of 150px/s. After 60 seconds it sends two or three per volley; intervals shrink to 0.36–0.54 seconds by 110 seconds, and base speed rises to a 245px/s cap. Aimed-shot probability rises from 20% to 55%, preventing indefinitely safe stationary lanes. Normal sends one to four meteors with irregular timing and 75% aimed shots, capped at 290px/s. Hard sends one to four meteors per irregular volley, mixing aimed and scattered trajectories without fixed axis changes or scheduled recovery, capped at 325px/s. Boss phases send two to three, two to four and two to five meteors per volley with randomized firing intervals, capped at 350px/s. All tiers retain the 70-meteor field cap, exclude nearby spawn borders and limit speed to preserve at least 550ms before a newborn meteor could hit a stationary ship. Bosses are cleared by surviving their attacks; this cursor-dodging game has no shooting or boss hit points.

Boss warnings and phase countdowns appear in the HUD. Meteors start fully visible inside the border. At the same instant, an expanding portal ripple, rotating elliptical ring and seven tumbling sparks play at their birth position for 0.55 seconds, while the meteor moves away. The collision rim is full-sized from birth; there is no hidden spawn immunity. Quiet FX replaces the expanding rings and sparks with a simple fading rim. Pause freezes spawning, meteor movement and effect time; retries clear meteors, effects and the spawn timer.

There are no active abilities, pulse controls, Overdrive bonuses, ship variants or loadout unlocks. Star chains and near misses provide the scoring: stars start after 1.5 seconds and respawn after 0.85 seconds; collect within two seconds for 150 rather than 100 points, multiplied by a combo capped at ×5. Chains last eight seconds; each one-time 40-point near miss extends an active chain by one second, capped at eight seconds remaining. Missing a star resets the chain. Swept collisions detect fast pointer and enemy crossings, and fatal frames grant no near-miss points.

The **Flight log** shows career badges and medals. Collect five stars, earn eight near misses, or survive 30 seconds in a single flight to earn the corresponding badge. Earned badges persist; partial objective progress resets each flight. Bronze requires 1,000 points, Silver 3,000 and Gold 6,000. The tailored difficulty rules store score and survival records under `tailored:` keys per mode/difficulty (one shared boss record for Extreme) in the existing `~/.config/rebos_shell/mousedash.ini`; older records and badges remain preserved without comparing previous rules against the new difficulties.

Verify with `node desktop/tests/test_mousedash.cjs`. The optional `node desktop/tests/audit_mousedash.cjs` runs 20 seeded meteor-field trials per difficulty with a 450px/s movement cap and 250ms perception/decision delay. It models obstacle dodging only, does not pursue stars; it does not establish human completion rates. The launcher builds a cached native confinement helper using Qt 6.9+, a C++ compiler, Qt Quick/Wayland development libraries and wayland-protocols (included in the desktop package list). Launch through `rebos_shell starwake` or the app launcher to load the helper; direct `qs -p MouseDash.qml` runs do not load it. No network services are required.


### Floating desktop tools

Open **System Monitor** from the launcher or use the monitor
button in the bar or island dashboard. Each expands the compact monitor from the top bar or collapses it again.
You can also run `rebos_shell compact-resources` or click × to close it. The
gauges show CPU load, memory, space used on the first configured disk, and CPU
temperature. Select **CPU** or **Memory** to rank processes by CPU load or resident
memory. Select **Disk** to rank processes by their combined disk read and write
rate across devices, or **Temp** to rank hardware sensors by temperature.
The **Swap** bar shows used and total swap and sorts processes by swapped memory.
Select the active control again to reverse the order. An em dash marks an
unavailable process reading. The remaining bars show network throughput. Filter the list by process name
or PID. Select **End**, then confirm the process name and PID to send SIGTERM.
The background section lists the desktop's status tray applications.

Press **Mod+N** to open the floating Neovim notepad. Press it again to save
and close the editor. The launcher opens or focuses the notepad.
The editor starts in insert mode and follows the desktop
palette and terminal font. Notepad saves automatically when the editor closes.
Press Escape and enter `:wq` to save and close from inside the editor.

Notepad saves to `$XDG_DATA_HOME/enclosure/scratchpad/scratch` (the default
data directory is `~/.local/share`). The `rebos_shell notepad` and
`rebos_shell scratchpad` commands open the same window.

## Quick settings

Click the gear or clock on the top island to open quick settings. Music, weather, calendar, alerts, Bluetooth and timers have direct shortcuts. During playback the track title opens the player. The heart saves a favorite on this desktop. Calendar events use local time and appear as notifications when due.

Super-click the clock for a five-minute timer. The nearest countdown appears beside the clock. Click the countdown to manage timers, or click the weather reading to open the forecast. To bind a custom duration in keyboard settings, use `qs ipc call timer start 25`, replacing 25 with a duration in minutes.

In Alerts, expand a conversation to see the actions its app supplied. An inline reply field appears when the sender supports replies. A voice message supplied as a local audio file URI can be played from the conversation.
