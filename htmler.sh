#!/bin/bash
# htmler.sh -- Convert .md and code files to a single tabbed HTML
#
# Uses Python markdown library for proper semantic HTML conversion,
# styled to match the nvim vscode dark theme + markview.nvim rendering.
# Features: syntax-highlighted code blocks, light/dark mode toggle,
#           color themes, reader font and size, custom output name.
# Supports: Markdown (.md), C/C++/CUDA (.c, .cc, .cxx, .cpp, .cu, .h, .hpp),
#           Python (.py), Jupyter (.ipynb),
#           Verilog / SystemVerilog (.v, .vh, .sv, .svh), LLVM IR (.ll).
# Code files are automatically wrapped in markdown code blocks with syntax highlighting.
# v6: Added support for C/C++/CUDA code files.
# v7: Verilog, SystemVerilog, LLVM IR, a reader font picker
#     (Inter, Palatino, JetBrains Mono, Fira Code, and others),
#     and a font-size stepper.
# v8: "Sage" color scheme: Space Grotesk headings, Inter body, JetBrains Mono
#     code, flat cards.
#     Inline SVG diagrams: <figure class="fig"> with theme-aware s-*/t-* classes.
#
# Usage: ./htmler.sh [-o output.html] [-x dir ...] [-f file ...] [file ...]
#   -o output.html   Name of the generated HTML (default: combine_docs.html)
#   -f file          Include a specific file (.md, .c, .cpp, .py, .v, .sv, .ll, …).
#                    Repeatable. May also be given as positional arguments.
#                    When any files are specified, ONLY those files are included,
#                    in the order given.
#   -x dir           Exclude a directory from recursive discovery. Repeatable.
#                    Matches a directory name (e.g. figures) or a path relative
#                    to the current directory (e.g. docs/figures). Ignored when
#                    explicit files are given.
#   (no files)       Default: recursively discover every supported file under cwd.
# Output: combine_docs.html (default) or specified file in the current directory
# Author: Nagesh N Nazare

set -euo pipefail

OUTPUT_NAME="combine_docs.html"
MD_FILES=()
EXCLUDE_DIRS=()

usage() {
    echo "Usage: $0 [-o output.html] [-x dir ...] [-f file.md|file.c|file.v|file.ll ...] [file ...]" >&2
}

while getopts "o:f:x:h" opt; do
    case "$opt" in
        o) OUTPUT_NAME="$OPTARG" ;;
        f) MD_FILES+=("$OPTARG") ;;
        x) EXCLUDE_DIRS+=("$OPTARG") ;;
        h) usage; exit 0 ;;
        *) usage; exit 1 ;;
    esac
done
shift $((OPTIND - 1))

# Any remaining positional arguments are also treated as explicit .md files.
if [ "$#" -gt 0 ]; then
    MD_FILES+=("$@")
fi

SCRIPT_DIR="$(pwd)"
FINAL="$SCRIPT_DIR/$OUTPUT_NAME"

# Try to get repo name and author from git remote
if git_url=$(git config --get remote.origin.url 2>/dev/null); then
    # Extract repo name and author from git URL (handles both SSH and HTTPS)
    # SSH: git@github.com:user/repo.git -> user/repo
    # HTTPS: https://github.com/user/repo.git -> user/repo
    REPO_NAME=$(echo ${git_url} | sed 's|https://github.com/||' | sed 's|.git||')
else
    # Fall back to output filename
    REPO_NAME="$(basename "$OUTPUT_NAME" .html | sed 's/[_-]/ /g')"
fi

# Construct title as "Author/RepoName"
TITLE="$REPO_NAME"

# Locate a usable Python 3 interpreter. Honor an explicit $PYTHON_BIN override,
# otherwise probe common names/locations on PATH. This keeps the script portable
# across machines instead of hard-coding /usr/bin/python3.6.
_py_is_ok() {
    # Accept only a real Python >= 3.6 (older 3.x lacks pip/FileNotFoundError/etc.).
    "$1" -c 'import sys; sys.exit(0 if sys.version_info[:2] >= (3, 6) else 1)' >/dev/null 2>&1
}
find_python() {
    local cand p
    if [ -n "${PYTHON_BIN:-}" ]; then
        if ! p="$(command -v "$PYTHON_BIN" 2>/dev/null)"; then
            echo "ERROR: PYTHON_BIN='$PYTHON_BIN' is not executable." >&2
            return 1
        fi
        if _py_is_ok "$p"; then
            echo "$p"
            return 0
        fi
        echo "ERROR: PYTHON_BIN='$PYTHON_BIN' is older than Python 3.6." >&2
        return 1
    fi
    # Probe specific modern versions BEFORE the bare 'python3' name, because on
    # some systems 'python3' points at an ancient build (e.g. 3.1). Verify each
    # candidate's version and pick the first one that is >= 3.6.
    for cand in python3.13 python3.12 python3.11 python3.10 python3.9 python3.8 python3.7 python3.6 python3 python; do
        if p="$(command -v "$cand" 2>/dev/null)" && _py_is_ok "$p"; then
            echo "$p"
            return 0
        fi
    done
    # Fall back to common absolute locations that may not be on PATH.
    for p in /usr/bin/python3.* /usr/local/bin/python3.* /opt/*/bin/python3.*; do
        if [ -x "$p" ] && _py_is_ok "$p"; then
            echo "$p"
            return 0
        fi
    done
    return 1
}

PYTHON_BIN="$(find_python)" || {
    echo "ERROR: No Python >= 3.6 interpreter found. Install Python 3.6+ or set PYTHON_BIN=/path/to/python3.6." >&2
    exit 1
}

# Pass excluded directories via env var (newline-separated) so they don't collide
# with the positional file arguments consumed by the Python script.
HTMLER_EXCLUDE_DIRS=""
if [ "${#EXCLUDE_DIRS[@]}" -gt 0 ]; then
    HTMLER_EXCLUDE_DIRS="$(printf '%s\n' "${EXCLUDE_DIRS[@]}")"
fi

REPO_URL=""
if git_url=$(git config --get remote.origin.url 2>/dev/null); then
    # Normalize SSH URLs to browser-friendly HTTPS URLs so the footer badge can
    # link directly to the current repo when the project is a git checkout.
    REPO_URL="$git_url"
    if [[ "$REPO_URL" =~ ^git@github\.com: ]]; then
        REPO_URL="https://github.com/${REPO_URL#git@github.com:}"
    elif [[ "$REPO_URL" =~ ^git@ ]]; then
        REPO_URL="https://${REPO_URL#git@}"
    elif [[ "$REPO_URL" =~ ^ssh://git@ ]]; then
        REPO_URL="https://${REPO_URL#ssh://git@}"
    fi
    REPO_URL="${REPO_URL%.git}"
fi
export HTMLER_EXCLUDE_DIRS
export HTMLER_REPO_URL="$REPO_URL"

"$PYTHON_BIN" - "$SCRIPT_DIR" "$FINAL" "$TITLE" ${MD_FILES[@]+"${MD_FILES[@]}"} << 'PYTHON_SCRIPT'
import sys, os, glob, re, html, json, base64, mimetypes, urllib.parse

src_dir = sys.argv[1]
out_file = sys.argv[2]
doc_title = sys.argv[3]
explicit_files = sys.argv[4:]  # optional, user-specified files (-f / positional)
repo_url = os.environ.get('HTMLER_REPO_URL', '').strip()

# Flat source files are wrapped in one fenced block. The value is the
# Pygments / Markdown language name. Longer suffixes are matched first so
# ".svh" is SystemVerilog and not a ".v" or ".h" file.
CODE_LANG_BY_EXT = {
    '.c': 'c',
    '.cc': 'cpp',
    '.cxx': 'cpp',
    '.cpp': 'cpp',
    '.c++': 'cpp',
    '.h': 'c',
    '.hpp': 'cpp',
    '.cu': 'cuda',
    '.py': 'python',
    '.v': 'verilog',
    '.vh': 'verilog',
    '.sv': 'systemverilog',
    '.svh': 'systemverilog',
    '.ll': 'llvm',
}
_CODE_EXTS_BY_LEN = sorted(CODE_LANG_BY_EXT, key=len, reverse=True)


def code_lang_for(path):
    """Pygments language for a source file, or None if it is not one."""
    name = path.lower()
    for ext in _CODE_EXTS_BY_LEN:
        if name.endswith(ext):
            return CODE_LANG_BY_EXT[ext]
    return None


def is_supported_file(path):
    """Markdown, notebooks, and the source types listed in CODE_LANG_BY_EXT."""
    name = path.lower()
    return name.endswith('.md') or name.endswith('.ipynb') or code_lang_for(path) is not None

def _load_user_excludes():
    """Read user-specified directory excludes from the environment.

    Each entry may be a bare directory name (matched anywhere in the tree) or a
    path relative to the root (matched against the directory's relative path).
    """
    raw = os.environ.get('HTMLER_EXCLUDE_DIRS', '')
    names, rel_paths = set(), set()
    for line in raw.splitlines():
        entry = line.strip().rstrip('/')
        if not entry:
            continue
        norm = os.path.normpath(entry).replace(os.sep, '/')
        if '/' in norm:
            rel_paths.add(os.path.normcase(norm))
        else:
            names.add(norm)
    return names, rel_paths


def collect_md_files(root):
    """Find every .md file under root (recursively), skipping noise dirs."""
    skip = {'.git', 'node_modules', '.venv', 'venv', '__pycache__', '.idea', '.vscode'}
    user_names, user_rel_paths = _load_user_excludes()
    found = []
    for dirpath, dirnames, filenames in os.walk(root):
        kept = []
        for d in dirnames:
            if d in skip or d.startswith('.'):
                continue
            if d in user_names:
                continue
            rel = os.path.relpath(os.path.join(dirpath, d), root).replace(os.sep, '/')
            if os.path.normcase(rel) in user_rel_paths:
                continue
            kept.append(d)
        dirnames[:] = kept
        for fn in filenames:
            if is_supported_file(fn):
                found.append(os.path.join(dirpath, fn))
    return found


def order_key(abs_path):
    """Sort key: top-level README first, then by path depth then name."""
    rel = os.path.relpath(abs_path, src_dir).replace(os.sep, '/')
    name = os.path.basename(rel).lower()
    depth = rel.count('/')
    # 0 = root README (highest priority), 1 = everything else.
    is_root_readme = (depth == 0 and name == 'readme.md')
    return (0 if is_root_readme else 1, depth, rel.lower())


def resolve_explicit(paths):
    """Resolve user-specified files into an ordered list.

    Each argument may be a plain path or a glob pattern (e.g. dir1/*.md,
    docs/**/*.md). Patterns are matched relative to src_dir when not absolute.
    Order between arguments is preserved; matches within one glob are sorted.
    Supports Markdown, notebooks, C/C++/CUDA, Python, Verilog, and LLVM IR.
    """
    import glob as _glob
    resolved = []
    seen = set()
    for p in paths:
        base = p if os.path.isabs(p) else os.path.join(src_dir, p)
        if any(ch in p for ch in '*?['):
            matches = sorted(_glob.glob(base, recursive=True))
            if not matches:
                print("[!] No files match pattern:", p, file=sys.stderr)
                continue
        else:
            matches = [base]
        for cand in matches:
            cand = os.path.normpath(cand)
            if not is_supported_file(cand):
                print("[!] Skipping non-supported file:", cand, file=sys.stderr)
                continue
            if not os.path.isfile(cand):
                print("[!] Skipping missing file:", cand, file=sys.stderr)
                continue
            key = os.path.normcase(cand)
            if key in seen:
                continue
            seen.add(key)
            resolved.append(cand)
    return resolved


if explicit_files:
    # Only include the files the user asked for, in the given order.
    md_files = resolve_explicit(explicit_files)
    if not md_files:
        print("No valid files among the specified arguments.", file=sys.stderr)
        sys.exit(1)
else:
    # Default: recursively discover every supported file (README first).
    md_files = sorted(collect_md_files(src_dir), key=order_key)
    if not md_files:
        print("No supported files found under", src_dir, file=sys.stderr)
        sys.exit(1)

import subprocess, importlib


def _pip_install(pip_name):
    """Install a package into the user site, tolerating PEP-668 'externally
    managed' environments by retrying with --break-system-packages."""
    attempts = [
        [sys.executable, '-m', 'pip', 'install', '--user', pip_name],
        [sys.executable, '-m', 'pip', 'install', '--user', '--break-system-packages', pip_name],
    ]
    for cmd in attempts:
        try:
            subprocess.check_call(cmd)
            return True
        except (subprocess.CalledProcessError, FileNotFoundError):
            continue
    # pip may be absent entirely; try to bootstrap it once, then retry.
    try:
        subprocess.check_call([sys.executable, '-m', 'ensurepip', '--user'])
        subprocess.check_call(attempts[0])
        return True
    except (subprocess.CalledProcessError, FileNotFoundError):
        return False


def ensure_import(module_name, pip_name=None):
    pip_name = pip_name or module_name
    try:
        return importlib.import_module(module_name)
    except ImportError:
        pass
    print("[*] Python package '%s' not found -> installing '%s' (pip --user)..."
          % (module_name, pip_name), file=sys.stderr)
    if not _pip_install(pip_name):
        print("ERROR: failed to auto-install '%s'. Install it manually with: "
              "pip install --user %s" % (pip_name, pip_name), file=sys.stderr)
        sys.exit(1)
    # Make the freshly installed user-site visible to this running process.
    try:
        import site
        user_site = site.getusersitepackages()
        if user_site and user_site not in sys.path:
            sys.path.insert(0, user_site)
    except Exception:
        pass
    importlib.invalidate_caches()
    try:
        return importlib.import_module(module_name)
    except ImportError:
        print("ERROR: '%s' still not importable after installation." % module_name,
              file=sys.stderr)
        sys.exit(1)


markdown = ensure_import('markdown')

# Pygments powers build-time syntax highlighting so the generated page needs no
# runtime highlighter (no CDN script, no work on load). Highlighting happens
# once here; the browser just paints pre-colored spans.
pygments = ensure_import('pygments', 'Pygments')
from pygments import highlight as _pyg_highlight
from pygments.formatters import HtmlFormatter as _PygHtmlFormatter
from pygments.lexers import get_lexer_by_name as _pyg_get_lexer
from pygments.util import ClassNotFound as _PygClassNotFound

# nowrap=True emits only the token <span>s (no <div class="highlight"><pre>
# wrapper) so we can drop them straight into the existing <pre><code> markup.
_PYG_FORMATTER = _PygHtmlFormatter(nowrap=True)


def _protect_latex_snippet(text, replacements):
    """Replace LaTeX formulas with placeholders so markdown leaves them intact."""
    result = []
    i = 0
    in_code = False
    code_delim = None
    while i < len(text):
        if text[i] == '`':
            run = 1
            while i + run < len(text) and text[i + run] == '`':
                run += 1
            if not in_code:
                code_delim = run
                in_code = True
            elif run == code_delim:
                code_delim = None
                in_code = False
            result.append(text[i:i + run])
            i += run
            continue

        if not in_code and text[i] == '$' and (i == 0 or text[i - 1] != '\\'):
            if i + 1 < len(text) and text[i + 1] == '$':
                end = text.find('$$', i + 2)
                if end != -1:
                    token = '%%HTMLER_LATEX_BLOCK_%d%%' % len(replacements)
                    replacements.append((token, text[i:end + 2]))
                    result.append(token)
                    i = end + 2
                    continue
            end = text.find('$', i + 1)
            if end != -1:
                token = '%%HTMLER_LATEX_INLINE_%d%%' % len(replacements)
                replacements.append((token, text[i:end + 1]))
                result.append(token)
                i = end + 1
                continue

        result.append(text[i])
        i += 1

    return ''.join(result)


def protect_latex_delimiters(text):
    """Mask LaTeX formulas before markdown conversion and restore them after."""
    lines = text.splitlines(keepends=True)
    out = []
    replacements = []
    in_fence = False
    fence_marker = None
    buffer = []

    for line in lines:
        clean_line = re.sub(r'^(?:\s*>\s*)+', '', line.rstrip('\r\n')).strip()
        if clean_line.startswith('```') or clean_line.startswith('~~~'):
            marker = clean_line[:3]
            if not in_fence:
                if buffer:
                    out.append(_protect_latex_snippet(''.join(buffer), replacements))
                    buffer = []
                in_fence = True
                fence_marker = marker
            elif marker == fence_marker:
                in_fence = False
                fence_marker = None
            out.append(line)
            continue

        if in_fence:
            out.append(line)
        else:
            buffer.append(line)

    if buffer:
        out.append(_protect_latex_snippet(''.join(buffer), replacements))

    return ''.join(out), replacements


def restore_latex_delimiters(body_html, replacements):
    """Restore masked LaTeX formulas after markdown conversion."""
    for token, original in replacements:
        body_html = body_html.replace(token, original)
    return body_html


# Colored prose marks:
#   {gc}graph_cut{/gc}  {cc}cell_count{/cc}  {st}static{/st}  {dy}dynamic{/dy}
#   {fail}failed{/fail}  {pass}passed{/pass}
# Friendly aliases (rust, blue, green, purple, bad, ok, …) map to those classes.
# Applied to Markdown source, outside fenced and inline code, before conversion.
_INK_ALIASES = {
    'gc': 'gc', 'rust': 'gc', 'orange': 'gc',
    'cc': 'cc', 'blue': 'cc', 'navy': 'cc',
    'st': 'st', 'green': 'st', 'olive': 'st',
    'dy': 'dy', 'purple': 'dy', 'violet': 'dy',
    'fail': 'fail', 'bad': 'fail', 'red': 'fail',
    'pass': 'pass', 'ok': 'pass',
}
_INK_MARK_RE = re.compile(
    r'\{(' + '|'.join(sorted(_INK_ALIASES, key=len, reverse=True)) + r')\}'
    r'([^{}\n]*)'
    r'\{/\1\}',
    re.IGNORECASE)


def _colorize_ink_snippet(text):
    """Turn {gc}…{/gc} marks into spans, leaving inline `code` untouched."""
    def repl(m):
        cls = _INK_ALIASES.get(m.group(1).lower())
        inner = m.group(2)
        if not cls or inner == '':
            return m.group(0)
        return '<span class="%s">%s</span>' % (cls, html.escape(inner, quote=False))

    parts = re.split(r'(`+[^`]*`+)', text)
    out = []
    for i, part in enumerate(parts):
        if i % 2 == 1 and part.startswith('`'):
            out.append(part)
        else:
            out.append(_INK_MARK_RE.sub(repl, part))
    return ''.join(out)


def colorize_ink(text):
    """Paint colored prose marks. Fenced code blocks are copied through as-is."""
    lines = text.splitlines(keepends=True)
    out = []
    in_fence = False
    fence_marker = None
    buffer = []

    def flush():
        if buffer:
            out.append(_colorize_ink_snippet(''.join(buffer)))
            del buffer[:]

    for line in lines:
        clean_line = re.sub(r'^(?:\s*>\s*)+', '', line.rstrip('\r\n')).strip()
        if clean_line.startswith('```') or clean_line.startswith('~~~'):
            marker = clean_line[:3]
            if not in_fence:
                flush()
                in_fence = True
                fence_marker = marker
            elif marker == fence_marker:
                in_fence = False
                fence_marker = None
            out.append(line)
            continue
        if in_fence:
            out.append(line)
        else:
            buffer.append(line)
    flush()
    return ''.join(out)


def github_slugify(value, separator):
    """Mimic GitHub's heading-anchor slugify so hand-written in-doc anchor
    links like (#52-object-layout--this) line up with generated heading ids."""
    value = value.strip().lower()
    # drop everything that is not a word char, whitespace or hyphen
    value = re.sub(r'[^\w\s-]', '', value, flags=re.UNICODE)
    # GitHub turns each space into a hyphen WITHOUT collapsing runs,
    # which is how "a & b" -> "a--b"
    value = value.replace(' ', separator)
    return value

md_converter = markdown.Markdown(extensions=[
    'fenced_code',
    'tables',
    'sane_lists',
    'smarty',
    'attr_list',
    'md_in_html',
    'toc',
], extension_configs={
    'toc': {'slugify': github_slugify, 'separator': '-'},
})

TASK_UNCHECKED_RE = re.compile(r'<li>\s*\[ \]\s*')
TASK_CHECKED_RE = re.compile(r'<li>\s*\[[xX]\]\s*')


def render_task_lists(body):
    """Turn `- [ ]` / `- [x]` list items into real (read-only) checkboxes."""
    body = TASK_UNCHECKED_RE.sub(
        '<li class="task-list-item"><input type="checkbox" disabled> ', body)
    body = TASK_CHECKED_RE.sub(
        '<li class="task-list-item"><input type="checkbox" checked disabled> ', body)
    return body


# GitHub-style admonitions: "> [!NOTE]" blockquotes -> styled callout boxes.
# Done entirely at build time so there is zero runtime/JS cost.
CALLOUT_RE = re.compile(
    r'<blockquote>\s*<p>\s*\[!(NOTE|TIP|WARNING|IMPORTANT|CAUTION)\]\s*(?:</p>|<br\s*/?>)?\s*(.*?)</blockquote>',
    re.DOTALL | re.IGNORECASE)

CALLOUT_TITLES = {
    'note': 'Note', 'tip': 'Tip', 'warning': 'Warning',
    'important': 'Important', 'caution': 'Caution',
}


def render_callouts(body):
    """Convert `> [!NOTE]`-style blockquotes into semantic callout panels."""
    def repl(m):
        kind = m.group(1).lower()
        rest = m.group(2).strip()
        title = CALLOUT_TITLES.get(kind, kind.title())
        if rest and not re.match(r'^<(p|ul|ol|div|h[1-6]|pre|table|blockquote)\b', rest, re.I):
            rest = '<p>' + rest
        return ('<div class="callout callout-{k}">'
                '<div class="callout-title">{t}</div>'
                '<div class="callout-body">{b}</div></div>').format(
                    k=kind, t=title, b=rest)
    return CALLOUT_RE.sub(repl, body)


_TAG_RE = re.compile(r'<[^>]+>')


def estimate_reading(body_html):
    """Rough word count + reading-time (minutes) for the doc meta line."""
    text = html.unescape(_TAG_RE.sub(' ', body_html))
    words = len(text.split())
    minutes = max(1, int(round(words / 200.0)))
    return words, minutes


# ── Build-time syntax highlighting ──────────────────────────────────────────
# Fenced code blocks come out of Markdown as <pre><code class="language-xxx">
# with HTML-escaped text. We colorize them once, here, with Pygments so there
# is zero runtime cost and the page works offline (no highlight.js CDN).
_CODE_BLOCK_RE = re.compile(r'<pre><code([^>]*)>(.*?)</code></pre>', re.DOTALL)
_LANG_CLASS_RE = re.compile(r'language-([\w+.#-]+)')
_PLAIN_LANGS = {'text', 'plain', 'plaintext', 'none', 'output'}

# Monotonic counter giving every highlighted, multi-line code block a unique id
# so its per-line anchors (#Lb-n) never clash across the whole page.
_pyg_block_counter = [0]


def _highlight_code(code, lang):
    """Return Pygments-highlighted inner HTML (spans only), or None to skip."""
    try:
        lexer = _pyg_get_lexer(lang, stripnl=False)
    except _PygClassNotFound:
        return None
    out = _pyg_highlight(code, lexer, _PYG_FORMATTER)
    # highlight() appends a trailing newline; drop it so the block keeps the
    # same visible height it had before colorizing.
    if out.endswith('\n'):
        out = out[:-1]
    return out


def _wrap_code_lines(highlighted, block_id):
    """Wrap each code line so the CSS gutter can number it and each line can be
    linked to / :target-highlighted. The line break comes from the block-level
    .cl (no literal '\\n'), which keeps copy-to-clipboard output clean while the
    gutter numbers (CSS ::before counters) stay out of the copied text."""
    lines = highlighted.split('\n')
    out = []
    for n, line in enumerate(lines, start=1):
        lid = 'L%d-%d' % (block_id, n)
        out.append(
            '<span class="cl" id="{lid}">'
            '<a class="lnr" href="#{lid}" tabindex="-1" aria-hidden="true"></a>'
            '{code}</span>'.format(lid=lid, code=line))
    return ''.join(out)


def apply_syntax_highlighting(body_html):
    """Colorize fenced code blocks at build time (keeps the <pre><code> shape
    the copy button + language label logic already depend on) and add anchored
    line numbers for multi-line blocks."""
    def repl(m):
        attrs, inner = m.group(1), m.group(2)
        lm = _LANG_CLASS_RE.search(attrs)
        lang = lm.group(1) if lm else None
        classes = 'pygcode'
        data_lang = ''
        new_inner = inner
        numbered = False
        if lang:
            classes += ' language-' + lang
            data_lang = ' data-lang="%s"' % html.escape(lang, quote=True)
            if lang.lower() not in _PLAIN_LANGS:
                highlighted = _highlight_code(html.unescape(inner), lang)
                if highlighted is not None:
                    if '\n' in highlighted:
                        _pyg_block_counter[0] += 1
                        new_inner = _wrap_code_lines(highlighted, _pyg_block_counter[0])
                        numbered = True
                    else:
                        new_inner = highlighted
        if numbered:
            classes += ' has-linenos'
        return '<pre><code class="%s"%s>%s</code></pre>' % (classes, data_lang, new_inner)
    return _CODE_BLOCK_RE.sub(repl, body_html)


# ── Collapsible sections (build-time <details>, zero runtime JS) ─────────────
# Each <h2> and the body that follows it (up to the next <h2>) is wrapped in a
# native <details> so long sections can be folded away. Sections stay open by
# default so nothing is hidden on load and in-page navigation keeps working;
# only sections with a substantial body are wrapped (short ones are left plain
# to avoid a fold control on a one-line section).
_H2_SPLIT_RE = re.compile(r'(<h2\b[^>]*>.*?</h2>)', re.DOTALL)
_FOLD_MIN_CHARS = 480


def add_collapsible_sections(body_html):
    parts = _H2_SPLIT_RE.split(body_html)
    if len(parts) < 3:
        return body_html
    out = [parts[0]]
    i = 1
    while i < len(parts):
        heading = parts[i]
        content = parts[i + 1] if i + 1 < len(parts) else ''
        visible = re.sub(r'<[^>]+>', '', content).strip()
        if len(visible) >= _FOLD_MIN_CHARS:
            out.append(
                '<details class="sec-fold" open>'
                '<summary class="sec-summary">%s</summary>'
                '<div class="sec-body">%s</div>'
                '</details>' % (heading, content))
        else:
            out.append(heading + content)
        i += 2
    return ''.join(out)


# ── Syntax color schemes ────────────────────────────────────────────────────
# Pygments tokenizes each code block into <span class="k">, <span class="nf">…
# using short token classes. Rather than ship one hard-coded palette, we emit
# CSS for a family of named schemes (VS Code, Monokai, One Dark Pro, Tokyo
# Night, Ayu, Catppuccin, Paper, Sage, Classic, High Contrast) — each
# with a dark and a light variant. Paper is the warm editorial palette (cream
# paper / ink, Palatino, rust · navy · olive · purple prose). Sage is the
# sage-and-ink palette (Space Grotesk, Inter).
# Every rule is scoped by BOTH
# the active scheme and the light/dark mode, e.g.
#   body[data-scheme="vscode"][data-theme="dark"] .tab-content pre code.pygcode .k
# so the reader can switch either axis at runtime and the code re-colors with no
# rebuild. Palettes are hand-tuned to mirror the editors they are named after.
#
# Each role maps to the Pygments token classes it should paint.
_TOKEN_ROLES = [
    ('comment',   ['c', 'ch', 'cm', 'cp', 'cpf', 'c1', 'cs', 'cd']),
    ('keyword',   ['k', 'kc', 'kd', 'kn', 'kp', 'kr']),
    ('type',      ['kt']),
    ('operator',  ['o', 'ow']),
    ('string',    ['s', 'sa', 'sb', 'sc', 'dl', 'sd', 's2', 'se', 'sh',
                   'si', 'sx', 'sr', 's1', 'ss']),
    ('number',    ['m', 'mb', 'mf', 'mh', 'mi', 'mo', 'il']),
    ('function',  ['nf', 'fm']),
    ('decorator', ['nd']),
    ('klass',     ['nc', 'ne']),
    ('namespace', ['nn']),
    ('builtin',   ['nb', 'bp']),
    ('constant',  ['no']),
    ('variable',  ['nv', 'vc', 'vg', 'vi', 'nl']),
    ('attribute', ['na']),
    ('tag',       ['nt']),
    ('error',     ['err']),
]

