# htmler

> Turn a folder of Markdown, source code, and Jupyter notebooks into a single, self-contained, beautifully styled HTML page.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Shell: Bash](https://img.shields.io/badge/Shell-Bash-4EAA25?logo=gnubash&logoColor=white)](htmler.sh)
[![Python: 3.6+](https://img.shields.io/badge/Python-3.6%2B-3776AB?logo=python&logoColor=white)](https://www.python.org/)
[![Zero config](https://img.shields.io/badge/Setup-Zero%20config-success)](#quick-start)

`htmler` is a single Bash script. It walks a directory, converts every Markdown, source, and notebook file it finds, and stitches them into **one portable HTML file** with tabbed navigation, full-text search, a table of contents, syntax highlighting, math, diagrams, and light and dark themes. There is no build step and no server. Run it, then open the result in any browser.

## Contents

- [Quick start](#quick-start)
- [Installation](#installation)
- [Building a page](#building-a-page)
- [Writing content](#writing-content)
- [Diagrams](#diagrams)
- [Reading the page](#reading-the-page)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Themes](#themes)
- [Fonts](#fonts)
- [Saved state](#saved-state)
- [Printing and PDF](#printing-and-pdf)
- [Footer and repository badge](#footer-and-repository-badge)
- [Requirements](#requirements)
- [Limitations](#limitations)
- [License](#license)

## Quick start

### No download

```bash
# Run it directly from the web
wget -qO- https://raw.githubusercontent.com/nageshnnazare/htmler/refs/heads/main/htmler.sh | bash -s -- -o index.html
```

### Downloaded local copy

```bash
# Make it executable once
chmod +x htmler.sh

# From inside any docs folder: discover and convert everything
./htmler.sh

# Open the result
open combine_docs.html        # macOS
xdg-open combine_docs.html    # Linux
```

That's it. By default `htmler` recursively finds every supported file under the current directory and writes `combine_docs.html`.

## Installation

`htmler` is a standalone script. Clone the repository, or copy `htmler.sh` on its own, and put it somewhere on your `PATH`:

```bash
git clone https://github.com/nageshnnazare/htmler.git
cd htmler
chmod +x htmler.sh

# Optional: make it available everywhere
ln -s "$(pwd)/htmler.sh" ~/bin/htmler.sh
```

## Building a page

### Command line

```text
htmler.sh [-o output.html] [-x dir ...] [-f file ...] [file ...]

  -o output.html   Name of the generated HTML (default: combine_docs.html)
  -f file          Include a specific file (repeatable). May also be passed as
                   positional arguments or as a glob. When any files are given,
                   ONLY those files are included, in the order provided.
  -x dir           Exclude a directory from recursive discovery (repeatable).
                   Matches a bare directory name (e.g. figures) anywhere in the
                   tree, or a path relative to the current directory
                   (e.g. docs/figures). Ignored when explicit files are given.
  -h               Show usage.

  (no files)       Default: recursively discover every supported file under the
                   current directory, with README pinned to the top.
```

| Option | Meaning |
|--------|---------|
| `-o NAME` | Output file name. The file is written to the current directory. Default: `combine_docs.html`. |
| `-f PATH` | Include one file or glob. Repeat it for more. |
| `PATH ...` | Positional paths work the same as `-f`. Put them after the options. |
| `-x DIR` | Leave a directory out of discovery. Repeat it for more. |
| `-h` | Print the usage text and exit. |

Running with no paths and no `-f` converts everything it finds. Any unknown option prints the usage text and exits with an error.

### Examples

```bash
# Convert everything under the current directory (default)
./htmler.sh

# Custom output name
./htmler.sh -o guide.html

# Discover everything, but skip some directories
./htmler.sh -x figures -x build
./htmler.sh -x docs/figures        # exclude a specific path

# A hand-picked, ordered set of files
./htmler.sh -o guide.html -f README.md -f docs/intro.md -f docs/api.md

# A list after a single -f
./htmler.sh -f README.md HOWTO.md CHANGELOG.md

# Globs (expanded by your shell, or quoted and expanded by htmler)
./htmler.sh -o api.html -f 'docs/*.md'
./htmler.sh -o all.html -f 'docs/**/*.md'

# Mix Markdown with source files and notebooks
./htmler.sh -o project.html -f README.md -f src/main.cpp -f notebooks/demo.ipynb
```

### Choosing files

- **Discovery (no files given).** Every supported file under the current directory is included, at any depth. These directories are always skipped: `.git`, `node_modules`, `.venv`, `venv`, `__pycache__`, `.idea`, `.vscode`, and any directory whose name starts with a dot.
- **`-x`.** A bare name such as `figures` skips every directory with that name. A path with a slash, such as `docs/figures`, skips only that path, relative to the current directory. `-x` is ignored when you pass files.
- **Explicit files.** When you pass files, only those files are included, in the order given. Duplicates are skipped. Files of an unsupported type are skipped with a warning, and so are paths that do not exist.
- **Globs.** A path containing `*`, `?`, or `[` is treated as a pattern, relative to the current directory. `**` matches any number of folders, so `docs/**/*.md` finds Markdown at every depth. A pattern with no matches prints a warning. Matches inside one pattern are sorted by name.

### Order and labels

Discovery sorts files so the top-level `README.md` comes first, then shallower files come before deeper ones, and within each level files are sorted by path, ignoring case. When you pass files, the order is the order you gave.

Each document becomes a numbered tab, shown as `N. Label`:

- Numeric prefixes are removed from names, so `03_patterns.md` is labelled `Patterns`.
- Underscores and hyphens become spaces, and each word is capitalised.
- Folders join the label with `/`, so `docs/api/io.md` is labelled `Docs / Api / Io`.
- A file named `README` takes its folder's name as its label. The top-level `README` is labelled `README`.

The tab numbers are the numbers you use with [Go to a tab](#go-to-a-tab).

### Title

The page title and the header use the repository name from the `origin` remote when the folder is a git repository. GitHub HTTPS remotes show as `owner/repo`. Without a remote, the title is the output file name with `-` and `_` replaced by spaces.

### Supported file types

| Type | Extensions |
|------|-----------|
| Markdown  | `.md` |
| C / C++   | `.c`, `.cc`, `.cxx`, `.c++`, `.cpp`, `.h`, `.hpp` |
| CUDA      | `.cu` |
| Python    | `.py` |
| Jupyter   | `.ipynb` |
| Verilog   | `.v`, `.vh` |
| SystemVerilog | `.sv`, `.svh` |
| LLVM IR   | `.ll` |

Source files are wrapped in fenced code blocks with the right language for highlighting. Notebooks have their Markdown and code cells rendered in order. See [Notebooks](#notebooks) and [Source files](#source-files).

## Writing content

### Markdown

Write ordinary Markdown. These extensions are enabled:

- **Fenced code blocks** with syntax highlighting. See [Code blocks](#code-blocks).
- **Tables** written with pipes.
- **Lists.** An ordered list starts at the number you write.
- **Smart punctuation.** Straight quotes become curly quotes, `--` becomes an en dash, `---` becomes an em dash, and `...` becomes an ellipsis. Code is never changed.
- **Attribute lists.** Add an ID or classes to a heading or paragraph with braces, for example `## Setup {#setup}`.
- **Table of contents.** A line containing only `[TOC]` inserts a table of contents for the document at that spot.
- **Heading IDs.** Every heading gets a GitHub-style ID, so `## Getting Started` becomes `#getting-started`. Links such as `[setup](#getting-started)` and `[setup](other.md#getting-started)` work.
- **Raw HTML.** HTML you write passes through unchanged.

### Markdown inside HTML blocks

Markdown is rendered inside these HTML blocks: `<div>`, `<p>`, `<center>`, `<section>`, `<article>`, `<header>`, `<footer>`, and `<aside>`. Use this to lay out content without losing Markdown inside it:

```html
<div>

**Bold text**, a [link to a guide](guide.md), and a list:

- one
- two

</div>
```

### Callouts

A blockquote whose first line is `[!NOTE]`, `[!TIP]`, `[!IMPORTANT]`, `[!WARNING]`, or `[!CAUTION]` becomes a styled callout. The marker is case-insensitive, and the box is titled Note, Tip, Important, Warning, or Caution.

```markdown
> [!NOTE]
> Useful background that is not required reading.

> [!WARNING]
> Destructive. Back up first.
```

A callout body can contain several paragraphs, lists, and code blocks. Each `>` line continues the callout. To put two callouts next to each other, separate them with a paragraph. See [Limitations](#limitations).

### Task lists

```markdown
- [x] Parser written
- [ ] Renderer tested
```

Items show as disabled checkboxes. They display status, but the boxes cannot be ticked in the page.

### Math

Math is rendered in the browser with MathJax.

- Inline math: `$a^2 + b^2$`
- Display math, on its own line: `$$E = mc^2$$`
- A literal dollar sign: write `\$`. A dollar sign inside a code span or code block is never treated as math.

MathJax loads from a CDN when the page opens, so math needs an internet connection. The `\(...\)` and `\[...\]` forms are not recognised. See [Limitations](#limitations).

### Colored text marks

Wrap a word or phrase in a mark to color it. Open and close with the same name:

| Write | Color |
|-------|-------|
| `{gc}graph_cut{/gc}` | rust (also `{rust}` and `{orange}`) |
| `{cc}cell_count{/cc}` | navy (also `{blue}` and `{navy}`) |
| `{st}static{/st}` | olive (also `{green}` and `{olive}`) |
| `{dy}dynamic{/dy}` | purple (also `{purple}` and `{violet}`) |
| `{fail}failed{/fail}` | rose, bold (also `{bad}` and `{red}`) |
| `{pass}passed{/pass}` | olive, bold (also `{ok}`) |

The hues follow the light and dark toggle on every theme. Marks are not applied inside code spans or code blocks, so code text stays as written.

### Code blocks

A fenced block with a language name is highlighted when the page is built. Any language Pygments recognises works, for example `python`, `cpp`, `cuda`, `verilog`, `systemverilog`, `llvm`, and `bash`. An unrecognised name is shown without colors.

- Code blocks show their language name and a **Copy** button.
- A block with two or more lines shows **line numbers**. Click a number to link to that line; the line is highlighted.

### Collapsible sections

Each `##` section that has enough text gets a disclosure triangle beside its heading. Click the heading to fold or unfold the section. Sections with only a little text are always open. Printing always shows every section.

### Images

Local images are embedded in the page, so the HTML file needs no companion files:

- `![Alt text](figure.png)`
- `<img src="figure.png">`

The image types are PNG, JPEG, GIF, SVG, WebP, BMP, ICO, AVIF, APNG, and JFIF. An SVG embedded this way keeps its own colors and does not follow the theme. Remote images (`https://...`) are left as links and need an internet connection. Large images make the HTML file larger.

### Links between documents

A link to another Markdown file in the build opens that document in the page instead of a new file:

| Link | Opens |
|------|-------|
| `[Guide](guide.md)` | the document `guide.md` |
| `[Setup](guide.md#setup)` | `guide.md`, scrolled to the `setup` heading |
| `[Sub](sub/)` | the `README.md` of the `sub` folder |
| `[Top](#getting-started)` | a heading in the current document |

Paths are resolved from the current file. If no document has that path, the file name alone is used, as long as it is unique among the documents. Links to web addresses open in a new tab. Links to files that are not part of the build are left as written.

### Notebooks

A `.ipynb` file becomes one document. Markdown cells are rendered, code cells are highlighted, and each cell's outputs appear below it. Supported outputs are:

- text output and streams
- HTML and Markdown output
- PNG and JPEG images, embedded in the page
- errors, with terminal colour codes removed

### Source files

A source file (`.c`, `.cpp`, `.cu`, `.py`, `.v`, `.sv`, `.ll`, and the other types in [Supported file types](#supported-file-types)) becomes a document. Its heading is the file name, and the whole file follows as a highlighted code block.

## Diagrams

htmler can draw diagrams in three ways. Pick the one that suits the content.

### Box diagrams

Write a `diagram` fence, and htmler draws nested boxes:

````markdown
```diagram
title: Build pipeline
box[blue] Parse
  text: Reads **Markdown** and `code` spans
box[green dashed] Render
  text: Writes one HTML file
box[red] Publish
```
````

- `title: …` sets the diagram's title. Use it once, at the top.
- `box[color …] Title` starts a box. Colors are `blue`, `green`, `orange`, `red`, `purple`, `teal`, `gray`, and `grey`. Add `dashed` for a dashed outline. The brackets can be empty for a plain box.
- Any other line is a line of text in the box above it. The `text:` prefix is optional.
- **Nest by indentation.** Indent a child box or line with spaces to put it inside the box above. Each level is nested under the nearest box with less indentation.
- `**bold**` and `` `code` `` work inside boxes.

### Box diagrams beside ASCII art

Put the box definition in an HTML comment, then write the ASCII art in a normal fence right after it. Markdown viewers such as GitHub hide the comment and show the art. htmler draws the boxes and puts the art under a collapsed **Details** heading:

````markdown
<!--diagram
title: shared_ptr layout
box[blue] sp
  text: ptr -> Widget object
-->
```text
sp ┌────────┐
   │ ptr ───┼──▶ [ Widget ]
   └────────┘
```
````

An ASCII fence placed right after a `diagram` fence is kept the same way, as a collapsed **Details** block.

### SVG figures

Diagrams can also be drawn as inline SVG. Write a figure as raw HTML in your Markdown, in one block with no blank lines inside:

```html
<figure><div class="fig">
<svg viewBox="0 0 720 120" role="img" aria-label="Two boxes">
  <rect class="s-box" x="20" y="20" width="200" height="60" rx="6"/>
  <text class="t-b" x="34" y="48">Registers</text>
  <rect class="s-acc" x="260" y="20" width="200" height="60" rx="6"/>
  <text class="t-acc" x="274" y="48">cache</text>
</svg>
</div>
<figcaption>Figure 1.1. Caption text.</figcaption></figure>
```

The `s-*` (shape) and `t-*` (text) classes take their colors and fonts from the active theme, so one diagram follows every light and dark theme. Shapes: `s-box`, `s-soft`, `s-acc`, `s-warn`, `s-line`, `s-arrow`, `s-arrow-acc`, `s-arrow-warn`. Text: `t-b` (bold title; Space Grotesk in Sage), `t-m` (muted note), `t-mono` (code), `t-acc` and `t-warn` (highlighted values). The "warn" role uses the theme's secondary highlight.

A standalone `.svg` file (`![](diagram.svg)`) is embedded as an image and keeps its own colors, so it does not follow the theme. Paste the markup inline to get the theme colors.

## Reading the page

### The top bar

| Control | What it does |
|---------|--------------|
| Brand button | Shows or hides the **Documents** tree on the left. `Ctrl/⌘ + B` |
| ← | Goes back to where you were before your last jump. `Alt + ←` |
| Document menu | Picks any document. Each entry is numbered. |
| `‹` and `›` | Previous and next document. |
| Contents button | Shows or hides **On this page** on the right. `Ctrl/⌘ + I` |
| Search | Searches every document. `Ctrl/⌘ + K` |
| `Aa` | Reading font and size. See [Fonts](#fonts). |
| Palette | Code color scheme. See [Themes](#themes). |
| Sun/moon | Light or dark mode. `Ctrl/⌘ + Shift + L` |

The bar shrinks after you scroll down, and expands again when you scroll up. Once condensed, it shows the title of the open document.

### Documents

The **Documents** tree on the left lists every document, grouped by folder. Folders start collapsed. The folder that contains the open document is expanded automatically. Click a name to open it.

### Search

Press `Ctrl/⌘ + K`, or `/` when you are not typing in a field, to open search.

- Type at least two characters. Matching is case-insensitive and literal: characters such as `.` and `*` match themselves.
- Results are paragraphs, list items, table cells, quotes, code blocks, and headings from every document. At most 100 results are listed.
- The preview on the right shows the match with its surrounding text.
- `↑` and `↓` move through the results, and `Enter` opens the highlighted one. You can also click a result.
- Opening a result switches to its document, scrolls to the match, and highlights it.

### Go to a tab

Press `g`, type a tab number, then press `Enter`. A small badge shows the number as you type. If you stop typing for about a second, the jump happens on its own. Any other key cancels. `gn` and `gp` move to the next and previous document.

### Back

The **←** button in the top bar, or `Alt + ←` (Option + ← on macOS), returns you to the position before your last jump, including the scroll position. Up to 200 steps are remembered. Following a link, opening a search result, using a bookmark, jumping by number, and the `‹` and `›` buttons are all recorded.

### On this page

The panel on the right lists the H1 to H4 headings of the open document, nested to match their structure. It highlights the section you are reading, and clicking an entry jumps to it. Toggle it with `Ctrl/⌘ + I`.

On screens 1024 px wide or narrower, both sidebars open over the content and start closed. On wider screens, each sidebar reopens in the state you left it. See [Saved state](#saved-state).

### Heading links and bookmarks

Hover a heading to show two icons:

- **#** copies a link to that section. Opening the link later brings you straight to it.
- The **bookmark** icon saves the section. Bookmarks are listed under **On this page**. Click one to jump to it, or click its **×** to remove it.

### Copy and raw view

Each document has two buttons in its meta line:

- **Copy as Markdown** copies the document's source Markdown.
- The **code** button switches the page to a raw Markdown view of the document. Click it again to return to the rendered page.

### Reading time

The meta line also shows the reading time, at 200 words per minute, and the word count.

### Progress, back to top, and the condensed bar

A thin progress bar across the top shows how far through the document you are. A **Back to top** button appears when you scroll down and hides when you scroll up.

### Deep links

Each document has its own address ending in `#tab-N`, and the address updates as you move between documents. Share or bookmark that address to open the same document. A heading ID also works as an address fragment: `combine_docs.html#setup` opens the document that contains the `setup` heading and scrolls to it.

### Floating controls

The top-bar buttons, the document menu, dropdown menus, the Back to top button, and the copy and raw buttons use a frosted-glass style. In Chromium-based browsers such as Chrome, Edge, and Brave, the glass also bends the content behind it slightly at its edges. In Safari and Firefox the glass is a plain frosted blur.

## Keyboard shortcuts

On macOS, `⌘` and `⌥` (Option) replace `Ctrl` and `Alt`.

| Shortcut | Action |
|----------|--------|
| `Ctrl/⌘ + K` | Open or close search |
| `/` | Open search (when you are not typing in a field) |
| `↑` / `↓` | Move through search results |
| `Enter` | Open the highlighted search result |
| `Esc` | Close search, or an open font or color menu |
| `Ctrl/⌘ + B` | Show or hide the Documents sidebar |
| `Ctrl/⌘ + I` | Show or hide the On this page panel |
| `Ctrl/⌘ + Shift + L` | Switch between light and dark mode |
| `g`, digits, `Enter` | Go to tab number (the jump also happens after about a second) |
| `gn` | Next document |
| `gp` | Previous document |
| `Alt + ←` | Go back |

## Themes

### Light and dark

Click the sun/moon button or press `Ctrl/⌘ + Shift + L` to switch. Until you choose, the page follows your system appearance and changes live when the system changes. After you choose, your choice is remembered.

### Color schemes

The palette button lists the color schemes with a swatch for each. The current one is checked. Every scheme has a light and a dark variant, and it colors code blocks. Every scheme except Classic also sets the page's surfaces and accent color. Diagrams follow whichever scheme and mode are active.

| Scheme | Look |
|--------|------|
| VS Code (default) | Dark+ and Light+ palette |
| Monokai | Pink, green, and cyan on olive |
| One Dark Pro | Calm, muted palette |
| Tokyo Night | Deep indigo with blue and violet tokens |
| Ayu | Near-black with orange and blue tokens |
| Catppuccin | Mocha (dark) and Latte (light) pastels |
| Paper | Cream paper and ink, Palatino, and rust, navy, and olive marks |
| Sage | Sage paper and green-black, Space Grotesk headings, Inter body, flat cards |
| Classic | GitHub-style code colors on the base page |
| High Contrast | Black background, bold tokens, cyan rules |

**Paper** uses cream paper (`#f4f1ea`) and Palatino in light mode, with code on a cream card. In dark mode it uses ink (`#1c1915`), with code on a darker ink block.

**Sage** uses sage paper (`#f5f7f6`) with a green accent (`#0b7a60`) in light mode. In dark mode it uses a green-black page (`#0e1412`) with a mint accent (`#3fcfa5`). Headings are set in Space Grotesk, prose in Inter, and code in JetBrains Mono. Cards are flat, with no shadows.

<table>
  <tr>
    <td width="50%" valign="top">
      <b>VS Code</b> (default), dark<br>
      <img src="screenshots/theme-vscode-dark.png" alt="VS Code dark theme" width="100%">
    </td>
    <td width="50%" valign="top">
      <b>VS Code</b>, light<br>
      <img src="screenshots/theme-vscode-light.png" alt="VS Code light theme" width="100%">
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <b>Monokai</b><br>
      <img src="screenshots/theme-monokai.png" alt="Monokai theme" width="100%">
    </td>
    <td width="50%" valign="top">
      <b>One Dark Pro</b><br>
      <img src="screenshots/theme-one-dark.png" alt="One Dark theme" width="100%">
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <b>High Contrast</b><br>
      <img src="screenshots/theme-high-contrast.png" alt="High Contrast theme" width="100%">
    </td>
    <td width="50%" valign="top">
      <b>Classic</b><br>
      <img src="screenshots/theme-default.png" alt="Classic theme" width="100%">
    </td>
  </tr>
</table>

Open the palette menu to switch schemes:

<img src="screenshots/theme-picker.png" alt="Theme picker menu" width="520">

## Fonts

The **Aa** button in the top bar opens the reading menu.

- **Size.** The **−** and **+** buttons change the text size from 80% to 160% in steps of 10%. Click the percentage between them to reset it to 100%.
- **Face.** Pick a typeface from the list. **Theme default** leaves the face to the color scheme. Paper keeps its Palatino, Sage keeps its Space Grotesk headings over Inter, and the other schemes use Inter, with JetBrains Mono for code.

| | Faces |
|---|---|
| Sans | Inter, Google Sans, IBM Plex Sans, System |
| Serif | Iowan Old Style, Palatino, Source Serif, Georgia |
| Mono | JetBrains Mono, Fira Code, IBM Plex Mono, Source Code Pro |

A mono choice is used for prose and for code. A sans or serif choice keeps a matching monospace face on code blocks. The face and the size are both remembered.

## Saved state

htmler stores these settings in your browser's local storage. Nothing is sent anywhere.

| Setting | Remembered |
|---------|------------|
| Light or dark mode | Once you choose one |
| Color scheme | Yes |
| Reading font and size | Yes |
| Documents and On this page panels | On wide screens, the state you left them in |
| Bookmarks | Yes |
| Last document and scroll position | Yes |

Settings are kept per generated file. The key includes the page title and the list of documents, so rebuilding the same set of documents keeps your settings. Rebuilding with a different set starts fresh.

Reloading the page, or using the browser's Back and Forward buttons, returns you to the last document at the same scroll position. Opening the file afresh, from a double-click, a typed address, or a clicked link, starts at the first document. An address ending in `#tab-N` always opens that document.

## Printing and PDF

Print with `Ctrl/⌘ + P` and choose **Save as PDF**. The page prints every document in order, each starting on a new page. The navigation, buttons, line numbers, and collapsing controls are removed, and every section is printed open.

## Footer and repository badge

Each page ends with the line *Stitched with ❤ using nageshnnazare/htmler.sh*.

If the folder is a git repository with an `origin` remote, a badge also links to that repository. SSH remotes are converted to HTTPS links. The same remote sets the page title, as described in [Title](#title).

## Requirements

| Requirement | Notes |
|-------------|-------|
| Bash        | Ships with macOS and Linux. |
| Python ≥ 3.6 | Auto-detected; override with `PYTHON_BIN=/path/to/python3`. htmler tries 3.13 down to 3.6, then `python3` and `python`. |
| `markdown`  | Installed automatically (`pip install --user`) if absent. |
| `Pygments`  | Powers build-time syntax highlighting; installed automatically if absent. |

An internet connection is only needed to fetch web fonts and MathJax from a CDN when a page is opened, and to install `markdown` and `Pygments` if they are missing. Syntax highlighting is baked into the page at build time, so the code colors work offline.

## Limitations

- **Math delimiters.** Only `$…$` and `$$…$$` are recognised. The `\(…\)` and `\[…\]` forms lose their backslashes and do not render.
- **Adjacent callouts.** Two callouts separated only by a blank line merge into one, and the second marker shows as plain text. Put a paragraph between them.
- **Math and web fonts need the internet.** MathJax and the web fonts load from a CDN when a page opens, so math and those fonts need a connection. Code highlighting and the rest of the page work offline.

## License

[MIT](LICENSE) © Nagesh Nazare