# Ordered so the picker lists them predictably. 'label' is shown in the menu.
SYNTAX_SCHEMES = [
    ('vscode', 'VS Code', {
        'dark': {
            'bg': '#1e1e1e', 'border': '#333333', 'base': '#d4d4d4',
            'comment': '#6a9955', 'keyword': '#569cd6', 'type': '#4ec9b0',
            'operator': '#d4d4d4', 'string': '#ce9178', 'number': '#b5cea8',
            'function': '#dcdcaa', 'decorator': '#dcdcaa', 'klass': '#4ec9b0',
            'namespace': '#4ec9b0', 'builtin': '#569cd6', 'constant': '#4fc1ff',
            'variable': '#9cdcfe', 'attribute': '#9cdcfe', 'tag': '#569cd6',
            'error': '#f44747',
        },
        'light': {
            'bg': '#ffffff', 'border': '#e0e0e0', 'base': '#1f1f1f',
            'comment': '#008000', 'keyword': '#0000ff', 'type': '#267f99',
            'operator': '#1f1f1f', 'string': '#a31515', 'number': '#098658',
            'function': '#795e26', 'decorator': '#795e26', 'klass': '#267f99',
            'namespace': '#267f99', 'builtin': '#0000ff', 'constant': '#0070c1',
            'variable': '#001080', 'attribute': '#001080', 'tag': '#800000',
            'error': '#cd3131',
        },
    }),
    ('monokai', 'Monokai', {
        'dark': {
            'bg': '#272822', 'border': '#3e3d32', 'base': '#f8f8f2',
            'italic_types': True,
            'comment': '#75715e', 'keyword': '#f92672', 'type': '#66d9ef',
            'operator': '#f92672', 'string': '#e6db74', 'number': '#ae81ff',
            'function': '#a6e22e', 'decorator': '#a6e22e', 'klass': '#a6e22e',
            'namespace': '#f8f8f2', 'builtin': '#66d9ef', 'constant': '#ae81ff',
            'variable': '#f8f8f2', 'attribute': '#a6e22e', 'tag': '#f92672',
            'error': '#f92672',
        },
        'light': {
            'bg': '#fafafa', 'border': '#e4e4da', 'base': '#2a2a2a',
            'italic_types': True,
            'comment': '#9a9488', 'keyword': '#ce2969', 'type': '#1a9eb5',
            'operator': '#ce2969', 'string': '#8a6d0a', 'number': '#8a54d6',
            'function': '#529b00', 'decorator': '#529b00', 'klass': '#529b00',
            'namespace': '#2a2a2a', 'builtin': '#1a9eb5', 'constant': '#8a54d6',
            'variable': '#2a2a2a', 'attribute': '#529b00', 'tag': '#ce2969',
            'error': '#ce2969',
        },
    }),
    ('onedark', 'One Dark Pro', {
        'dark': {
            'bg': '#282c34', 'border': '#3b4048', 'base': '#abb2bf',
            'comment': '#7f848e', 'keyword': '#c678dd', 'type': '#e5c07b',
            'operator': '#56b6c2', 'string': '#98c379', 'number': '#d19a66',
            'function': '#61afef', 'decorator': '#61afef', 'klass': '#e5c07b',
            'namespace': '#e5c07b', 'builtin': '#56b6c2', 'constant': '#d19a66',
            'variable': '#e06c75', 'attribute': '#d19a66', 'tag': '#e06c75',
            'error': '#e06c75',
        },
        'light': {
            'bg': '#fafafa', 'border': '#e5e5e6', 'base': '#383a42',
            'comment': '#a0a1a7', 'keyword': '#a626a4', 'type': '#c18401',
            'operator': '#0184bc', 'string': '#50a14f', 'number': '#986801',
            'function': '#4078f2', 'decorator': '#4078f2', 'klass': '#c18401',
            'namespace': '#c18401', 'builtin': '#0184bc', 'constant': '#986801',
            'variable': '#e45649', 'attribute': '#986801', 'tag': '#e45649',
            'error': '#e45649',
        },
    }),
    ('tokyonight', 'Tokyo Night', {
        'dark': {
            'bg': '#1a1b26', 'border': '#292e42', 'base': '#c0caf5',
            'comment': '#565f89', 'keyword': '#bb9af7', 'type': '#2ac3de',
            'operator': '#89ddff', 'string': '#9ece6a', 'number': '#ff9e64',
            'function': '#7aa2f7', 'decorator': '#7aa2f7', 'klass': '#2ac3de',
            'namespace': '#2ac3de', 'builtin': '#2ac3de', 'constant': '#ff9e64',
            'variable': '#c0caf5', 'attribute': '#7aa2f7', 'tag': '#f7768e',
            'error': '#f7768e',
        },
        'light': {
            'bg': '#e1e2e7', 'border': '#c4c8da', 'base': '#3760bf',
            'comment': '#848cb5', 'keyword': '#9854f1', 'type': '#007197',
            'operator': '#006a83', 'string': '#587539', 'number': '#b15c00',
            'function': '#2e7de9', 'decorator': '#2e7de9', 'klass': '#007197',
            'namespace': '#007197', 'builtin': '#007197', 'constant': '#b15c00',
            'variable': '#3760bf', 'attribute': '#2e7de9', 'tag': '#f52a65',
            'error': '#f52a65',
        },
    }),
    ('ayu', 'Ayu', {
        'dark': {
            'bg': '#0b0e14', 'border': '#1c2230', 'base': '#bfbdb6',
            'comment': '#5c6773', 'keyword': '#ff8f40', 'type': '#59c2ff',
            'operator': '#f29668', 'string': '#aad94c', 'number': '#d2a6ff',
            'function': '#ffb454', 'decorator': '#ffb454', 'klass': '#59c2ff',
            'namespace': '#59c2ff', 'builtin': '#59c2ff', 'constant': '#d2a6ff',
            'variable': '#bfbdb6', 'attribute': '#ffb454', 'tag': '#39bae6',
            'error': '#f07178',
        },
        'light': {
            'bg': '#fcfcfc', 'border': '#e6e7e9', 'base': '#5c6166',
            'comment': '#787b80', 'keyword': '#fa8d3e', 'type': '#399ee6',
            'operator': '#ed9366', 'string': '#86b300', 'number': '#a37acc',
            'function': '#f2ae49', 'decorator': '#f2ae49', 'klass': '#399ee6',
            'namespace': '#399ee6', 'builtin': '#399ee6', 'constant': '#a37acc',
            'variable': '#5c6166', 'attribute': '#f2ae49', 'tag': '#55b4d4',
            'error': '#e65050',
        },
    }),
    ('catppuccin', 'Catppuccin', {
        'dark': {
            'bg': '#1e1e2e', 'border': '#313244', 'base': '#cdd6f4',
            'comment': '#6c7086', 'keyword': '#cba6f7', 'type': '#f9e2af',
            'operator': '#94e2d5', 'string': '#a6e3a1', 'number': '#fab387',
            'function': '#89b4fa', 'decorator': '#89b4fa', 'klass': '#f9e2af',
            'namespace': '#f9e2af', 'builtin': '#f38ba8', 'constant': '#fab387',
            'variable': '#cdd6f4', 'attribute': '#89b4fa', 'tag': '#89b4fa',
            'error': '#f38ba8',
        },
        'light': {
            'bg': '#eff1f5', 'border': '#ccd0da', 'base': '#4c4f69',
            'comment': '#8c8fa1', 'keyword': '#8839ef', 'type': '#df8e1d',
            'operator': '#179299', 'string': '#40a02b', 'number': '#fe640b',
            'function': '#1e66f5', 'decorator': '#1e66f5', 'klass': '#df8e1d',
            'namespace': '#df8e1d', 'builtin': '#d20f39', 'constant': '#fe640b',
            'variable': '#4c4f69', 'attribute': '#1e66f5', 'tag': '#1e66f5',
            'error': '#d20f39',
        },
    }),
    # Warm editorial palette: cream paper and
    # dark ink, with rust / navy / olive / purple as the prose colors. Light
    # mode code sits on the cream card with those dark hues; dark mode code
    # sits on ink with the lifted hues. Heading colors are set in SCHEME_UI.
    ('paper', 'Paper', {
        'dark': {
            'bg': '#12100d', 'border': '#3d362c', 'base': '#f4f1ea',
            'comment': '#a39888', 'keyword': '#e8926a', 'type': '#d2a4ef',
            'operator': '#e7d7c3', 'string': '#b5cf78', 'number': '#8eb4e3',
            'function': '#e8926a', 'decorator': '#d2a4ef', 'klass': '#d2a4ef',
            'namespace': '#8eb4e3', 'builtin': '#8eb4e3', 'constant': '#e8926a',
            'variable': '#f4f1ea', 'attribute': '#b5cf78', 'tag': '#e8926a',
            'error': '#f09aaf',
        },
        'light': {
            'bg': '#fffdf8', 'border': '#d9d2c5', 'base': '#1c1915',
            'comment': '#8a8175', 'keyword': '#9a3412', 'type': '#6b21a8',
            'operator': '#5c564c', 'string': '#3f6212', 'number': '#1d4e89',
            'function': '#9a3412', 'decorator': '#6b21a8', 'klass': '#6b21a8',
            'namespace': '#1d4e89', 'builtin': '#1d4e89', 'constant': '#9a3412',
            'variable': '#1c1915', 'attribute': '#3f6212', 'tag': '#9a3412',
            'error': '#9f1239',
        },
    }),
    # Sage: sage paper and ink, with a green accent as the keyword color. Code
    # sits on a tinted code-block fill (#edf2f0 / #111a17) with a muted border.
    ('sage', 'Sage', {
        'dark': {
            'bg': '#111a17', 'border': '#26332e', 'base': '#e2eae7',
            'comment': '#95a59f', 'keyword': '#3fcfa5', 'type': '#7cc4ec',
            'operator': '#c3d0cb', 'string': '#f2a654', 'number': '#c8a2f0',
            'function': '#8fd3f0', 'decorator': '#c8a2f0', 'klass': '#7cc4ec',
            'namespace': '#7cc4ec', 'builtin': '#3fcfa5', 'constant': '#c8a2f0',
            'variable': '#e2eae7', 'attribute': '#7cc4ec', 'tag': '#3fcfa5',
            'error': '#f97066',
        },
        'light': {
            'bg': '#edf2f0', 'border': '#d8e0dc', 'base': '#17211e',
            'comment': '#56645f', 'keyword': '#0b7a60', 'type': '#1f5f8b',
            'operator': '#3a4a45', 'string': '#a8550a', 'number': '#6b46a8',
            'function': '#0e6a85', 'decorator': '#6b46a8', 'klass': '#1f5f8b',
            'namespace': '#1f5f8b', 'builtin': '#0b7a60', 'constant': '#6b46a8',
            'variable': '#17211e', 'attribute': '#1f5f8b', 'tag': '#0b7a60',
            'error': '#b42318',
        },
    }),
    # Hacker: classic phosphor green-on-black terminal aesthetic with distinct
    # shades of green across headings, sidebar, prose, and code tokens.
    ('hacker', 'Hacker', {
        'dark': {
            'bg': '#030b03', 'border': '#145214', 'base': '#22e555',
            'comment': '#266b35', 'keyword': '#a6ff96', 'type': '#00bfa5',
            'operator': '#4ade80', 'string': '#76ff03', 'number': '#b2ff59',
            'function': '#00ff41', 'decorator': '#69f0ae', 'klass': '#00e676',
            'namespace': '#1de9b6', 'builtin': '#86efac', 'constant': '#ccff90',
            'variable': '#22e555', 'attribute': '#69f0ae', 'tag': '#39ff14',
            'error': '#a3e635',
        },
        'light': {
            'bg': '#edf9ef', 'border': '#a7d7b2', 'base': '#0a4718',
            'comment': '#3b7a4b', 'keyword': '#022c0c', 'type': '#047857',
            'operator': '#166534', 'string': '#3f6212', 'number': '#15803d',
            'function': '#006b1b', 'decorator': '#065f46', 'klass': '#047857',
            'namespace': '#0d9488', 'builtin': '#008a24', 'constant': '#4d7c0f',
            'variable': '#0a4718', 'attribute': '#059669', 'tag': '#006b1b',
            'error': '#14532d',
        },
    }),
    # Gruvbox: warm retro earthy brown/cream with amber, terracotta & aqua.
    ('gruvbox', 'Gruvbox', {
        'dark': {
            'bg': '#1d2021', 'border': '#504945', 'base': '#ebdbb2',
            'comment': '#928374', 'keyword': '#fb4934', 'type': '#fabd2f',
            'operator': '#fe8019', 'string': '#b8bb26', 'number': '#d3869b',
            'function': '#b8bb26', 'decorator': '#fe8019', 'klass': '#fabd2f',
            'namespace': '#8ec07c', 'builtin': '#83a598', 'constant': '#d3869b',
            'variable': '#ebdbb2', 'attribute': '#83a598', 'tag': '#fb4934',
            'error': '#fb4934',
        },
        'light': {
            'bg': '#f2e5bc', 'border': '#d5c4a1', 'base': '#3c3836',
            'comment': '#928374', 'keyword': '#9d0006', 'type': '#b57614',
            'operator': '#af3a03', 'string': '#79740e', 'number': '#8f3f71',
            'function': '#79740e', 'decorator': '#af3a03', 'klass': '#b57614',
            'namespace': '#427b58', 'builtin': '#076678', 'constant': '#8f3f71',
            'variable': '#3c3836', 'attribute': '#076678', 'tag': '#9d0006',
            'error': '#9d0006',
        },
    }),
    # Nord: arctic frost-blue & slate palette.
    ('nord', 'Nord', {
        'dark': {
            'bg': '#242933', 'border': '#434c5e', 'base': '#d8dee9',
            'comment': '#616e88', 'keyword': '#81a1c1', 'type': '#8fbcbb',
            'operator': '#81a1c1', 'string': '#a3be8c', 'number': '#b48ead',
            'function': '#88c0d0', 'decorator': '#d08770', 'klass': '#8fbcbb',
            'namespace': '#8fbcbb', 'builtin': '#88c0d0', 'constant': '#ebcb8b',
            'variable': '#d8dee9', 'attribute': '#8fbcbb', 'tag': '#81a1c1',
            'error': '#bf616a',
        },
        'light': {
            'bg': '#e5e9f0', 'border': '#cbd5e1', 'base': '#2e3440',
            'comment': '#64748b', 'keyword': '#3b5998', 'type': '#0f766e',
            'operator': '#475569', 'string': '#3f6212', 'number': '#7e22ce',
            'function': '#0369a1', 'decorator': '#c2410c', 'klass': '#0f766e',
            'namespace': '#0f766e', 'builtin': '#0369a1', 'constant': '#b45309',
            'variable': '#2e3440', 'attribute': '#0369a1', 'tag': '#3b5998',
            'error': '#be123c',
        },
    }),
    # Solarized: Ethan Schoonover's low-eye-strain teal-navy & warm parchment.
    ('solarized', 'Solarized', {
        'dark': {
            'bg': '#073642', 'border': '#134b57', 'base': '#93a1a1',
            'comment': '#586e75', 'keyword': '#859900', 'type': '#b58900',
            'operator': '#859900', 'string': '#2aa198', 'number': '#d33682',
            'function': '#268bd2', 'decorator': '#cb4b16', 'klass': '#b58900',
            'namespace': '#268bd2', 'builtin': '#268bd2', 'constant': '#cb4b16',
            'variable': '#839496', 'attribute': '#268bd2', 'tag': '#268bd2',
            'error': '#dc322f',
        },
        'light': {
            'bg': '#eee8d5', 'border': '#d8d0b8', 'base': '#586e75',
            'comment': '#93a1a1', 'keyword': '#859900', 'type': '#b58900',
            'operator': '#859900', 'string': '#2aa198', 'number': '#d33682',
            'function': '#268bd2', 'decorator': '#cb4b16', 'klass': '#b58900',
            'namespace': '#268bd2', 'builtin': '#268bd2', 'constant': '#cb4b16',
            'variable': '#657b83', 'attribute': '#268bd2', 'tag': '#268bd2',
            'error': '#dc322f',
        },
    }),
    # Dracula: charcoal-violet with vibrant pink, cyan, purple & green.
    ('dracula', 'Dracula', {
        'dark': {
            'bg': '#21222c', 'border': '#44475a', 'base': '#f8f8f2',
            'comment': '#6272a4', 'keyword': '#ff79c6', 'type': '#8be9fd',
            'operator': '#ff79c6', 'string': '#f1fa8c', 'number': '#bd93f9',
            'function': '#50fa7b', 'decorator': '#ffb86c', 'klass': '#8be9fd',
            'namespace': '#8be9fd', 'builtin': '#8be9fd', 'constant': '#bd93f9',
            'variable': '#f8f8f2', 'attribute': '#50fa7b', 'tag': '#ff79c6',
            'error': '#ff5555', 'italic_types': True,
        },
        'light': {
            'bg': '#f4f4f8', 'border': '#d6d6e2', 'base': '#282a36',
            'comment': '#6b7280', 'keyword': '#db2777', 'type': '#0891b2',
            'operator': '#db2777', 'string': '#b45309', 'number': '#7c3aed',
            'function': '#059669', 'decorator': '#ea580c', 'klass': '#0891b2',
            'namespace': '#0891b2', 'builtin': '#0891b2', 'constant': '#7c3aed',
            'variable': '#282a36', 'attribute': '#059669', 'tag': '#db2777',
            'error': '#dc2626', 'italic_types': True,
        },
    }),
    # Amber CRT: warm amber phosphor on pure black (retro terminal sister to Hacker).
    ('amber', 'Amber CRT', {
        'dark': {
            'bg': '#050300', 'border': '#4a2e00', 'base': '#ffb000',
            'comment': '#7a4b00', 'keyword': '#ffe082', 'type': '#ff8f00',
            'operator': '#ffa000', 'string': '#ffd54f', 'number': '#ffcc80',
            'function': '#ffb300', 'decorator': '#ffca28', 'klass': '#ff8f00',
            'namespace': '#ffa726', 'builtin': '#ffe082', 'constant': '#ffcc80',
            'variable': '#ffb000', 'attribute': '#ffd54f', 'tag': '#ffb300',
            'error': '#ff6f00',
        },
        'light': {
            'bg': '#fef6e4', 'border': '#e5c98b', 'base': '#5c3300',
            'comment': '#9c6b30', 'keyword': '#78350f', 'type': '#b45309',
            'operator': '#92400e', 'string': '#a16207', 'number': '#c2410c',
            'function': '#78350f', 'decorator': '#b45309', 'klass': '#b45309',
            'namespace': '#92400e', 'builtin': '#78350f', 'constant': '#c2410c',
            'variable': '#5c3300', 'attribute': '#a16207', 'tag': '#78350f',
            'error': '#9a3412',
        },
    }),
    # Monochrome: pure zero-hue grayscale for distraction-free e-ink reading.
    ('monochrome', 'Monochrome', {
        'dark': {
            'bg': '#141414', 'border': '#333333', 'base': '#e5e5e5',
            'comment': '#737373', 'keyword': '#ffffff', 'type': '#d4d4d4',
            'operator': '#a3a3a3', 'string': '#bfbfbf', 'number': '#d4d4d4',
            'function': '#f5f5f5', 'decorator': '#a3a3a3', 'klass': '#e5e5e5',
            'namespace': '#d4d4d4', 'builtin': '#f5f5f5', 'constant': '#d4d4d4',
            'variable': '#e5e5e5', 'attribute': '#bfbfbf', 'tag': '#ffffff',
            'error': '#ffffff', 'italic_types': True,
        },
        'light': {
            'bg': '#f5f5f5', 'border': '#d4d4d4', 'base': '#171717',
            'comment': '#737373', 'keyword': '#000000', 'type': '#262626',
            'operator': '#525252', 'string': '#404040', 'number': '#262626',
            'function': '#000000', 'decorator': '#525252', 'klass': '#171717',
            'namespace': '#262626', 'builtin': '#000000', 'constant': '#262626',
            'variable': '#171717', 'attribute': '#404040', 'tag': '#000000',
            'error': '#000000', 'italic_types': True,
        },
    }),
    # The original htmler palette (GitHub-flavored code tokens on htmler's own
    # blue chrome). Kept verbatim as 'Classic' — this is the pre-theme-overhaul
    # look, renamed from the former 'Default'. Handled specially in
    # build_pygments_css: it keeps the page's base chrome and only recolors code.
    ('classic', 'Classic', {
        'dark': {
            'bg': '#0d1117', 'border': '#21262d', 'base': '#e6edf3',
            'comment': '#8b949e', 'keyword': '#ff7b72', 'type': '#ff7b72',
            'operator': '#ff7b72', 'string': '#a5d6ff', 'number': '#a5d6ff',
            'function': '#d2a8ff', 'decorator': '#d2a8ff', 'klass': '#f0883e',
            'namespace': '#ff7b72', 'builtin': '#e6edf3', 'constant': '#79c0ff',
            'variable': '#79c0ff', 'attribute': '#e6edf3', 'tag': '#7ee787',
            'error': '#f85149',
        },
        'light': {
            'bg': '#f6f8fa', 'border': '#d0d7de', 'base': '#24292f',
            'comment': '#6e7781', 'keyword': '#cf222e', 'type': '#cf222e',
            'operator': '#0550ae', 'string': '#0a3069', 'number': '#0550ae',
            'function': '#8250df', 'decorator': '#8250df', 'klass': '#953800',
            'namespace': '#953800', 'builtin': '#0550ae', 'constant': '#953800',
            'variable': '#953800', 'attribute': '#0550ae', 'tag': '#116329',
            'error': '#cf222e',
        },
    }),
    ('highcontrast', 'High Contrast', {
        'dark': {
            'bg': '#000000', 'border': '#6fc3df', 'base': '#ffffff', 'bold': True,
            'comment': '#7ca668', 'keyword': '#4fc1ff', 'type': '#4effe3',
            'operator': '#ffffff', 'string': '#ffb86c', 'number': '#b5ff7a',
            'function': '#fff95e', 'decorator': '#fff95e', 'klass': '#4effe3',
            'namespace': '#4effe3', 'builtin': '#4fc1ff', 'constant': '#ff7edb',
            'variable': '#ffffff', 'attribute': '#7fe7ff', 'tag': '#4fc1ff',
            'error': '#ff5f5f',
        },
        'light': {
            'bg': '#ffffff', 'border': '#0f4a6e', 'base': '#000000', 'bold': True,
            'comment': '#3d7a2a', 'keyword': '#0000cc', 'type': '#007a6e',
            'operator': '#000000', 'string': '#a31515', 'number': '#0a6e00',
            'function': '#6a4e00', 'decorator': '#6a4e00', 'klass': '#007a6e',
            'namespace': '#007a6e', 'builtin': '#0000cc', 'constant': '#9a008a',
            'variable': '#000000', 'attribute': '#001a99', 'tag': '#7a0000',
            'error': '#b5000a',
        },
    }),
]

DEFAULT_SCHEME = 'vscode'

# id -> {'dark': {...}, 'light': {...}} for quick token-color lookups.
SYNTAX_SCHEMES_BY_ID = {s: palettes for s, _label, palettes in SYNTAX_SCHEMES}

# Serif stack used by the Paper scheme.
_PAPER_FONT = ('"Iowan Old Style", Palatino, "Palatino Linotype", '
               '"Book Antiqua", Georgia, serif')

# Sage: Inter for prose, Space Grotesk for headings and table heads.
# Code stays on the page-wide JetBrains Mono (--font-mono).
_SAGE_BODY_FONT = ('"Inter", -apple-system, "Segoe UI", Roboto, '
                   '"Helvetica Neue", Arial, sans-serif')
_SAGE_DISPLAY_FONT = ('"Space Grotesk", "Helvetica Neue", Arial, '
                      'sans-serif')
_HACKER_FONT = ('"JetBrains Mono", "Fira Code", "SF Mono", "Cascadia Code", '
                'Consolas, monospace')

# Whole-page UI palette per scheme+mode. These drive the CSS custom properties
# (page/sidebar/header backgrounds, borders, text, accent), so switching scheme
# re-skins the ENTIRE document — navbar, sidebar, tables, links — not just code.
# Heading/link/inline-code hues are derived from the matching syntax palette
# above so the chrome always feels like one product with its code.
SCHEME_UI = {
    'vscode': {
        'dark':  {'bg': '#1e1e1e', 'surface': '#252526', 'elev': '#2d2d30',
                  'border': '#3c3c3c', 'text': '#d4d4d4', 'text2': '#a6a6a6',
                  'text3': '#6e7681', 'accent': '#4fa6ff', 'toc': '#4ec9b0'},
        'light': {'bg': '#ffffff', 'surface': '#f8f8f8', 'elev': '#f0f0f0',
                  'border': '#e0e0e0', 'text': '#1f1f1f', 'text2': '#5a5a5a',
                  'text3': '#8a8a8a', 'accent': '#005fb8', 'toc': '#267f99'},
    },
    'monokai': {
        'dark':  {'bg': '#272822', 'surface': '#2e2f28', 'elev': '#383930',
                  'border': '#414339', 'text': '#f8f8f2', 'text2': '#c2c3b7',
                  'text3': '#75715e', 'accent': '#66d9ef', 'toc': '#a6e22e'},
        'light': {'bg': '#fafaf5', 'surface': '#f3f2ea', 'elev': '#eceadd',
                  'border': '#dedcce', 'text': '#2a2a2a', 'text2': '#63625a',
                  'text3': '#9a9488', 'accent': '#c6285a', 'toc': '#529b00'},
    },
    'onedark': {
        'dark':  {'bg': '#282c34', 'surface': '#21252b', 'elev': '#2c313a',
                  'border': '#3b4048', 'text': '#abb2bf', 'text2': '#868e9c',
                  'text3': '#5c6370', 'accent': '#61afef', 'toc': '#e5c07b'},
        'light': {'bg': '#fafafa', 'surface': '#f0f0f1', 'elev': '#eaeaeb',
                  'border': '#dcdcdd', 'text': '#383a42', 'text2': '#696c77',
                  'text3': '#a0a1a7', 'accent': '#4078f2', 'toc': '#c18401'},
    },
    'tokyonight': {
        'dark':  {'bg': '#1a1b26', 'surface': '#1f2335', 'elev': '#24283b',
                  'border': '#292e42', 'text': '#c0caf5', 'text2': '#a9b1d6',
                  'text3': '#565f89', 'accent': '#7aa2f7', 'toc': '#bb9af7'},
        'light': {'bg': '#e1e2e7', 'surface': '#e9e9ec', 'elev': '#dcdee3',
                  'border': '#c4c8da', 'text': '#3760bf', 'text2': '#6172b0',
                  'text3': '#848cb5', 'accent': '#2e7de9', 'toc': '#9854f1'},
    },
    'ayu': {
        'dark':  {'bg': '#0b0e14', 'surface': '#0d1017', 'elev': '#131721',
                  'border': '#1c2230', 'text': '#bfbdb6', 'text2': '#9299a3',
                  'text3': '#5c6773', 'accent': '#59c2ff', 'toc': '#ffb454'},
        'light': {'bg': '#fcfcfc', 'surface': '#f3f4f5', 'elev': '#ececed',
                  'border': '#e0e1e3', 'text': '#5c6166', 'text2': '#787b80',
                  'text3': '#a0a4a8', 'accent': '#399ee6', 'toc': '#f2ae49'},
    },
    'catppuccin': {
        'dark':  {'bg': '#1e1e2e', 'surface': '#181825', 'elev': '#313244',
                  'border': '#313244', 'text': '#cdd6f4', 'text2': '#a6adc8',
                  'text3': '#6c7086', 'accent': '#89b4fa', 'toc': '#cba6f7'},
        'light': {'bg': '#eff1f5', 'surface': '#e6e9ef', 'elev': '#dce0e8',
                  'border': '#ccd0da', 'text': '#4c4f69', 'text2': '#6c6f85',
                  'text3': '#8c8fa1', 'accent': '#1e66f5', 'toc': '#8839ef'},
    },
    # Cream paper in the light, ink (#1c1915) in the dark. `content`
    # is the page field; `surface` is the sidebar card; `card` is tables.
    # Headings stay the ink/paper color — the rust/navy/olive/purple live on
    # the {gc} {cc} {st} {dy} prose marks, not on every title.
    'paper': {
        'dark':  {'bg': '#1c1915', 'content': '#1c1915', 'surface': '#24201b',
                  'elev': '#2e2923', 'card': '#26221c',
                  'border': '#3d362c', 'text': '#f4f1ea', 'text2': '#b7aea2',
                  'text3': '#8a8175', 'accent': '#8eb4e3', 'toc': '#b5cf78',
                  'h1': '#f4f1ea', 'h2': '#f4f1ea', 'h3': '#f4f1ea', 'h4': '#f4f1ea',
                  'inline': '#e8926a', 'table': '#b7aea2',
                  'font': _PAPER_FONT, 'flat': True},
        'light': {'bg': '#f4f1ea', 'content': '#f4f1ea', 'surface': '#fffdf8',
                  'elev': '#efeae0', 'card': '#fffdf8',
                  'border': '#d9d2c5', 'text': '#1c1915', 'text2': '#5c564c',
                  'text3': '#8a8175', 'accent': '#1d4e89', 'toc': '#3f6212',
                  'h1': '#1c1915', 'h2': '#1c1915', 'h3': '#1c1915', 'h4': '#1c1915',
                  'inline': '#9a3412', 'table': '#5c564c',
                  'font': _PAPER_FONT, 'flat': True},
    },
    # Sage: `bg` is the page, `surface` the sidebar and header, `card` the
    # table fill, `elev` the inline-code and table-head fill. Accent is green;
    # `toc` is a warm ochre.
    'sage': {
        'dark':  {'bg': '#0e1412', 'content': '#0e1412', 'surface': '#141c19',
                  'elev': '#111a17', 'card': '#141c19',
                  'border': '#26332e', 'text': '#e2eae7', 'text2': '#95a59f',
                  'text3': '#7f8e88', 'accent': '#3fcfa5', 'toc': '#f2a654',
                  'h1': '#e2eae7', 'h2': '#e2eae7', 'h3': '#e2eae7', 'h4': '#e2eae7',
                  'inline': '#3fcfa5', 'table': '#95a59f',
                  'font': _SAGE_BODY_FONT, 'display': _SAGE_DISPLAY_FONT,
                  'flat': True},
        'light': {'bg': '#f5f7f6', 'content': '#f5f7f6', 'surface': '#ffffff',
                  'elev': '#edf2f0', 'card': '#ffffff',
                  'border': '#d8e0dc', 'text': '#17211e', 'text2': '#56645f',
                  'text3': '#7b8883', 'accent': '#0b7a60', 'toc': '#a8550a',
                  'h1': '#17211e', 'h2': '#17211e', 'h3': '#17211e', 'h4': '#17211e',
                  'inline': '#0b7a60', 'table': '#56645f',
                  'font': _SAGE_BODY_FONT, 'display': _SAGE_DISPLAY_FONT,
                  'flat': True},
    },
    # Hacker: pure black background with differentiable shades of green across
    # headings, sidebar, prose, inline code, and code blocks.
    'hacker': {
        'dark':  {'bg': '#000000', 'content': '#000000', 'surface': '#020802',
                  'elev': '#051405', 'card': '#020802',
                  'border': '#145214', 'text': '#18d64b', 'text2': '#149e38',
                  'text3': '#17692c', 'accent': '#39ff14', 'toc': '#76ff03',
                  'h1': '#a6ff96', 'h2': '#39ff14', 'h3': '#00e676', 'h4': '#76ff03',
                  'inline': '#69f0ae', 'table': '#a6ff96',
                  'font': _HACKER_FONT, 'flat': True},
        'light': {'bg': '#f4fff6', 'content': '#f4fff6', 'surface': '#ffffff',
                  'elev': '#e6f7ea', 'card': '#ffffff',
                  'border': '#a7d7b2', 'text': '#0a4718', 'text2': '#166534',
                  'text3': '#3b7a4b', 'accent': '#008a24', 'toc': '#3f6212',
                  'h1': '#022c0c', 'h2': '#006b1b', 'h3': '#047857', 'h4': '#3f6212',
                  'inline': '#047857', 'table': '#022c0c',
                  'font': _HACKER_FONT, 'flat': True},
    },
    'gruvbox': {
        'dark':  {'bg': '#282828', 'content': '#282828', 'surface': '#1d2021',
                  'elev': '#3c3836', 'card': '#32302f',
                  'border': '#504945', 'text': '#ebdbb2', 'text2': '#d5c4a1',
                  'text3': '#928374', 'accent': '#fabd2f', 'toc': '#fe8019',
                  'h1': '#fbf1c7', 'h2': '#fabd2f', 'h3': '#b8bb26', 'h4': '#83a598',
                  'inline': '#fe8019', 'table': '#fabd2f'},
        'light': {'bg': '#fbf1c7', 'content': '#fbf1c7', 'surface': '#f2e5bc',
                  'elev': '#ebdbb2', 'card': '#fff8df',
                  'border': '#d5c4a1', 'text': '#3c3836', 'text2': '#504945',
                  'text3': '#7c6f64', 'accent': '#af3a03', 'toc': '#79740e',
                  'h1': '#282828', 'h2': '#9d0006', 'h3': '#79740e', 'h4': '#076678',
                  'inline': '#af3a03', 'table': '#3c3836'},
    },
    'nord': {
        'dark':  {'bg': '#2e3440', 'content': '#2e3440', 'surface': '#242933',
                  'elev': '#3b4252', 'card': '#3b4252',
                  'border': '#434c5e', 'text': '#eceff4', 'text2': '#d8dee9',
                  'text3': '#8892a4', 'accent': '#88c0d0', 'toc': '#a3be8c',
                  'h1': '#eceff4', 'h2': '#88c0d0', 'h3': '#81a1c1', 'h4': '#a3be8c',
                  'inline': '#8fbcbb', 'table': '#88c0d0'},
        'light': {'bg': '#eceff4', 'content': '#eceff4', 'surface': '#ffffff',
                  'elev': '#e5e9f0', 'card': '#ffffff',
                  'border': '#d8dee9', 'text': '#2e3440', 'text2': '#4c566a',
                  'text3': '#64748b', 'accent': '#3b5998', 'toc': '#0f766e',
                  'h1': '#2e3440', 'h2': '#3b5998', 'h3': '#0369a1', 'h4': '#0f766e',
                  'inline': '#0369a1', 'table': '#2e3440'},
    },
    'solarized': {
        'dark':  {'bg': '#002b36', 'content': '#002b36', 'surface': '#073642',
                  'elev': '#0a3f4d', 'card': '#073642',
                  'border': '#134b57', 'text': '#93a1a1', 'text2': '#839496',
                  'text3': '#586e75', 'accent': '#268bd2', 'toc': '#2aa198',
                  'h1': '#fdf6e3', 'h2': '#268bd2', 'h3': '#2aa198', 'h4': '#b58900',
                  'inline': '#cb4b16', 'table': '#93a1a1'},
        'light': {'bg': '#fdf6e3', 'content': '#fdf6e3', 'surface': '#eee8d5',
                  'elev': '#e6dfc8', 'card': '#fffdf5',
                  'border': '#d8d0b8', 'text': '#586e75', 'text2': '#657b83',
                  'text3': '#93a1a1', 'accent': '#268bd2', 'toc': '#2aa198',
                  'h1': '#073642', 'h2': '#268bd2', 'h3': '#2aa198', 'h4': '#b58900',
                  'inline': '#cb4b16', 'table': '#073642'},
    },
    'dracula': {
        'dark':  {'bg': '#282a36', 'content': '#282a36', 'surface': '#21222c',
                  'elev': '#343746', 'card': '#2e303e',
                  'border': '#44475a', 'text': '#f8f8f2', 'text2': '#cfd2e0',
                  'text3': '#6272a4', 'accent': '#bd93f9', 'toc': '#ff79c6',
                  'h1': '#f8f8f2', 'h2': '#ff79c6', 'h3': '#8be9fd', 'h4': '#50fa7b',
                  'inline': '#50fa7b', 'table': '#bd93f9'},
        'light': {'bg': '#f8f8f2', 'content': '#f8f8f2', 'surface': '#ffffff',
                  'elev': '#eeeee8', 'card': '#ffffff',
                  'border': '#d6d6e2', 'text': '#282a36', 'text2': '#4b5563',
                  'text3': '#6b7280', 'accent': '#7c3aed', 'toc': '#db2777',
                  'h1': '#1e1f29', 'h2': '#db2777', 'h3': '#0891b2', 'h4': '#059669',
                  'inline': '#059669', 'table': '#7c3aed'},
    },
    'amber': {
        'dark':  {'bg': '#000000', 'content': '#000000', 'surface': '#060400',
                  'elev': '#140d00', 'card': '#060400',
                  'border': '#4a2e00', 'text': '#ffb000', 'text2': '#d48806',
                  'text3': '#8c5800', 'accent': '#ffe082', 'toc': '#ff8f00',
                  'h1': '#ffe082', 'h2': '#ffb000', 'h3': '#ff8f00', 'h4': '#ffd54f',
                  'inline': '#ffd54f', 'table': '#ffe082',
                  'font': _HACKER_FONT, 'flat': True},
        'light': {'bg': '#fffbf0', 'content': '#fffbf0', 'surface': '#ffffff',
                  'elev': '#fef3c7', 'card': '#ffffff',
                  'border': '#e5c98b', 'text': '#5c3300', 'text2': '#78350f',
                  'text3': '#9c6b30', 'accent': '#b45309', 'toc': '#92400e',
                  'h1': '#451a03', 'h2': '#78350f', 'h3': '#b45309', 'h4': '#a16207',
                  'inline': '#b45309', 'table': '#451a03',
                  'font': _HACKER_FONT, 'flat': True},
    },
    'monochrome': {
        'dark':  {'bg': '#111111', 'content': '#111111', 'surface': '#0a0a0a',
                  'elev': '#1c1c1c', 'card': '#161616',
                  'border': '#333333', 'text': '#e5e5e5', 'text2': '#a3a3a3',
                  'text3': '#737373', 'accent': '#ffffff', 'toc': '#d4d4d4',
                  'h1': '#ffffff', 'h2': '#e5e5e5', 'h3': '#d4d4d4', 'h4': '#a3a3a3',
                  'inline': '#ffffff', 'table': '#ffffff', 'flat': True},
        'light': {'bg': '#fafafa', 'content': '#fafafa', 'surface': '#ffffff',
                  'elev': '#f0f0f0', 'card': '#ffffff',
                  'border': '#d4d4d4', 'text': '#171717', 'text2': '#404040',
                  'text3': '#737373', 'accent': '#000000', 'toc': '#262626',
                  'h1': '#000000', 'h2': '#171717', 'h3': '#262626', 'h4': '#404040',
                  'inline': '#000000', 'table': '#000000', 'flat': True},
    },
    'highcontrast': {
        'dark':  {'bg': '#000000', 'surface': '#0d0d0d', 'elev': '#1a1a1a',
                  'border': '#6fc3df', 'text': '#ffffff', 'text2': '#d6d6d6',
                  'text3': '#a6a6a6', 'accent': '#4fc1ff', 'toc': '#fff95e'},
        'light': {'bg': '#ffffff', 'surface': '#f7f7f7', 'elev': '#ededed',
                  'border': '#0f4a6e', 'text': '#000000', 'text2': '#2a2a2a',
                  'text3': '#555555', 'accent': '#0645ad', 'toc': '#9a008a'},
    },
}


def _hex_rgb(h):
    h = h.lstrip('#')
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def _rgba(h, a):
    r, g, b = _hex_rgb(h)
    return 'rgba(%d,%d,%d,%s)' % (r, g, b, a)


def _mix(h1, h2, t):
    a, b = _hex_rgb(h1), _hex_rgb(h2)
    c = tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))
    return '#%02x%02x%02x' % c


def _scheme_ui_css(scheme, mode):
    """Emit CSS-variable overrides that re-theme the whole page for one
    scheme+mode. Specificity (body + 2 attrs) beats the base :root defaults."""
    ui = SCHEME_UI[scheme][mode]
    tok = dict(SYNTAX_SCHEMES_BY_ID[scheme][mode])
    bg, surface, elev = ui['bg'], ui['surface'], ui['elev']
    border, text, text2, text3 = ui['border'], ui['text'], ui['text2'], ui['text3']
    accent = ui['accent']
    hover = _mix(accent, '#ffffff' if mode == 'dark' else '#000000', 0.28)
    v = {
        '--bg-body': bg,
        '--bg-sidebar': surface,
        '--bg-content': ui.get('content', surface),
        '--bg-header': _rgba(surface, 0.82),
        '--glass-bg': 'linear-gradient(180deg, %s 0%%, %s 100%%)' % (
            _rgba(surface, 0.85), _rgba(surface, 0.6)),
        '--glass-border': _rgba(border, 0.7),
        '--bg-code-block': tok['bg'],
        '--bg-code-inline': elev,
        '--bg-table-even': elev,
        '--bg-table-head': elev,
        '--bg-blockquote': elev,
        '--bg-search-input': elev,
        '--bg-search-overlay-inner': surface,
        '--bg-sr-item-hover': elev,
        '--bg-sr-item-border': border,
        '--border-main': border,
        '--border-header': border,
        '--border-input': border,
        '--border-table': border,
        '--border-code': tok.get('border', border),
        '--text-primary': text,
        '--text-secondary': text2,
        '--text-muted': text3,
        '--text-strong': text,
        '--text-blockquote': text2,
        '--text-heading-h1': ui.get('h1', accent),
        '--text-heading-h2': ui.get('h2', tok['function']),
        '--text-heading-h3': ui.get('h3', tok['type']),
        '--text-heading-h4': ui.get('h4', tok['klass']),
        '--text-code-inline': ui.get('inline', tok['string']),
        '--text-link': accent,
        '--text-link-hover': hover,
        '--text-tab-active': accent,
        '--text-table-header': ui.get('table', accent),
        '--accent': accent,
        '--accent-soft': _rgba(accent, 0.14),
        '--accent-strong': _rgba(accent, 0.30),
        '--sidebar-toggle-bg': elev,
        '--sidebar-toggle-border': border,
        '--sidebar-toggle-hover': _mix(elev, text, 0.10),
        '--nav-active-bg': _rgba(accent, 0.12),
        '--nav-doc-active-bg': accent,
        '--nav-doc-active-fg': bg,
        '--nav-hl-doc': accent,
        '--nav-hl-doc-bg': _rgba(accent, 0.14),
        '--nav-hl-toc': ui['toc'],
        '--nav-hl-toc-bg': _rgba(ui['toc'], 0.15),
        '--scrollbar-thumb': _mix(border, text, 0.15),
    }
    if ui.get('font'):
        v['--font-sans'] = ui['font']
    if ui.get('display'):
        v['--font-display'] = ui['display']
    if 'radius' in ui:
        v['--radius-sm'] = ui['radius']
        v['--radius-md'] = ui['radius']
        v['--radius-lg'] = ui['radius']
    if ui.get('flat'):
        v['--shadow-sm'] = 'none'
        v['--shadow-md'] = 'none'
        v['--shadow-lg'] = 'none'
    if ui.get('card'):
        v['--paper-card'] = ui['card']
    decls = ' '.join('%s: %s;' % (k, val) for k, val in v.items())
    root = 'body[data-scheme="%s"][data-theme="%s"]' % (scheme, mode)
    return '%s { %s }' % (root, decls)


def _scheme_css(scheme, mode, pal, chrome=True):
    """Emit token-color CSS for one scheme+mode, scoped so the active pair wins.

    When `chrome` is False the code-block background/border and base text color
    are left to the page's own theme variables — used by the 'Default' scheme so
    it keeps htmler's original look untouched."""
    root = 'body[data-scheme="%s"][data-theme="%s"]' % (scheme, mode)
    pre = '%s .tab-content pre' % root
    code = '%s .tab-content pre code' % root
    tok = '%s .tab-content pre code.pygcode' % root
    lines = []
    if chrome:
        lines.append('%s { background: %s; border-color: %s; }' % (
            pre, pal['bg'], pal.get('border', pal['bg'])))
        lines.append('%s { color: %s; }' % (code, pal['base']))
    bold = ' font-weight: 700;' if pal.get('bold') else ''
    for role, classes in _TOKEN_ROLES:
        color = pal.get(role)
        if not color:
            continue
        sel = ', '.join('%s .%s' % (tok, c) for c in classes)
        lines.append('%s { color: %s;%s }' % (sel, color, bold))
    # Italic comments everywhere; italic types/classes only where the scheme asks.
    lines.append(', '.join('%s .%s' % (tok, c)
                           for c in ['c', 'ch', 'cm', 'c1', 'cs', 'cd']) +
                 ' { font-style: italic; }')
    if pal.get('italic_types'):
        lines.append(', '.join('%s .%s' % (tok, c)
                               for c in ['kt', 'nc']) + ' { font-style: italic; }')
    return '\n'.join(lines)


def build_pygments_css():
    """CSS for every scheme x {dark,light}: whole-page UI variables plus code
    token colors, scoped so the active combination wins. Switching either the
    scheme or the light/dark mode re-skins the page instantly (no rebuild)."""
    out = []
    for scheme, _label, palettes in SYNTAX_SCHEMES:
        for mode in ('dark', 'light'):
            # 'Classic' keeps htmler's original chrome (page/sidebar/accent) and
            # code-block frame; it only recolors code tokens. Every other scheme
            # re-skins the whole page and ships its own code-block frame.
            if scheme != 'classic':
                out.append(_scheme_ui_css(scheme, mode))
            out.append(_scheme_css(scheme, mode, palettes[mode],
                                   chrome=(scheme != 'classic')))
    return '\n'.join(out)


# ── ```diagram blocks → nested, colored boxes (rendered at build time) ──────
# A small indentation-based DSL, e.g.:
#
#   ```diagram
#   title: 9.1 Architecture
#   box[blue] Command
#     text: detail / auto / opt
#     box[green] InternalEnable (RAII scope guard)
#       text: Activated at **do()**, **chk()** scope
#     box[red dashed] InternalForceDisable
#       text: Overrides InternalEnable to **DISABLE** recovery
#   ```
#
# Nesting is driven purely by leading-space indentation. Output is plain
# HTML/CSS — no runtime JavaScript and no external libraries.
DIAGRAM_FENCE_RE = re.compile(
    r'(?ms)^[ \t]*```[ \t]*diagram[ \t]*\n(.*?)\n[ \t]*```[ \t]*'
    r'(?:\s*\n[ \t]*```[^\n]*\n(.*?)\n[ \t]*```[ \t]*)?')

# Alternative authoring form for "ASCII in the .md, boxes in the HTML":
# put the DSL inside an HTML comment (invisible to Markdown viewers) and keep
# the human-readable ASCII art in a normal fenced block right after it. At build
# time we render the comment into boxes and keep the immediately-following ASCII
# fence as a collapsed "Details" block, so the .md shows ASCII and the generated
# HTML shows the boxes with the ASCII art under Details.
#
#   <!--diagram
#   title: shared_ptr layout
#   box[blue] sp
#     text: ptr -> Widget object
#   -->
#   ```
#   sp ┌────────┐
#      │ ptr ───┼──▶ [ Widget ]
#      └────────┘
#   ```
#
# The trailing ASCII fence is OPTIONAL: a bare <!--diagram ... --> comment just
# renders the boxes at that spot.
DIAGRAM_COMMENT_RE = re.compile(
    r'(?ms)^[ \t]*<!--[ \t]*diagram[ \t]*\n'        # comment opener
    r'(.*?)'                                           # DSL body (group 1)
    r'^[ \t]*-->[ \t]*'                                # comment closer
    r'(?:\s*\n[ \t]*```[^\n]*\n(.*?)\n[ \t]*```[ \t]*)?')

_DBOX_RE = re.compile(r'^box\s*\[([^\]]*)\]\s*(.*)$', re.IGNORECASE)
_DIAGRAM_COLORS = {'blue', 'green', 'orange', 'red', 'purple', 'teal',
                   'gray', 'grey'}


def _fenced_code_spans(text):
    """Character spans of fenced code blocks in Markdown text.

    A ```diagram fence is diagram markup rather than code, so it is not
    included. Diagram syntax that is written as an example inside another code
    fence falls inside one of these spans and is left as plain code."""
    spans = []
    opened = None  # (fence char, fence length, start offset, is_diagram)
    pos = 0
    for line in text.splitlines(keepends=True):
        if opened is None:
            m = re.match(r'[ \t]*(`{3,}|~{3,})[ \t]*(\S*)', line)
            if m:
                opened = (m.group(1)[0], len(m.group(1)), pos,
                          m.group(2).lower() == 'diagram')
        else:
            m = re.match(r'[ \t]*(`{3,}|~{3,})[ \t]*$', line)
            if m and m.group(1)[0] == opened[0] and len(m.group(1)) >= opened[1]:
                if not opened[3]:
                    spans.append((opened[2], pos + len(line)))
                opened = None
        pos += len(line)
    if opened is not None and not opened[3]:
        spans.append((opened[2], pos))
    return spans


def _diagram_inline(text):
    """Escape HTML then apply the tiny inline markup the DSL understands."""
    out = html.escape(text, quote=False)
    out = re.sub(r'\*\*(.+?)\*\*', r'<b>\1</b>', out)
    out = re.sub(r'`([^`]+?)`', r'<code>\1</code>', out)
    return out


def render_ascii_diagram(src):
    """Render an ASCII diagram as a collapsed details/summary block."""
    body = html.escape(src.rstrip('\n'), quote=False)
    return ('<details class="ascii-diagram">'
            '<summary>Details</summary>'
            '<pre><code>%s</code></pre>'
            '</details>') % body


def render_diagram_dsl(src):
    """Parse the diagram DSL into nested box HTML."""
    root = {'type': 'root', 'title': None, 'children': []}
    stack = [(-1, root)]  # (indent, node) — root never pops
    for raw in src.split('\n'):
        if not raw.strip():
            continue
        indent = len(raw) - len(raw.lstrip(' '))
        content = raw.strip()
        if content.lower().startswith('title:'):
            if root['title'] is None:
                root['title'] = content.split(':', 1)[1].strip()
            continue
        m = _DBOX_RE.match(content)
        if m:
            attrs = [a for a in re.split(r'[\s,]+', m.group(1).strip().lower()) if a]
            node = {
                'type': 'box',
                'title': m.group(2).strip(),
                'colors': [a for a in attrs if a in _DIAGRAM_COLORS],
                'dashed': 'dashed' in attrs,
                'children': [],
            }
            while len(stack) > 1 and stack[-1][0] >= indent:
                stack.pop()
            stack[-1][1]['children'].append(node)
            stack.append((indent, node))
            continue
        if content.lower().startswith('text:'):
            content = content.split(':', 1)[1].strip()
        node = {'type': 'text', 'text': content}
        while len(stack) > 1 and stack[-1][0] >= indent:
            stack.pop()
        stack[-1][1]['children'].append(node)

    def render(children):
        parts = []
        for c in children:
            if c['type'] == 'box':
                classes = ['dbox'] + c['colors'] + (['dashed'] if c['dashed'] else [])
                title = ('<div class="dbox-title">%s</div>' % _diagram_inline(c['title'])
                         if c['title'] else '')
                parts.append('<div class="%s">%s%s</div>' % (
                    ' '.join(classes), title, render(c['children'])))
            else:
                parts.append('<div class="dtext">%s</div>' % _diagram_inline(c['text']))
        return ''.join(parts)

    inner = ''
    if root['title']:
        inner += '<div class="diagram-title">%s</div>' % _diagram_inline(root['title'])
    inner += render(root['children'])
    return '<div class="diagram">%s</div>' % inner

def prettify(component):
    """Turn a path component like '03_patterns' into 'Patterns'."""
    c = re.sub(r'^[0-9]+[_-]', '', component)
    c = c.replace('_', ' ').replace('-', ' ').strip()
    if c.lower() == 'readme':
        return 'README'
    if c.lower() == 'cheatsheet':
        return 'Cheatsheet'
    return c.title() if c else component


def make_label(rel_path):
    """Build a human label from a relative path. Files named README take the
    name of their containing folder so they don't all collapse to 'README'."""
    parts = rel_path.replace(os.sep, '/').split('/')
    parts[-1] = os.path.splitext(parts[-1])[0]
    if parts[-1].lower() == 'readme' and len(parts) > 1:
        parts = parts[:-1]
    cleaned = [prettify(p) for p in parts]
    cleaned = [c for c in cleaned if c]
    return ' / '.join(cleaned) if cleaned else 'README'


def get_language_from_extension(filepath):
    """Map file extension to a Markdown / Pygments language identifier."""
    return code_lang_for(filepath) or 'text'


def wrap_code_file_as_markdown(filepath):
    """Read a code file and wrap it in a markdown fenced code block."""
    with open(filepath, 'r', encoding='utf-8', errors='replace') as f:
        code_content = f.read()
    
    # Get the filename for a title
    filename = os.path.basename(filepath)
    lang = get_language_from_extension(filepath)
    
    # Create markdown with heading and code block
    md_content = f"# {filename}\n\n```{lang}\n{code_content}\n```\n"
    return md_content


def wrap_ipynb_file_as_markdown(filepath):
    """Read a Jupyter Notebook (.ipynb) file and wrap its cells as markdown/code blocks with outputs."""
    try:
        with open(filepath, 'r', encoding='utf-8', errors='replace') as f:
            nb = json.load(f)
        md_cells = []
        filename = os.path.basename(filepath)
        md_cells.append(f"# {filename}\n")
        
        cells = nb.get('cells', [])
        for cell in cells:
            cell_type = cell.get('cell_type')
            source_lines = cell.get('source', [])
            if isinstance(source_lines, str):
                source = source_lines
            else:
                source = "".join(source_lines)
            
            if cell_type == 'markdown':
                md_cells.append(source + "\n")
            elif cell_type == 'code':
                exec_cnt = cell.get('execution_count')
                exec_label = f" [{exec_cnt}]" if exec_cnt is not None else ""
                md_cells.append(f"###### [In{exec_label}]:\n```python\n{source}\n```\n")
                
                # Extract and format outputs
                outputs = cell.get('outputs', [])
                for out in outputs:
                    out_type = out.get('output_type')
                    if out_type == 'stream':
                        text = "".join(out.get('text', []))
                        if text:
                            md_cells.append(f"###### [Out{exec_label}]:\n```\n{text}\n```\n")
                    elif out_type in ('execute_result', 'display_data'):
                        data = out.get('data', {})
                        if 'image/png' in data:
                            img_data = data['image/png']
                            img_str = "".join(img_data) if isinstance(img_data, list) else img_data
                            md_cells.append(f"\n<img src=\"data:image/png;base64,{img_str.strip()}\" style=\"max-width:100%; height:auto;\" />\n")
                        elif 'image/jpeg' in data:
                            img_data = data['image/jpeg']
                            img_str = "".join(img_data) if isinstance(img_data, list) else img_data
                            md_cells.append(f"\n<img src=\"data:image/jpeg;base64,{img_str.strip()}\" style=\"max-width:100%; height:auto;\" />\n")
                        elif 'text/html' in data:
                            html_text = "".join(data['text/html']) if isinstance(data['text/html'], list) else data['text/html']
                            md_cells.append(f"\n{html_text}\n")
                        elif 'text/markdown' in data:
                            md_text = "".join(data['text/markdown']) if isinstance(data['text/markdown'], list) else data['text/markdown']
                            md_cells.append(f"\n{md_text}\n")
                        elif 'text/plain' in data:
                            text = "".join(data['text/plain']) if isinstance(data['text/plain'], list) else data['text/plain']
                            if text:
                                md_cells.append(f"###### [Out{exec_label}]:\n```\n{text}\n```\n")
                    elif out_type == 'error':
                        traceback = "\n".join(out.get('traceback', []))
                        traceback_clean = re.sub(r'\x1B(?:[@-Z\\-_]|\[[0-?]*[ -/]*[@-~])', '', traceback)
                        md_cells.append(f"###### [Error]:\n```\n{traceback_clean}\n```\n")
        return "\n".join(md_cells)
    except Exception as e:
        return f"# {os.path.basename(filepath)}\n\nError parsing notebook: {e}\n"


_BQ_OPEN_FENCE_RE = re.compile(
    r'^(?P<prefix>(?:\s*>\s*)+)(?P<fence>`{3,}|~{3,})\s*(?P<lang>[\w#.+-]*)?\s*$'
)


def stash_blockquote_code_blocks(text):
    """Extract fenced code blocks inside blockquotes (> ```lang ... > ```) and replace
    them with placeholder tokens inside the blockquote structure so python-markdown
    parses the surrounding blockquote text cleanly without breaking on inner code."""
    lines = text.splitlines(keepends=True)
    out_lines = []
    stashed = []
    i = 0

    while i < len(lines):
        line = lines[i]
        m = _BQ_OPEN_FENCE_RE.match(line)
        if m:
            prefix = m.group('prefix')
            fence = m.group('fence')
            fence_char = fence[0]
            fence_len = len(fence)
            lang = m.group('lang') or ''

            code_lines = []
            i += 1

            while i < len(lines):
                cur_line = lines[i]
                clean_cur = cur_line.rstrip('\r\n')

                # Check if this line is closing fence
                without_quotes = re.sub(r'^(?:\s*>\s*)+', '', clean_cur).strip()
                if without_quotes.startswith(fence_char * fence_len) and set(without_quotes) <= {fence_char}:
                    i += 1
                    break

                # Strip one layer of quote prefix matching the blockquote
                content_line = cur_line
                if content_line.startswith(prefix):
                    content_line = content_line[len(prefix):]
                elif content_line.startswith(prefix.strip()):
                    content_line = content_line[len(prefix.strip()):]
                elif re.match(r'^(?:\s*>\s*)+', content_line):
                    content_line = re.sub(r'^(?:\s*>\s*)+', '', content_line, count=1)

                code_lines.append(content_line)
                i += 1

            code_content = ''.join(code_lines)
            if code_content.endswith('\n'):
                code_content = code_content[:-1]

            escaped_code = html.escape(code_content)
            code_attr = f' class="language-{lang}"' if lang else ''
            code_html = f'<pre><code{code_attr}>{escaped_code}</code></pre>'

            token = f'HTMLER_BQCODE_{len(stashed)}_END'
            stashed.append((token, code_html))

            out_lines.append(f'{prefix}\n{prefix}{token}\n{prefix}\n')
        else:
            out_lines.append(line)
            i += 1

    return ''.join(out_lines), stashed


def fix_cuddled_lists(text):
    """Ensure cuddled lists (lists immediately following a paragraph without a blank line)
    are separated by a blank line so that python-markdown renders them as lists.
    Supports list items both plain and inside blockquotes (> - item, >> 1. item, etc.)."""
    lines = text.splitlines()
    new_lines = []
    in_code_block = False
    
    # Regex to match list items: optional blockquote prefixes (>), spaces, then marker (- | * | + | 1.) and space
    list_item_re = re.compile(r'^(?:\s*>\s*)*\s*(\d+\.|[\*\-+])\s+')
    
    for i, line in enumerate(lines):
        clean_line = re.sub(r'^(?:\s*>\s*)+', '', line.strip())
        if clean_line.startswith('```'):
            in_code_block = not in_code_block
            new_lines.append(line)
            continue
            
        if in_code_block:
            new_lines.append(line)
            continue
            
        if list_item_re.match(line):
            if i > 0:
                prev_line = lines[i-1]
                prev_clean = re.sub(r'^(?:\s*>\s*)+', '', prev_line).strip()
                prev_is_list = bool(list_item_re.match(prev_line))
                # Insert a blank line if the previous line has text and is not:
                # a list item, heading, horizontal rule, or callout tag line like [!NOTE]
                if (prev_clean and 
                    not prev_is_list and 
                    not prev_clean.startswith('#') and 
                    not (prev_clean.startswith('---') or prev_clean.startswith('***') or prev_clean.startswith('___'))):
                    prefix_match = re.match(r'^((?:\s*>\s*)+)', line)
                    bq_prefix = prefix_match.group(1) if prefix_match else ''
                    new_lines.append(bq_prefix.rstrip())
                    
        new_lines.append(line)
        
    return '\n'.join(new_lines)


def enable_md_in_html(text):
    """Add markdown="1" to raw HTML block opening tags (e.g. <div ...>, <center ...>, <p ...>)
    so that python-markdown's md_in_html extension parses markdown (images, badges, bold, etc.) inside them."""
    lines = text.splitlines()
    new_lines = []
    in_code_block = False
    html_block_re = re.compile(r'(<)(div|center|p|section|article|header|footer|aside)\b([^>]*)(>)', re.IGNORECASE)
    
    for line in lines:
        clean_line = re.sub(r'^(?:\s*>\s*)+', '', line.strip())
        if clean_line.startswith('```'):
            in_code_block = not in_code_block
            new_lines.append(line)
            continue
        if in_code_block:
            new_lines.append(line)
            continue
        
        def _repl(m):
            prefix, tag, attrs, suffix = m.groups()
            if 'markdown=' not in attrs.lower():
                return f"{prefix}{tag}{attrs} markdown=\"1\"{suffix}"
            return m.group(0)
            
        # Only touch tags outside inline code spans (odd parts are `code`).
        parts = re.split(r'(`+[^`]*`+)', line)
        for idx in range(0, len(parts), 2):
            parts[idx] = html_block_re.sub(_repl, parts[idx])
        new_lines.append(''.join(parts))
    return '\n'.join(new_lines)


# ── Inline local images (and image links) into the self-contained HTML ──────
# The generated file is a single standalone .html, so relative image paths on
# disk would be dead links. At build time we:
#   1. Turn Markdown links that point at an image file, e.g. [caption](pic.png),
#      into real <img> elements instead of anchors ("the actual image, not a
#      link").
#   2. Embed every local image (both the above and normal ![alt](pic.png)) as a
#      base64 data: URI so the picture travels inside the HTML.
# Remote (http/https) and already-inlined (data:) images are left untouched.
IMAGE_EXTS = {
    '.png', '.jpg', '.jpeg', '.gif', '.svg', '.webp',
    '.bmp', '.ico', '.avif', '.apng', '.jfif',
}

IMG_TAG_RE = re.compile(r'<img\b[^>]*>', re.I)
IMG_SRC_RE = re.compile(r'(\bsrc\s*=\s*)(["\'])(.*?)\2', re.I)
# Anchor with its href + inner content (non-greedy, spans newlines).
ANCHOR_RE = re.compile(
    r'<a\b([^>]*?)\shref\s*=\s*(["\'])(.*?)\2([^>]*)>(.*?)</a>', re.I | re.S)


def _is_local_image_ref(raw):
    """True if `raw` looks like a path to a local image file (not a URL)."""
    if not raw:
        return False
    ref = html.unescape(raw).strip()
    if not ref or ref.startswith('#') or ref.startswith('data:'):
        return False
    if re.match(r'^[a-z][a-z0-9+.-]*://', ref, re.I) or re.match(r'^(mailto|tel):', ref, re.I):
        return False
    clean = ref.split('#', 1)[0].split('?', 1)[0]
    return os.path.splitext(clean)[1].lower() in IMAGE_EXTS


def _image_data_uri(base_dir, raw_src):
    """Resolve a (possibly relative) image reference against base_dir and return
    a base64 data: URI, or None when the file can't be read."""
    ref = html.unescape(raw_src).strip().split('#', 1)[0].split('?', 1)[0]
    try:
        ref = urllib.parse.unquote(ref)
    except Exception:
        pass
    abs_path = ref if os.path.isabs(ref) else os.path.normpath(os.path.join(base_dir, ref))
    if not os.path.isfile(abs_path):
        print("[!] Image not found, leaving reference as-is:", raw_src, file=sys.stderr)
        return None
    ext = os.path.splitext(abs_path)[1].lower()
    mime = mimetypes.guess_type(abs_path)[0]
    if not mime:
        mime = 'image/svg+xml' if ext == '.svg' else 'application/octet-stream'
    try:
        with open(abs_path, 'rb') as fh:
            data = fh.read()
    except OSError as e:
        print("[!] Could not read image %s: %s" % (abs_path, e), file=sys.stderr)
        return None
    b64 = base64.b64encode(data).decode('ascii')
    return 'data:%s;base64,%s' % (mime, b64)


def inline_images(body_html, base_dir):
    """Convert image links to <img> and embed all local images as data URIs."""

    def _anchor_repl(m):
        pre, quote, href, post, inner = m.groups()
        if not _is_local_image_ref(href):
            return m.group(0)
        data_uri = _image_data_uri(base_dir, href)
        if not data_uri:
            return m.group(0)
        # Alt text: prefer the link's visible text, else a nested img's alt.
        alt = re.sub(r'<[^>]+>', '', inner).strip()
        if not alt:
            am = re.search(r'\balt\s*=\s*(["\'])(.*?)\1', inner, re.I)
            if am:
                alt = html.unescape(am.group(2))
        return '<img src="%s" alt="%s" loading="lazy">' % (
            data_uri, html.escape(alt, quote=True))

    body_html = ANCHOR_RE.sub(_anchor_repl, body_html)

    def _img_repl(m):
        tag = m.group(0)
        sm = IMG_SRC_RE.search(tag)
        if not sm:
            return tag
        src = sm.group(3)
        if src.startswith('data:') or not _is_local_image_ref(src):
            return tag
        data_uri = _image_data_uri(base_dir, src)
        if not data_uri:
            return tag
        return tag[:sm.start(3)] + data_uri + tag[sm.end(3):]

    return IMG_TAG_RE.sub(_img_repl, body_html)


tabs = []
for order, md_path in enumerate(md_files, start=1):
    rel_path = os.path.relpath(md_path, src_dir).replace(os.sep, '/')
    rel_noext = os.path.splitext(rel_path)[0]
    rel_dir = os.path.dirname(rel_path)
    label = make_label(rel_path)
    tab_name = "{0}. {1}".format(order, label)

    # Check if it's a code file or notebook and wrap/parse it accordingly
    if code_lang_for(rel_path):
        md_text = wrap_code_file_as_markdown(md_path)
    elif rel_path.lower().endswith('.ipynb'):
        md_text = wrap_ipynb_file_as_markdown(md_path)
    else:
        with open(md_path, 'r', encoding='utf-8', errors='replace') as f:
            md_text = f.read()

    # Keep the untouched Markdown source for the "Copy as Markdown" / raw view.
    raw_source = md_text

    # Pull ```diagram blocks out before markdown sees them (their indentation
    # and custom syntax must not be touched), leaving a plain-text token we
    # swap back for the rendered HTML afterwards.
    diagram_html = []

    def _stash_diagram(m):
        rendered = render_diagram_dsl(m.group(1))
        ascii_src = m.group(2) if m.lastindex and m.lastindex >= 2 else None
        if ascii_src is not None:
            rendered += render_ascii_diagram(ascii_src)
        diagram_html.append(rendered)
        return '\n\nDIAGRAMBLOCK%dENDDIAGRAM\n\n' % (len(diagram_html) - 1)

    # Comment form first (it may capture an optional trailing ASCII fence),
    # then the plain ```diagram fenced form.
    def _stash_outside_code(regex, text):
        """Stash diagram matches, leaving examples inside code fences as text."""
        spans = _fenced_code_spans(text)

        def _sub(m):
            if any(s <= m.start() < e for s, e in spans):
                return m.group(0)
            return _stash_diagram(m)
        return regex.sub(_sub, text)

    md_text = _stash_outside_code(DIAGRAM_COMMENT_RE, md_text)
    md_text = _stash_outside_code(DIAGRAM_FENCE_RE, md_text)
    md_text = colorize_ink(md_text)

    md_text, bq_code_stashes = stash_blockquote_code_blocks(md_text)
    md_text, math_replacements = protect_latex_delimiters(md_text)
    md_text = fix_cuddled_lists(md_text)
    md_text = enable_md_in_html(md_text)
    md_converter.reset()
    body_html = md_converter.convert(md_text)
    for tok, code_html in bq_code_stashes:
        body_html = body_html.replace(f'<p>{tok}</p>', code_html)
        body_html = body_html.replace(tok, code_html)
    body_html = restore_latex_delimiters(body_html, math_replacements)
    body_html = render_task_lists(body_html)
    body_html = render_callouts(body_html)
    # Colorize code blocks now (before diagram tokens are swapped back in, so
    # the ASCII-art diagram <pre> blocks are left untouched).
    body_html = apply_syntax_highlighting(body_html)
    for i, dhtml in enumerate(diagram_html):
        token = 'DIAGRAMBLOCK%dENDDIAGRAM' % i
        body_html = body_html.replace('<p>%s</p>' % token, dhtml)
        body_html = body_html.replace(token, dhtml)
    # Resolve image links/sources relative to the source file's own directory,
    # then embed them as data: URIs so the standalone HTML shows real pictures.
    body_html = inline_images(body_html, os.path.dirname(os.path.abspath(md_path)))
    # Wrap long <h2> sections in <details> so they can be folded (native/no JS).
    body_html = add_collapsible_sections(body_html)
    words, mins = estimate_reading(body_html)
    tabs.append({
        'name': tab_name,
        'path': rel_path,        # e.g. 01_pthreads/README.md
        'pathNoExt': rel_noext,  # e.g. 01_pthreads/README
        'dir': rel_dir,          # e.g. 01_pthreads  ('' for root)
        'body': body_html,
        'raw': raw_source,
        'words': words,
        'mins': mins,
    })
    print("[*] Converted {0} -> {1}".format(rel_path, tab_name))

def js_escape(s):
    # The final `.replace('</', '<\\/')` is critical: an HTML parser ends a
    # <script> element at the first literal "</script>" no matter where it sits
    # in the JS source (even inside a string/template literal). Doc content can
    # legitimately contain "</script>" (e.g. an XSS example in a code block),
    # which would otherwise truncate the whole page script. Turning "</" into
    # "<\/" keeps the same string value in JS while hiding the closing tag from
    # the parser. Must run AFTER backslash-doubling so the inserted "\" survives.
    return (s.replace('\\', '\\\\')
             .replace('`', '\\`')
             .replace('${', '\\${')
             .replace('</', '<\\/'))

tab_js_entries = []
for t in tabs:
    escaped_name = js_escape(t['name'])
    escaped_path = js_escape(t['path'])
    escaped_dir = js_escape(t['dir'])
    escaped_body = js_escape(t['body'])
    escaped_raw = js_escape(t['raw'])
    tab_js_entries.append(
        '  {{ name: `{name}`, path: `{path}`, dir: `{dir}`, words: {words}, mins: {mins}, body: `{body}`, raw: `{raw}` }}'.format(
            name=escaped_name, path=escaped_path, dir=escaped_dir,
            words=t['words'], mins=t['mins'], body=escaped_body, raw=escaped_raw))

tab_data_js = 'const TAB_DATA = [\n' + ',\n'.join(tab_js_entries) + '\n];'

escaped_title = html.escape(doc_title)

# Per-site localStorage namespace so bookmarks / theme / last-open state never
# leak between different generated HTML files (all file:// pages otherwise share
# one localStorage origin). Derived from the title + the set of document paths
# so it stays stable across regenerations of the same doc set.
import hashlib as _hashlib
_ns_seed = doc_title + '|' + '|'.join(t['path'] for t in tabs)
storage_ns = 'htmler:' + _hashlib.md5(_ns_seed.encode('utf-8')).hexdigest()[:10] + ':'

if repo_url:
    repo_short = repo_url.rstrip('/').split('/')[-1]
    repo_name = repo_url.rstrip('/').split('/')[-2:] if '/' in repo_url.rstrip('/') else [repo_short]
    repo_label = '/'.join(repo_name)
    left_repo_html = (
        '<a class="page-credit-badge" href="{href}" target="_blank" rel="noopener noreferrer" '
        'aria-label="Open repository">{label}</a>'
    ).format(href=html.escape(repo_url, quote=True), label=html.escape(repo_label))
else:
    left_repo_html = ''

HTML_TEMPLATE = r'''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>%%DOC_TITLE%% &mdash; Documentation</title>
<!-- Favicon: the brand "book" glyph (same as the sidebar toggle) on an accent tile -->
<link rel="icon" type="image/svg+xml" href="data:image/svg+xml,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20viewBox='0%200%2032%2032'%3E%3Cdefs%3E%3ClinearGradient%20id='t'%20x1='0'%20y1='0'%20x2='32'%20y2='32'%20gradientUnits='userSpaceOnUse'%3E%3Cstop%20offset='0'%20stop-color='%231b2333'/%3E%3Cstop%20offset='1'%20stop-color='%230b0f18'/%3E%3C/linearGradient%3E%3C/defs%3E%3Crect%20width='32'%20height='32'%20rx='7'%20fill='url(%23t)'/%3E%3Cg%20transform='translate(8%208)'%20fill='%234a90ff'%3E%3Cpath%20d='M0%201.75A.75.75%200%200%201%20.75%201h4.253c1.227%200%202.317.59%203%201.501A3.743%203.743%200%200%201%2011.006%201h4.245a.75.75%200%200%201%20.75.75v10.5a.75.75%200%200%201-.75.75h-4.507a2.25%202.25%200%200%200-1.591.659l-.622.621a.75.75%200%200%201-1.06%200l-.622-.621A2.25%202.25%200%200%200%205.258%2013H.75a.75.75%200%200%201-.75-.75Zm7.251%2010.324.004-5.073-.002-2.253A2.25%202.25%200%200%200%205.003%202.5H1.5v9h3.757a3.75%203.75%200%200%201%201.994.574ZM8.755%204.75l-.004%207.322a3.752%203.752%200%200%201%201.992-.572H14.5v-9h-3.495a2.25%202.25%200%200%200-2.25%202.25Z'/%3E%3C/g%3E%3C/svg%3E">
<!-- Typography -->
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Fira+Code:wght@400;500;600&family=Google+Sans:wght@400;500;600;700&family=IBM+Plex+Mono:wght@400;500;600&family=IBM+Plex+Sans:wght@400;500;600;700&family=Inter:wght@400;500;600;700;800&family=JetBrains+Mono:wght@400;500;600&family=Source+Code+Pro:wght@400;500;600&family=Source+Serif+4:wght@400;600;700&family=Space+Grotesk:wght@500;600;700&display=swap">
<!-- Syntax highlighting is baked in at build time (Pygments); no runtime highlighter needed. -->
<script>
window.MathJax = {
  tex: {
    inlineMath: [['$', '$'], ['\\(', '\\)']],
    displayMath: [['$$', '$$'], ['\\[', '\\]']],
    processEscapes: true,
    processEnvironments: true
  },
  options: {
    skipHtmlTags: ['script', 'noscript', 'style', 'textarea', 'pre', 'code']
  }
};
</script>
<script id="MathJax-script" async src="https://cdn.jsdelivr.net/npm/mathjax@3/es5/tex-mml-chtml.js"></script>
<style>
/* === CSS Custom Properties for theming === */
/* - Nagesh N Nazare - */
:root {
    --header-height: 56px;
    --sidebar-width: 280px;
    /* Let the document fill the available width (no wasted screen real-estate). */
    --content-max: none;

    --font-sans: "Inter", -apple-system, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
    /* Reader size. 1 is the designed size; the navbar stepper changes it. */
    --font-scale: 1;
    --font-mono: "JetBrains Mono", "SF Mono", "Cascadia Code", "Fira Code", "Consolas", monospace;

    --radius-sm: 6px;
    --radius-md: 10px;
    --radius-lg: 14px;

    --shadow-sm: 0 1px 2px rgba(0,0,0,0.35);
    --shadow-md: 0 8px 24px rgba(0,0,0,0.35);
    --shadow-lg: 0 24px 64px rgba(0,0,0,0.55);

    --bg-body: #0b0d12;
    --bg-header: rgba(15,17,23,0.82);
    /* Apple-style "liquid glass" navbar (dark) */
    --glass-bg: linear-gradient(180deg, rgba(28,31,42,0.62) 0%, rgba(13,15,20,0.46) 100%);
    --glass-tint: rgba(20,22,30,0.30);
    --glass-border: rgba(255,255,255,0.10);
    --glass-highlight: rgba(255,255,255,0.14);
    --glass-shadow: 0 10px 30px rgba(0,0,0,0.45);
    --glass-blur: 22px;
    /* Shared liquid-glass backdrop filter: moderate blur + saturation so the
       page behind shows through (transparent), Apple-style, without a milky fill. */
    --glass-filter: blur(18px) saturate(200%);
    /* Floating glass controls (dark) -- transparent, the blur does the work. */
    --ctrl-bg: rgba(255,255,255,0.04);
    --ctrl-bg-hover: rgba(255,255,255,0.09);
    --ctrl-border: rgba(255,255,255,0.12);
    /* Resting icon/text color inside every glass control: pure white in dark
       mode, pure black in light mode (kept independent of the active scheme so
       the controls always read at maximum contrast). */
    --ctrl-fg: #ffffff;
    --ctrl-shadow: 0 4px 18px rgba(0,0,0,0.30), inset 0 1px 0 rgba(255,255,255,0.18);
    --ctrl-shadow-hover: 0 8px 26px rgba(0,0,0,0.38), inset 0 1px 0 rgba(255,255,255,0.26);
    /* Light-catching rim gradient: a single highlight on the top-left diagonal
       edge that fades to nothing before reaching the opposite side -- the
       asymmetric, Apple-style refractive glass edge. */
    --glass-rim: linear-gradient(135deg, rgba(255,255,255,0.32) 0%, rgba(255,255,255,0.08) 16%, rgba(255,255,255,0) 42%);
    --bg-sidebar: #0e1016;
    --bg-content: #0b0d12;
    --bg-code-block: #14161f;
    --bg-code-inline: #1b1e2a;
    --bg-heading: transparent;
    --bg-table-even: #14161f;
    --bg-table-head: #181b27;
    --bg-blockquote: #13161f;
    --bg-search-input: #1b1e2a;
    --bg-search-overlay-inner: #13151d;
    --bg-search-overlay-bg: rgba(4,5,8,0.66);
    --bg-sr-item-hover: #1b1e2a;
    --bg-sr-item-border: #1c1f2b;
    --bg-highlight: #6b3d12;

    --border-main: #1f2230;
    --border-header: #242838;
    --border-input: #2a2e40;
    --border-table: #262a3a;
    --border-code: #23273a;

    --text-primary: #d6d8e3;
    --text-secondary: #969ab4;
    --text-muted: #5e6280;
    --text-heading-h1: #6cb1f0;
    --text-heading-h2: #e0a07f;
    --text-heading-h3: #e2e08c;
    --text-heading-h4: #82c46b;
    --text-code-inline: #e0a07f;
    --text-link: #6cb1f0;
    --text-link-hover: #9bcbf7;
    --text-strong: #e8eaf2;
    --text-tab-active: #6cb1f0;
    --text-mark-fg: #ffd98a;
    --text-blockquote: #aab0cc;
    --text-table-header: #6cb1f0;

    --accent: #6cb1f0;
    --accent-soft: rgba(108,177,240,0.14);
    --accent-strong: rgba(108,177,240,0.32);

    --sidebar-toggle-bg: #1b1e2a;
    --sidebar-toggle-border: #2a2e40;
    --sidebar-toggle-hover: #262a3a;
    --nav-active-bg: rgba(108,177,240,0.12);
    --nav-doc-active-bg: var(--accent);
    --nav-doc-active-fg: #0a0f17;
    /* Sidebar highlight colors: same treatment, distinct hue per list so the
       "Documents" (blue) and "On this page" (amber) selections read apart. */
    --nav-hl-doc: #6cb1f0;
    --nav-hl-doc-bg: rgba(108,177,240,0.14);
    --nav-hl-toc: #e6b450;
    --nav-hl-toc-bg: rgba(230,180,80,0.16);
    --scrollbar-thumb: #2a2e40;

    /* Prose ink colors. Dark-mode lifts of the light hues
       so rust / navy / olive / purple / fail / pass stay readable on ink. */
    --gc: #e8926a;
    --cc: #8eb4e3;
    --st: #b5cf78;
    --dy: #d2a4ef;
    --bad: #f09aaf;
    --ok: #b5cf78;

    /* Diagram (```diagram) box accent palette */
    --d-blue: #5aa2f0;
    --d-green: #56c98a;
    --d-orange: #e0a23c;
    --d-red: #e8666f;
    --d-purple: #b58cf0;
    --d-teal: #45c4c4;
    --d-gray: #9aa0b4;
}

[data-theme="light"] {
    --shadow-sm: 0 1px 2px rgba(16,24,40,0.06);
    --shadow-md: 0 8px 24px rgba(16,24,40,0.10);
    --shadow-lg: 0 24px 64px rgba(16,24,40,0.18);

    --bg-body: #f6f7fb;
    --bg-header: rgba(255,255,255,0.85);
    /* Apple-style "liquid glass" navbar (light) */
    --glass-bg: linear-gradient(180deg, rgba(255,255,255,0.78) 0%, rgba(245,247,251,0.55) 100%);
    --glass-tint: rgba(255,255,255,0.35);
    --glass-border: rgba(255,255,255,0.65);
    --glass-highlight: rgba(255,255,255,0.85);
    --glass-shadow: 0 10px 30px rgba(16,24,40,0.12);
    --glass-blur: 22px;
    --glass-filter: blur(18px) saturate(190%);
    /* Floating glass controls (light) -- transparent, the blur does the work. */
    --ctrl-bg: rgba(255,255,255,0.35);
    --ctrl-bg-hover: rgba(255,255,255,0.55);
    --ctrl-border: rgba(255,255,255,0.6);
    --ctrl-fg: #000000;
    --ctrl-shadow: 0 4px 18px rgba(16,24,40,0.10), inset 0 1px 0 rgba(255,255,255,0.8);
    --ctrl-shadow-hover: 0 8px 26px rgba(16,24,40,0.16), inset 0 1px 0 rgba(255,255,255,0.95);
    /* Light-catching rim gradient: brightest at the top-left/bottom-right
       corners, dimmer along the edges -- a refractive glass edge. */
    --glass-rim: linear-gradient(135deg, rgba(255,255,255,0.85) 0%, rgba(255,255,255,0.3) 16%, rgba(255,255,255,0) 42%);
    --bg-sidebar: #ffffff;
    --bg-content: #ffffff;
    --bg-code-block: #f4f5fa;
    --bg-code-inline: #eceef5;
    --bg-heading: transparent;
    --bg-table-even: #f7f8fc;
    --bg-table-head: #eef1f8;
    --bg-blockquote: #f4f6fb;
    --bg-search-input: #f1f2f8;
    --bg-search-overlay-inner: #ffffff;
    --bg-search-overlay-bg: rgba(16,24,40,0.28);
    --bg-sr-item-hover: #f1f3f9;
    --bg-sr-item-border: #ebeef5;
    --bg-highlight: #ffe9a8;

    --border-main: #e4e7f0;
    --border-header: #e0e3ee;
    --border-input: #d4d8e6;
    --border-table: #dde1ec;
    --border-code: #e4e7f0;

    --text-primary: #1f2433;
    --text-secondary: #5a6078;
    --text-muted: #8b90a8;
    --text-heading-h1: #1f6fc4;
    --text-heading-h2: #b25a30;
    --text-heading-h3: #8a7610;
    --text-heading-h4: #3d7a22;
    --text-code-inline: #b25a30;
    --text-link: #1f6fc4;
    --text-link-hover: #14508f;
    --text-strong: #11151f;
    --text-tab-active: #1f6fc4;
    --text-mark-fg: #6b4e00;
    --text-blockquote: #4a5066;
    --text-table-header: #1f6fc4;

    --accent: #1f6fc4;
    --accent-soft: rgba(31,111,196,0.10);
    --accent-strong: rgba(31,111,196,0.22);

    --sidebar-toggle-bg: #ffffff;
    --sidebar-toggle-border: #e0e3ee;
    --sidebar-toggle-hover: #eef1f8;
    --nav-active-bg: rgba(31,111,196,0.10);
    --nav-doc-active-bg: var(--accent);
    --nav-doc-active-fg: #ffffff;
    --nav-hl-doc: #1f6fc4;
    --nav-hl-doc-bg: rgba(31,111,196,0.12);
    --nav-hl-toc: #b8730f;
    --nav-hl-toc-bg: rgba(184,115,15,0.14);
    --scrollbar-thumb: #d0d4e2;

    /* Prose ink colors on cream paper. */
    --gc: #9a3412;
    --cc: #1d4e89;
    --st: #3f6212;
    --dy: #6b21a8;
    --bad: #9f1239;
    --ok: #3f6212;

    /* Diagram (```diagram) box accent palette (darker for light bg contrast) */
    --d-blue: #1f6fc4;
    --d-green: #2f8f52;
    --d-orange: #c1771f;
    --d-red: #d23f4a;
    --d-purple: #7d4fd0;
    --d-teal: #1f8a8a;
    --d-gray: #6a7187;
}

/* === Reset & base === */
*, *::before, *::after { box-sizing: border-box; margin: 0; padding: 0; }

html {
    color-scheme: dark;
    scroll-behavior: smooth;
    /* Honour the device safe-area (notch / home indicator) on iOS. */
    -webkit-text-size-adjust: 100%;
    text-size-adjust: 100%;
    /* Hide the browser's main page scrollbar (right + bottom) while keeping
       the page fully scrollable. Sidebars and code blocks scroll the same
       way, without a visible bar. Tables keep a thin one. */
    scrollbar-width: none;        /* Firefox */
    -ms-overflow-style: none;     /* legacy Edge/IE */
}
html::-webkit-scrollbar,
body::-webkit-scrollbar { width: 0; height: 0; display: none; }  /* WebKit/Blink */
[data-theme="light"] { color-scheme: light; }

body {
    /* - Nagesh N Nazare - */
    font-family: var(--font-sans);
    background: var(--bg-body);
    color: var(--text-primary);
    line-height: 1.7;
    font-size: 15.5px;
    -webkit-font-smoothing: antialiased;
    text-rendering: optimizeLegibility;
    transition: background 0.25s, color 0.25s;
    /* Never let wide code/tables push the whole page sideways on small screens. */
    overflow-x: hidden;
}

::selection { background: var(--accent-strong); }

/* === GitHub-style (Octicon) inline icons === */
.icon {
    display: inline-block;
    width: 16px;
    height: 16px;
    fill: currentColor;
    flex-shrink: 0;
    vertical-align: text-bottom;
    overflow: visible;
}

/* === Header bar (doc selector + search + theme toggle) ===
   The bar itself is fully transparent; the liquid-glass effect lives only on
   the individual floating controls inside it. */
.header-bar {
    background: transparent;
    border: none;
    box-shadow: none;
    position: fixed;
    top: 0;
    left: 0;
    right: 0;
    z-index: 100;
    height: var(--header-height);
    pointer-events: none;
}
/* Re-enable interaction for the actual controls (the bar is click-through). */
.header-inner > * { pointer-events: auto; }

.header-inner {
    display: flex;
    align-items: center;
    gap: 12px;
    padding: 0 18px;
    height: 100%;
    min-width: 0;
    position: relative;
}

/* iOS-style condensed title: hidden until the page is scrolled down. */
.nav-doc-title {
    position: absolute;
    left: 50%;
    right: auto;
    top: 50%;
    transform: translate(-50%, calc(-50% + 8px));
    max-width: min(60vw, 520px);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    /* Keep this perfectly in sync with .doc-select so the title looks identical
       whether it is shown in the picker or floating in the condensed navbar. */
    font-weight: 600;
    font-size: 13px;
    letter-spacing: -0.01em;
    color: var(--ctrl-fg);
    background: var(--ctrl-bg);
    border: 1px solid var(--ctrl-border);
    box-shadow: var(--ctrl-shadow);
    -webkit-backdrop-filter: var(--glass-filter);
    backdrop-filter: var(--glass-filter);
    padding: 7px 18px;
    border-radius: 999px;
    opacity: 0;
    pointer-events: none;
    transition: opacity 0.4s cubic-bezier(0.32,0.72,0,1), transform 0.4s cubic-bezier(0.32,0.72,0,1);
}

/* Smoothly fade/lift the menu items in and out as the bar condenses. */
.brand-name, .doc-selector, .search-widget {
    transition: opacity 0.4s cubic-bezier(0.32,0.72,0,1), transform 0.4s cubic-bezier(0.32,0.72,0,1);
}

/* Apple-style entrance for the navbar controls when the page first loads:
   a soft fade with a gentle scale-up (no sliding). `backwards` keeps them
   hidden during their delay but reverts to normal afterwards so the condense
   transitions above keep working. */
@keyframes nav-pop-in {
    from { opacity: 0; transform: scale(0.94); }
    to   { opacity: 1; transform: none; }
}
.brand, .doc-selector, .search-widget {
    animation: nav-pop-in 0.6s cubic-bezier(0.32, 0.72, 0, 1) backwards;
}
.brand         { animation-delay: 0.04s; }
.doc-selector  { animation-delay: 0.10s; }
.search-widget { animation-delay: 0.16s; }

@media (prefers-reduced-motion: reduce) {
    .brand, .doc-selector, .search-widget { animation: none; }
}

/* Condensed: keep the sidebar toggle icon, drop the back button, collection
   name + menu items, and reveal the centered document title. */
body.nav-condensed .nav-back,
body.nav-condensed .brand-name,
body.nav-condensed .doc-selector,
body.nav-condensed .search-widget {
    opacity: 0;
    transform: translateY(-8px);
    pointer-events: none;
}
body.nav-condensed .nav-doc-title {
    opacity: 1;
    transform: translate(-50%, -50%);
    pointer-events: auto;
}

.brand {
    display: flex;
    align-items: center;
    gap: 10px;
    font-weight: 700;
    font-size: 14px;
    letter-spacing: -0.01em;
    color: var(--text-primary);
    white-space: nowrap;
    flex-shrink: 0;
    margin-right: 2px;
}
/* The document title is the dominant element of the navbar. */
.brand-name {
    font-size: 18px;
    font-weight: 800;
    letter-spacing: -0.02em;
    /*text-transform: capitalize;*/
    color: var(--accent);
    background: linear-gradient(180deg, var(--text-link-hover), var(--accent));
    -webkit-background-clip: text;
    background-clip: text;
    -webkit-text-fill-color: transparent;
}
.doc-selector {
    display: flex;
    align-items: center;
    gap: 8px;
    min-width: 0;
    flex-shrink: 1;
    /* Sit at the very right end of the navbar, after the button cluster. */
    order: 10;
}

.doc-selector-label {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    font-size: 11px;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 1px;
    color: var(--text-muted);
    white-space: nowrap;
    flex-shrink: 0;
}
.doc-selector-label .icon { width: 14px; height: 14px; }

.doc-select {
    background: var(--ctrl-bg);
    border: 1px solid var(--ctrl-border);
    box-shadow: var(--ctrl-shadow);
    -webkit-backdrop-filter: var(--glass-filter);
    backdrop-filter: var(--glass-filter);
    color: var(--ctrl-fg);
    font-family: inherit;
    font-size: 13px;
    font-weight: 600;
    /* Match the 36px height of the navbar icon buttons exactly. */
    box-sizing: border-box;
    height: 36px;
    padding: 0 30px 0 14px;
    border-radius: 999px;
    outline: none;
    cursor: pointer;
    min-width: 160px;
    max-width: min(420px, 42vw);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    /* Transition only background-color (not the `background` shorthand) so the
       chevron icon never fades/slides on hover. Apple-style easing. */
    transition: border-color 0.3s ease, background-color 0.3s cubic-bezier(0.32,0.72,0,1), color 0.25s ease, box-shadow 0.3s cubic-bezier(0.32,0.72,0,1), transform 0.3s cubic-bezier(0.32,0.72,0,1);
    appearance: none;
    background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='12' height='12' viewBox='0 0 12 12'%3E%3Cpath fill='%23888' d='M3 4.5L6 7.5L9 4.5'/%3E%3C/svg%3E");
    background-repeat: no-repeat;
    background-position: right 12px center;
}

.doc-select:hover {
    background-color: var(--ctrl-bg-hover);
    box-shadow: var(--ctrl-shadow-hover);
    transform: scale(1.02);
}
.doc-select:active { transform: scale(0.98); }
.doc-select:focus { border-color: var(--accent); }

/* === Floating circular icon buttons (Apple-style) ===
   The title/sidebar toggle, theme toggle and search button share one identical
   look so every navbar icon matches. */
.brand-toggle,
.nav-back,
.theme-toggle,
.search-toggle,
.toc-toggle,
.doc-nav {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    /* A 36px-tall pill: with no label it stays square (=> circle via the big
       radius); on hover it grows to fit the text label. */
    min-width: 36px;
    height: 36px;
    padding: 0;
    border-radius: 999px;
    background: var(--ctrl-bg);
    border: 1px solid var(--ctrl-border);
    box-shadow: var(--ctrl-shadow);
    -webkit-backdrop-filter: var(--glass-filter);
    backdrop-filter: var(--glass-filter);
    color: var(--ctrl-fg);
    cursor: pointer;
    font-size: 16px;
    flex-shrink: 0;
    position: relative;
    /* Apple-style easing: gentle, no overshoot. */
    transition: background 0.3s cubic-bezier(0.32,0.72,0,1), color 0.2s ease, border-color 0.3s ease, box-shadow 0.3s cubic-bezier(0.32,0.72,0,1), transform 0.3s cubic-bezier(0.32,0.72,0,1), opacity 0.2s ease, padding 0.34s cubic-bezier(0.32,0.72,0,1);
}
/* Refractive liquid-glass rim: a bright, light-catching highlight that traces
   the edges and corners of each button. Built as a gradient "border" using the
   mask-compositing trick so only the 1px ring is painted. */
.brand-toggle::after,
.nav-back::after,
.theme-toggle::after,
.search-toggle::after,
.toc-toggle::after,
.doc-nav::after {
    content: "";
    position: absolute;
    inset: 0;
    border-radius: inherit;
    padding: 1px;
    background: var(--glass-rim);
    -webkit-mask: linear-gradient(#000 0 0) content-box, linear-gradient(#000 0 0);
            mask: linear-gradient(#000 0 0) content-box, linear-gradient(#000 0 0);
    -webkit-mask-composite: xor;
            mask-composite: exclude;
    pointer-events: none;
    opacity: 0.7;
    transition: opacity 0.3s cubic-bezier(0.32,0.72,0,1);
}
.brand-toggle:hover::after,
.nav-back:hover::after,
.theme-toggle:hover::after,
.search-toggle:hover::after,
.toc-toggle:hover::after,
.doc-nav:hover::after { opacity: 0.95; }
.brand-toggle:hover,
.nav-back:hover,
.theme-toggle:hover,
.search-toggle:hover,
.toc-toggle:hover,
.doc-nav:hover {
    background: var(--ctrl-bg-hover);
    color: var(--accent);
    box-shadow: var(--ctrl-shadow-hover);
}
/* Hover-to-expand pill: only buttons that actually contain a .btn-label child
   widen on hover. Removing the <span class="btn-label"> from a button's markup
   disables its expansion while keeping all of this styling intact. */
.brand-toggle:has(.btn-label):hover,
.nav-back:has(.btn-label):hover,
.theme-toggle:has(.btn-label):hover,
.search-toggle:has(.btn-label):hover,
.toc-toggle:has(.btn-label):hover,
.doc-nav:has(.btn-label):hover {
    padding: 0 14px;
}
.brand-toggle:active,
.nav-back:active,
.theme-toggle:active,
.search-toggle:active,
.toc-toggle:active,
.doc-nav:active { transform: scale(0.94); }
.brand-toggle .icon,
.nav-back .icon,
.theme-toggle .icon,
.search-toggle .icon,
.toc-toggle .icon,
.doc-nav .icon { width: 17px; height: 17px; }
/* The brand icon follows the button's theme-aware color instead of a fixed blue. */
.brand-toggle .brand-icon {
    width: 18px;
    height: 18px;
    color: var(--accent);
    fill: currentColor;
}
.brand-toggle:hover .brand-icon { color: var(--text-link-hover); }

/* === Hover-to-expand button labels === */
.btn-label {
    display: inline-block;
    max-width: 0;
    opacity: 0;
    margin-left: 0;
    overflow: hidden;
    white-space: nowrap;
    font-family: var(--font-sans);
    font-size: 13px;
    font-weight: 600;
    letter-spacing: -0.01em;
    line-height: 1;
    transition: max-width 0.36s cubic-bezier(0.32,0.72,0,1),
                opacity 0.28s ease,
                margin-left 0.36s cubic-bezier(0.32,0.72,0,1);
}
.brand-toggle:hover .btn-label,
.nav-back:hover .btn-label,
.theme-toggle:hover .btn-label,
.search-toggle:hover .btn-label,
.toc-toggle:hover .btn-label,
.doc-nav:hover .btn-label {
    max-width: 120px;
    opacity: 1;
    margin-left: 8px;
}
@media (prefers-reduced-motion: reduce) {
    .btn-label { transition: none; }
}

/* Navbar button groups: prev/next live in their own wrapper, the search/theme/
   TOC tools in another, so the two clusters are visually distinct. */
.nav-btn-group {
    display: inline-flex;
    align-items: center;
    gap: 8px;
}

/* === Code color-scheme picker (dropdown) === */
.scheme-picker { position: relative; display: inline-flex; }
.scheme-menu {
    position: absolute;
    top: calc(100% + 10px);
    right: 0;
    z-index: 1200;
    min-width: 194px;
    padding: 6px;
    border-radius: 14px;
    background: var(--glass-bg);
    -webkit-backdrop-filter: var(--glass-filter);
    backdrop-filter: var(--glass-filter);
    border: 1px solid var(--glass-border);
    box-shadow: var(--glass-shadow);
    opacity: 0;
    visibility: hidden;
    transform: translateY(-6px) scale(0.97);
    transform-origin: top right;
    transition: opacity 0.2s ease, transform 0.24s cubic-bezier(0.32,0.72,0,1), visibility 0.2s;
}
.scheme-menu.open { opacity: 1; visibility: visible; transform: translateY(0) scale(1); }
.font-menu { min-width: 220px; }
.font-toggle-mark {
    font-family: Palatino, "Palatino Linotype", Georgia, serif;
    font-size: 15px;
    font-weight: 600;
    letter-spacing: -0.04em;
    line-height: 1;
}
/* Size stepper lives inside the font menu, not in the navbar. */
.font-size-row {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    margin: 0 4px 6px;
    padding: 2px 4px 8px;
    border-bottom: 1px solid var(--glass-border);
}
.font-size-row .scheme-menu-title { padding: 4px 6px; }
.font-size-ctrl {
    position: relative;
    display: inline-flex;
    align-items: stretch;
    height: 28px;
    border-radius: 999px;
    background: var(--ctrl-bg);
    border: 1px solid var(--ctrl-border);
    box-shadow: var(--ctrl-shadow);
    -webkit-backdrop-filter: var(--glass-filter);
    backdrop-filter: var(--glass-filter);
    overflow: hidden;
    flex-shrink: 0;
    transition: background 0.3s cubic-bezier(0.32,0.72,0,1), box-shadow 0.3s cubic-bezier(0.32,0.72,0,1);
}
.font-size-ctrl::after {
    content: "";
    position: absolute;
    inset: 0;
    border-radius: inherit;
    padding: 1px;
    background: var(--glass-rim);
    -webkit-mask: linear-gradient(#000 0 0) content-box, linear-gradient(#000 0 0);
            mask: linear-gradient(#000 0 0) content-box, linear-gradient(#000 0 0);
    -webkit-mask-composite: xor;
            mask-composite: exclude;
    pointer-events: none;
    opacity: 0.7;
    z-index: 1;
    transition: opacity 0.3s cubic-bezier(0.32,0.72,0,1);
}
.font-size-ctrl:hover {
    background: var(--ctrl-bg-hover);
    box-shadow: var(--ctrl-shadow-hover);
}
.font-size-ctrl:hover::after { opacity: 0.95; }
.font-size-ctrl button {
    appearance: none;
    -webkit-appearance: none;
    border: none;
    background: transparent;
    color: var(--ctrl-fg);
    font-family: var(--font-sans);
    cursor: pointer;
    padding: 0 10px;
    line-height: 1;
}
.font-size-ctrl button + button {
    box-shadow: inset 1px 0 0 var(--ctrl-border);
}
.font-size-ctrl button:hover:not(:disabled) { background: var(--ctrl-bg-hover); }
.font-size-ctrl button:disabled { opacity: 0.35; cursor: default; }
.font-size-ctrl .font-size-step { font-size: 15px; font-weight: 600; }
.font-scale-label {
    min-width: 2.8em;
    padding: 0 2px;
    font-size: 11px;
    font-weight: 600;
    font-variant-numeric: tabular-nums;
    color: var(--text-secondary);
}
.scheme-menu-title {
    font-size: 10.5px;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 0.7px;
    color: var(--text-muted);
    padding: 6px 10px 4px;
}
.scheme-item {
    display: flex;
    align-items: center;
    gap: 10px;
    width: 100%;
    padding: 8px 10px;
    border: none;
    background: transparent;
    border-radius: 9px;
    color: var(--text-secondary);
    font-family: var(--font-sans);
    font-size: 13.5px;
    font-weight: 500;
    text-align: left;
    cursor: pointer;
    transition: background 0.16s ease, color 0.16s ease;
}
.scheme-item:hover { background: var(--nav-active-bg); color: var(--text-primary); }
.scheme-item .swatch {
    width: 22px;
    height: 16px;
    border-radius: 5px;
    flex-shrink: 0;
    border: 1px solid rgba(127,127,127,0.35);
    display: inline-flex;
    overflow: hidden;
}
.scheme-item .swatch i { flex: 1; height: 100%; display: block; }
.scheme-item .scheme-name { flex: 1; }
.scheme-item .scheme-check {
    width: 15px; height: 15px; flex-shrink: 0; opacity: 0;
    color: var(--accent);
}
.scheme-item.active { color: var(--text-primary); font-weight: 600; }
.scheme-item.active .scheme-check { opacity: 1; }

/* History-back and the prev/next buttons dim + disable when there is nowhere
   to go (start/end of the collection, or no navigation history yet). */
.nav-back:disabled,
.doc-nav:disabled {
    opacity: 0.32;
    cursor: default;
    pointer-events: none;
    box-shadow: var(--ctrl-shadow);
    transform: none;
}

/* The brand/sidebar toggle icon carries the brand accent color. It stays a
   fixed circular branding mark and does NOT expand into a labelled pill. */
.brand-toggle { color: var(--ctrl-fg); }
.brand-toggle:hover { color: var(--text-link-hover); padding: 0; }

/* === Search widget === */
.search-widget {
    padding: 0;
    display: flex;
    align-items: center;
    gap: 14px;          /* larger gap separates the two button groups */
    flex-shrink: 0;
    /* Push the button cluster (and the doc selector after it) to the right. */
    margin-left: auto;
}

.search-kbd {
    color: var(--ctrl-fg);
    font-size: 11px;
    font-family: var(--font-mono);
    background: var(--ctrl-bg);
    border: 1px solid var(--ctrl-border);
    box-shadow: var(--ctrl-shadow);
    -webkit-backdrop-filter: var(--glass-filter);
    backdrop-filter: var(--glass-filter);
    border-radius: 999px;
    padding: 3px 9px;
    line-height: 1.4;
}

/* === Search results panel === */
.search-results {
    display: none;
    position: fixed;
    top: 0; left: 0; right: 0; bottom: 0;
    z-index: 200;
    background: var(--bg-search-overlay-bg);
}

.search-results.open { display: flex; justify-content: center; padding-top: 60px; }

.search-results-inner {
    background: var(--bg-search-overlay-inner);
    border: 1px solid var(--border-header);
    border-radius: 8px;
    width: min(940px, 94vw);
    max-height: 70vh;
    display: flex;
    flex-direction: column;
    box-shadow: 0 16px 48px rgba(0,0,0,0.5);
    transition: background 0.25s, border-color 0.25s;
}

/* Two-column body: results list on the left, live preview on the right. */
.sr-panes {
    display: flex;
    flex: 1;
    min-height: 0;
}

.sr-header {
    padding: 12px 16px;
    border-bottom: 1px solid var(--border-input);
    display: flex;
    align-items: center;
    gap: 10px;
    flex-shrink: 0;
}

.sr-header input {
    flex: 1;
    background: var(--bg-body);
    border: 1px solid var(--border-input);
    color: var(--text-primary);
    font-family: inherit;
    font-size: 14px;
    padding: 8px 12px;
    border-radius: 4px;
    outline: none;
    transition: background 0.25s, border-color 0.25s, color 0.25s;
}
.sr-header input:focus { border-color: var(--text-tab-active); }
.sr-header input::placeholder { color: var(--text-muted); }

.sr-count {
    color: var(--text-muted);
    font-size: 12px;
    white-space: nowrap;
    flex-shrink: 0;
}

.sr-body {
    overflow-y: auto;
    flex: 0 0 44%;
    padding: 4px 0;
    border-right: 1px solid var(--border-input);
}

/* Live preview pane: shows surrounding context for the active result. */
.sr-preview {
    flex: 1 1 56%;
    overflow-y: auto;
    padding: 16px 18px;
    min-width: 0;
}
.sr-pv-doc {
    font-size: 11px;
    font-weight: 700;
    letter-spacing: 0.02em;
    text-transform: uppercase;
    color: var(--text-tab-active);
    margin-bottom: 6px;
}
.sr-pv-head {
    font-size: 15px;
    font-weight: 600;
    color: var(--text-heading-h2);
    margin-bottom: 12px;
    line-height: 1.35;
}

/* The preview renders real document markup. Neutralise the heavy .tab-content
   container chrome (it's meant to be a full page panel) but keep all the
   descendant styling (code, lists, tables, emphasis) intact. */
.sr-preview .tab-content.sr-pv-render {
    display: block;
    max-width: none;
    margin: 0;
    padding: 0;
    background: none;
    border: none;
    border-radius: 0;
    box-shadow: none;
    animation: none;
    font-size: 13.5px;
    color: var(--text-secondary);
}
.sr-pv-render > :first-child { margin-top: 0; }
.sr-pv-render > :last-child { margin-bottom: 0; }
/* Non-matched context blocks are dimmed so the hit stands out. */
.sr-pv-render > *:not(.sr-pv-hit) { opacity: 0.5; }
.sr-pv-render .sr-pv-hit {
    position: relative;
    padding-left: 12px;
}
.sr-pv-render .sr-pv-hit::before {
    content: '';
    position: absolute;
    left: 0; top: 2px; bottom: 2px;
    width: 3px;
    border-radius: 2px;
    background: var(--accent);
}
.sr-pv-render h1, .sr-pv-render h2, .sr-pv-render h3,
.sr-pv-render h4, .sr-pv-render h5, .sr-pv-render h6 {
    font-size: 15px;
    margin: 6px 0;
}
.sr-pv-render pre { margin: 8px 0; font-size: 12px; }
.sr-pv-render p, .sr-pv-render li { font-size: 13.5px; }
/* Interactive/hover affordances copied in from the source are inert here. */
.sr-pv-render .heading-anchor,
.sr-pv-render .heading-bookmark,
.sr-pv-render .code-copy-btn,
.sr-pv-render .code-lang-label { display: none !important; }
.sr-preview mark {
    background: var(--bg-highlight);
    color: var(--text-mark-fg);
    border-radius: 2px;
    padding: 0 2px;
    font-weight: 600;
}

@media (max-width: 720px) {
    .sr-preview { display: none; }
    .sr-body { flex: 1; border-right: none; }
}

.sr-empty {
    color: var(--text-muted);
    text-align: center;
    padding: 32px 16px;
    font-size: 14px;
}

.sr-item {
    padding: 8px 16px;
    cursor: pointer;
    border-bottom: 1px solid var(--bg-sr-item-border);
    transition: background 0.1s;
}
.sr-item:hover, .sr-item.sr-active { background: var(--bg-sr-item-hover); }

.sr-item-tab {
    font-size: 11px;
    font-weight: 600;
    color: var(--text-tab-active);
    margin-bottom: 2px;
}

.sr-item-heading {
    font-size: 12px;
    color: var(--text-heading-h2);
    margin-bottom: 3px;
}

.sr-item-snippet {
    font-size: 13px;
    color: var(--text-secondary);
    line-height: 1.45;
    overflow: hidden;
    display: -webkit-box;
    -webkit-line-clamp: 2;
    -webkit-box-orient: vertical;
}

.sr-item-snippet mark, .search-highlight {
    background: var(--bg-highlight);
    color: var(--text-mark-fg);
    border-radius: 2px;
    padding: 0 1px;
}

/* === Page layout: sidebar + content === */
.page-layout {
    display: flex;
    min-height: 100vh;
}

/* === Sidebar nav (Left) & TOC (Right) ===
   The sidebars span the full viewport height so their backgrounds meet the navbar
   seamlessly. */
.sidebar-nav,
.toc-sidebar {
    width: var(--sidebar-width);
    min-width: var(--sidebar-width);
    /* Same glass fill and blur as the theme button. Square, with no rim
       line of its own — the button's 1px ring reads as a stripe on a pane. */
    border-radius: 0;
    background: var(--ctrl-bg);
    border: none;
    box-shadow: var(--ctrl-shadow);
    -webkit-backdrop-filter: var(--glass-filter);
    backdrop-filter: var(--glass-filter);
    position: sticky;
    top: 0;
    height: 100vh;
    padding-top: var(--header-height);
    overflow-y: auto;
    overflow-x: hidden;
    flex-shrink: 0;
    transition: width 0.2s, min-width 0.2s, padding 0.2s, opacity 0.2s, background 0.25s, border-color 0.25s, box-shadow 0.25s;
    z-index: 50;
    scrollbar-width: none;
    -ms-overflow-style: none;
}
.sidebar-nav::-webkit-scrollbar,
.toc-sidebar::-webkit-scrollbar { width: 0; height: 0; display: none; }

.sidebar-nav.collapsed {
    width: 0;
    min-width: 0;
    padding: 0;
    opacity: 0;
    pointer-events: none;
}

.toc-sidebar.collapsed {
    width: 0;
    min-width: 0;
    padding: 0;
    opacity: 0;
    pointer-events: none;
}

.nav-title {
    display: flex;
    align-items: center;
    gap: 7px;
    font-size: 10px;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 1.2px;
    color: var(--text-muted);
    padding: 14px 14px 6px;
}
.nav-title .icon { width: 13px; height: 13px; opacity: 0.85; }

/* Directory Tree Structure Styling */
.nav-dir-item {
    list-style: none;
    margin: 4px 0;
}
.nav-dir-header {
    display: flex;
    align-items: center;
    gap: 6px;
    padding: 5px 8px;
    color: var(--text-secondary);
    font-size: 12.5px;
    font-weight: 600;
    cursor: pointer;
    border-radius: 0;
    user-select: none;
    transition: background 0.3s cubic-bezier(0.32,0.72,0,1), color 0.2s ease;
}
.nav-dir-header:hover {
    color: var(--accent);
    background: var(--ctrl-bg-hover);
}
.nav-dir-header .chevron-icon {
    width: 14px;
    height: 14px;
    opacity: 0.7;
    transition: transform 0.2s ease;
}
.nav-dir-header .folder-icon {
    width: 15px;
    height: 15px;
    color: var(--accent);
}
.nav-dir-children {
    list-style: none;
    margin-left: 12px;
    padding-left: 6px;
    border-left: 1px dashed var(--border-main);
}
.nav-dir-item:not(.expanded) > .nav-dir-children {
    display: none;
}
.nav-dir-item.expanded > .nav-dir-header .chevron-icon {
    transform: rotate(90deg);
}

.nav-list {
    list-style: none;
    padding: 0 6px 16px;
    margin: 0;
}

/* Apple-style fade-in for the navigation entries each time a sidebar opens. */
@keyframes nav-item-in {
    from { opacity: 0; transform: scale(0.98); }
    to   { opacity: 1; transform: none; }
}
/* Both sidebars share the exact same entrance. The left "Documents" tree nests
   its file entries inside .nav-dir-children (not .nav-list), so it must be
   covered too -- otherwise nested items wouldn't animate and the two sidebars
   would look mismatched. */
.sidebar-nav:not(.collapsed) .nav-list > li,
.sidebar-nav:not(.collapsed) .nav-dir-children > li,
.toc-sidebar:not(.collapsed) .nav-list > li {
    animation: nav-item-in 0.4s cubic-bezier(0.32, 0.72, 0, 1) backwards;
}
.nav-list > li:nth-child(1), .nav-dir-children > li:nth-child(1) { animation-delay: 0.02s; }
.nav-list > li:nth-child(2), .nav-dir-children > li:nth-child(2) { animation-delay: 0.05s; }
.nav-list > li:nth-child(3), .nav-dir-children > li:nth-child(3) { animation-delay: 0.08s; }
.nav-list > li:nth-child(4), .nav-dir-children > li:nth-child(4) { animation-delay: 0.11s; }
.nav-list > li:nth-child(5), .nav-dir-children > li:nth-child(5) { animation-delay: 0.14s; }
.nav-list > li:nth-child(6), .nav-dir-children > li:nth-child(6) { animation-delay: 0.17s; }
.nav-list > li:nth-child(n+7), .nav-dir-children > li:nth-child(n+7) { animation-delay: 0.2s; }
@media (prefers-reduced-motion: reduce) {
    .sidebar-nav:not(.collapsed) .nav-list > li,
    .sidebar-nav:not(.collapsed) .nav-dir-children > li,
    .toc-sidebar:not(.collapsed) .nav-list > li { animation: none; }
}

.nav-list a {
    display: block;
    padding: 3px 10px;
    color: var(--text-secondary);
    text-decoration: none;
    font-size: 12px;
    line-height: 1.5;
    border-radius: 0;
    border-left: none;
    transition: color 0.2s ease, background 0.3s cubic-bezier(0.32,0.72,0,1);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
}

.nav-list a:hover {
    color: var(--accent);
    background: var(--ctrl-bg-hover);
}

/* "On this page" (TOC): nested list with a dashed vertical guide per indent
   level, mirroring the "Documents" sidebar tree. Deeper headings sit inside a
   .toc-sub whose dashed left border draws the indent line; empty ones vanish. */
.toc-sidebar .toc-sub {
    list-style: none;
    margin: 0 0 0 12px;
    padding-left: 8px;
    border-left: 1px dashed var(--border-main);
}
.toc-sidebar .toc-sub:empty { display: none; }
/* Indentation now comes from the nested lists, so keep each row's own text
   padding uniform (the per-level padding is only used in the flat doc list). */
.toc-sidebar .nav-list .nav-h1,
.toc-sidebar .nav-list .nav-h2,
.toc-sidebar .nav-list .nav-h3,
.toc-sidebar .nav-list .nav-h4 { padding-left: 8px; }

/* "On this page" (TOC) active heading — themed accent (orange/yellow on the
   Default theme; each other theme supplies its own matching hue). */
#navList a.nav-active,
#navList a.nav-active:hover {
    color: var(--accent);
    background: var(--ctrl-bg-hover);
    border-radius: 0;
}

.nav-list .nav-h1 { padding-left: 10px; font-weight: 600; color: var(--text-secondary); margin-top: 6px; }
.nav-list .nav-h2 { padding-left: 20px; }
.nav-list .nav-h3 { padding-left: 30px; font-size: 11px; }
.nav-list .nav-h4 { padding-left: 40px; font-size: 11px; color: var(--text-muted); }

/* Active document — identical highlight treatment to the TOC, but a distinct
   (blue) hue so the two sidebars are easy to tell apart. */
#docList a.nav-doc-active,
#docList a.nav-doc-active:hover {
    color: var(--accent);
    background: var(--ctrl-bg-hover);
    border-radius: 0;
    font-weight: 600;
}

.sidebar-section + .sidebar-section {
    border-top: 1px solid var(--border-main);
}

/* === Tab content === */
.content-area {
    flex: 1;
    min-width: 0;
    padding: calc(var(--header-height) + 28px) 40px 80px;
}

.tab-content {
    display: none;
    font-size: calc(1em * var(--font-scale, 1));
    max-width: var(--content-max);
    margin: 0 auto;
    background: var(--bg-content);
    border: 1px solid var(--border-main);
    border-radius: var(--radius-lg);
    padding: 40px 48px 56px;
    box-shadow: var(--shadow-sm);
    transition: background 0.25s, border-color 0.25s;
}
.tab-content.active { display: block; animation: fade-in 0.45s cubic-bezier(0.32, 0.72, 0, 1); }

@keyframes fade-in {
    from { opacity: 0; transform: scale(0.99); }
    to   { opacity: 1; transform: none; }
}

/* === Reading progress bar (top of viewport) === */
.read-progress {
    position: fixed;
    top: 0; left: 0;
    height: 2px;
    width: 0;
    background: linear-gradient(90deg, var(--accent), var(--text-link-hover));
    z-index: 120;
    pointer-events: none;
    /* width is set imperatively; keep the easing tiny so it tracks the scroll. */
    transition: width 0.08s linear;
}

/* === Skip-to-content (keyboard / screen-reader) === */
.skip-link {
    position: fixed;
    top: 8px;
    left: 50%;
    transform: translateX(-50%) translateY(-150%);
    z-index: 300;
    background: var(--accent);
    color: var(--nav-doc-active-fg);
    font-weight: 700;
    font-size: 13px;
    padding: 8px 16px;
    border-radius: 999px;
    text-decoration: none;
    transition: transform 0.2s ease;
}
.skip-link:focus { transform: translateX(-50%) translateY(0); }

/* === Doc meta line (breadcrumb + reading time) === */
.doc-meta {
    display: flex;
    align-items: center;
    flex-wrap: wrap;
    gap: 8px 12px;
    margin-bottom: 22px;
    font-size: 12px;
    color: var(--text-muted);
}
.doc-breadcrumb { display: inline-flex; align-items: center; gap: 6px; min-width: 0; }
.doc-breadcrumb .crumb-sep { opacity: 0.5; }
.doc-reading-time {
    display: inline-flex;
    align-items: center;
    gap: 5px;
    margin-left: auto;
    white-space: nowrap;
}
.doc-reading-time .icon { width: 13px; height: 13px; }

/* Per-document tools (Copy as Markdown / Raw view) in the meta line. Icon
   buttons that share the navbar's liquid-glass control styling. */
.doc-tools { display: inline-flex; align-items: center; gap: 6px; }
.doc-tool-btn {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    width: 28px;
    height: 28px;
    padding: 0;
    color: var(--ctrl-fg);
    background: var(--ctrl-bg);
    border: 1px solid var(--ctrl-border);
    box-shadow: var(--ctrl-shadow);
    -webkit-backdrop-filter: var(--glass-filter);
    backdrop-filter: var(--glass-filter);
    border-radius: 50%;
    cursor: pointer;
    transition: color 0.15s, background 0.15s, border-color 0.15s, box-shadow 0.15s, transform 0.15s;
}
.doc-tool-btn:hover { color: var(--accent); background: var(--ctrl-bg-hover); box-shadow: var(--ctrl-shadow-hover); }
.doc-tool-btn:active { transform: scale(0.94); }
.doc-tool-btn.active { color: var(--accent); border-color: var(--accent); }
.doc-tool-btn.copied { color: var(--text-heading-h4); border-color: var(--text-heading-h4); }
.doc-tool-btn .icon { width: 15px; height: 15px; }
/* The copy/check glyphs are solid shapes that fill their viewBox, so at 15px
   they read visually larger than the thin-stroked "raw view" (<>) icon beside
   them. Nudge them down a touch so all doc-tool icons look the same size. */
.doc-tool-btn.copy-md .icon { width: 13px; height: 13px; }

/* Raw Markdown view: hide the rendered content, keep meta + raw <pre>. */
.tab-content.raw-mode > :not(.doc-meta):not(.doc-raw) { display: none !important; }
.doc-raw { white-space: pre; }
.doc-raw code { color: var(--text-primary); }

/* === Collapsible sections (build-time <details>, native folding) === */
.tab-content details.sec-fold { margin: 0; }
.tab-content .sec-summary {
    display: block;
    list-style: none;
    cursor: pointer;
    position: relative;
    outline: none;
}
.tab-content .sec-summary::-webkit-details-marker { display: none; }
.tab-content .sec-summary > h2 { margin-top: 26px; }
.tab-content details.sec-fold:first-of-type .sec-summary > h2 { margin-top: 4px; }
/* Disclosure caret sitting in the left margin of the heading. */
.tab-content .sec-summary::before {
    content: "";
    position: absolute;
    left: -20px;
    top: 1.15em;
    width: 6px;
    height: 6px;
    border-right: 2px solid var(--text-muted);
    border-bottom: 2px solid var(--text-muted);
    transform: rotate(-45deg);
    opacity: 0;
    transition: transform 0.2s ease, opacity 0.15s ease;
}
.tab-content .sec-summary:hover::before,
.tab-content details:not([open]) > .sec-summary::before { opacity: 0.85; }
.tab-content details[open] > .sec-summary::before { transform: rotate(45deg); }
.tab-content details:not([open]) > .sec-summary > h2 { border-bottom-style: dashed; opacity: 0.9; }

/* === Anchored line numbers + line highlight (CSS gutter, no runtime JS) === */
.tab-content pre code.has-linenos { display: inline-block; counter-reset: cl-ln; }
.tab-content code.has-linenos .cl {
    display: block;
    counter-increment: cl-ln;
    position: relative;
    padding-left: 3.4em;
    scroll-margin-top: calc(var(--header-height) + 24px);
    /* Blank source lines have no in-flow content (the line number is absolutely
       positioned), so without a floor they collapse to zero height and their
       number overlaps the next line's. Reserve exactly one line box. */
    min-height: 1.55em;
}
.tab-content code.has-linenos .lnr {
    position: absolute;
    left: 0;
    width: 2.6em;
    text-align: right;
    color: var(--text-muted);
    opacity: 0.45;
    -webkit-user-select: none;
    user-select: none;
    text-decoration: none;
    border: none;
    cursor: pointer;
}
.tab-content code.has-linenos .lnr::before { content: counter(cl-ln); }
.tab-content code.has-linenos .lnr:hover { opacity: 1; color: var(--accent); }
.tab-content code.has-linenos .cl:target,
.tab-content code.has-linenos .cl.line-active {
    background: var(--bg-code-inline);
    box-shadow: inset 3px 0 0 var(--accent);
    border-radius: 2px;
}
.tab-content code.has-linenos .cl.line-active .lnr { opacity: 1; color: var(--accent); }

/* === "g + number" quick document jump badge === */
.gjump-badge {
    position: fixed;
    bottom: 24px;
    left: 50%;
    transform: translateX(-50%) translateY(12px);
    display: inline-flex;
    align-items: center;
    gap: 8px;
    font-family: var(--font-mono);
    font-size: 13px;
    font-weight: 600;
    color: var(--ctrl-fg);
    background: var(--ctrl-bg);
    border: 1px solid var(--ctrl-border);
    box-shadow: var(--ctrl-shadow);
    padding: 8px 14px;
    border-radius: 999px;
    z-index: 200;
    opacity: 0;
    visibility: hidden;
    pointer-events: none;
    transition: opacity 0.18s ease, transform 0.18s ease, visibility 0s linear 0.18s;
}
.gjump-badge.show {
    opacity: 1;
    visibility: visible;
    transform: translateX(-50%);
    -webkit-backdrop-filter: var(--glass-filter);
    backdrop-filter: var(--glass-filter);
    transition: opacity 0.18s ease, transform 0.18s ease, visibility 0s;
}
.gjump-badge .gjump-label { color: var(--text-muted); font-family: var(--font-sans); font-weight: 700; text-transform: uppercase; letter-spacing: 1px; font-size: 10px; }

/* === Back-to-top floating button === */
.to-top {
    position: fixed;
    left: 50%;
    bottom: max(18px, env(safe-area-inset-bottom));
    top: auto;
    width: 40px;
    height: 40px;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    border-radius: 50%;
    background: var(--ctrl-bg);
    border: 1px solid var(--ctrl-border);
    box-shadow: var(--ctrl-shadow);
    color: var(--ctrl-fg);
    cursor: pointer;
    z-index: 110;
    opacity: 0;
    /* visibility (delayed to after the fade) fully removes the button when
       hidden. Without it the backdrop-filter keeps painting a faint glass
       circle at opacity:0, so the button never appears to disappear when you
       scroll back to the top. The filter itself only lives on .show. */
    visibility: hidden;
    transform: translateX(-50%) translateY(12px) scale(0.9);
    pointer-events: none;
    transition: opacity 0.3s cubic-bezier(0.32,0.72,0,1), transform 0.3s cubic-bezier(0.32,0.72,0,1), visibility 0s linear 0.3s, color 0.2s, background 0.2s;
}
.to-top.show {
    opacity: 1;
    visibility: visible;
    transform: translateX(-50%);
    pointer-events: auto;
    -webkit-backdrop-filter: var(--glass-filter);
    backdrop-filter: var(--glass-filter);
    transition: opacity 0.3s cubic-bezier(0.32,0.72,0,1), transform 0.3s cubic-bezier(0.32,0.72,0,1), visibility 0s, color 0.2s, background 0.2s;
}
.to-top:hover { color: var(--accent); background: var(--ctrl-bg-hover); }
.to-top:active { transform: translateX(-50%) scale(0.92); }
.to-top .icon { width: 18px; height: 18px; }

/* === Heading permalink anchors === */
.tab-content .heading-anchor {
    position: relative;
    opacity: 0;
    margin-left: 8px;
    font-size: 0.8em;
    color: var(--text-muted);
    text-decoration: none;
    border-bottom: none;
    cursor: pointer;
    transition: opacity 0.15s, color 0.15s;
}
.tab-content h1:hover .heading-anchor,
.tab-content h2:hover .heading-anchor,
.tab-content h3:hover .heading-anchor,
.tab-content h4:hover .heading-anchor { opacity: 0.7; }
.tab-content .heading-anchor:hover { opacity: 1; color: var(--accent); background: none; }

/* "Link copied" confirmation bubble shown after clicking a permalink. */
.tab-content .heading-anchor.copied { opacity: 1; color: var(--text-heading-h4); }
.tab-content .heading-anchor.copied::after {
    content: "Link copied";
    position: absolute;
    left: 50%;
    bottom: calc(100% + 6px);
    transform: translateX(-50%);
    background: var(--accent);
    color: var(--nav-doc-active-fg);
    font-family: var(--font-sans);
    font-size: 11px;
    font-weight: 600;
    letter-spacing: 0;
    padding: 3px 8px;
    border-radius: 6px;
    white-space: nowrap;
    pointer-events: none;
    box-shadow: var(--shadow-md);
    animation: anchor-tip 1.4s ease forwards;
}
@keyframes anchor-tip {
    0%      { opacity: 0; transform: translateX(-50%) translateY(4px); }
    12%, 78% { opacity: 1; transform: translateX(-50%) translateY(0); }
    100%    { opacity: 0; transform: translateX(-50%) translateY(-3px); }
}

/* === Section bookmarks === */
/* Star toggle revealed on heading hover, next to the permalink anchor. */
.tab-content .heading-bookmark {
    display: inline-flex;
    align-items: center;
    vertical-align: middle;
    margin-left: 6px;
    padding: 0;
    background: none;
    border: none;
    cursor: pointer;
    color: var(--text-muted);
    opacity: 0;
    transition: opacity 0.15s, color 0.15s, transform 0.15s;
}
.tab-content .heading-bookmark .icon { width: 0.82em; height: 0.82em; fill: none; stroke: currentColor; stroke-width: 1.5; }
.tab-content h1:hover .heading-bookmark,
.tab-content h2:hover .heading-bookmark,
.tab-content h3:hover .heading-bookmark,
.tab-content h4:hover .heading-bookmark { opacity: 0.65; }
.tab-content .heading-bookmark:hover { opacity: 1; color: var(--accent); transform: scale(1.12); }
/* Bookmarked: filled star, always visible. */
.tab-content .heading-bookmark.on { opacity: 1; color: var(--accent); }
.tab-content .heading-bookmark.on .icon { fill: currentColor; stroke: currentColor; }

/* Bookmarks list in the sidebar. */
#bookmarkList a {
    display: flex;
    align-items: center;
    gap: 6px;
    justify-content: space-between;
}
#bookmarkList .bm-label { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
#bookmarkList .bm-doc { display: block; font-size: 10px; color: var(--text-muted); text-transform: none; letter-spacing: 0; }
#bookmarkList .bm-remove {
    flex-shrink: 0;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    width: 16px;
    height: 16px;
    border: none;
    background: none;
    color: var(--text-muted);
    cursor: pointer;
    border-radius: 4px;
    opacity: 0;
    transition: opacity 0.12s, color 0.12s, background 0.12s;
}
#bookmarkList li:hover .bm-remove { opacity: 0.8; }
#bookmarkList .bm-remove:hover { color: var(--accent); background: var(--bg-code-block); opacity: 1; }
#bookmarkList .bm-remove svg { width: 11px; height: 11px; }

/* === Callouts / admonitions (built at conversion time) === */
.callout {
    margin: 18px 0;
    padding: 12px 16px 12px 14px;
    border: 1px solid var(--border-main);
    border-left: 3px solid var(--accent);
    border-radius: 0 var(--radius-md) var(--radius-md) 0;
    background: var(--bg-blockquote);
}
.callout-title {
    font-weight: 700;
    font-size: calc(13px * var(--font-scale, 1));
    letter-spacing: 0.01em;
    margin-bottom: 4px;
    color: var(--accent);
}
.callout-body > :first-child { margin-top: 0; }
.callout-body > :last-child { margin-bottom: 0; }
.callout-note      { border-left-color: var(--text-link);     }
.callout-note .callout-title    { color: var(--text-link);     }
.callout-tip       { border-left-color: var(--text-heading-h4); }
.callout-tip .callout-title     { color: var(--text-heading-h4); }
.callout-important { border-left-color: var(--text-heading-h3); }
.callout-important .callout-title { color: var(--text-heading-h3); }
.callout-warning   { border-left-color: var(--text-heading-h2); }
.callout-warning .callout-title { color: var(--text-heading-h2); }
.callout-caution   { border-left-color: #e0555f; }
.callout-caution .callout-title { color: #e0555f; }

/* === Diagrams (```diagram blocks, rendered to nested boxes at build time) === */
.diagram {
    margin: 22px 0;
    padding: 24px 24px 28px;
    border: 1px solid var(--border-main);
    border-radius: var(--radius-lg, 16px);
    background: linear-gradient(180deg, rgba(127,127,127,0.04), transparent);
}
.diagram-title {
    font-size: calc(17px * var(--font-scale, 1));
    font-weight: 800;
    letter-spacing: -0.01em;
    color: var(--text-primary);
    margin-bottom: 16px;
}
/* A titled box. Title sits on the top border like a fieldset legend. */
.dbox {
    position: relative;
    border: 1.5px solid var(--dbox-color, var(--border-main));
    border-radius: 13px;
    padding: 20px 20px 18px;
    margin-top: 22px;
    background: var(--dbox-fill, rgba(127,127,127,0.03));
    box-shadow: inset 0 1px 0 rgba(255,255,255,0.04), var(--shadow-md);
}
.dbox:first-child { margin-top: 4px; }
.dbox > .dbox-title {
    position: absolute;
    top: -9px;
    left: 18px;
    padding: 1px 10px;
    border-radius: 7px;
    font-size: calc(11px * var(--font-scale, 1));
    font-weight: 800;
    letter-spacing: 1px;
    text-transform: uppercase;
    color: var(--dbox-color, var(--text-primary));
    background: var(--bg-content);
}
.dbox.dashed { border-style: dashed; }
.dtext {
    color: var(--text-secondary);
    font-size: calc(14px * var(--font-scale, 1));
    line-height: 1.55;
    margin: 8px 0;
}
.dtext:first-of-type { margin-top: 4px; }
.dtext:last-child { margin-bottom: 0; }
.dtext b { color: var(--text-primary); font-weight: 700; }
.dtext code, .dbox-title code {
    font-family: var(--font-mono);
    font-size: 0.92em;
    background: var(--bg-code-inline);
    padding: 1px 5px;
    border-radius: 5px;
}
/* color variants drive both border + legend via a single custom property */
.dbox.blue   { --dbox-color: var(--d-blue);   --dbox-fill: color-mix(in srgb, var(--d-blue) 7%, transparent); }
.dbox.green  { --dbox-color: var(--d-green);  --dbox-fill: color-mix(in srgb, var(--d-green) 7%, transparent); }
.dbox.orange { --dbox-color: var(--d-orange); --dbox-fill: color-mix(in srgb, var(--d-orange) 7%, transparent); }
.dbox.red    { --dbox-color: var(--d-red);    --dbox-fill: color-mix(in srgb, var(--d-red) 7%, transparent); }
.dbox.purple { --dbox-color: var(--d-purple); --dbox-fill: color-mix(in srgb, var(--d-purple) 7%, transparent); }
.dbox.teal   { --dbox-color: var(--d-teal);   --dbox-fill: color-mix(in srgb, var(--d-teal) 7%, transparent); }
.dbox.gray   { --dbox-color: var(--d-gray);   --dbox-fill: color-mix(in srgb, var(--d-gray) 7%, transparent); }

/* === Visible keyboard focus rings === */
/* Keyboard focus ring. Do NOT set border-radius here -- modern browsers round
   the outline to the element's own radius, and forcing a radius would square
   off the pill-shaped document selector when focused. */
:focus-visible {
    outline: 2px solid var(--accent);
    outline-offset: 2px;
}
.doc-select:focus-visible, .nav-list a:focus-visible { outline-offset: 1px; }

/* === Headings === */
.tab-content h1, .tab-content h2, .tab-content h3,
.tab-content h4, .tab-content h5, .tab-content h6 {
    font-weight: 700;
    letter-spacing: -0.012em;
    scroll-margin-top: calc(var(--header-height) + 18px);
    transition: color 0.25s;
}

.tab-content h1 {
    font-size: 2.0em;
    color: var(--text-heading-h1);
    margin: 0 0 22px;
    padding-bottom: 16px;
    border-bottom: 1px solid var(--border-main);
}
.tab-content h1:first-child { margin-top: 0; }

.tab-content h2 {
    font-size: 1.5em;
    color: var(--text-heading-h2);
    margin: 40px 0 14px;
    padding-left: 14px;
    border-left: 3px solid var(--text-heading-h2);
}

.tab-content h3 {
    font-size: 1.22em;
    color: var(--text-heading-h3);
    margin: 30px 0 10px;
}

.tab-content h4 {
    font-size: 1.08em;
    color: var(--text-heading-h4);
    margin: 24px 0 8px;
}

.tab-content h5 {
    font-size: 1.0em;
    color: var(--text-heading-h1);
    margin: 18px 0 6px;
}

.tab-content h6 {
    font-size: 0.92em;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    color: var(--text-secondary);
    margin: 16px 0 6px;
}

/* === Paragraphs & text === */
.tab-content p { margin: 12px 0; }

.tab-content strong { color: var(--text-strong); font-weight: 700; }
.tab-content em { color: var(--text-primary); font-style: italic; }

/* Colored prose:
   {gc}…{/gc} {cc}…{/cc} {st}…{/st} {dy}…{/dy} {fail}…{/fail} {pass}…{/pass}
   Aliases (rust, blue, green, …) compile to these classes. Kept off the
   diagram color names (green, red, …) so ```diagram boxes are not restyled.
   Color follows the light/dark toggle via --gc/--cc/--st/--dy/--bad/--ok. */
.tab-content .gc { color: var(--gc); }
.tab-content .cc { color: var(--cc); }
.tab-content .st { color: var(--st); }
.tab-content .dy { color: var(--dy); }
.tab-content .fail { color: var(--bad); font-weight: 600; }
.tab-content .pass { color: var(--ok); font-weight: 600; }
.tab-content .tag {
    display: inline-block;
    font-family: var(--font-mono);
    font-size: calc(12px * var(--font-scale, 1));
    line-height: 1;
    letter-spacing: 0.04em;
    text-transform: uppercase;
    font-weight: 400;
}

/* Paper: editorial type, quiet headings, card tables, ink code blocks. */
body[data-scheme="paper"] .tab-content {
    font-size: calc(15px * var(--font-scale, 1));
    line-height: 1.55;
}
body[data-scheme="paper"] .tab-content h1,
body[data-scheme="paper"] .tab-content h2,
body[data-scheme="paper"] .tab-content h3,
body[data-scheme="paper"] .tab-content h4 {
    font-weight: 600;
    letter-spacing: 0;
}
body[data-scheme="paper"] .tab-content h2 {
    border-left: none;
    padding-left: 0;
}
body[data-scheme="paper"] .tab-content th {
    font-family: var(--font-mono);
    font-size: calc(12px * var(--font-scale, 1));
    font-weight: 600;
    letter-spacing: 0.02em;
    color: var(--text-secondary);
}
body[data-scheme="paper"] .tab-content table {
    background: var(--paper-card);
    box-shadow: none;
}
body[data-scheme="paper"] .tab-content pre {
    box-shadow: none;
}
body[data-scheme="paper"][data-theme="dark"] .tab-content code.has-linenos .lnr {
    color: #a39888;
    opacity: 0.75;
}
body[data-scheme="paper"][data-theme="light"] .tab-content code.has-linenos .lnr {
    color: #8a8175;
    opacity: 0.9;
}
body[data-scheme="paper"][data-theme="dark"] .tab-content code.has-linenos .cl:target,
body[data-scheme="paper"][data-theme="dark"] .tab-content code.has-linenos .cl.line-active {
    background: rgba(244, 241, 234, 0.08);
}
body[data-scheme="paper"][data-theme="light"] .tab-content code.has-linenos .cl:target,
body[data-scheme="paper"][data-theme="light"] .tab-content code.has-linenos .cl.line-active {
    background: rgba(28, 25, 21, 0.06);
}

/* Sage: Space Grotesk headings and table heads over Inter prose, flat
   cards, no shadows. Colors come from SCHEME_UI / SYNTAX_SCHEMES. Headings
   keep their own face, so the Aa reading-font picker only changes prose. */
body[data-scheme="sage"] .tab-content {
    font-size: calc(16px * var(--font-scale, 1));
    line-height: 1.65;
}
body[data-scheme="sage"] .tab-content h1,
body[data-scheme="sage"] .tab-content h2,
body[data-scheme="sage"] .tab-content h3,
body[data-scheme="sage"] .tab-content h4 {
    font-family: var(--font-display);
    font-weight: 600;
    letter-spacing: -0.01em;
}
body[data-scheme="sage"] .tab-content h2 {
    border-left: none;
    padding-left: 0;
}
body[data-scheme="sage"] .tab-content th {
    font-family: var(--font-display);
    font-size: calc(13px * var(--font-scale, 1));
    font-weight: 600;
    letter-spacing: 0;
    color: var(--text-primary);
}
body[data-scheme="sage"] .tab-content table {
    background: var(--paper-card);
    box-shadow: none;
}
body[data-scheme="sage"] .tab-content pre {
    box-shadow: none;
}

/* Hacker: classic phosphor green-on-black terminal aesthetic. */
body[data-scheme="hacker"][data-theme="dark"] {
    background: #000000;
}
body[data-scheme="hacker"][data-theme="dark"] .tab-content h1,
body[data-scheme="hacker"][data-theme="dark"] .tab-content h2,
body[data-scheme="hacker"][data-theme="dark"] .tab-content h3 {
    text-shadow: 0 0 8px rgba(0, 255, 65, 0.35);
}
body[data-scheme="hacker"] ::selection {
    background: #00ff41;
    color: #000000;
}
body[data-scheme="hacker"][data-theme="light"] ::selection {
    background: #006b1b;
    color: #ffffff;
}
body[data-scheme="hacker"][data-theme="dark"] .tab-content table,
body[data-scheme="hacker"][data-theme="dark"] .tab-content blockquote {
    background: #020802;
    border-color: #145214;
    box-shadow: none;
}
body[data-scheme="hacker"][data-theme="dark"] .tab-content pre {
    background: #030b03;
    border-color: #145214;
    box-shadow: none;
}

/* Amber CRT: warm phosphor amber-on-black terminal aesthetic. */
body[data-scheme="amber"][data-theme="dark"] {
    background: #000000;
}
body[data-scheme="amber"][data-theme="dark"] .tab-content h1,
body[data-scheme="amber"][data-theme="dark"] .tab-content h2,
body[data-scheme="amber"][data-theme="dark"] .tab-content h3 {
    text-shadow: 0 0 8px rgba(255, 176, 0, 0.32);
}
body[data-scheme="amber"] ::selection {
    background: #ffb000;
    color: #000000;
}
body[data-scheme="amber"][data-theme="light"] ::selection {
    background: #78350f;
    color: #ffffff;
}
body[data-scheme="amber"][data-theme="dark"] .tab-content table,
body[data-scheme="amber"][data-theme="dark"] .tab-content blockquote {
    background: #060400;
    border-color: #4a2e00;
    box-shadow: none;
}
body[data-scheme="amber"][data-theme="dark"] .tab-content pre {
    background: #050300;
    border-color: #4a2e00;
    box-shadow: none;
}

/* Monochrome: pure grayscale e-ink look with subtle weight hierarchy. */
body[data-scheme="monochrome"] .tab-content h2 {
    border-left-color: var(--border-main);
}
body[data-scheme="monochrome"] .tab-content pre code.pygcode .k,
body[data-scheme="monochrome"] .tab-content pre code.pygcode .kd,
body[data-scheme="monochrome"] .tab-content pre code.pygcode .kn,
body[data-scheme="monochrome"] .tab-content pre code.pygcode .kp,
body[data-scheme="monochrome"] .tab-content pre code.pygcode .kr {
    font-weight: 700;
}

/* === Diagrams: inline SVG ===
   Author a figure as raw HTML in Markdown, with no blank lines inside it:
     <figure><div class="fig"><svg viewBox="0 0 720 200"> ... </svg></div>
     <figcaption>Figure 1.1. Caption.</figcaption></figure>
   The s-* and t-* classes pick colors and fonts from the active theme, so a
   diagram follows light/dark and every color scheme. Accent is the theme's
   accent; the "warn" role uses the theme's secondary highlight (the TOC hue). */
.tab-content figure { margin: 24px 0; }
.tab-content .fig {
    overflow-x: auto;
    background: var(--bg-sidebar);
    border: 1px solid var(--border-main);
    border-radius: var(--radius-md);
    padding: 14px;
}
.tab-content .fig svg { display: block; width: 100%; min-width: 560px; height: auto; }
.tab-content figcaption {
    font-size: calc(13px * var(--font-scale, 1));
    color: var(--text-muted);
    margin-top: 8px;
    max-width: 68ch;
}
/* Shapes and lines */
.tab-content .fig .s-bg         { fill: var(--bg-sidebar); }
.tab-content .fig .s-box        { fill: var(--bg-sidebar); stroke: var(--border-main); stroke-width: 1.2; }
.tab-content .fig .s-soft       { fill: var(--bg-code-block); stroke: var(--border-main); stroke-width: 1.2; }
.tab-content .fig .s-acc        { fill: var(--accent-soft); stroke: var(--accent); stroke-width: 1.4; }
.tab-content .fig .s-accfill    { fill: var(--accent); }
.tab-content .fig .s-warn       { fill: var(--nav-hl-toc-bg); stroke: var(--nav-hl-toc); stroke-width: 1.4; }
.tab-content .fig .s-warnfill   { fill: var(--nav-hl-toc); }
.tab-content .fig .s-line       { stroke: var(--border-main); stroke-width: 1; fill: none; }
.tab-content .fig .s-arrow      { stroke: var(--text-muted); stroke-width: 1.4; fill: none; }
.tab-content .fig .s-arrow-acc  { stroke: var(--accent); stroke-width: 1.6; fill: none; }
.tab-content .fig .s-arrow-warn { stroke: var(--nav-hl-toc); stroke-width: 1.6; fill: none; }
/* Text */
.tab-content .fig .t       { fill: var(--text-primary); font-family: var(--font-sans); font-size: 12px; }
.tab-content .fig .t-b     { fill: var(--text-strong); font-family: var(--font-display, var(--font-sans)); font-size: 13px; font-weight: 600; }
.tab-content .fig .t-m     { fill: var(--text-muted); font-family: var(--font-sans); font-size: 11px; }
.tab-content .fig .t-mono  { fill: var(--text-primary); font-family: var(--font-mono); font-size: 11px; }
.tab-content .fig .t-acc   { fill: var(--accent); font-family: var(--font-mono); font-size: 11px; font-weight: 500; }
.tab-content .fig .t-warn  { fill: var(--nav-hl-toc); font-family: var(--font-mono); font-size: 11px; font-weight: 500; }

/* === Inline code === */
.tab-content code {
    font-family: var(--font-mono);
    color: var(--text-code-inline);
    background: var(--bg-code-inline);
    padding: 0.12em 0.42em;
    border-radius: 5px;
    font-size: 0.86em;
    border: 1px solid var(--border-code);
    transition: background 0.25s, color 0.25s;
}

/* === Fenced code blocks === */
/* The wrapper is the positioning context for the copy button + language label
   so they stay pinned to the visible corner while the <pre> scrolls sideways. */
.tab-content .code-wrap {
    position: relative;
    margin: 16px 0;
}
.tab-content .code-wrap > pre { margin: 0; }
.tab-content pre {
    background: var(--bg-code-block);
    border: 1px solid var(--border-code);
    border-radius: var(--radius-md);
    padding: 18px 18px 16px;
    margin: 16px 0;
    overflow-x: auto;
    line-height: 1.55;
    position: relative;
    box-shadow: var(--shadow-sm);
    transition: background 0.25s, border-color 0.25s;
    /* Keep code horizontally scrollable but hide the scrollbar itself -- it was
       visually noisy. Line numbers are unaffected. */
    scrollbar-width: none;              /* Firefox */
    -ms-overflow-style: none;           /* old Edge */
    /* Smoother scrolling for wide code (long .c/.cpp/.cu lines): keep a
       horizontal swipe inside the block instead of chaining to the page (which
       caused janky, stuttery page scroll), and give iOS momentum scrolling. */
    overscroll-behavior-x: contain;
    -webkit-overflow-scrolling: touch;
}
.tab-content pre::-webkit-scrollbar { width: 0; height: 0; display: none; }  /* WebKit/Blink */

.tab-content pre code {
    background: transparent;
    color: var(--text-primary);
    /* inline-block sized to content (min 100% width) so the right padding is
       part of the scrollable area -- otherwise a horizontal scroll container
       drops padding-right and code butts against the border. */
    display: inline-block;
    min-width: 100%;
    box-sizing: border-box;
    padding: 0 20px 0 0;
    border: none;
    font-size: calc(13.5px * var(--font-scale, 1));
}

/* === Build-time syntax highlighting (Pygments) ===
   Keep our themed <pre> background/padding; Pygments only supplies token
   colors. The generated per-theme token rules are injected below. */
.tab-content pre code.pygcode {
    background: transparent !important;
    display: inline-block;
    min-width: 100%;
    box-sizing: border-box;
    padding: 0 20px 0 0 !important;
}
%%PYGMENTS_CSS%%

/* Language label on code blocks */
.code-lang-label {
    position: absolute;
    top: 8px;
    right: 12px;
    font-size: calc(10px * var(--font-scale, 1));
    font-family: var(--font-mono);
    color: var(--text-muted);
    text-transform: uppercase;
    letter-spacing: 0.6px;
    pointer-events: none;
    opacity: 0.75;
}

/* Copy-to-clipboard button */
.code-copy-btn {
    position: absolute;
    top: 6px;
    right: 8px;
    display: inline-flex;
    align-items: center;
    gap: 5px;
    font-family: var(--font-sans);
    font-size: calc(11px * var(--font-scale, 1));
    font-weight: 600;
    color: var(--text-secondary);
    background: var(--bg-code-inline);
    border: 1px solid var(--border-input);
    border-radius: 999px;
    padding: 4px 11px;
    cursor: pointer;
    opacity: 0;
    transform: translateY(-2px);
    transition: opacity 0.15s, background 0.15s, color 0.15s, transform 0.15s;
}
.tab-content .code-wrap:hover .code-copy-btn { opacity: 1; transform: none; }
.code-copy-btn:hover { color: var(--text-primary); background: var(--sidebar-toggle-hover); border-color: var(--accent); }
.code-copy-btn.copied { color: var(--text-heading-h4); border-color: var(--text-heading-h4); }
.tab-content .code-wrap:hover .code-lang-label { opacity: 0; }

/* === Lists === */
.tab-content ul, .tab-content ol {
    margin: 12px 0 12px 4px;
    padding-left: 26px;
}
.tab-content ul { list-style: none; }
.tab-content ul > li { position: relative; padding-left: 4px; }
.tab-content ul > li::before {
    content: "";
    position: absolute;
    left: -16px;
    top: 0.72em;
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--accent);
    opacity: 0.85;
}
.tab-content ul ul > li::before {
    background: transparent;
    border: 1.5px solid var(--accent);
    width: 6px; height: 6px;
}

.tab-content li { margin: 6px 0; }
.tab-content ol li::marker { color: var(--accent); font-weight: 700; }

.tab-content li > ul, .tab-content li > ol { margin-top: 6px; margin-bottom: 6px; }

/* Task-list checkboxes (- [ ] / - [x]) */
.tab-content li.task-list-item { list-style: none; padding-left: 0; }
.tab-content li.task-list-item::before { display: none; }
.tab-content li.task-list-item input[type="checkbox"] {
    appearance: none;
    -webkit-appearance: none;
    width: 17px; height: 17px;
    margin: 0 9px -3px -22px;
    border: 1.5px solid var(--border-input);
    border-radius: 5px;
    background: var(--bg-code-inline);
    position: relative;
    vertical-align: baseline;
    cursor: default;
}
.tab-content li.task-list-item input[type="checkbox"]:checked {
    background: var(--accent);
    border-color: var(--accent);
}
.tab-content li.task-list-item input[type="checkbox"]:checked::after {
    content: "";
    position: absolute;
    left: 5px; top: 1px;
    width: 4px; height: 9px;
    border: solid #0b0d12;
    border-width: 0 2px 2px 0;
    transform: rotate(45deg);
}

/* === Links === */
.tab-content a {
    color: var(--text-link);
    text-decoration: none;
    border-bottom: 1px solid var(--accent-strong);
    transition: color 0.15s, border-color 0.15s, background 0.15s;
    border-radius: 2px;
}
.tab-content a:hover {
    color: var(--text-link-hover);
    border-bottom-color: var(--text-link-hover);
    background: var(--accent-soft);
}
/* Cross-document links get a subtle trailing arrow to signal navigation */
.tab-content a.xref-link::after {
    content: "\2197";
    font-size: 0.78em;
    margin-left: 2px;
    opacity: 0.55;
    vertical-align: super;
    line-height: 0;
}

/* === Tables === */
.tab-content table {
    border-collapse: separate;
    border-spacing: 0;
    margin: 18px 0;
    width: 100%;
    font-size: calc(14px * var(--font-scale, 1));
    border: 1px solid var(--border-table);
    border-radius: var(--radius-md);
    overflow: hidden;
    box-shadow: var(--shadow-sm);
}

.tab-content th {
    background: var(--bg-table-head);
    color: var(--text-table-header);
    font-weight: 700;
    text-align: left;
    padding: 10px 14px;
    border-bottom: 1px solid var(--border-table);
    transition: background 0.25s, color 0.25s, border-color 0.25s;
}
.tab-content th + th, .tab-content td + td { border-left: 1px solid var(--border-table); }

.tab-content td {
    padding: 9px 14px;
    border-bottom: 1px solid var(--border-table);
    transition: border-color 0.25s;
}
.tab-content tr:last-child td { border-bottom: none; }

.tab-content tbody tr:nth-child(even) td {
    background: var(--bg-table-even);
    transition: background 0.25s;
}
.tab-content tbody tr:hover td { background: var(--accent-soft); }

/* Tables are wrapped (via JS) in a scroll container so wide tables never blow
   out the layout; on narrow screens they scroll horizontally instead. */
.table-scroll {
    max-width: 100%;
    overflow-x: auto;
    -webkit-overflow-scrolling: touch;
    margin: 18px 0;
    scrollbar-width: thin;
    scrollbar-color: var(--scrollbar-thumb) transparent;
}
.table-scroll::-webkit-scrollbar { height: 8px; }
.table-scroll::-webkit-scrollbar-thumb { background: var(--scrollbar-thumb); border-radius: 4px; }
.table-scroll > table { margin: 0; }

/* === Horizontal rules === */
.tab-content hr {
    border: none;
    border-top: 1px solid var(--border-main);
    margin: 32px 0;
}

/* === Blockquotes === */
.tab-content blockquote {
    border-left: 3px solid var(--accent);
    padding: 12px 18px;
    margin: 18px 0;
    color: var(--text-blockquote);
    background: var(--bg-blockquote);
    border-radius: 0 var(--radius-md) var(--radius-md) 0;
    transition: background 0.25s, color 0.25s;
}
.tab-content blockquote p:first-child { margin-top: 0; }
.tab-content blockquote p:last-child { margin-bottom: 0; }
.tab-content blockquote > .code-wrap:first-child,
.tab-content blockquote > pre:first-child { margin-top: 0; }
.tab-content blockquote > .code-wrap:last-child,
.tab-content blockquote > pre:last-child { margin-bottom: 0; }

/* === Responsive === */

/* Media never overflows its container. */
.tab-content img,
.tab-content video,
.tab-content svg { max-width: 100%; height: auto; }

/* ---- Tablets & iPad (portrait + landscape): sidebars become overlay drawers ---- */
@media (max-width: 1024px) {
    /* Keep the sidebar toggle reachable; just drop the long collection title so
       the controls fit. The condensed title still names the current doc. */
    .brand-name { display: none; }
    .brand { margin-right: 0; }

    .content-area { padding: calc(var(--header-height) + 18px) 20px calc(var(--dock-clearance, 120px) + 52px); }
    /* Sit above the footer dock. The dock rules live with the footer CSS so
       they win over the base pill layout. */
    .to-top { bottom: var(--dock-clearance, 120px); }
    .gjump-badge { bottom: calc(var(--dock-clearance, 120px) + 52px); }
    .tab-content { padding: 26px 22px 40px; border-radius: var(--radius-md); }
    .search-kbd { display: none; }

    /* Sidebars float over the content instead of squeezing it. */
    .sidebar-nav, .toc-sidebar {
        position: fixed;
        top: 0;
        height: 100vh;
        z-index: 150;
        box-shadow: var(--glass-shadow);
    }
    .sidebar-nav { left: 0; }
    .toc-sidebar { right: 0; }

    /* Dimmed, blurred backdrop while either drawer is open. */
    body::before {
        content: "";
        position: fixed;
        inset: 0;
        background: rgba(0,0,0,0.45);
        backdrop-filter: blur(4px);
        -webkit-backdrop-filter: blur(4px);
        z-index: 140;
        opacity: 0;
        pointer-events: none;
        transition: opacity 0.25s ease;
    }
    body:not(.sidebar-collapsed)::before,
    body:not(.toc-collapsed)::before {
        opacity: 1;
        pointer-events: auto;
    }
}

/* ---- Small tablets / large phones (e.g. iPad portrait, big phones) ---- */
@media (max-width: 768px) {
    /* Respect the notch / rounded corners on iOS. */
    .header-inner {
        gap: 8px;
        padding-left: max(12px, env(safe-area-inset-left));
        padding-right: max(12px, env(safe-area-inset-right));
    }
    /* Keep the SAME element order as the desktop navbar: brand on the left, the
       icon-button cluster together, and the document picker pinned to the far
       right. (Previously the picker jumped to the middle on small screens.) The
       picker just shrinks to fit rather than growing full-width. */
    .doc-selector { min-width: 0; }
    .doc-select { min-width: 0; max-width: 40vw; width: auto; }

    .content-area {
        padding-left: max(14px, env(safe-area-inset-left));
        padding-right: max(14px, env(safe-area-inset-right));
        padding-top: calc(var(--header-height) + 14px);
    }
    /* Edge-to-edge reading panel on small screens. */
    .tab-content { padding: 22px 16px 36px; border-radius: var(--radius-md); }
    .tab-content h1 { font-size: 1.7em; }
    .tab-content h2 { font-size: 1.34em; }
    .tab-content h3 { font-size: 1.16em; }

    /* Wide tables grow to their content and scroll inside the wrapper. */
    .table-scroll > table { width: auto; min-width: 100%; }
    /* Long unbroken tokens wrap instead of overflowing. */
    .tab-content p code, .tab-content li code { overflow-wrap: anywhere; word-break: break-word; }

    .sidebar-nav, .toc-sidebar { width: min(86vw, 340px); min-width: 0; }
}

/* ---- Phones ---- */
@media (max-width: 600px) {
    :root { --header-height: 52px; }
    body { font-size: 15px; }
    .doc-selector-label { display: none; }
    /* Header is tight on phones: drop the prev/next pair and the in-app back
       button (the picker still switches documents) so the desktop element order
       still fits with a usable-width picker on the right. */
    .nav-btn-group-docnav { display: none; }
    .nav-back { display: none; }
    /* The document picker takes whatever space the icon buttons leave, so a
       long title ellipsizes instead of pushing Search / Aa / theme off screen. */
    .doc-selector { flex: 1 1 0; min-width: 0; }
    .doc-select { width: 100%; min-width: 0; max-width: 100%; }
    .header-inner { gap: 6px; }
    .search-widget { gap: 6px; }
    /* Comfortable tap targets. */
    .brand-toggle, .theme-toggle, .search-toggle, .toc-toggle { width: 38px; height: 38px; }
    .nav-btn-group { gap: 6px; }
    .doc-select { height: 38px; }
    /* Pin both dropdowns to the viewport so a long font or theme list stays
       on screen instead of running off the left or the bottom. */
    .scheme-menu {
        position: fixed;
        top: calc(var(--header-height) + 8px);
        left: max(8px, env(safe-area-inset-left));
        right: max(8px, env(safe-area-inset-right));
        width: auto;
        min-width: 0;
        max-height: min(70vh, 520px);
        overflow-y: auto;
    }
    .content-area { padding-top: calc(var(--header-height) + 10px); }
    .tab-content { padding: 18px 14px 32px; }
    .tab-content h1 { font-size: 1.5em; padding-bottom: 12px; margin-bottom: 18px; }
    .tab-content h2 { margin: 30px 0 12px; }
    .tab-content pre { padding: 14px 14px 12px; }
    /* No hover on touch, so keep the copy button visible. */
    .code-copy-btn { opacity: 1; transform: none; }
    .nav-doc-title { max-width: 64vw; font-size: 13px; padding: 6px 14px; }
}

/* ---- Very small phones ---- */
@media (max-width: 380px) {
    .header-inner { gap: 4px; padding-left: 8px; padding-right: 8px; }
    .nav-btn-group, .doc-selector { gap: 4px; }
    .brand-toggle, .theme-toggle, .search-toggle, .toc-toggle { width: 36px; height: 36px; }
    .doc-select { height: 36px; padding-left: 10px; padding-right: 22px; }
    .tab-content { padding: 16px 11px 28px; }
}

/* Devices that can't hover (touch): always show the copy button. */
@media (hover: none) {
    .code-copy-btn { opacity: 1; transform: none; }
    .tab-content .code-wrap:hover .code-lang-label { opacity: 1; }
}

/* === Footer credit === */
.page-credit-wrap {
    position: fixed;
    left: 18px;
    right: 18px;
    bottom: 16px;
    z-index: 50;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 14px;
    pointer-events: none;
}
.page-credit-wrap > * {
    pointer-events: auto;
}
.page-credit-badge {
    display: inline-flex;
    align-items: center;
    justify-content: center;
    min-height: 36px;
    padding: 8px 14px;
    border-radius: 999px;
    border: 1px solid var(--border-main);
    background: color-mix(in srgb, var(--bg-sidebar) 82%, transparent);
    color: var(--accent);
    font-size: 11px;
    letter-spacing: 0.02em;
    text-decoration: none;
    backdrop-filter: blur(10px) saturate(140%);
    -webkit-backdrop-filter: blur(10px) saturate(140%);
    box-shadow: var(--shadow-sm);
    opacity: 0;
    transform: translateY(18px) scale(0.96);
    pointer-events: none;
    transition: opacity 0.28s ease, transform 0.28s ease, border-color 0.2s ease, color 0.2s ease;
}
.page-credit-badge.visible {
    opacity: 1;
    transform: translateY(0) scale(1);
    pointer-events: auto;
}
.page-credit-badge:hover {
    color: var(--accent);
    border-color: var(--accent);
}
.page-credit {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    padding: 8px 14px;
    border-radius: 999px;
    border: 1px solid var(--border-main);
    background: color-mix(in srgb, var(--bg-sidebar) 82%, transparent);
    color: var(--text-secondary);
    font-size: 11px;
    letter-spacing: 0.02em;
    backdrop-filter: blur(10px) saturate(140%);
    -webkit-backdrop-filter: blur(10px) saturate(140%);
    box-shadow: var(--shadow-sm);
    user-select: none;
    opacity: 0;
    transform: translateY(18px) scale(0.96);
    pointer-events: none;
    transition: opacity 0.28s ease, transform 0.28s ease, border-color 0.2s ease;
}
.page-credit.visible {
    opacity: 1;
    transform: translateY(0) scale(1);
    pointer-events: auto;
}
.page-credit a {
    color: var(--text-link);
    text-decoration: none;
    border-bottom: 1px solid transparent;
}
.page-credit a:hover {
    border-bottom-color: var(--text-link);
    background: transparent;
}
.page-credit .heart {
    color: #ff5f7a;
    font-size: 12px;
}

/* Tablet and phone: the two footer pills and the centered back-to-top button
   share one bottom edge. Wrap the pills so they stack instead of overlapping,
   and keep them inside the safe area. --dock-clearance (set from the dock's
   real height) lifts the button above whichever row count fits. */
@media (max-width: 1024px) {
    .page-credit-wrap {
        left: max(10px, env(safe-area-inset-left));
        right: max(10px, env(safe-area-inset-right));
        bottom: max(10px, env(safe-area-inset-bottom));
        flex-wrap: wrap;
        justify-content: center;
        align-items: center;
        gap: 8px;
    }
    .page-credit,
    .page-credit-badge {
        max-width: 100%;
        min-width: 0;
        white-space: normal;
        text-align: center;
        justify-content: center;
        line-height: 1.35;
        overflow-wrap: anywhere;
    }
}

/* === Print === */
@media print {
    .header-bar, .sidebar-nav, .toc-sidebar, .sidebar-toggle, .to-top,
    .code-copy-btn, .heading-anchor, .doc-tools, .gjump-badge,
    .code-lang-label, .page-credit { display: none !important; }
    /* Print every document, not just the active one. */
    .tab-content { display: block !important; page-break-after: always; }
    /* Never leave a section (or raw view) folded/hidden on paper. */
    .tab-content.raw-mode > :not(.doc-meta):not(.doc-raw) { display: revert !important; }
    .doc-raw { display: none !important; }
    details.sec-fold > .sec-body { display: block !important; }
    .sec-summary::before { display: none !important; }
    /* Line-number gutters add noise on paper; keep the code, drop the numbers. */
    code.has-linenos .cl { padding-left: 0 !important; }
    code.has-linenos .lnr { display: none !important; }
    body { background: white; color: #222; }
    .search-results { display: none !important; }
    .page-layout { display: block; }
}
</style>
</head>
<body data-theme="dark" data-scheme="%%DEFAULT_SCHEME%%" class="sidebar-collapsed toc-collapsed">

<a class="skip-link" href="#tabPanels">Skip to content</a>
<div class="read-progress" id="readProgress"></div>

<div class="header-bar">
  <div class="header-inner" id="headerInner">
    <div class="brand">
      <button class="brand-toggle" id="sidebarToggle" title="Toggle sidebar (Ctrl+B)" aria-label="Toggle sidebar">
        <svg class="icon brand-icon" viewBox="0 0 16 16" aria-hidden="true"><path fill="currentColor" d="M0 1.75A.75.75 0 0 1 .75 1h4.253c1.227 0 2.317.59 3 1.501A3.743 3.743 0 0 1 11.006 1h4.245a.75.75 0 0 1 .75.75v10.5a.75.75 0 0 1-.75.75h-4.507a2.25 2.25 0 0 0-1.591.659l-.622.621a.75.75 0 0 1-1.06 0l-.622-.621A2.25 2.25 0 0 0 5.258 13H.75a.75.75 0 0 1-.75-.75Zm7.251 10.324.004-5.073-.002-2.253A2.25 2.25 0 0 0 5.003 2.5H1.5v9h3.757a3.75 3.75 0 0 1 1.994.574ZM8.755 4.75l-.004 7.322a3.752 3.752 0 0 1 1.992-.572H14.5v-9h-3.495a2.25 2.25 0 0 0-2.25 2.25Z"></path></svg>
      </button>
      <button class="nav-back" id="navBack" title="Go back (Alt+&larr;)" aria-label="Go back" disabled>
        <svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M6.78 1.97a.75.75 0 0 1 0 1.06L3.81 6h6.44A4.75 4.75 0 0 1 15 10.75v2.5a.75.75 0 0 1-1.5 0v-2.5a3.25 3.25 0 0 0-3.25-3.25H3.81l2.97 2.97a.75.75 0 1 1-1.06 1.06L1.47 7.28a.75.75 0 0 1 0-1.06l4.25-4.25a.75.75 0 0 1 1.06 0Z"></path></svg>
      </button>
      <span class="brand-name">%%DOC_TITLE%%</span>
    </div>
    <div class="doc-selector">
      <select class="doc-select" id="docSelect" title="Switch document"></select>
      <button class="toc-toggle" id="tocToggle" title="Toggle table of contents (Ctrl+I)" aria-label="Toggle table of contents">
        <svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M2 4a1 1 0 1 1 0-2 1 1 0 0 1 0 2Zm3.75-1.5h8.5a.75.75 0 0 1 0 1.5h-8.5a.75.75 0 0 1 0-1.5Zm0 5h8.5a.75.75 0 0 1 0 1.5h-8.5a.75.75 0 0 1 0-1.5ZM2 9a1 1 0 1 1 0-2 1 1 0 0 1 0 2Zm1 4a1 1 0 1 1-2 0 1 1 0 0 1 2 0Zm2.75-.5h8.5a.75.75 0 0 1 0 1.5h-8.5a.75.75 0 0 1 0-1.5Z"></path></svg>
      </button>
    </div>
    <div class="search-widget">
      <div class="nav-btn-group nav-btn-group-docnav">
        <button class="doc-nav" id="docPrev" title="Previous document" aria-label="Previous document">
          <svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M9.78 12.78a.75.75 0 0 1-1.06 0L4.47 8.53a.75.75 0 0 1 0-1.06l4.25-4.25a.75.75 0 0 1 1.06 1.06L6.06 8l3.72 3.72a.75.75 0 0 1 0 1.06Z"></path></svg>
        </button>
        <button class="doc-nav" id="docNext" title="Next document" aria-label="Next document">
          <svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M6.22 3.22a.75.75 0 0 1 1.06 0l4.25 4.25a.75.75 0 0 1 0 1.06l-4.25 4.25a.75.75 0 0 1-1.06-1.06L9.94 8 6.22 4.28a.75.75 0 0 1 0-1.06Z"></path></svg>
        </button>
      </div>
      <div class="nav-btn-group nav-btn-group-tools">
        <button class="search-toggle" id="searchTrigger" title="Search all documents (Ctrl+K)" aria-label="Search">
          <svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M10.68 11.74a6 6 0 0 1-7.922-8.982 6 6 0 0 1 8.982 7.922l3.04 3.04a.749.749 0 0 1-.326 1.275.749.749 0 0 1-.734-.215ZM11.5 7a4.499 4.499 0 1 0-8.997 0A4.499 4.499 0 0 0 11.5 7Z"></path></svg>
        </button>
        <div class="scheme-picker">
          <button class="theme-toggle scheme-toggle" id="fontToggle" title="Reading font" aria-label="Reading font" aria-haspopup="true" aria-expanded="false">
            <span class="font-toggle-mark">Aa</span>
          </button>
          <div class="scheme-menu font-menu" id="fontMenu" role="menu" aria-hidden="true"></div>
        </div>
        <div class="scheme-picker">
          <button class="theme-toggle scheme-toggle" id="schemeToggle" title="Code color theme" aria-label="Code color theme" aria-haspopup="true" aria-expanded="false">
            <svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M8 1.5a6.5 6.5 0 1 0 0 13c.76 0 1.375-.616 1.375-1.375 0-.35-.132-.667-.35-.908a1.372 1.372 0 0 1-.35-.908c0-.76.616-1.376 1.375-1.376H11.5A3 3 0 0 0 14.5 7c0-3.038-2.91-5.5-6.5-5.5Zm-4 7a1 1 0 1 1 0-2 1 1 0 0 1 0 2Zm1.75-3a1 1 0 1 1 0-2 1 1 0 0 1 0 2Zm4.5 0a1 1 0 1 1 0-2 1 1 0 0 1 0 2Zm2.25 3a1 1 0 1 1 0-2 1 1 0 0 1 0 2Z"></path></svg>
          </button>
          <div class="scheme-menu" id="schemeMenu" role="menu" aria-hidden="true"></div>
        </div>
        <button class="theme-toggle" id="themeToggle" title="Toggle light/dark mode (Ctrl+Shift+L)" aria-label="Toggle theme"></button>
      </div>
    </div>
    <div class="nav-doc-title" id="navDocTitle" aria-hidden="true"></div>
  </div>
</div>

<div class="search-results" id="searchOverlay">
  <div class="search-results-inner">
    <div class="sr-header">
      <input type="text" id="searchInput" placeholder="Search across all documentation..." autofocus>
      <span class="sr-count" id="srCount"></span>
    </div>
    <div class="sr-panes">
      <div class="sr-body" id="srBody">
        <div class="sr-empty">Type to search across all tabs</div>
      </div>
      <div class="sr-preview" id="srPreview">
        <div class="sr-empty sr-pv-hint">Preview appears here</div>
      </div>
    </div>
  </div>
</div>

<div class="page-layout">
  <nav class="sidebar-nav collapsed" id="sidebarNav">
    <div class="sidebar-section" id="docListSection">
      <div class="nav-title">
        <svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M0 1.75C0 .784.784 0 1.75 0h12.5C15.216 0 16 .784 16 1.75v12.5A1.75 1.75 0 0 1 14.25 16H1.75A1.75 1.75 0 0 1 0 14.25Zm9.5 0v6.396l1.215-.812a.25.25 0 0 1 .27 0l1.215.812V1.75a.25.25 0 0 0-.25-.25h-2.2a.25.25 0 0 0-.25.25Zm-1.5 0a.25.25 0 0 0-.25-.25H1.75a.25.25 0 0 0-.25.25v12.5c0 .138.112.25.25.25H8Zm9.5 12.5V1.75a.25.25 0 0 0-.25-.25H13v8.5a.75.75 0 0 1-1.166.624L10 11.149l-1.834 1.225A.75.75 0 0 1 8 11.75V14.5h6.25a.25.25 0 0 0 .25-.25Z"></path></svg>
        Documents
      </div>
      <ul class="nav-list" id="docList"></ul>
    </div>
  </nav>
  <div class="content-area">
    <div id="tabPanels"></div>
  </div>
  <button class="to-top" id="toTop" title="Back to top" aria-label="Back to top">
    <svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M3.47 7.78a.75.75 0 0 1 0-1.06l4-4a.75.75 0 0 1 1.06 0l4 4a.75.75 0 0 1-1.06 1.06L8.75 4.81V13a.75.75 0 0 1-1.5 0V4.81L4.53 7.78a.75.75 0 0 1-1.06 0Z"></path></svg>
  </button>
  <div class="gjump-badge" id="gjumpBadge" aria-hidden="true"><span class="gjump-label">Go to</span><span id="gjumpNum"></span></div>
  <nav class="toc-sidebar collapsed" id="tocSidebar">
    <div class="sidebar-section" id="tocSection">
      <div class="nav-title">
        <svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M5.75 2.5h8.5a.75.75 0 0 1 0 1.5h-8.5a.75.75 0 0 1 0-1.5Zm0 5h8.5a.75.75 0 0 1 0 1.5h-8.5a.75.75 0 0 1 0-1.5Zm0 5h8.5a.75.75 0 0 1 0 1.5h-8.5a.75.75 0 0 1 0-1.5ZM2 14a1 1 0 1 1 0-2 1 1 0 0 1 0 2Zm1-6a1 1 0 1 1-2 0 1 1 0 0 1 2 0ZM2 4a1 1 0 1 1 0-2 1 1 0 0 1 0 2Z"></path></svg>
        On this page
      </div>
      <ul class="nav-list" id="navList"></ul>
    </div>
    <div class="sidebar-section" id="bookmarkSection" hidden>
      <div class="nav-title">
        <svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M3 2.75C3 1.784 3.784 1 4.75 1h6.5c.966 0 1.75.784 1.75 1.75v11.5a.75.75 0 0 1-1.2.6L8 12.09l-3.8 2.76a.75.75 0 0 1-1.2-.6Zm1.75-.25a.25.25 0 0 0-.25.25v10.026l3.05-2.213a.75.75 0 0 1 .9 0l3.05 2.213V2.75a.25.25 0 0 0-.25-.25Z"></path></svg>
        Bookmarks
      </div>
      <ul class="nav-list" id="bookmarkList"></ul>
    </div>
  </nav>
</div>

<div class="page-credit-wrap">
  %%LEFT_REPO_HTML%%
  <footer class="page-credit" id="pageCredit" aria-label="Generated with love from this repo">
    <span>Stitched with <span class="heart" aria-label="love">❤</span> using <a href="https://github.com/nageshnnazare/htmler.sh" target="_blank" rel="noopener noreferrer">nageshnnazare/htmler.sh</a></span>
  </footer>
</div>

<script>
%%TAB_DATA%%

const docSelect = document.getElementById('docSelect');
const docList = document.getElementById('docList');
const tabPanels = document.getElementById('tabPanels');
const navDocTitle = document.getElementById('navDocTitle');
const pageCredit = document.getElementById('pageCredit');
const pageCreditBadge = document.querySelector('.page-credit-badge');
let navLastY = 0;

function syncDockClearance() {
    const wrap = document.querySelector('.page-credit-wrap');
    if (!wrap) return;
    // Only the tablet/phone layout parks the back-to-top button above the
    // footer. On a wide screen the button sits in the gap between the pills.
    if (!window.matchMedia('(max-width: 1024px)').matches) {
        document.documentElement.style.removeProperty('--dock-clearance');
        return;
    }
    const bottom = parseFloat(window.getComputedStyle(wrap).bottom) || 0;
    const clearance = Math.ceil(wrap.offsetHeight + bottom + 14);
    document.documentElement.style.setProperty('--dock-clearance', clearance + 'px');
}

function updatePageCredit() {
    const scrollable = document.documentElement.scrollHeight - window.innerHeight;
    const nearEnd = window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 24;
    const shouldShow = nearEnd || scrollable <= 24;
    if (pageCredit) pageCredit.classList.toggle('visible', shouldShow);
    if (pageCreditBadge) pageCreditBadge.classList.toggle('visible', shouldShow);
    syncDockClearance();
}
window.addEventListener('scroll', updatePageCredit, { passive: true });
window.addEventListener('resize', updatePageCredit);
if (window.ResizeObserver) {
    const dock = document.querySelector('.page-credit-wrap');
    if (dock) new ResizeObserver(syncDockClearance).observe(dock);
}
window.addEventListener('load', updatePageCredit);
updatePageCredit();

// Prettify function in JS (matching Python's prettify)
function prettify(component) {
    let c = component.replace(/^[0-9]+[_-]/, '');
    c = c.replace(/_/g, ' ').replace(/-/g, ' ').trim();
    if (c.toLowerCase() === 'readme') return 'README';
    if (c.toLowerCase() === 'cheatsheet') return 'Cheatsheet';
    return c.replace(/\b\w/g, l => l.toUpperCase());
}

// Like prettify(), but keeps any leading "01_"/"2-" style number as a "01. "
// prefix so the sidebar mirrors the on-disk ordering of the documents.
function prettifyKeepNum(component) {
    const m = component.match(/^([0-9]+)[_-]/);
    const prefix = m ? m[1] + '. ' : '';
    return prefix + prettify(component);
}

const HTML_ESCAPES = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' };
function escapeHtml(s) { return String(s == null ? '' : s).replace(/[&<>"]/g, c => HTML_ESCAPES[c]); }
function cleanName(name) { return (name || '').replace(/^\s*\d+\.\s*/, ''); }
function renderMathInNode(node) {
    if (window.MathJax && typeof window.MathJax.typesetPromise === 'function') {
        window.MathJax.typesetPromise([node]).catch(() => {});
    } else {
        window.setTimeout(() => renderMathInNode(node), 50);
    }
}

const CLOCK_ICON = '<svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M8 1.5a6.5 6.5 0 1 0 0 13 6.5 6.5 0 0 0 0-13ZM0 8a8 8 0 1 1 16 0A8 8 0 0 1 0 8Zm8.75-4.25v3.94l2.4 2.4a.75.75 0 0 1-1.06 1.06l-2.62-2.62a.75.75 0 0 1-.22-.53V3.75a.75.75 0 0 1 1.5 0Z"></path></svg>';
const COPY_ICON = '<svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M0 6.75C0 5.784.784 5 1.75 5h1.5a.75.75 0 0 1 0 1.5h-1.5a.25.25 0 0 0-.25.25v7.5c0 .138.112.25.25.25h7.5a.25.25 0 0 0 .25-.25v-1.5a.75.75 0 0 1 1.5 0v1.5A1.75 1.75 0 0 1 9.25 16h-7.5A1.75 1.75 0 0 1 0 14.25Z"></path><path d="M5 1.75C5 .784 5.784 0 6.75 0h7.5C15.216 0 16 .784 16 1.75v7.5A1.75 1.75 0 0 1 14.25 11h-7.5A1.75 1.75 0 0 1 5 9.25Zm1.75-.25a.25.25 0 0 0-.25.25v7.5c0 .138.112.25.25.25h7.5a.25.25 0 0 0 .25-.25v-7.5a.25.25 0 0 0-.25-.25Z"></path></svg>';
const CHECK_ICON = '<svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M13.78 4.22a.75.75 0 0 1 0 1.06l-7.25 7.25a.75.75 0 0 1-1.06 0L1.72 8.78a.751.751 0 0 1 .018-1.042.751.751 0 0 1 1.042-.018L6 10.94l6.72-6.72a.75.75 0 0 1 1.06 0Z"></path></svg>';
const CODE_ICON = '<svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="m11.28 3.22 4.25 4.25a.75.75 0 0 1 0 1.06l-4.25 4.25a.749.749 0 0 1-1.275-.326.749.749 0 0 1 .215-.734L13.94 8l-3.72-3.72a.749.749 0 0 1 .326-1.275.749.749 0 0 1 .734.215Zm-6.56 0a.751.751 0 0 1 1.042.018.751.751 0 0 1 .018 1.042L2.06 8l3.72 3.72a.749.749 0 0 1-.326 1.275.749.749 0 0 1-.734-.215L.47 8.53a.75.75 0 0 1 0-1.06Z"></path></svg>';
// Star (outline; filled via CSS when active) for section bookmarks.
const STAR_ICON = '<svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 2.5l2.9 5.88 6.49.94-4.7 4.58 1.11 6.46L12 17.9l-5.8 3.05 1.11-6.46-4.7-4.58 6.49-.94Z" stroke-linejoin="round"/></svg>';
const XMARK_ICON = '<svg viewBox="0 0 16 16" aria-hidden="true" fill="currentColor"><path d="M3.72 3.72a.75.75 0 0 1 1.06 0L8 6.94l3.22-3.22a.75.75 0 1 1 1.06 1.06L9.06 8l3.22 3.22a.75.75 0 1 1-1.06 1.06L8 9.06l-3.22 3.22a.75.75 0 0 1-1.06-1.06L6.94 8 3.72 4.78a.75.75 0 0 1 0-1.06Z"/></svg>';

TAB_DATA.forEach((tab, idx) => {
    const opt = document.createElement('option');
    opt.value = String(idx);
    opt.textContent = tab.name;
    docSelect.appendChild(opt);

    const panel = document.createElement('div');
    panel.className = 'tab-content';
    panel.id = 'panel-' + idx;
    panel.dataset.dir = tab.dir || '';
    panel.innerHTML = tab.body;
    // Code decoration, table wrapping and MathJax typesetting are deferred to
    // the first time this panel is shown (see renderPanelOnce), so opening the
    // page stays cheap no matter how many documents are bundled.

    // Breadcrumb + reading-time meta line (prepended, built once).
    const meta = document.createElement('div');
    meta.className = 'doc-meta';
    const crumbs = cleanName(tab.name).split(' / ');
    const crumbHtml = crumbs.map((c, i) =>
        '<span class="crumb">' + escapeHtml(c) + '</span>' +
        (i < crumbs.length - 1 ? '<span class="crumb-sep">/</span>' : '')
    ).join('');
    const words = (tab.words || 0).toLocaleString();
    meta.innerHTML =
        '<span class="doc-breadcrumb">' + crumbHtml + '</span>' +
        '<span class="doc-reading-time">' + CLOCK_ICON +
        (tab.mins || 1) + ' min read \u00b7 ' + words + ' words</span>';

    // Per-doc tools: copy the raw Markdown, or toggle a raw source view. Icon
    // buttons, styled to match the navbar's glass controls.
    const tools = document.createElement('span');
    tools.className = 'doc-tools';
    const copyMdBtn = document.createElement('button');
    copyMdBtn.type = 'button';
    copyMdBtn.className = 'doc-tool-btn copy-md';
    copyMdBtn.title = 'Copy as Markdown';
    copyMdBtn.setAttribute('aria-label', 'Copy as Markdown');
    copyMdBtn.innerHTML = COPY_ICON;
    copyMdBtn.addEventListener('click', () => {
        const done = () => {
            copyMdBtn.innerHTML = CHECK_ICON;
            copyMdBtn.classList.add('copied');
            setTimeout(() => { copyMdBtn.innerHTML = COPY_ICON; copyMdBtn.classList.remove('copied'); }, 1600);
        };
        const text = tab.raw || '';
        if (navigator.clipboard && navigator.clipboard.writeText) {
            navigator.clipboard.writeText(text).then(done).catch(() => fallbackCopy(text, done));
        } else {
            fallbackCopy(text, done);
        }
    });
    const rawBtn = document.createElement('button');
    rawBtn.type = 'button';
    rawBtn.className = 'doc-tool-btn';
    rawBtn.title = 'Toggle raw Markdown view';
    rawBtn.setAttribute('aria-label', 'Toggle raw Markdown view');
    rawBtn.innerHTML = CODE_ICON;
    rawBtn.addEventListener('click', () => {
        const on = panel.classList.toggle('raw-mode');
        rawBtn.classList.toggle('active', on);
        rawBtn.title = on ? 'Show rendered view' : 'Toggle raw Markdown view';
        if (on && !panel.querySelector('.doc-raw')) {
            const pre = document.createElement('pre');
            pre.className = 'doc-raw';
            const code = document.createElement('code');
            code.textContent = tab.raw || '';
            pre.appendChild(code);
            panel.appendChild(pre);
        }
    });
    tools.appendChild(copyMdBtn);
    tools.appendChild(rawBtn);
    meta.appendChild(tools);
    panel.insertBefore(meta, panel.firstChild);

    tabPanels.appendChild(panel);
});

// Build directory tree structure
const docTree = { files: [], dirs: {} };
TAB_DATA.forEach((tab, idx) => {
    const parts = (tab.path || '').split('/');
    let current = docTree;
    for (let i = 0; i < parts.length - 1; i++) {
        const dirName = parts[i];
        if (!current.dirs[dirName]) {
            current.dirs[dirName] = { files: [], dirs: {} };
        }
        current = current.dirs[dirName];
    }
    current.files.push({ tab, idx });
});

// Build HTML from tree
function createTreeHtml(node, parentPath = '') {
    const ul = document.createElement('ul');
    ul.className = 'nav-list';
    
    // Sort directories and add them
    Object.keys(node.dirs).sort().forEach(dirName => {
        const dirNode = node.dirs[dirName];
        const li = document.createElement('li');
        li.className = 'nav-dir-item'; // collapsed by default; only the open file's directory is expanded on activation
        
        const header = document.createElement('div');
        header.className = 'nav-dir-header';
        
        const chevron = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
        chevron.setAttribute('class', 'icon chevron-icon');
        chevron.setAttribute('viewBox', '0 0 16 16');
        chevron.innerHTML = '<path d="M6.22 3.22a.75.75 0 0 1 1.06 0l4.25 4.25a.75.75 0 0 1 0 1.06l-4.25 4.25a.75.75 0 0 1-1.06-1.06L9.94 8 6.22 4.28a.75.75 0 0 1 0-1.06Z"></path>';
        
        const folder = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
        folder.setAttribute('class', 'icon folder-icon');
        folder.setAttribute('viewBox', '0 0 16 16');
        folder.innerHTML = '<path d="M1.75 1A1.75 1.75 0 0 0 0 2.75v10.5C0 14.216.784 15 1.75 15h12.5A1.75 1.75 0 0 0 16 13.25v-8.5A1.75 1.75 0 0 0 14.25 3H7.58L6.06 1.48A1.75 1.75 0 0 0 4.81 1H1.75Zm0 1.5h3.06c.2 0 .39.08.53.22L6.873 4.25H14.25a.25.25 0 0 1 .25.25v8.5a.25.25 0 0 1-.25.25H1.75a.25.25 0 0 1-.25-.25v-10.5a.25.25 0 0 1 .25-.25Z"></path>';
        
        const label = document.createElement('span');
        label.className = 'dir-name';
        label.textContent = prettifyKeepNum(dirName);
        
        header.appendChild(chevron);
        header.appendChild(folder);
        header.appendChild(label);
        li.appendChild(header);
        
        const childrenContainer = createTreeHtml(dirNode, parentPath ? parentPath + '/' + dirName : dirName);
        childrenContainer.className = 'nav-dir-children';
        li.appendChild(childrenContainer);
        
        header.addEventListener('click', (e) => {
            e.stopPropagation();
            li.classList.toggle('expanded');
        });
        
        ul.appendChild(li);
    });
    
    // Sort and add files
    node.files.forEach(({ tab, idx }) => {
        const li = document.createElement('li');
        const a = document.createElement('a');
        a.href = '#tab-' + idx;
        
        // Use the basename, keeping any leading "NN_" document number prefix.
        const baseName = tab.path.split('/').pop() || tab.name;
        let displayName = baseName.replace(/\.[a-zA-Z0-9]+$/, '');
        displayName = prettifyKeepNum(displayName);
        
        a.textContent = displayName;
        a.title = tab.name;
        a.dataset.docIdx = String(idx);
        a.addEventListener('click', function(e) {
            e.preventDefault();
            activateTab(idx);
        });
        li.appendChild(a);
        ul.appendChild(li);
    });
    
    return ul;
}

const treeHtml = createTreeHtml(docTree);
while (treeHtml.firstChild) {
    docList.appendChild(treeHtml.firstChild);
}

/* ───── Cross-document link resolution (supports nested folders) ─────
   Docs may live in sub-directories and link to each other with relative
   paths ("../03_patterns/README.md"), bare files ("CHEATSHEET.md") or even a
   folder ("01_pthreads/"), which we resolve to that folder's README. */
/* - Nagesh N Nazare - */
const BY_PATH = {};        // "01_pthreads/readme.md"  -> idx
const BY_DIR_README = {};  // "01_pthreads" / ""        -> idx (README of dir)
const BY_BASENAME = {};    // "cheatsheet.md"           -> idx (only if unique)
const BASENAME_DUP = {};

TAB_DATA.forEach((tab, idx) => {
    const path = (tab.path || '').toLowerCase();
    if (path) BY_PATH[path] = idx;
    const base = path.split('/').pop();
    if (base) {
        if (Object.prototype.hasOwnProperty.call(BY_BASENAME, base)) BASENAME_DUP[base] = true;
        else BY_BASENAME[base] = idx;
    }
    if (base === 'readme.md') {
        BY_DIR_README[(tab.dir || '').toLowerCase()] = idx;
    }
});
Object.keys(BASENAME_DUP).forEach(b => { delete BY_BASENAME[b]; });

/* Join a relative href onto a base directory and normalize . / .. segments. */
function joinPath(baseDir, rel) {
    if (rel.charAt(0) === '/') { baseDir = ''; rel = rel.replace(/^\/+/, ''); }
    const parts = (baseDir ? baseDir.split('/') : []).concat(rel.split('/'));
    const out = [];
    for (const p of parts) {
        if (p === '' || p === '.') continue;
        if (p === '..') { out.pop(); continue; }
        out.push(p);
    }
    return out.join('/');
}

function mdTarget(rawHref, baseDir) {
    if (!rawHref || rawHref.charAt(0) === '#') return null;
    if (/^[a-z][a-z0-9+.-]*:\/\//i.test(rawHref) || /^(mailto|tel):/i.test(rawHref)) return null;

    let anchor = '';
    let pathPart = rawHref;
    const hashIdx = pathPart.indexOf('#');
    if (hashIdx >= 0) {
        anchor = pathPart.substring(hashIdx + 1);
        pathPart = pathPart.substring(0, hashIdx);
        try { anchor = decodeURIComponent(anchor); } catch (e) {}
    }
    const qIdx = pathPart.indexOf('?');
    if (qIdx >= 0) pathPart = pathPart.substring(0, qIdx);
    if (!pathPart) return null;

    const joined = joinPath(baseDir || '', pathPart).toLowerCase();
    let idx;
    if (/\.md$/i.test(pathPart)) {
        idx = BY_PATH[joined];
        if (idx === undefined) {
            const base = joined.split('/').pop();
            idx = BY_BASENAME[base];
        }
    } else {
        // a directory reference -> that folder's README
        idx = BY_DIR_README[joined];
    }
    if (idx === undefined) return null;
    return { idx: idx, anchor: anchor };
}

function baseDirOf(node) {
    const panel = node && node.closest ? node.closest('.tab-content') : null;
    return panel ? (panel.dataset.dir || '') : '';
}

/* Tag links so we can style internal navigation distinctly from external ones. */
function classifyLinks() {
    document.querySelectorAll('.tab-content a[href]').forEach(a => {
        const href = a.getAttribute('href');
        if (!href) return;
        if (href.charAt(0) === '#') {
            a.classList.add('anchor-link');
        } else if (mdTarget(href, baseDirOf(a))) {
            a.classList.add('xref-link');
        } else if (/^[a-z][a-z0-9+.-]*:\/\//i.test(href)) {
            a.target = '_blank';
            a.rel = 'noopener noreferrer';
        }
    });
}
classifyLinks();

docSelect.addEventListener('change', () => {
    activateTab(parseInt(docSelect.value, 10));
});

/* Previous / next document buttons in the navbar. */
const docPrevBtn = document.getElementById('docPrev');
const docNextBtn = document.getElementById('docNext');
if (docPrevBtn) docPrevBtn.addEventListener('click', () => {
    const i = currentTabIdx();
    if (i > 0) { pushHistory(); activateTab(i - 1); }
});
if (docNextBtn) docNextBtn.addEventListener('click', () => {
    const i = currentTabIdx();
    if (i < TAB_DATA.length - 1) { pushHistory(); activateTab(i + 1); }
});

function updateDocNav(idx) {
    if (docPrevBtn) docPrevBtn.disabled = (idx <= 0);
    if (docNextBtn) docNextBtn.disabled = (idx >= TAB_DATA.length - 1);
}

/* ───── Syntax highlighting ───── */
/* - Nagesh N Nazare - */

function addCopyButton(container, block) {
    const btn = document.createElement('button');
    btn.className = 'code-copy-btn';
    btn.type = 'button';
    btn.textContent = 'Copy';
    btn.addEventListener('click', () => {
        const text = block.innerText;
        const done = () => {
            btn.textContent = 'Copied';
            btn.classList.add('copied');
            setTimeout(() => { btn.textContent = 'Copy'; btn.classList.remove('copied'); }, 1600);
        };
        if (navigator.clipboard && navigator.clipboard.writeText) {
            navigator.clipboard.writeText(text).then(done).catch(() => fallbackCopy(text, done));
        } else {
            fallbackCopy(text, done);
        }
    });
    container.appendChild(btn);
}

function fallbackCopy(text, done) {
    const ta = document.createElement('textarea');
    ta.value = text;
    ta.style.position = 'fixed';
    ta.style.opacity = '0';
    document.body.appendChild(ta);
    ta.select();
    try { document.execCommand('copy'); done(); } catch (e) {}
    document.body.removeChild(ta);
}

/* Code blocks are already colorized at build time (Pygments); at runtime we
   only add the language label + copy button, and only for the panel being
   viewed. */
function decorateCodeBlocks(root) {
    root.querySelectorAll('pre code').forEach(block => {
        if (block.dataset.decorated === '1') return;
        const pre = block.closest('pre');
        if (!pre) return;
        // Wrap the (horizontally scrollable) <pre> in a non-scrolling relative
        // container and hang the copy button / language label off THAT, so they
        // stay pinned to the visible top-right corner even when the code is
        // scrolled sideways (an absolutely-positioned child of the <pre> itself
        // would scroll away with the content).
        let wrap = pre.parentElement;
        if (!wrap || !wrap.classList.contains('code-wrap')) {
            wrap = document.createElement('div');
            wrap.className = 'code-wrap';
            pre.parentNode.insertBefore(wrap, pre);
            wrap.appendChild(pre);
        }
        const lang = block.dataset.lang ||
            (Array.from(block.classList).find(c => c.startsWith('language-')) || '')
                .replace('language-', '');
        if (lang) {
            const label = document.createElement('span');
            label.className = 'code-lang-label';
            label.textContent = lang;
            wrap.appendChild(label);
        }
        addCopyButton(wrap, block);
        block.dataset.decorated = '1';
    });
}

/* ───── Wrap tables so they scroll horizontally on narrow screens ───── */
/* - Nagesh N Nazare - */
function wrapTables(root) {
    root.querySelectorAll('table').forEach(table => {
        if (table.parentElement && table.parentElement.classList.contains('table-scroll')) return;
        const wrap = document.createElement('div');
        wrap.className = 'table-scroll';
        table.parentNode.insertBefore(wrap, table);
        wrap.appendChild(table);
    });
}

/* Do the per-panel DOM work (labels/copy buttons, table wrapping, math) exactly
   once, lazily, the first time a document is opened. */
function renderPanelOnce(idx) {
    const panel = document.getElementById('panel-' + idx);
    if (!panel || panel.dataset.rendered === '1') return;
    panel.dataset.rendered = '1';
    decorateCodeBlocks(panel);
    wrapTables(panel);
    renderMathInNode(panel);
}

/* Before printing / Save-as-PDF, make sure every panel is fully rendered (code
   labels, wrapped tables, typeset math) so the whole set captures correctly --
   the print stylesheet forces all panels visible. */
function renderAllPanels() {
    for (let i = 0; i < TAB_DATA.length; i++) renderPanelOnce(i);
}
window.addEventListener('beforeprint', renderAllPanels);

/* ───── Theme toggle ───── */
/* - Nagesh N Nazare - */

const themeToggleBtn = document.getElementById('themeToggle');

const ICON_SUN = '<svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M8 12a4 4 0 1 1 0-8 4 4 0 0 1 0 8Zm0-1.5a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5Zm5.657-8.157a.75.75 0 0 1 0 1.061l-1.061 1.06a.749.749 0 0 1-1.275-.326.749.749 0 0 1 .215-.734l1.06-1.06a.75.75 0 0 1 1.06 0Zm-9.193 9.193a.75.75 0 0 1 0 1.06l-1.06 1.061a.75.75 0 1 1-1.061-1.06l1.06-1.061a.75.75 0 0 1 1.061 0ZM8 0a.75.75 0 0 1 .75.75v1.5a.75.75 0 0 1-1.5 0V.75A.75.75 0 0 1 8 0ZM3 8a.75.75 0 0 1-.75.75H.75a.75.75 0 0 1 0-1.5h1.5A.75.75 0 0 1 3 8Zm13 0a.75.75 0 0 1-.75.75h-1.5a.75.75 0 0 1 0-1.5h1.5A.75.75 0 0 1 16 8Zm-8 5a.75.75 0 0 1 .75.75v1.5a.75.75 0 0 1-1.5 0v-1.5A.75.75 0 0 1 8 13Zm3.536-2.464a.75.75 0 0 1 1.06 0l1.061 1.06a.75.75 0 0 1-1.06 1.061l-1.061-1.06a.75.75 0 0 1 0-1.061Zm-8.132 0a.75.75 0 0 1 1.06 1.061l-1.06 1.06a.749.749 0 0 1-1.275-.326.749.749 0 0 1 .215-.734Z"></path></svg>';
const ICON_MOON = '<svg class="icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M9.598 1.591a.749.749 0 0 1 .785-.175 7.001 7.001 0 1 1-8.967 8.967.75.75 0 0 1 .961-.96 5.5 5.5 0 0 0 7.046-7.046.75.75 0 0 1 .175-.786Zm1.616 1.945a7 7 0 0 1-7.678 7.678 5.499 5.499 0 1 0 7.678-7.678Z"></path></svg>';

function getStoredTheme() {
    try { return localStorage.getItem('doc-theme'); } catch(e) { return null; }
}

const darkMql = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null;
function osTheme() { return (darkMql && darkMql.matches) ? 'dark' : 'light'; }

// Apply a theme. `persist` is true ONLY for an explicit user action; auto/OS
// applications must NOT write to storage, otherwise the very first auto theme
// would look like an explicit choice and we'd stop following the OS.
function setTheme(theme, persist) {
    document.body.setAttribute('data-theme', theme);
    themeToggleBtn.innerHTML = (theme === 'light' ? ICON_SUN : ICON_MOON);
    themeToggleBtn.title = theme === 'light'
        ? 'Switch to dark mode (Ctrl+Shift+L)'
        : 'Switch to light mode (Ctrl+Shift+L)';
    // Swap the liquid-glass material to this mode's preset (no-op until the
    // glass module has initialized at the end of the script).
    if (window.LiquidGlass) window.LiquidGlass.setMode(theme);
    if (persist) {
        try { localStorage.setItem('doc-theme', theme); } catch(e) {}
    }
}

function toggleTheme() {
    const current = document.body.getAttribute('data-theme') || 'dark';
    setTheme(current === 'dark' ? 'light' : 'dark', true);
}

(function initTheme() {
    const stored = getStoredTheme();
    if (stored === 'light' || stored === 'dark') {
        setTheme(stored, false);              // explicit user choice wins
    } else {
        setTheme(osTheme(), false);           // otherwise follow the OS (live)
    }
})();

// Live-follow the OS appearance while the reader hasn't picked a theme manually.
if (darkMql) {
    const onOsChange = (e) => {
        const stored = getStoredTheme();
        if (stored !== 'light' && stored !== 'dark') {
            setTheme(e.matches ? 'dark' : 'light', false);
        }
    };
    if (darkMql.addEventListener) darkMql.addEventListener('change', onOsChange);
    else if (darkMql.addListener) darkMql.addListener(onOsChange);  // older Safari
}

themeToggleBtn.addEventListener('click', toggleTheme);

document.addEventListener('keydown', (e) => {
    if ((e.ctrlKey || e.metaKey) && e.shiftKey && e.key === 'L') {
        e.preventDefault();
        toggleTheme();
    }
});

/* ───── Code color-scheme picker ─────
   A navbar dropdown that swaps the syntax-highlighting palette (VS Code,
   Monokai, One Dark, High Contrast, GitHub). Each scheme ships its own dark and
   light variant; the light/dark toggle above picks which variant is shown, so
   the two controls compose. The choice is remembered across visits. ───── */
/* - Nagesh N Nazare - */
const SCHEMES = %%SCHEME_DATA%%;
const DEFAULT_SCHEME = '%%DEFAULT_SCHEME%%';
// A few representative token colors per scheme, used for the menu swatches.
const SCHEME_SWATCHES = {
    vscode:       ['#569cd6', '#ce9178', '#dcdcaa', '#6a9955'],
    monokai:      ['#f92672', '#e6db74', '#a6e22e', '#ae81ff'],
    onedark:      ['#c678dd', '#98c379', '#61afef', '#e5c07b'],
    tokyonight:   ['#bb9af7', '#9ece6a', '#7aa2f7', '#e0af68'],
    ayu:          ['#ff8f40', '#aad94c', '#ffb454', '#59c2ff'],
    catppuccin:   ['#cba6f7', '#a6e3a1', '#89b4fa', '#fab387'],
    paper:        ['#9a3412', '#1d4e89', '#3f6212', '#6b21a8'],
    sage:         ['#0b7a60', '#a8550a', '#1f5f8b', '#6b46a8'],
    hacker:       ['#a6ff96', '#39ff14', '#00e676', '#76ff03'],
    gruvbox:      ['#fb4934', '#fabd2f', '#b8bb26', '#83a598'],
    nord:         ['#88c0d0', '#81a1c1', '#a3be8c', '#ebcb8b'],
    solarized:    ['#268bd2', '#2aa198', '#859900', '#cb4b16'],
    dracula:      ['#ff79c6', '#bd93f9', '#8be9fd', '#50fa7b'],
    amber:        ['#ffe082', '#ffb000', '#ff8f00', '#ffd54f'],
    monochrome:   ['#ffffff', '#a3a3a3', '#525252', '#171717'],
    classic:      ['#ff7b72', '#a5d6ff', '#d2a8ff', '#7ee787'],
    highcontrast: ['#4fc1ff', '#ffb86c', '#fff95e', '#4effe3']
};
const SCHEME_CHECK_SVG = '<svg class="scheme-check" viewBox="0 0 16 16" aria-hidden="true"><path fill="currentColor" d="M13.78 4.22a.75.75 0 0 1 0 1.06l-7.25 7.25a.75.75 0 0 1-1.06 0L1.72 8.78a.75.75 0 1 1 1.06-1.06L6 10.94l6.72-6.72a.75.75 0 0 1 1.06 0Z"></path></svg>';

const schemeToggleBtn = document.getElementById('schemeToggle');
const schemeMenu = document.getElementById('schemeMenu');

function getStoredScheme() {
    try { return localStorage.getItem('doc-scheme'); } catch(e) { return null; }
}

function setScheme(scheme, persist) {
    document.body.setAttribute('data-scheme', scheme);
    if (persist) { try { localStorage.setItem('doc-scheme', scheme); } catch(e) {} }
    schemeMenu.querySelectorAll('.scheme-item').forEach((el) => {
        const on = el.getAttribute('data-scheme') === scheme;
        el.classList.toggle('active', on);
        el.setAttribute('aria-checked', on ? 'true' : 'false');
    });
}

function buildSchemeMenu() {
    let html = '<div class="scheme-menu-title">Code color theme</div>';
    SCHEMES.forEach((s) => {
        const sw = (SCHEME_SWATCHES[s.id] || []).map(
            (c) => '<i style="background:' + c + '"></i>').join('');
        html += '<button class="scheme-item" role="menuitemradio" aria-checked="false"'
             +  ' data-scheme="' + s.id + '">'
             +  '<span class="swatch">' + sw + '</span>'
             +  '<span class="scheme-name">' + s.label + '</span>'
             +  SCHEME_CHECK_SVG + '</button>';
    });
    schemeMenu.innerHTML = html;
    schemeMenu.querySelectorAll('.scheme-item').forEach((el) => {
        el.addEventListener('click', () => {
            setScheme(el.getAttribute('data-scheme'), true);
            closeSchemeMenu();
        });
    });
}

function openSchemeMenu() {
    closeFontMenu();
    schemeMenu.classList.add('open');
    schemeMenu.setAttribute('aria-hidden', 'false');
    schemeToggleBtn.setAttribute('aria-expanded', 'true');
}
function closeSchemeMenu() {
    schemeMenu.classList.remove('open');
    schemeMenu.setAttribute('aria-hidden', 'true');
    schemeToggleBtn.setAttribute('aria-expanded', 'false');
}
function toggleSchemeMenu() {
    if (schemeMenu.classList.contains('open')) closeSchemeMenu();
    else openSchemeMenu();
}

buildSchemeMenu();
(function initScheme() {
    const stored = getStoredScheme();
    const valid = SCHEMES.some((s) => s.id === stored);
    setScheme(valid ? stored : DEFAULT_SCHEME, false);
})();

schemeToggleBtn.addEventListener('click', (e) => {
    e.stopPropagation();
    toggleSchemeMenu();
});
document.addEventListener('click', (e) => {
    if (schemeMenu.classList.contains('open') &&
        !schemeMenu.contains(e.target) && !schemeToggleBtn.contains(e.target)) {
        closeSchemeMenu();
    }
    if (fontMenu.classList.contains('open') &&
        !fontMenu.contains(e.target) && !fontToggleBtn.contains(e.target)) {
        closeFontMenu();
    }
});
document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && schemeMenu.classList.contains('open')) closeSchemeMenu();
    if (e.key === 'Escape' && fontMenu.classList.contains('open')) closeFontMenu();
});

/* ───── Reading font picker ─────
   Sets --font-sans and --font-mono on <body> as inline properties so the
   choice beats a scheme's built-in face (Paper uses Palatino). "Theme default"
   clears the override and lets the active scheme decide. Remembered across
   visits, same as the color theme. ───── */
const FONTS = [
    { group: 'Sans', id: 'inter', label: 'Inter',
      sans: '"Inter", -apple-system, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif',
      mono: '"JetBrains Mono", ui-monospace, "SF Mono", Menlo, Consolas, monospace' },
    { group: 'Sans', id: 'google-sans', label: 'Google Sans',
      sans: '"Google Sans", "Product Sans", Roboto, Arial, sans-serif',
      mono: '"JetBrains Mono", ui-monospace, "SF Mono", Menlo, Consolas, monospace' },
    { group: 'Sans', id: 'plex-sans', label: 'IBM Plex Sans',
      sans: '"IBM Plex Sans", "Segoe UI", sans-serif',
      mono: '"IBM Plex Mono", ui-monospace, Menlo, Consolas, monospace' },
    { group: 'Sans', id: 'system', label: 'System',
      sans: '-apple-system, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif',
      mono: 'ui-monospace, "SF Mono", Menlo, Consolas, monospace' },
    { group: 'Serif', id: 'iowan', label: 'Iowan Old Style',
      sans: '"Iowan Old Style", Palatino, "Palatino Linotype", "Book Antiqua", Georgia, serif',
      mono: '"JetBrains Mono", ui-monospace, "SF Mono", Menlo, Consolas, monospace' },
    { group: 'Serif', id: 'palatino', label: 'Palatino',
      sans: 'Palatino, "Palatino Linotype", "Book Antiqua", Georgia, serif',
      mono: '"JetBrains Mono", ui-monospace, "SF Mono", Menlo, Consolas, monospace' },
    { group: 'Serif', id: 'source-serif', label: 'Source Serif',
      sans: '"Source Serif 4", Palatino, Georgia, serif',
      mono: '"Source Code Pro", ui-monospace, Menlo, Consolas, monospace' },
    { group: 'Serif', id: 'georgia', label: 'Georgia',
      sans: 'Georgia, "Iowan Old Style", Palatino, serif',
      mono: '"JetBrains Mono", ui-monospace, "SF Mono", Menlo, Consolas, monospace' },
    { group: 'Mono', id: 'jetbrains', label: 'JetBrains Mono',
      sans: '"JetBrains Mono", ui-monospace, "SF Mono", Menlo, Consolas, monospace',
      mono: '"JetBrains Mono", ui-monospace, "SF Mono", Menlo, Consolas, monospace' },
    { group: 'Mono', id: 'firacode', label: 'Fira Code',
      sans: '"Fira Code", ui-monospace, "SF Mono", Menlo, Consolas, monospace',
      mono: '"Fira Code", ui-monospace, "SF Mono", Menlo, Consolas, monospace' },
    { group: 'Mono', id: 'plex-mono', label: 'IBM Plex Mono',
      sans: '"IBM Plex Mono", ui-monospace, Menlo, Consolas, monospace',
      mono: '"IBM Plex Mono", ui-monospace, Menlo, Consolas, monospace' },
    { group: 'Mono', id: 'source-code', label: 'Source Code Pro',
      sans: '"Source Code Pro", ui-monospace, Menlo, Consolas, monospace',
      mono: '"Source Code Pro", ui-monospace, Menlo, Consolas, monospace' }
];

const fontToggleBtn = document.getElementById('fontToggle');
const fontMenu = document.getElementById('fontMenu');

function getStoredFont() {
    try { return localStorage.getItem('doc-font'); } catch (e) { return null; }
}

function fontById(id) {
    for (let i = 0; i < FONTS.length; i++) {
        if (FONTS[i].id === id) return FONTS[i];
    }
    return null;
}

function setFont(id, persist) {
    const chosen = fontById(id);
    if (!chosen) {
        document.body.removeAttribute('data-font');
        document.body.style.removeProperty('--font-sans');
        document.body.style.removeProperty('--font-mono');
        if (persist) { try { localStorage.removeItem('doc-font'); } catch (e) {} }
    } else {
        document.body.setAttribute('data-font', chosen.id);
        document.body.style.setProperty('--font-sans', chosen.sans);
        document.body.style.setProperty('--font-mono', chosen.mono);
        if (persist) { try { localStorage.setItem('doc-font', chosen.id); } catch (e) {} }
    }
    const active = chosen ? chosen.id : 'theme';
    fontMenu.querySelectorAll('.scheme-item').forEach((el) => {
        const on = el.getAttribute('data-font') === active;
        el.classList.toggle('active', on);
        el.setAttribute('aria-checked', on ? 'true' : 'false');
    });
}

function buildFontMenu() {
    let html = '<div class="font-size-row">'
         + '<div class="scheme-menu-title">Size</div>'
         + '<div class="font-size-ctrl" role="group" aria-label="Font size">'
         + '<button type="button" class="font-size-step" id="fontSmaller" title="Decrease font size" aria-label="Decrease font size">−</button>'
         + '<button type="button" class="font-scale-label" id="fontScaleReset" title="Reset font size" aria-label="Reset font size">100%</button>'
         + '<button type="button" class="font-size-step" id="fontLarger" title="Increase font size" aria-label="Increase font size">+</button>'
         + '</div></div>';
    html += '<div class="scheme-menu-title">Reading font</div>';
    html += '<button class="scheme-item" role="menuitemradio" aria-checked="false" data-font="theme">'
         +  '<span class="scheme-name">Theme default</span>'
         +  SCHEME_CHECK_SVG + '</button>';
    let group = '';
    FONTS.forEach((f) => {
        if (f.group !== group) {
            group = f.group;
            html += '<div class="scheme-menu-title">' + group + '</div>';
        }
        const family = f.sans.replace(/"/g, "'");
        html += '<button class="scheme-item" role="menuitemradio" aria-checked="false"'
             +  ' data-font="' + f.id + '">'
             +  '<span class="scheme-name" style="font-family: ' + family + '">' + f.label + '</span>'
             +  SCHEME_CHECK_SVG + '</button>';
    });
    fontMenu.innerHTML = html;
    fontMenu.querySelectorAll('.scheme-item').forEach((el) => {
        el.addEventListener('click', () => {
            setFont(el.getAttribute('data-font'), true);
            closeFontMenu();
        });
    });
}

function openFontMenu() {
    closeSchemeMenu();
    fontMenu.classList.add('open');
    fontMenu.setAttribute('aria-hidden', 'false');
    fontToggleBtn.setAttribute('aria-expanded', 'true');
}
function closeFontMenu() {
    fontMenu.classList.remove('open');
    fontMenu.setAttribute('aria-hidden', 'true');
    fontToggleBtn.setAttribute('aria-expanded', 'false');
}
function toggleFontMenu() {
    if (fontMenu.classList.contains('open')) closeFontMenu();
    else openFontMenu();
}

buildFontMenu();
(function initFont() {
    const stored = getStoredFont();
    setFont(fontById(stored) ? stored : 'theme', false);
})();

fontToggleBtn.addEventListener('click', (e) => {
    e.stopPropagation();
    toggleFontMenu();
});

/* ───── Reading size ─────
   Steps --font-scale on the article (prose, headings, code, tables). The
   percent in the middle snaps back to the designed size. Remembered like the
   font face. ───── */
const FONT_SCALE_MIN = 0.8;
const FONT_SCALE_MAX = 1.6;
const FONT_SCALE_STEP = 0.1;
const fontSmallerBtn = document.getElementById('fontSmaller');
const fontLargerBtn = document.getElementById('fontLarger');
const fontScaleResetBtn = document.getElementById('fontScaleReset');

function clampFontScale(n) {
    const s = Math.round(Number(n) * 10) / 10;
    if (!isFinite(s)) return 1;
    if (s < FONT_SCALE_MIN) return FONT_SCALE_MIN;
    if (s > FONT_SCALE_MAX) return FONT_SCALE_MAX;
    return s;
}

function setFontScale(scale, persist) {
    const s = clampFontScale(scale);
    document.documentElement.style.setProperty('--font-scale', String(s));
    if (persist) { try { localStorage.setItem('doc-font-scale', String(s)); } catch (e) {} }
    const pct = Math.round(s * 100) + '%';
    fontScaleResetBtn.textContent = pct;
    fontSmallerBtn.disabled = s <= FONT_SCALE_MIN;
    fontLargerBtn.disabled = s >= FONT_SCALE_MAX;
    fontSmallerBtn.title = 'Decrease font size (' + pct + ')';
    fontLargerBtn.title = 'Increase font size (' + pct + ')';
}

function getStoredFontScale() {
    try { return localStorage.getItem('doc-font-scale'); } catch (e) { return null; }
}

(function initFontScale() {
    const stored = parseFloat(getStoredFontScale());
    setFontScale(isFinite(stored) ? stored : 1, false);
})();

fontSmallerBtn.addEventListener('click', () => {
    const cur = parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--font-scale')) || 1;
    setFontScale(cur - FONT_SCALE_STEP, true);
});
fontLargerBtn.addEventListener('click', () => {
    const cur = parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--font-scale')) || 1;
    setFontScale(cur + FONT_SCALE_STEP, true);
});
fontScaleResetBtn.addEventListener('click', () => setFontScale(1, true));

/* ───── Quick document jump: press "g", type a document number, then Enter
   (or just pause) to jump. Escape or "g" again cancels. ───── */
/* - Nagesh N Nazare - */
(function initGotoJump() {
    const badge = document.getElementById('gjumpBadge');
    const numEl = document.getElementById('gjumpNum');
    let active = false, buffer = '', timer = null;

    function isTyping() {
        const el = document.activeElement;
        return el && ['INPUT', 'TEXTAREA', 'SELECT'].includes(el.tagName);
    }
    function searchOpen() {
        const ov = document.getElementById('searchOverlay');
        return ov && ov.classList.contains('open');
    }
    function show() {
        if (!badge) return;
        if (numEl) numEl.textContent = buffer || '#';
        badge.classList.add('show');
    }
    function reset() {
        active = false; buffer = '';
        if (timer) { clearTimeout(timer); timer = null; }
        if (badge) badge.classList.remove('show');
    }
    function arm() {
        if (timer) clearTimeout(timer);
        timer = setTimeout(commit, 1100);
    }
    function commit() {
        const n = parseInt(buffer, 10);
        reset();
        if (!isNaN(n) && n >= 1 && n <= TAB_DATA.length) {
            if (typeof pushHistory === 'function') pushHistory();
            activateTab(n - 1);
        }
    }
    // gn / gp: jump to the next / previous document.
    function step(delta) {
        const cur = (typeof currentTabIdx === 'function') ? currentTabIdx() : 0;
        const next = Math.min(Math.max(cur + delta, 0), TAB_DATA.length - 1);
        reset();
        if (next !== cur) {
            if (typeof pushHistory === 'function') pushHistory();
            activateTab(next);
        }
    }

    document.addEventListener('keydown', (e) => {
        if (e.ctrlKey || e.metaKey || e.altKey) return;
        if (searchOpen()) return;
        if (!active) {
            if (e.key === 'g' && !isTyping()) {
                e.preventDefault();
                active = true; buffer = '';
                show(); arm();
            }
            return;
        }
        if (e.key >= '0' && e.key <= '9') {
            e.preventDefault();
            buffer += e.key;
            show(); arm();
        } else if (e.key === 'Enter') {
            e.preventDefault();
            commit();
        } else if (buffer === '' && (e.key === 'n' || e.key === 'N')) {
            e.preventDefault();
            step(1);
        } else if (buffer === '' && (e.key === 'p' || e.key === 'P')) {
            e.preventDefault();
            step(-1);
        } else {
            e.preventDefault();
            reset();
        }
    });
})();

/* ───── Tab activation ───── */
/* - Nagesh N Nazare - */

function activateTab(idx, resetScroll) {
    if (resetScroll === undefined) resetScroll = true;
    document.querySelectorAll('.tab-content').forEach(p => p.classList.remove('active'));
    document.getElementById('panel-' + idx).classList.add('active');
    renderPanelOnce(idx);
    docSelect.value = String(idx);
    docList.querySelectorAll('a').forEach(a => {
        a.classList.toggle('nav-doc-active', parseInt(a.dataset.docIdx, 10) === idx);
    });
    const activeLink = docList.querySelector(`a[data-doc-idx="${idx}"]`);
    if (activeLink) {
        // Keep only the open file's directory chain expanded; collapse the rest.
        docList.querySelectorAll('.nav-dir-item.expanded').forEach(d => d.classList.remove('expanded'));
        let parent = activeLink.closest('.nav-dir-item');
        while (parent) {
            parent.classList.add('expanded');
            parent = parent.parentElement.closest('.nav-dir-item');
        }
    }
    if (window.innerWidth <= 1024) {
        sidebarNav.classList.add('collapsed');
        document.body.classList.add('sidebar-collapsed');
        const tSidebar = document.getElementById('tocSidebar');
        if (tSidebar) {
            tSidebar.classList.add('collapsed');
            document.body.classList.add('toc-collapsed');
        }
    }
    history.replaceState(null, null, '#tab-' + idx);
    if (typeof buildToc === 'function') buildToc(idx);
    // Reflect the active document's title in the condensing navbar. Use the
    // full name (including any leading number) so it matches the picker exactly.
    if (navDocTitle && TAB_DATA[idx]) {
        navDocTitle.textContent = TAB_DATA[idx].name;
    }
    if (typeof updateDocNav === 'function') updateDocNav(idx);
    // Jump back to the top when switching documents so the reader starts at
    // the beginning rather than wherever the previous doc was scrolled to.
    if (resetScroll) {
        window.scrollTo({ top: 0, behavior: 'auto' });
        document.body.classList.remove('nav-condensed');
        navLastY = 0;
    }
    LS.set('doc-last-idx', String(idx));
}

/* ───── Lightweight state persistence (no per-scroll writes) ─────
   Remembers the last document, sidebar/TOC open state and scroll position so
   reopening the file resumes where you left off. Writes happen only on tab
   switch, panel toggle and page hide -- never during scrolling. */
/* - Nagesh N Nazare - */
// All persisted state is namespaced per generated doc set, because every
// file:// page shares a single localStorage origin -- without this, bookmarks,
// theme and last-open state would leak between different generated HTML files.
const STORAGE_NS = '%%STORAGE_NS%%';
const LS = {
    get(k) { try { return localStorage.getItem(STORAGE_NS + k); } catch (e) { return null; } },
    set(k, v) { try { localStorage.setItem(STORAGE_NS + k, v); } catch (e) {} },
};

/* ───── Section bookmarks (persisted in localStorage) ───── */
/* - Nagesh N Nazare - */
const BOOKMARKS_KEY = 'doc-bookmarks';
let bookmarks = (function () {
    try { return JSON.parse(LS.get(BOOKMARKS_KEY) || '[]') || []; }
    catch (e) { return []; }
})();

function saveBookmarks() { LS.set(BOOKMARKS_KEY, JSON.stringify(bookmarks)); }
function isBookmarked(tab, id) { return bookmarks.some(b => b.tab === tab && b.id === id); }

function toggleBookmark(tab, id, title) {
    const i = bookmarks.findIndex(b => b.tab === tab && b.id === id);
    let on;
    if (i >= 0) { bookmarks.splice(i, 1); on = false; }
    else {
        bookmarks.push({ tab: tab, id: id, title: title,
            doc: (TAB_DATA[tab] ? cleanName(TAB_DATA[tab].name) : '') });
        on = true;
    }
    saveBookmarks();
    renderBookmarks();
    return on;
}

function removeBookmark(tab, id) {
    const i = bookmarks.findIndex(b => b.tab === tab && b.id === id);
    if (i < 0) return;
    bookmarks.splice(i, 1);
    saveBookmarks();
    renderBookmarks();
    const esc = (window.CSS && CSS.escape) ? CSS.escape(id) : id.replace(/(["\\])/g, '\\$1');
    const star = document.querySelector('#panel-' + tab + ' .heading-bookmark[data-hid="' + esc + '"]');
    if (star) { star.classList.remove('on'); star.title = 'Bookmark this section'; }
}

// Reflect stored state onto the (lazily created) heading stars of a panel.
function syncBookmarkStars(panelIdx) {
    const panel = document.getElementById('panel-' + panelIdx);
    if (!panel) return;
    panel.querySelectorAll('.heading-bookmark').forEach(b => {
        const on = isBookmarked(panelIdx, b.dataset.hid);
        b.classList.toggle('on', on);
        b.title = on ? 'Remove bookmark' : 'Bookmark this section';
    });
}

function renderBookmarks() {
    const section = document.getElementById('bookmarkSection');
    const list = document.getElementById('bookmarkList');
    if (!section || !list) return;
    list.innerHTML = '';
    if (!bookmarks.length) { section.hidden = true; return; }
    section.hidden = false;
    bookmarks.forEach(b => {
        const li = document.createElement('li');
        const a = document.createElement('a');
        a.href = '#';
        a.className = 'nav-h2';
        a.title = (b.title || '') + (b.doc ? ' \u2014 ' + b.doc : '');
        a.innerHTML = '<span class="bm-label">' + escapeHtml(b.title || '(section)') +
            '<span class="bm-doc">' + escapeHtml(b.doc || '') + '</span></span>';
        a.addEventListener('click', e => {
            e.preventDefault();
            if (typeof pushHistory === 'function') pushHistory();
            gotoAnchor(b.tab, b.id);
        });
        const rm = document.createElement('button');
        rm.type = 'button';
        rm.className = 'bm-remove';
        rm.title = 'Remove bookmark';
        rm.setAttribute('aria-label', 'Remove bookmark');
        rm.innerHTML = XMARK_ICON;
        rm.addEventListener('click', e => {
            e.preventDefault();
            e.stopPropagation();
            removeBookmark(b.tab, b.id);
        });
        a.appendChild(rm);
        li.appendChild(a);
        list.appendChild(li);
    });
}
renderBookmarks();

function persistScroll() {
    LS.set('doc-last-idx', String(currentTabIdx()));
    LS.set('doc-last-y', String(Math.round(window.scrollY)));
}
window.addEventListener('pagehide', persistScroll);
document.addEventListener('visibilitychange', function () {
    if (document.visibilityState === 'hidden') persistScroll();
});

/* ───── Search index: pre-extract plain text per block ───── */
/* - Nagesh N Nazare - */

const searchIndex = [];

// Only leaf blocks (and headings) are indexed. Wrapper containers
// (div, details, ul, table, ...) are recursed into but NOT indexed
// themselves, otherwise the same region gets added multiple times
// (container + child + leaf) and search results — and their previews —
// come out as consecutive near-duplicates.
const LEAF_BLOCK = /^(P|LI|TD|TH|BLOCKQUOTE|PRE|DT|DD|FIGCAPTION|SUMMARY|H[1-6])$/;
const HAS_BLOCK_DESC = 'p,li,td,th,blockquote,pre,dt,dd,figcaption,summary,' +
    'h1,h2,h3,h4,h5,h6,ul,ol,dl,table,thead,tbody,tr,div,details,section,article,figure';

/* Flatten a tab body into an ordered list of leaf blocks. Shared by the index
   builder and the live preview so a result's blockNo maps back to the exact
   source element (letting the preview clone real, formatted HTML). */
function collectBlocks(root) {
    const out = [];
    let currentHeading = '';
    (function walk(node) {
        for (const child of node.childNodes) {
            if (child.nodeType !== Node.ELEMENT_NODE) continue;
            const tag = child.tagName;
            if (/^H[1-6]$/.test(tag)) currentHeading = child.textContent.trim();
            if (LEAF_BLOCK.test(tag)) {
                out.push({ el: child, heading: currentHeading, tag: tag });
                continue;
            }
            if (child.querySelector(HAS_BLOCK_DESC)) walk(child);
            else out.push({ el: child, heading: currentHeading, tag: tag });
        }
    })(root);
    return out;
}

TAB_DATA.forEach((tab, tabIdx) => {
    const tmp = document.createElement('div');
    tmp.innerHTML = tab.body;
    collectBlocks(tmp).forEach((b, blockNo) => {
        const text = b.el.textContent.trim();
        if (text.length > 0) {
            searchIndex.push({
                tabIdx: tabIdx,
                tabName: tab.name,
                heading: b.heading,
                text: text,
                tag: b.tag,
                blockNo: blockNo
            });
        }
    });
});

/* ───── Search overlay logic ───── */
/* - Nagesh N Nazare - */

const overlay = document.getElementById('searchOverlay');
const searchInput = document.getElementById('searchInput');
const searchTrigger = document.getElementById('searchTrigger');
const srBody = document.getElementById('srBody');
const srPreview = document.getElementById('srPreview');
const srCount = document.getElementById('srCount');
let srActiveIdx = -1;
let srResults = [];

function openSearch() {
    overlay.classList.add('open');
    searchInput.value = '';
    searchInput.focus();
    srBody.innerHTML = '<div class="sr-empty">Type to search across all tabs</div>';
    if (srPreview) srPreview.innerHTML = '<div class="sr-empty sr-pv-hint">Preview appears here</div>';
    srCount.textContent = '';
    srActiveIdx = -1;
    srResults = [];
}

function closeSearch() {
    overlay.classList.remove('open');
    searchInput.value = '';
}

searchTrigger.addEventListener('click', openSearch);

overlay.addEventListener('click', (e) => {
    if (e.target === overlay) closeSearch();
});

document.addEventListener('keydown', (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key === 'k') {
        e.preventDefault();
        if (overlay.classList.contains('open')) closeSearch();
        else openSearch();
        return;
    }
    if (e.key === '/' && !overlay.classList.contains('open') &&
        !['INPUT','TEXTAREA','SELECT'].includes(document.activeElement.tagName)) {
        e.preventDefault();
        openSearch();
        return;
    }
    if (e.key === 'Escape' && overlay.classList.contains('open')) {
        closeSearch();
        return;
    }
    if (overlay.classList.contains('open')) {
        if (e.key === 'ArrowDown') {
            e.preventDefault();
            if (srResults.length > 0) {
                srActiveIdx = Math.min(srActiveIdx + 1, srResults.length - 1);
                updateActiveResult();
            }
        } else if (e.key === 'ArrowUp') {
            e.preventDefault();
            if (srResults.length > 0) {
                srActiveIdx = Math.max(srActiveIdx - 1, 0);
                updateActiveResult();
            }
        } else if (e.key === 'Enter') {
            e.preventDefault();
            if (srActiveIdx >= 0 && srActiveIdx < srResults.length) {
                navigateToResult(srResults[srActiveIdx]);
            }
        }
    }
});

function updateActiveResult() {
    srBody.querySelectorAll('.sr-item').forEach((el, i) => {
        el.classList.toggle('sr-active', i === srActiveIdx);
    });
    const active = srBody.querySelector('.sr-active');
    if (active) active.scrollIntoView({ block: 'nearest' });
    renderPreview(srResults[srActiveIdx]);
}

function escapeRegex(s) { return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); }

/* Parse a tab body into leaf blocks on demand, caching the most recent one so
   scrolling through several results in the same doc doesn't re-parse each time. */
let pvCache = { tabIdx: -1, blocks: null };
function pvBlocks(tabIdx) {
    if (pvCache.tabIdx === tabIdx && pvCache.blocks) return pvCache.blocks;
    const tmp = document.createElement('div');
    tmp.innerHTML = (TAB_DATA[tabIdx] && TAB_DATA[tabIdx].body) || '';
    pvCache = { tabIdx: tabIdx, blocks: collectBlocks(tmp), root: tmp };
    return pvCache.blocks;
}

/* Wrap every case-insensitive occurrence of query inside a subtree's text
   nodes with <mark>, leaving the surrounding formatted markup intact. */
function highlightIn(root, query) {
    if (!query) return;
    const re = new RegExp(escapeRegex(query), 'gi');
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null);
    const nodes = [];
    let n;
    while ((n = walker.nextNode())) nodes.push(n);
    nodes.forEach(tn => {
        const val = tn.nodeValue;
        re.lastIndex = 0;
        if (!re.test(val)) return;
        re.lastIndex = 0;
        const frag = document.createDocumentFragment();
        let last = 0, m;
        while ((m = re.exec(val)) !== null) {
            if (m.index > last) frag.appendChild(document.createTextNode(val.slice(last, m.index)));
            const mk = document.createElement('mark');
            mk.textContent = m[0];
            frag.appendChild(mk);
            last = m.index + m[0].length;
            if (m.index === re.lastIndex) re.lastIndex++;
        }
        if (last < val.length) frag.appendChild(document.createTextNode(val.slice(last)));
        tn.parentNode.replaceChild(frag, tn);
    });
}

function pvIsLight(el) {
    return el && el.textContent.trim().length > 0 &&
        !el.querySelector('img,svg,canvas,video');
}

/* Render the actual matched block (plus a light sibling on each side for
   context) as formatted HTML, reusing the page's .tab-content styling so code,
   lists, tables and emphasis look just like they do in the document. */
function renderPreview(result) {
    if (!srPreview) return;
    if (!result) {
        srPreview.innerHTML = '<div class="sr-empty sr-pv-hint">Preview appears here</div>';
        return;
    }
    const query = searchInput.value.trim();

    const doc = document.createElement('div');
    doc.className = 'sr-pv-doc';
    doc.textContent = result.tabName;
    const head = document.createElement('div');
    head.className = 'sr-pv-head';
    if (result.heading) head.textContent = result.heading;

    const render = document.createElement('div');
    render.className = 'sr-pv-render tab-content';

    const blocks = pvBlocks(result.tabIdx);
    const block = blocks && blocks[result.blockNo];
    const el = block && block.el;

    if (el) {
        const prev = el.previousElementSibling;
        const next = el.nextElementSibling;
        if (pvIsLight(prev)) render.appendChild(prev.cloneNode(true));
        const hit = el.cloneNode(true);
        hit.classList.add('sr-pv-hit');
        render.appendChild(hit);
        if (pvIsLight(next)) render.appendChild(next.cloneNode(true));
        highlightIn(render, query);
    } else {
        // Fallback: block lookup failed, show plain matched text.
        const p = document.createElement('p');
        p.textContent = result.text;
        render.appendChild(p);
        highlightIn(render, query);
    }

    srPreview.innerHTML = '';
    srPreview.appendChild(doc);
    if (result.heading) srPreview.appendChild(head);
    srPreview.appendChild(render);
}

function highlightSnippet(text, query, maxLen) {
    const lower = text.toLowerCase();
    const qLower = query.toLowerCase();
    const pos = lower.indexOf(qLower);
    if (pos < 0) return text.substring(0, maxLen);

    const pad = Math.floor((maxLen - query.length) / 2);
    let start = Math.max(0, pos - pad);
    let end = Math.min(text.length, pos + query.length + pad);
    let snippet = text.substring(start, end);
    if (start > 0) snippet = '...' + snippet;
    if (end < text.length) snippet = snippet + '...';

    const re = new RegExp('(' + escapeRegex(query) + ')', 'gi');
    return snippet.replace(re, '<mark>$1</mark>');
}

let searchTimer = null;
searchInput.addEventListener('input', () => {
    clearTimeout(searchTimer);
    searchTimer = setTimeout(runSearch, 120);
});

function runSearch() {
    const query = searchInput.value.trim();
    if (query.length < 2) {
        srBody.innerHTML = '<div class="sr-empty">Type at least 2 characters</div>';
        srCount.textContent = '';
        srResults = [];
        srActiveIdx = -1;
        renderPreview(null);
        return;
    }

    const qLower = query.toLowerCase();
    const matches = [];
    const seen = new Set();

    for (const entry of searchIndex) {
        if (entry.text.toLowerCase().includes(qLower)) {
            const key = entry.tabIdx + ':' + entry.heading + ':' + entry.text.substring(0, 80);
            if (seen.has(key)) continue;
            seen.add(key);
            matches.push(entry);
            if (matches.length >= 100) break;
        }
    }

    srResults = matches;
    srActiveIdx = matches.length > 0 ? 0 : -1;

    if (matches.length === 0) {
        srBody.innerHTML = '<div class="sr-empty">No results for "' +
            query.replace(/</g,'&lt;') + '"</div>';
        srCount.textContent = '0 results';
        renderPreview(null);
        return;
    }

    srCount.textContent = matches.length >= 100 ? '100+ results' : matches.length + ' result' + (matches.length > 1 ? 's' : '');

    let html = '';
    matches.forEach((m, i) => {
        const snippet = highlightSnippet(m.text, query, 160);
        html += '<div class="sr-item' + (i === 0 ? ' sr-active' : '') + '" data-ridx="' + i + '">';
        html += '<div class="sr-item-tab">' + m.tabName + '</div>';
        if (m.heading) html += '<div class="sr-item-heading">' + m.heading.replace(/</g,'&lt;') + '</div>';
        html += '<div class="sr-item-snippet">' + snippet + '</div>';
        html += '</div>';
    });
    srBody.innerHTML = html;

    srBody.querySelectorAll('.sr-item').forEach(el => {
        el.addEventListener('click', () => {
            const idx = parseInt(el.dataset.ridx, 10);
            navigateToResult(srResults[idx]);
        });
        el.addEventListener('mouseenter', () => {
            const idx = parseInt(el.dataset.ridx, 10);
            if (idx !== srActiveIdx) {
                srActiveIdx = idx;
                updateActiveResult();
            }
        });
    });

    renderPreview(matches[0]);
}

function navigateToResult(result) {
    const savedQuery = searchInput.value.trim() || result.text.substring(0, 20);
    pushHistory();
    closeSearch();
    activateTab(result.tabIdx, false);

    requestAnimationFrame(() => {
        clearHighlights();
        const panel = document.getElementById('panel-' + result.tabIdx);
        const qLower = savedQuery.toLowerCase();
        const qLen = savedQuery.length;

        const hits = [];
        const walker = document.createTreeWalker(panel, NodeFilter.SHOW_TEXT);
        while (walker.nextNode()) {
            const node = walker.currentNode;
            const idx = node.textContent.toLowerCase().indexOf(qLower);
            if (idx >= 0) {
                hits.push({ node: node, offset: idx });
            }
        }

        let firstMark = null;
        for (let i = hits.length - 1; i >= 0; i--) {
            const h = hits[i];
            const range = document.createRange();
            range.setStart(h.node, h.offset);
            range.setEnd(h.node, h.offset + qLen);
            const mark = document.createElement('span');
            mark.className = 'search-highlight';
            mark.dataset.searchHighlight = '1';
            try { range.surroundContents(mark); firstMark = mark; } catch(e) {}
        }

        if (firstMark) {
            firstMark.scrollIntoView({ behavior: 'smooth', block: 'center' });
        }

        setTimeout(clearHighlights, 6000);
    });
}

function clearHighlights() {
    document.querySelectorAll('[data-search-highlight]').forEach(el => {
        const parent = el.parentNode;
        parent.replaceChild(document.createTextNode(el.textContent), el);
        parent.normalize();
    });
}

/* ───── Sidebar TOC + scroll spy ───── */
/* - Nagesh N Nazare - */

const sidebarNav = document.getElementById('sidebarNav');
const navList = document.getElementById('navList');
const sidebarToggle = document.getElementById('sidebarToggle');
const readProgress = document.getElementById('readProgress');
const toTopBtn = document.getElementById('toTop');
let currentTocHeadings = [];

function buildToc(panelIdx) {
    navList.innerHTML = '';
    currentTocHeadings = [];
    const panel = document.getElementById('panel-' + panelIdx);
    if (!panel) return;
    const headings = panel.querySelectorAll('h1, h2, h3, h4');
    // Stack of open nested lists so deeper headings nest under shallower ones,
    // giving the TOC a real tree (with per-level dashed indent guides).
    const tocStack = [{ level: 0, container: navList }];
    headings.forEach((h, i) => {
        if (!h.id) h.id = 'autoid-' + panelIdx + '-' + i;
        // Capture the clean heading text once (before any permalink anchor is
        // added) so the TOC label never picks up the trailing '#'.
        let title = h.getAttribute('data-title');
        if (title === null) {
            title = h.textContent;
            h.setAttribute('data-title', title);
            // Add a hover-revealed permalink anchor (built lazily, only for the
            // doc currently being viewed).
            const perma = document.createElement('a');
            perma.className = 'heading-anchor';
            perma.href = '#' + h.id;
            perma.textContent = '#';
            perma.setAttribute('aria-label', 'Copy link to this section');
            perma.title = 'Copy link to this section';
            const headingId = h.id;
            perma.addEventListener('click', function(e) {
                e.preventDefault();
                // Keep the doc-content click handler from also firing (it would
                // re-run scroll/history logic and resolve duplicate ids).
                e.stopPropagation();
                const url = location.href.split('#')[0] + '#' + headingId;
                const flash = function() {
                    perma.classList.remove('copied');
                    // Force reflow so the animation restarts on rapid clicks.
                    void perma.offsetWidth;
                    perma.classList.add('copied');
                    setTimeout(function() { perma.classList.remove('copied'); }, 1400);
                };
                if (navigator.clipboard && navigator.clipboard.writeText) {
                    navigator.clipboard.writeText(url).then(flash).catch(function() { fallbackCopy(url, flash); });
                } else {
                    fallbackCopy(url, flash);
                }
                history.replaceState(null, '', '#' + headingId);
                scrollToTarget(h);
            });
            h.appendChild(perma);

            // Bookmark star toggle for this section.
            const bm = document.createElement('button');
            bm.type = 'button';
            bm.className = 'heading-bookmark';
            bm.dataset.hid = headingId;
            bm.innerHTML = STAR_ICON;
            const bmTitle = title;
            bm.addEventListener('click', function(e) {
                e.preventDefault();
                e.stopPropagation();
                const on = toggleBookmark(panelIdx, headingId, bmTitle);
                bm.classList.toggle('on', on);
                bm.title = on ? 'Remove bookmark' : 'Bookmark this section';
            });
            h.appendChild(bm);
        }
        const level = h.tagName.substring(1);
        const li = document.createElement('li');
        const a = document.createElement('a');
        a.href = '#' + h.id;
        a.textContent = title;
        a.className = 'nav-h' + level;
        a.title = title;
        a.dataset.headingId = h.id;
        a.addEventListener('click', function(e) {
            e.preventDefault();
            h.scrollIntoView({ behavior: 'smooth', block: 'start' });
        });
        li.appendChild(a);
        // Nest under the nearest shallower heading; each nesting level draws a
        // dashed vertical indent guide via the .toc-sub border.
        const lvl = parseInt(level, 10);
        while (tocStack.length > 1 && tocStack[tocStack.length - 1].level >= lvl) {
            tocStack.pop();
        }
        tocStack[tocStack.length - 1].container.appendChild(li);
        const sub = document.createElement('ul');
        sub.className = 'toc-sub';
        li.appendChild(sub);
        tocStack.push({ level: lvl, container: sub });
        currentTocHeadings.push({ el: h, link: a });
    });
    if (typeof syncBookmarkStars === 'function') syncBookmarkStars(panelIdx);
    updateScrollSpy();
}

/* Single rAF-throttled scroll handler drives scroll-spy, the reading-progress
   bar and the back-to-top button -- one listener doing all the work keeps
   scrolling smooth (no extra runtime over the original two listeners). */
let spyRaf = null;
function updateScrollSpy() {
    if (spyRaf) return;
    spyRaf = requestAnimationFrame(() => {
        spyRaf = null;
        const scrollY = window.scrollY;

        // Reading progress + back-to-top (run regardless of TOC contents).
        const max = document.documentElement.scrollHeight - window.innerHeight;
        const pct = max > 0 ? Math.min(100, (scrollY / max) * 100) : 0;
        if (readProgress) readProgress.style.width = pct + '%';

        if (currentTocHeadings.length === 0) return;
        // Viewport-relative position of each heading. offsetTop can't be used
        // here: section <h2>s live inside a position:relative <summary>, so their
        // offsetTop is measured from that summary (~0) rather than the document,
        // which made the spy skip those sections. getBoundingClientRect().top is
        // always relative to the viewport, so every heading is comparable.
        const offset = 100;
        let activeEntry = currentTocHeadings[0];
        for (const entry of currentTocHeadings) {
            if (entry.el.getBoundingClientRect().top <= offset) {
                activeEntry = entry;
            } else {
                break;
            }
        }
        currentTocHeadings.forEach(e => e.link.classList.remove('nav-active'));
        if (activeEntry) {
            // Only update the highlight. Do NOT programmatically scroll either
            // sidebar -- they should stay put and move only when the user
            // scrolls them. (The previous code scrolled the wrong sidebar, the
            // left document list, which made it jump to the top on every click.)
            activeEntry.link.classList.add('nav-active');
        }
    });
}

/* ───── iOS-style condensing navbar (hide on scroll down, show on scroll up) ───── */
/* - Nagesh N Nazare - */
function updateNavCondense() {
    const y = window.scrollY;
    const NAV_TOP = 8;       // always expanded near the very top
    const NAV_TRIGGER = 72;  // must scroll past this before condensing
    const DELTA = 5;         // ignore tiny jitters
    // The back-to-top button mirrors the navbar, but inverted: it APPEARS when
    // you scroll down (navbar condenses) and hides when you scroll up (navbar
    // re-expands), instead of a fixed scroll-distance threshold.
    if (y <= NAV_TOP) {
        document.body.classList.remove('nav-condensed');
        if (toTopBtn) toTopBtn.classList.remove('show');
    } else if (y > navLastY + DELTA && y > NAV_TRIGGER) {
        document.body.classList.add('nav-condensed');    // scrolling down
        if (toTopBtn) toTopBtn.classList.add('show');
    } else if (y < navLastY - DELTA) {
        document.body.classList.remove('nav-condensed');  // scrolling up
        if (toTopBtn) toTopBtn.classList.remove('show');
    }
    navLastY = y;
}

/* One scroll listener for everything (was two). */
window.addEventListener('scroll', function () {
    updateNavCondense();
    updateScrollSpy();
}, { passive: true });

if (toTopBtn) {
    toTopBtn.addEventListener('click', function () {
        window.scrollTo({ top: 0, behavior: 'smooth' });
    });
}

const tocSidebar = document.getElementById('tocSidebar');
const tocToggle = document.getElementById('tocToggle');

/* Expand only the open file's directory chain and scroll it into view inside
   the sidebar, so opening the sidebar (Ctrl/⌘+B) always points at the file
   you are reading -- even inside a long, deeply-nested document list. */
function revealActiveInSidebar() {
    const idx = currentTabIdx();
    const activeLink = docList.querySelector('a[data-doc-idx="' + idx + '"]');
    if (!activeLink) return;
    docList.querySelectorAll('.nav-dir-item.expanded').forEach(d => d.classList.remove('expanded'));
    let parent = activeLink.closest('.nav-dir-item');
    while (parent) {
        parent.classList.add('expanded');
        parent = parent.parentElement.closest('.nav-dir-item');
    }
    // Center the active entry once the open animation has laid the list out.
    requestAnimationFrame(() => requestAnimationFrame(() => {
        const cRect = sidebarNav.getBoundingClientRect();
        const lRect = activeLink.getBoundingClientRect();
        sidebarNav.scrollTop += (lRect.top - cRect.top)
            - (sidebarNav.clientHeight / 2) + (lRect.height / 2);
    }));
}

function toggleSidebar() {
    const collapsed = sidebarNav.classList.toggle('collapsed');
    document.body.classList.toggle('sidebar-collapsed', collapsed);
    if (!collapsed && window.innerWidth <= 1024) {
        tocSidebar.classList.add('collapsed');
        document.body.classList.add('toc-collapsed');
    }
    if (!collapsed) revealActiveInSidebar();
    LS.set('doc-sidebar', collapsed ? 'closed' : 'open');
}

function toggleToc() {
    const collapsed = tocSidebar.classList.toggle('collapsed');
    document.body.classList.toggle('toc-collapsed', collapsed);
    if (!collapsed && window.innerWidth <= 1024) {
        sidebarNav.classList.add('collapsed');
        document.body.classList.add('sidebar-collapsed');
    }
    LS.set('doc-toc', collapsed ? 'closed' : 'open');
}

sidebarToggle.addEventListener('click', toggleSidebar);
tocToggle.addEventListener('click', toggleToc);

document.addEventListener('click', (e) => {
    if (window.innerWidth <= 1024) {
        if (!sidebarNav.contains(e.target) && !tocSidebar.contains(e.target) &&
            !sidebarToggle.contains(e.target) && !tocToggle.contains(e.target)) {
            sidebarNav.classList.add('collapsed');
            document.body.classList.add('sidebar-collapsed');
            tocSidebar.classList.add('collapsed');
            document.body.classList.add('toc-collapsed');
        }
    }
});

document.addEventListener('keydown', (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key === 'b' && !overlay.classList.contains('open')) {
        e.preventDefault();
        toggleSidebar();
    }
    if ((e.ctrlKey || e.metaKey) && e.key === 'i' && !overlay.classList.contains('open')) {
        e.preventDefault();
        toggleToc();
    }
});

/* ───── Anchor + cross-document link interception ───── */
/* - Nagesh N Nazare - */

/* Find an element by id, preferring the given panel (heading ids can collide
   across documents because each file is converted independently). */
function findById(id, preferredPanel) {
    if (preferredPanel) {
        const scoped = preferredPanel.querySelector('[id="' + id.replace(/(["\\])/g, '\\$1') + '"]');
        if (scoped) return scoped;
    }
    return document.getElementById(id);
}

function scrollToTarget(target) {
    // If the target sits inside a folded <details> section, open its ancestor
    // chain first so the scroll lands on visible content.
    let d = target.closest ? target.closest('details') : null;
    while (d) {
        d.open = true;
        d = d.parentElement ? d.parentElement.closest('details') : null;
    }
    requestAnimationFrame(() => target.scrollIntoView({ behavior: 'smooth', block: 'start' }));
}

function gotoAnchor(idx, anchor) {
    activateTab(idx, !anchor);
    const panel = document.getElementById('panel-' + idx);
    if (anchor) {
        const target = findById(anchor, panel);
        if (target) { scrollToTarget(target); return; }
    }
}

/* ───── Navigation history (browser-style back button) ─────
   Whenever a link takes the reader to another section/document, remember where
   they were (which tab + scroll position) so the navbar back button can return
   them to exactly that spot. */
/* - Nagesh N Nazare - */
const navBackBtn = document.getElementById('navBack');
let navHistory = [];

function currentTabIdx() {
    const v = parseInt(docSelect.value, 10);
    return isNaN(v) ? 0 : v;
}

function updateBackBtn() {
    if (navBackBtn) navBackBtn.disabled = navHistory.length === 0;
}

function pushHistory() {
    navHistory.push({ idx: currentTabIdx(), y: window.scrollY });
    if (navHistory.length > 200) navHistory.shift();
    updateBackBtn();
}

function navBack() {
    const state = navHistory.pop();
    if (!state) return;
    activateTab(state.idx, false);
    // Restore the exact scroll position after the panel becomes visible.
    requestAnimationFrame(() => window.scrollTo({ top: state.y, behavior: 'auto' }));
    updateBackBtn();
}

if (navBackBtn) navBackBtn.addEventListener('click', navBack);
document.addEventListener('keydown', (e) => {
    if (e.altKey && e.key === 'ArrowLeft' && !overlay.classList.contains('open')) {
        e.preventDefault();
        navBack();
    }
});

document.addEventListener('click', function(e) {
    const link = e.target.closest('a[href]');
    if (!link) return;
    // Only handle links that live inside document content. Links in the
    // sidebars (TOC "on this page", document list) have their own handlers;
    // letting this run for them would resolve duplicate heading ids against
    // the wrong panel (every same-template doc shares the same ids).
    const ownerPanel = link.closest('.tab-content');
    if (!ownerPanel) return;
    const href = link.getAttribute('href');
    if (!href) return;

    // Code line-number anchor: highlight that line and scroll to it (kept out
    // of the app's #tab-N hash state, so we mark it with a class rather than
    // relying on :target which the tab-state hash would clobber).
    if (link.classList.contains('lnr')) {
        e.preventDefault();
        const lid = href.substring(1);
        const cl = findById(lid, ownerPanel);
        if (cl) {
            ownerPanel.querySelectorAll('.cl.line-active').forEach(x => x.classList.remove('line-active'));
            cl.classList.add('line-active');
            scrollToTarget(cl);
        }
        return;
    }

    // In-page anchor: resolve within the panel that owns the link first.
    if (href.charAt(0) === '#') {
        const id = href.substring(1);
        if (!id) return;
        const target = findById(id, ownerPanel);
        if (target) {
            e.preventDefault();
            pushHistory();
            const dest = target.closest('.tab-content');
            if (dest) {
                const m = dest.id.match(/^panel-(\d+)$/);
                if (m) activateTab(parseInt(m[1], 10), false);
            }
            scrollToTarget(target);
        }
        return;
    }

    // Cross-document link to another bundled doc (file or folder), optionally #anchor.
    const md = mdTarget(href, baseDirOf(link));
    if (md) {
        e.preventDefault();
        pushHistory();
        gotoAnchor(md.idx, md.anchor);
    }
});

/* ───── Startup ───── */
/* - Nagesh N Nazare - */

// Restore persisted sidebar / TOC open state (only on desktop, where the
// drawers don't overlay the content).
if (window.innerWidth > 1024) {
    if (LS.get('doc-sidebar') === 'open') {
        sidebarNav.classList.remove('collapsed');
        document.body.classList.remove('sidebar-collapsed');
    }
    if (LS.get('doc-toc') === 'open') {
        tocSidebar.classList.remove('collapsed');
        document.body.classList.remove('toc-collapsed');
    }
}

/* Distinguish a genuine reload/refresh from a fresh open (a clicked link, a
   typed URL, or a bookmark). On a refresh we keep the reader where they were;
   on a fresh open we always start on the first document. */
function isReloadNavigation() {
    try {
        const nav = performance.getEntriesByType && performance.getEntriesByType('navigation')[0];
        if (nav && nav.type) return nav.type === 'reload' || nav.type === 'back_forward';
    } catch (e) {}
    // Fallback for older browsers.
    return !!(performance.navigation && (performance.navigation.type === 1 || performance.navigation.type === 2));
}
const wasReload = isReloadNavigation();

const hash = location.hash || '';
const tabMatch = hash.match(/^#tab-(\d+)$/);
if (tabMatch) {
    // A refresh preserves "#tab-N", so this keeps us on the same document.
    // Restore the scroll position too when it is a genuine reload.
    const idx = Math.min(parseInt(tabMatch[1], 10), TAB_DATA.length - 1);
    activateTab(idx, !wasReload);
    if (wasReload) {
        const lastY = parseInt(LS.get('doc-last-y'), 10);
        if (!isNaN(lastY) && lastY > 0) {
            requestAnimationFrame(() => window.scrollTo({ top: lastY, behavior: 'auto' }));
        }
    }
} else if (hash.length > 1) {
    const targetId = hash.substring(1);
    const target = document.getElementById(targetId);
    if (target) {
        const panels = document.querySelectorAll('.tab-content');
        for (let i = 0; i < panels.length; i++) {
            if (panels[i].contains(target)) {
                activateTab(i, false);
                requestAnimationFrame(() => {
                    target.scrollIntoView({ behavior: 'smooth', block: 'start' });
                });
                break;
            }
        }
    } else {
        activateTab(0);
    }
} else if (wasReload) {
    // Refreshed before any tab was recorded in the URL: resume last document.
    const lastIdx = parseInt(LS.get('doc-last-idx'), 10);
    const lastY = parseInt(LS.get('doc-last-y'), 10);
    if (!isNaN(lastIdx) && lastIdx >= 0 && lastIdx < TAB_DATA.length) {
        activateTab(lastIdx, false);
        if (!isNaN(lastY) && lastY > 0) {
            requestAnimationFrame(() => window.scrollTo({ top: lastY, behavior: 'auto' }));
        }
    } else {
        activateTab(0);
    }
} else {
    // Fresh open (clicked link / newly opened file): always start on tab 1.
    activateTab(0);
}

/* ───── Liquid glass: real SVG-displacement refraction ─────
   Instead of a plain frosted
   backdrop, each glass surface bends the page behind it at its rim (with a
   faint prism fringe) via a per-element SVG displacement-map backdrop-filter,
   while the interior stays legible. Two presets give light and dark mode a
   distinctly different material. Refraction is Chromium-only; Safari/Firefox
   keep the CSS frosted-blur fallback. The CSS "dressing" (tint, rim, shadow)
   is untouched -- it is what still reads as glass. */
/* - Nagesh N Nazare - */
(function () {
    const SVG_NS = 'http://www.w3.org/2000/svg';

    // Per-mode material. Dark: a stronger magnifying bulge with a visible
    // prism fringe and a punchier saturate. Light: a gentler bend and a
    // brighter, cleaner frost so text behind stays crisp.
    const PRESETS = {
        dark:  { scale: -84, chroma: 5,   border: 0.11, mapBlur: 8,  blur: 4, saturate: 1.7, fallbackBlur: 18 },
        light: { scale: -54, chroma: 1.5, border: 0.11, mapBlur: 11, blur: 7, saturate: 1.4, fallbackBlur: 16 },
    };

    // Every glass surface in the page (navbar controls, doc picker, floating
    // buttons, dropdown, per-doc tools).
    const GLASS_SELECTOR = [
        '.brand-toggle', '.nav-back', '.doc-nav', '.search-toggle',
        '.theme-toggle', '.toc-toggle', '.doc-select', '.search-kbd',
        '.nav-doc-title', '.scheme-menu', '.to-top', '.gjump-badge',
        '.doc-tool-btn'
    ].join(',');

    // Chromium can run SVG filters through backdrop-filter; Safari and Firefox
    // silently no-op, so they fall back to the CSS frosted blur.
    const supported = (function () {
        try {
            const ua = navigator.userAgent;
            const isSafari = /Safari/.test(ua) && !/Chrome|Chromium|Edg/.test(ua);
            const isFirefox = /Firefox/.test(ua);
            if (isSafari || isFirefox) return false;
            if (!(window.CSS && CSS.supports && CSS.supports('backdrop-filter', 'url(#lg)'))) return false;
            const c = document.createElement('canvas');
            c.width = c.height = 4;
            c.getContext('2d').getImageData(0, 0, 1, 1);
            return true;
        } catch (e) { return false; }
    })();

    let uid = 0;
    let defs = null;
    function ensureDefs() {
        if (defs) return defs;
        const svg = document.createElementNS(SVG_NS, 'svg');
        // 0x0 (not display:none, which would break feImage), off in a corner.
        svg.setAttribute('width', '0');
        svg.setAttribute('height', '0');
        svg.setAttribute('aria-hidden', 'true');
        svg.style.position = 'absolute';
        svg.style.overflow = 'hidden';
        defs = document.createElementNS(SVG_NS, 'defs');
        svg.appendChild(defs);
        document.body.appendChild(svg);
        return defs;
    }

    // Displacement map (gradient-difference method): a red left->right ramp
    // encodes X displacement, a blue top->bottom ramp encodes Y. A blurred,
    // inset 50%-gray rounded rect neutralizes the interior so refraction is
    // confined to an edge band whose curvature is set by the blur radius.
    function makeMap(w, h, radius, border, mapBlur) {
        const canvas = document.createElement('canvas');
        canvas.width = w; canvas.height = h;
        const ctx = canvas.getContext('2d');
        const gx = ctx.createLinearGradient(0, 0, w, 0);
        gx.addColorStop(0, 'rgb(0,0,0)');
        gx.addColorStop(1, 'rgb(255,0,0)');
        ctx.fillStyle = gx; ctx.fillRect(0, 0, w, h);
        const gy = ctx.createLinearGradient(0, 0, 0, h);
        gy.addColorStop(0, 'rgb(0,0,0)');
        gy.addColorStop(1, 'rgb(0,0,255)');
        ctx.globalCompositeOperation = 'difference';
        ctx.fillStyle = gy; ctx.fillRect(0, 0, w, h);
        ctx.globalCompositeOperation = 'source-over';
        const inset = border * Math.min(w, h);
        ctx.filter = 'blur(' + mapBlur + 'px)';
        ctx.fillStyle = 'rgba(128,128,128,0.93)';
        const iw = Math.max(w - inset * 2, 0);
        const ih = Math.max(h - inset * 2, 0);
        if (ctx.roundRect) {
            ctx.beginPath();
            ctx.roundRect(inset, inset, iw, ih, Math.max(radius - inset, 2));
            ctx.fill();
        } else {
            ctx.fillRect(inset, inset, iw, ih);
        }
        ctx.filter = 'none';
        return canvas.toDataURL();
    }

    // Three displacement passes at staggered scales (R strongest), each
    // isolated to one channel and recombined with screen blends -> the faint
    // chromatic-aberration fringe at the rim.
    function buildFilter(id, scales) {
        const filter = document.createElementNS(SVG_NS, 'filter');
        filter.setAttribute('id', id);
        filter.setAttribute('x', '0'); filter.setAttribute('y', '0');
        filter.setAttribute('width', '100%'); filter.setAttribute('height', '100%');
        // Filters default to linearRGB, which remaps the map's neutral gray and
        // injects a constant phantom displacement -- sRGB is load-bearing.
        filter.setAttribute('color-interpolation-filters', 'sRGB');
        const feImage = document.createElementNS(SVG_NS, 'feImage');
        feImage.setAttribute('x', '0'); feImage.setAttribute('y', '0');
        feImage.setAttribute('result', 'map');
        feImage.setAttribute('preserveAspectRatio', 'none');
        filter.appendChild(feImage);
        const keep = [
            '1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0',
            '0 0 0 0 0 0 1 0 0 0 0 0 0 0 0 0 0 0 1 0',
            '0 0 0 0 0 0 0 0 0 0 0 0 1 0 0 0 0 0 1 0'
        ];
        const channels = [];
        for (let i = 0; i < 3; i++) {
            const disp = document.createElementNS(SVG_NS, 'feDisplacementMap');
            disp.setAttribute('in', 'SourceGraphic');
            disp.setAttribute('in2', 'map');
            disp.setAttribute('scale', scales[i]);
            disp.setAttribute('xChannelSelector', 'R');
            disp.setAttribute('yChannelSelector', 'B');
            disp.setAttribute('result', 'd' + i);
            filter.appendChild(disp);
            const cm = document.createElementNS(SVG_NS, 'feColorMatrix');
            cm.setAttribute('in', 'd' + i);
            cm.setAttribute('type', 'matrix');
            cm.setAttribute('values', keep[i]);
            cm.setAttribute('result', 'c' + i);
            filter.appendChild(cm);
            channels.push('c' + i);
        }
        const b1 = document.createElementNS(SVG_NS, 'feBlend');
        b1.setAttribute('in', channels[0]); b1.setAttribute('in2', channels[1]);
        b1.setAttribute('mode', 'screen'); b1.setAttribute('result', 'c01');
        filter.appendChild(b1);
        const b2 = document.createElementNS(SVG_NS, 'feBlend');
        b2.setAttribute('in', 'c01'); b2.setAttribute('in2', channels[2]);
        b2.setAttribute('mode', 'screen');
        filter.appendChild(b2);
        ensureDefs().appendChild(filter);
        return { filter: filter, feImage: feImage };
    }

    function resolveRadius(el, w, h) {
        const raw = getComputedStyle(el).borderTopLeftRadius || '0px';
        const v = parseFloat(raw) || 0;
        const px = raw.trim().endsWith('%') ? (v / 100) * Math.min(w, h) : v;
        return Math.min(px, Math.min(w, h) / 2);
    }

    const controllers = [];
    function currentMode() {
        return document.body.getAttribute('data-theme') === 'light' ? 'light' : 'dark';
    }

    function attach(el) {
        if (el.__lg) return el.__lg;
        if (!supported) {
            // Keep the CSS frosted backdrop; just tag the element for authors.
            el.classList.add('lg-fallback');
            const ctrl = { supported: false, refresh: function () {}, setMode: function () {} };
            el.__lg = ctrl; controllers.push(ctrl); return ctrl;
        }
        const id = 'lg-' + (++uid);
        let parts = null;
        let mode = null;

        function apply(newMode) {
            mode = newMode;
            const o = PRESETS[mode] || PRESETS.dark;
            if (parts) parts.filter.remove();
            const scales = [o.scale, o.scale + o.chroma, o.scale + 2 * o.chroma];
            parts = buildFilter(id, scales);
            refresh();
            const bf = 'url(#' + id + ') blur(' + o.blur + 'px) saturate(' + o.saturate + ')';
            el.style.backdropFilter = bf;
            el.style.webkitBackdropFilter = bf;
        }

        function refresh() {
            if (!parts) return;
            const w = el.offsetWidth, h = el.offsetHeight;
            if (!w || !h) return;
            const o = PRESETS[mode] || PRESETS.dark;
            try {
                const map = makeMap(w, h, resolveRadius(el, w, h), o.border, o.mapBlur);
                parts.feImage.setAttribute('href', map);
                parts.feImage.setAttribute('width', w);
                parts.feImage.setAttribute('height', h);
            } catch (e) {}
        }

        apply(currentMode());
        let timer = null;
        if (window.ResizeObserver) {
            const ro = new ResizeObserver(function () {
                clearTimeout(timer); timer = setTimeout(refresh, 120);
            });
            ro.observe(el);
        }
        const ctrl = {
            supported: true,
            refresh: refresh,
            setMode: function (m) { if (m !== mode) apply(m); }
        };
        el.__lg = ctrl; controllers.push(ctrl); return ctrl;
    }

    function attachAll(root) {
        (root || document).querySelectorAll(GLASS_SELECTOR).forEach(attach);
    }

    window.LiquidGlass = {
        supported: supported,
        attach: attach,
        attachAll: attachAll,
        setMode: function (m) { controllers.forEach(function (c) { c.setMode(m); }); },
        refreshAll: function () { controllers.forEach(function (c) { c.refresh(); }); }
    };

    attachAll(document);
})();
</script>

</body>
</html>'''

pygments_css = build_pygments_css()
scheme_data_js = json.dumps([{'id': s, 'label': l} for s, l, _ in SYNTAX_SCHEMES])

final_html = (HTML_TEMPLATE
              .replace('%%TAB_DATA%%', tab_data_js)
              .replace('%%DOC_TITLE%%', escaped_title)
              .replace('%%STORAGE_NS%%', storage_ns)
              .replace('%%PYGMENTS_CSS%%', pygments_css)
              .replace('%%SCHEME_DATA%%', scheme_data_js)
              .replace('%%DEFAULT_SCHEME%%', DEFAULT_SCHEME)
              .replace('%%LEFT_REPO_HTML%%', left_repo_html))

with open(out_file, 'w') as f:
    f.write(final_html)

print("\n[OK] Generated: {0}".format(out_file))
print("     Open in browser: file://{0}".format(out_file))
PYTHON_SCRIPT
