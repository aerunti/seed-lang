#!/usr/bin/env python3
"""seed doc - generate HTML documentation for a Seed project.

Source of truth:
  - `///` comments before a top-level item (fn, struct, enum, resource, const, let)
  - `//!` comments at the top of a source file
  - Markdown guides (README.md and docs/*.md)

Output (default build/doc):
  index.html, api/<module>.html, guide/<name>.html, search-index.json, static/

`--check` validates public docs, required sections, links and guides without
writing HTML. `--strict` turns warnings into errors.
"""

from __future__ import annotations

import argparse
import html
import json
import re
import shutil
import sys
import webbrowser
from dataclasses import dataclass, field
from pathlib import Path

GUIDE_ORDER = [
    "README.md",
    "docs/PRD.md",
    "docs/SPECS.md",
    "docs/ROADMAP.md",
    "docs/CHANGELOG.md",
    "docs/DECISIONS.md",
    "docs/RELEASE.md",
    "docs/DOCS.md",
]

KNOWN_TYPES = {
    "int", "i32", "u32", "u64", "u8", "f32", "f64", "bool", "rune",
    "string", "bytes", "file", "void", "List", "Map", "Buf", "Result",
    "Option", "task",
}

DECL_RE = re.compile(
    r"^(?P<pub>pub\s+)?(?P<unsafe>unsafe\s+)?"
    r"(?P<kind>fn|struct|enum|resource|const|let)\s+"
    r"(?P<name>[A-Za-z_][A-Za-z0-9_]*)"
)


@dataclass
class Member:
    name: str
    type: str
    doc: str
    kind: str = "field"


@dataclass
class Item:
    module: str
    kind: str
    name: str
    signature: str
    doc: str
    public: bool
    line: int
    members: list[Member] = field(default_factory=list)

    @property
    def anchor(self) -> str:
        return f"{self.kind}-{self.name}"


@dataclass
class Module:
    rel: str
    path: Path
    doc: str
    items: list[Item] = field(default_factory=list)

    @property
    def flat(self) -> str:
        return self.rel[:-3].replace("/", "_")


@dataclass
class Problem:
    severity: str
    where: str
    message: str


class Checker:
    def __init__(self) -> None:
        self.problems: list[Problem] = []

    def error(self, where: str, message: str) -> None:
        self.problems.append(Problem("error", where, message))

    def warn(self, where: str, message: str) -> None:
        self.problems.append(Problem("warning", where, message))

    def has_errors(self, strict: bool) -> bool:
        if any(p.severity == "error" for p in self.problems):
            return True
        return strict and any(p.severity == "warning" for p in self.problems)


def read_toml_subset(path: Path) -> dict:
    """Reads [package] and [docs] without a TOML dependency."""
    if not path.is_file():
        return {}
    text = path.read_text(encoding="utf-8")
    data: dict = {}
    section = ""
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        raw = lines[i]
        line = raw.strip()
        i += 1
        if not line or line.startswith("#"):
            continue
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1].strip()
            continue
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        value = value.strip()
        if section == "docs" and key == "guides" and value.startswith("["):
            buf = value
            while "]" not in buf and i < len(lines):
                buf += "\n" + lines[i]
                i += 1
            value = buf
        if value.startswith('"') and value.endswith('"'):
            parsed = value[1:-1]
        elif value.startswith("[") and value.endswith("]"):
            parsed = re.findall(r'"([^"]*)"', value)
        else:
            parsed = value
        data[f"{section}.{key}"] = parsed
    return data


def discover_sources(project: Path, src_dir: str) -> list[Path]:
    root = project / src_dir
    if not root.is_dir():
        return []
    return sorted(root.rglob("*.sd"))


def doc_text(lines: list[str]) -> str:
    return "\n".join(lines).strip("\n")


def collect_docs(lines: list[str], start: int) -> tuple[list[str], int]:
    docs: list[str] = []
    i = start
    while i < len(lines):
        s = lines[i].strip()
        if s.startswith("///") and not s.startswith("////"):
            docs.append(s[3:].lstrip(" "))
            i += 1
            continue
        break
    return docs, i


def collect_module_docs(lines: list[str]) -> tuple[list[str], bool]:
    docs: list[str] = []
    for raw in lines:
        s = raw.strip()
        if s.startswith("//!") and not s.startswith("//!!"):
            docs.append(s[3:].lstrip(" "))
            continue
        if s == "" or s.startswith("//"):
            continue
        break
    return docs, bool(docs)


def signature_of(lines: list[str], start: int, max_lines: int = 12) -> tuple[str, int]:
    parts: list[str] = []
    i = start
    depth = 0
    while i < len(lines) and i - start < max_lines:
        line = lines[i]
        text = line.strip()
        cut = text.find("{")
        if cut >= 0:
            parts.append(text[:cut].strip())
            return " ".join(p for p in parts if p).strip(), i
        if text.endswith(";"):
            parts.append(text[:-1].strip())
            return " ".join(p for p in parts if p).strip(), i
        parts.append(text)
        i += 1
    return " ".join(p for p in parts if p).strip(), min(i, len(lines) - 1)


def parse_members(lines: list[str], start: int, end: int, kind: str) -> list[Member]:
    members: list[Member] = []
    docs: list[str] = []
    i = start
    while i < end:
        raw = lines[i]
        s = raw.strip()
        i += 1
        if s == "" or s.startswith("//"):
            if s.startswith("///") and not s.startswith("////"):
                docs.append(s[3:].lstrip(" "))
            continue
        if s in ("}", "{"):
            docs = []
            continue
        if s.startswith("pub ") or s.startswith("unsafe "):
            s = re.sub(r"^(pub|unsafe)\s+", "", s)
        if kind in ("struct", "resource"):
            m = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*:\s*(.+?);?$", s)
            if m:
                members.append(Member(m.group(1), m.group(2).strip(), doc_text(docs)))
        elif kind == "enum":
            m = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\s*(?:\(([^)]*)\))?\s*[;,]?$", s)
            if m:
                members.append(Member(m.group(1), (m.group(2) or "").strip(), doc_text(docs), "variant"))
        docs = []
    return members


def parse_source(path: Path, rel: str) -> Module:
    lines = path.read_text(encoding="utf-8").splitlines()
    module_docs, _ = collect_module_docs(lines)
    module = Module(rel=rel, path=path, doc=doc_text(module_docs))
    i = 0
    n = len(lines)
    while i < n:
        raw = lines[i]
        s = raw.strip()
        if s.startswith("//!") and not s.startswith("//!!"):
            i += 1
            continue
        if s.startswith("///") and not s.startswith("////"):
            docs, i = collect_docs(lines, i)
            while i < n:
                t = lines[i].strip()
                if t == "" or (t.startswith("//") and not t.startswith("///")):
                    i += 1
                    continue
                break
            if i >= n:
                break
            m = DECL_RE.match(lines[i])
            if not m:
                continue
            docs_text = doc_text(docs)
        else:
            if s == "" or s.startswith("//"):
                i += 1
                continue
            m = DECL_RE.match(raw)
            if not m:
                i += 1
                continue
            docs_text = ""
        kind = m.group("kind")
        if kind == "let":
            kind = "global"
        item = Item(
            module=rel,
            kind=kind,
            name=m.group("name"),
            signature="",
            doc=docs_text,
            public=bool(m.group("pub")),
            line=i + 1,
        )
        sig, sig_end = signature_of(lines, i)
        item.signature = sig
        if item.kind in ("struct", "enum", "resource"):
            brace = lines[i].find("{")
            if brace < 0:
                j = i
                while j < n and "{" not in lines[j]:
                    j += 1
                brace_line = j
            else:
                brace_line = i
            depth = 0
            started = False
            body_end = brace_line
            while body_end < n:
                for ch in lines[body_end]:
                    if ch == "{":
                        depth += 1
                        started = True
                    elif ch == "}":
                        depth -= 1
                if started and depth <= 0:
                    break
                body_end += 1
            item.members = parse_members(lines, brace_line + 1, body_end, item.kind)
            i = body_end + 1
        else:
            i = max(sig_end + 1, i + 1)
        module.items.append(item)
    return module


def required_sections(item: Item) -> list[str]:
    sections: list[str] = []
    sig = item.signature
    if item.kind == "fn":
        inside = re.search(r"\((.*?)\)", sig, re.S)
        params = inside.group(1).strip() if inside else ""
        if params:
            sections.append("# Arguments")
        if re.search(r"->\s*(?!void\b)", sig):
            sections.append("# Returns")
        if re.search(r"\b(Result|Option)\b", sig):
            sections.append("# Errors")
        if "unsafe" in sig:
            sections.append("# Safety")
    if item.kind == "resource":
        sections.append("# Ownership")
    return sections


def check_links(
    text: str,
    where: str,
    source_file: Path | None,
    project: Path,
    guide_files: dict[str, Path],
    item_names: set[str],
    checker: Checker,
) -> None:
    # Examples in fenced blocks are documentation, not live links.
    text = re.sub(r"(?ms)^[ \t]*```[^\n]*\n.*?^[ \t]*```[ \t]*$", "", text)
    for m in re.finditer(r"\[([^\]]+)\]\(([^)]+)\)", text):
        url = m.group(2).strip()
        if url.startswith(("http://", "https://", "mailto:", "#", "api/", "guide/")):
            continue
        target = url.split("#", 1)[0]
        if not target.endswith(".md"):
            continue
        base = source_file.parent if source_file else project
        candidate = (base / target).resolve()
        if not candidate.is_file():
            checker.error(where, f"broken documentation link: {url}")
    for m in re.finditer(r"\[`([^`]+)`\](?!\()", text):
        name = m.group(1).strip()
        if name in item_names:
            continue
        if name in KNOWN_TYPES:
            continue
        if "." in name:
            short = name.split(".")[-1]
            if short in item_names or short in KNOWN_TYPES:
                continue
        checker.warn(where, f"unknown intra-doc link: {name}")


def check_modules(
    modules: list[Module],
    project: Path,
    guide_files: dict[str, Path],
    strict: bool,
    private: bool,
    checker: Checker,
) -> None:
    item_names = {i.name for m in modules for i in m.items}
    for module in modules:
        if not module.doc:
            checker.warn(f"{module.rel}:1", "module has no //! documentation")
        for item in module.items:
            if not item.public and not private:
                continue
            where = f"{module.rel}:{item.line}"
            if not item.doc:
                checker.error(where, f"public {item.kind} '{item.name}' has no /// documentation")
                continue
            for section in required_sections(item):
                if section not in item.doc:
                    checker.warn(where, f"{item.kind} '{item.name}' is missing section {section}")
            for member in item.members:
                if not member.doc:
                    checker.warn(where, f"{item.kind} '{item.name}' member '{member.name}' has no documentation")
            check_links(item.doc, where, module.path, project, guide_files, item_names, checker)
    for rel, path in guide_files.items():
        text = path.read_text(encoding="utf-8")
        check_links(text, rel, path, project, guide_files, item_names, checker)


# --------------------------------------------------------------------- Markdown

def slugify(text: str) -> str:
    s = re.sub(r"<[^>]+>", "", text)
    s = re.sub(r"[^A-Za-z0-9]+", "-", s.lower()).strip("-")
    return s or "section"


class Resolver:
    def __init__(
        self,
        base: str,
        module: Module | None,
        modules: list[Module],
        guides: dict[str, Path],
        anchors: dict[str, str],
    ) -> None:
        self.base = base
        self.module = module
        self.guides = guides
        self.guide_stems = {Path(rel).stem for rel in guides}
        self.anchors = anchors
        self.items: dict[str, tuple[str, str]] = {}
        for m in modules:
            for item in m.items:
                self.items[item.name] = (f"api/{m.flat}.html", item.anchor)

    def url(self, raw: str) -> str:
        raw = raw.strip()
        if raw.startswith(("http://", "https://", "mailto:", "#")):
            return raw
        target, _, frag = raw.partition("#")
        if target.endswith(".md"):
            p = Path(target)
            stem = p.stem
            if stem in self.guide_stems:
                return f"{self.base}/guide/{stem}.html" + (f"#{frag}" if frag else "")
            return f"{self.base}/{target[:-3]}.html" + (f"#{frag}" if frag else "")
        return raw + (f"#{frag}" if frag else "")

    def intra(self, name: str) -> str | None:
        name = name.strip()
        short = name.split("::")[-1]
        if short in self.items:
            page, anchor = self.items[short]
            return f"{self.base}/{page}#{anchor}"
        if name in KNOWN_TYPES:
            return None
        return None


def render_inline(text: str, resolver: Resolver) -> str:
    s = html.escape(text, quote=False)
    placeholders: list[str] = []

    def stash(value: str) -> str:
        placeholders.append(value)
        return f"\x00{len(placeholders) - 1}\x00"

    s = re.sub(
        r"!\[([^\]]*)\]\(([^)]+)\)",
        lambda m: stash(f'<img src="{html.escape(resolver.url(m.group(2)), quote=True)}" alt="{m.group(1)}">'),
        s,
    )
    s = re.sub(
        r"\[([^\]]+)\]\(([^)]+)\)",
        lambda m: stash(f'<a href="{html.escape(resolver.url(m.group(2)), quote=True)}">{m.group(1)}</a>'),
        s,
    )
    s = re.sub(
        r"\[`([^`]+)`\]",
        lambda m: (
            stash(f'<a href="{html.escape(resolver.intra(m.group(1)), quote=True)}"><code>{m.group(1)}</code></a>')
            if resolver.intra(m.group(1))
            else stash(f"<code>{m.group(1)}</code>")
        ),
        s,
    )
    s = re.sub(r"`([^`]+)`", lambda m: stash(f"<code>{m.group(1)}</code>"), s)
    s = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", s)
    s = re.sub(r"(?<!\*)\*([^*]+)\*(?!\*)", r"<em>\1</em>", s)
    s = re.sub(r"(?<![A-Za-z0-9_])_([^_]+)_(?![A-Za-z0-9_])", r"<em>\1</em>", s)
    s = re.sub(r"~~([^~]+)~~", r"<del>\1</del>", s)
    for i, value in enumerate(placeholders):
        s = s.replace(f"\x00{i}\x00", value)
    return s


def render_markdown(text: str, resolver: Resolver) -> str:
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    out: list[str] = []
    i = 0
    n = len(lines)

    def para(buf: list[str]) -> str:
        return f"<p>{render_inline(' '.join(x.strip() for x in buf), resolver)}</p>"

    while i < n:
        line = lines[i]
        stripped = line.strip()
        if not stripped:
            i += 1
            continue
        if stripped.startswith("```"):
            lang = stripped[3:].strip()
            i += 1
            code: list[str] = []
            while i < n and not lines[i].strip().startswith("```"):
                code.append(lines[i])
                i += 1
            i += 1
            cls = f' class="language-{html.escape(lang)}"' if lang else ""
            out.append(f"<pre><code{cls}>{html.escape(chr(10).join(code))}</code></pre>")
            continue
        m = re.match(r"^(#{1,6})\s+(.*)$", stripped)
        if m:
            level = len(m.group(1))
            label = m.group(2).strip()
            slug = slugify(label)
            out.append(f'<h{level} id="{slug}">{render_inline(label, resolver)}</h{level}>')
            i += 1
            continue
        if re.match(r"^(\*\s*){3,}$|^(-\s*){3,}$|^(_\s*){3,}$", stripped):
            out.append("<hr>")
            i += 1
            continue
        if stripped.startswith(">"):
            buf: list[str] = []
            while i < n and lines[i].strip().startswith(">"):
                buf.append(lines[i].strip()[1:].strip())
                i += 1
            out.append(f"<blockquote>{para(buf)}</blockquote>")
            continue
        if "|" in stripped and i + 1 < n and re.match(r"^\s*\|?[\s:|-]+\|?\s*$", lines[i + 1]):
            rows: list[list[str]] = []
            header = [c.strip() for c in stripped.strip("|").split("|")]
            i += 2
            while i < n and "|" in lines[i]:
                rows.append([c.strip() for c in lines[i].strip().strip("|").split("|")])
                i += 1
            body = ["<table><thead><tr>" + "".join(f"<th>{render_inline(c, resolver)}</th>" for c in header) + "</tr></thead><tbody>"]
            for row in rows:
                body.append("<tr>" + "".join(f"<td>{render_inline(c, resolver)}</td>" for c in row) + "</tr>")
            body.append("</tbody></table>")
            out.append("".join(body))
            continue
        m = re.match(r"^(\s*)([-*+]|\d+\.)\s+(.*)$", line)
        if m:
            ordered = m.group(2)[0].isdigit()
            tag = "ol" if ordered else "ul"
            items: list[str] = []
            while i < n:
                mm = re.match(r"^\s*([-*+]|\d+\.)\s+(.*)$", lines[i])
                if not mm:
                    break
                items.append(f"<li>{render_inline(mm.group(2), resolver)}</li>")
                i += 1
            out.append(f"<{tag}>" + "".join(items) + f"</{tag}>")
            continue
        buf = [line]
        i += 1
        while i < n:
            nxt = lines[i]
            if not nxt.strip() or re.match(r"^(#{1,6})\s", nxt.strip()) or nxt.strip().startswith("```") or nxt.strip().startswith(">"):
                break
            if re.match(r"^\s*([-*+]|\d+\.)\s+", nxt):
                break
            buf.append(nxt)
            i += 1
        out.append(para(buf))
    return "\n".join(out)


# ------------------------------------------------------------------------- HTML

CSS = """
:root { color-scheme: light dark; }
body { margin: 0; font-family: system-ui, -apple-system, Segoe UI, sans-serif; line-height: 1.55; }
header { border-bottom: 1px solid #8884; padding: .75rem 1.25rem; display: flex; gap: 1rem; align-items: baseline; flex-wrap: wrap; }
header strong { font-size: 1.05rem; }
header a { text-decoration: none; }
main { max-width: 62rem; margin: 0 auto; padding: 1.25rem; }
h1, h2, h3 { line-height: 1.25; }
pre { background: #8881; padding: .75rem; overflow-x: auto; border-radius: 6px; }
code { font-family: ui-monospace, SFMono-Regular, Consolas, monospace; }
.sig { font-size: .95rem; }
.version { font-size: .8rem; opacity: .7; font-weight: 400; margin-left: .5rem; }
.item { border-top: 1px solid #8883; padding-top: 1rem; margin-top: 1rem; }
.item h3 { margin-bottom: .25rem; }
.kind { font-size: .75rem; text-transform: uppercase; letter-spacing: .04em; opacity: .65; margin-right: .5rem; }
.members { margin: .5rem 0 0 1rem; }
.muted { opacity: .7; }
input[type=search] { width: 100%; padding: .5rem; margin: .5rem 0 1rem; }
footer { border-top: 1px solid #8883; margin-top: 2rem; padding: 1rem 1.25rem; font-size: .8rem; opacity: .7; }
#results li { margin: .25rem 0; }
@media (prefers-color-scheme: dark) { a { color: #8ab4f8; } }
"""

JS = """
const input = document.querySelector('#search');
const results = document.querySelector('#results');
let index = [];
if (input) { fetch('search-index.json').then(r => r.json()).then(d => { index = d; }); }
if (input) {
  input.addEventListener('input', () => {
    const q = input.value.toLowerCase();
    results.innerHTML = '';
    if (!q) return;
    for (const it of index.filter(x => (x.name + ' ' + x.summary).toLowerCase().includes(q)).slice(0, 30)) {
      const li = document.createElement('li');
      const a = document.createElement('a');
      a.href = it.url; a.textContent = it.name;
      li.append(a, document.createTextNode(' - ' + it.kind + ' in ' + it.module));
      results.append(li);
    }
  });
}
"""


def page(title: str, body: str, base: str, version: str) -> str:
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(title)}</title>
<link rel="stylesheet" href="{base}/static/doc.css">
</head>
<body>
<header>
  <strong>{html.escape(title)}</strong>
  <a href="{base}/index.html">Home</a>
  <a href="{base}/index.html#api">API</a>
  <a href="{base}/index.html#guides">Guides</a>
  <span class="version">{html.escape(version)}</span>
</header>
<main>
{body}
</main>
<footer>Generated by <code>seed doc</code>.</footer>
<script src="{base}/static/doc.js" defer></script>
</body>
</html>
"""


def summary_from_markdown(text: str) -> str:
    for line in text.splitlines():
        s = line.strip()
        if not s or s.startswith("#") or s.startswith("```") or s.startswith("|"):
            continue
        return re.sub(r"[*_`]", "", s)
    return ""


def generate(
    project: Path,
    out: Path,
    name: str,
    version: str,
    modules: list[Module],
    guides: dict[str, Path],
    entry: Path | None,
) -> None:
    if out.exists():
        if out.resolve() == project.resolve() or (out / "seed.toml").exists():
            raise SystemExit(f"seed doc: refusing to replace {out}")
        shutil.rmtree(out)
    (out / "api").mkdir(parents=True)
    (out / "guide").mkdir(parents=True)
    (out / "static").mkdir(parents=True)
    (out / "static" / "doc.css").write_text(CSS, encoding="utf-8")
    (out / "static" / "doc.js").write_text(JS, encoding="utf-8")

    guide_map = guides
    entry_text = entry.read_text(encoding="utf-8") if entry and entry.is_file() else ""
    summary = summary_from_markdown(entry_text)
    resolver_index = Resolver(".", None, modules, guide_map, {})
    readme_html = render_markdown(entry_text, resolver_index) if entry_text else ""

    api_index: list[str] = []
    search: list[dict] = []
    for module in modules:
        public_items = [i for i in module.items if i.public]
        if not public_items and not module.doc:
            continue
        api_index.append(f'<li><a href="api/{module.flat}.html">{html.escape(module.rel)}</a>')
        if public_items:
            api_index.append("<ul>")
            for item in sorted(public_items, key=lambda x: (x.name, x.kind)):
                api_index.append(
                    f'<li><a href="api/{module.flat}.html#{item.anchor}"><span class="kind">{item.kind}</span>'
                    f'{html.escape(item.name)}</a></li>'
                )
                search.append({
                    "name": item.name,
                    "kind": item.kind,
                    "module": module.rel,
                    "summary": summary_from_markdown(item.doc),
                    "url": f"api/{module.flat}.html#{item.anchor}",
                })
            api_index.append("</ul>")
        api_index.append("</li>")

        body = [f"<h1>{html.escape(module.rel)}</h1>"]
        if module.doc:
            body.append(render_markdown(module.doc, resolver_index))
        for item in sorted(module.items, key=lambda x: (x.name, x.kind)):
            if not item.public:
                continue
            resolver = Resolver("..", module, modules, guide_map, {})
            body.append(f'<section class="item" id="{item.anchor}">')
            body.append(f'<h3><span class="kind">{item.kind}</span>{html.escape(item.name)}</h3>')
            if item.signature:
                body.append(f'<pre class="sig"><code>{html.escape(item.signature)}</code></pre>')
            if item.doc:
                body.append(render_markdown(item.doc, resolver))
            if item.members:
                body.append('<ul class="members">')
                for member in item.members:
                    sig = f"{member.name}: {member.type}" if member.type else member.name
                    body.append(f'<li><code>{html.escape(sig)}</code>')
                    if member.doc:
                        body.append(f" - {render_inline(member.doc.splitlines()[0], resolver)}")
                    body.append("</li>")
                body.append("</ul>")
            body.append(f'<p class="muted">{html.escape(module.rel)}:{item.line}</p>')
            body.append("</section>")
        (out / "api" / f"{module.flat}.html").write_text(
            page(f"{name} - {module.rel}", "\n".join(body), "..", version), encoding="utf-8"
        )

    guides_html: list[str] = []
    for rel, path in guides.items():
        stem = path.stem
        text = path.read_text(encoding="utf-8")
        resolver = Resolver("..", None, modules, guide_map, {})
        body = render_markdown(text, resolver)
        (out / "guide" / f"{stem}.html").write_text(
            page(f"{name} - {stem}", body, "..", version), encoding="utf-8"
        )
        guides_html.append(f'<li><a href="guide/{stem}.html">{html.escape(rel)}</a></li>')

    index_body = [
        f"<h1>{html.escape(name)}<span class=\"version\">{html.escape(version)}</span></h1>",
        f'<p class="muted">{html.escape(summary)}</p>' if summary else "",
        '<h2 id="guides">Guides</h2><ul>' + "".join(guides_html) + "</ul>",
        '<h2 id="api">API</h2><ul>' + "".join(api_index) + "</ul>",
        '<h2>Search</h2><input id="search" type="search" placeholder="Filter API..."><ul id="results"></ul>',
        '<h2>README</h2>' + readme_html if readme_html else "",
    ]
    (out / "index.html").write_text(
        page(name, "\n".join(index_body), ".", version), encoding="utf-8"
    )
    (out / "search-index.json").write_text(json.dumps(search, indent=2, ensure_ascii=False), encoding="utf-8")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="seed doc")
    parser.add_argument("--project", default=".")
    parser.add_argument("--src", default="src")
    parser.add_argument("--out", default="")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--strict", action="store_true")
    parser.add_argument("--private", action="store_true")
    parser.add_argument("--open", action="store_true")
    args = parser.parse_args(argv)

    project = Path(args.project).resolve()
    if not (project / "seed.toml").is_file():
        print(f"seed doc: no seed.toml in {project}", file=sys.stderr)
        return 2
    meta = read_toml_subset(project / "seed.toml")
    name = meta.get("package.name", project.name)
    version = meta.get("package.version", "0.0.0")

    sources = discover_sources(project, args.src)
    if not sources:
        print(f"seed doc: no .sd sources under {project / args.src}", file=sys.stderr)
        return 2
    src_root = project / args.src
    modules = [parse_source(p, p.relative_to(src_root).as_posix()) for p in sources]

    guides: dict[str, Path] = {}
    for rel in GUIDE_ORDER:
        p = project / rel
        if p.is_file():
            guides[rel] = p
    configured = meta.get("docs.guides")
    missing_guides = []
    if isinstance(configured, list):
        guides = {}
        for rel in configured:
            p = project / rel
            if p.is_file():
                guides[rel] = p
            else:
                missing_guides.append(rel)
    entry_rel = meta.get("docs.entry", "README.md")
    entry = project / entry_rel if isinstance(entry_rel, str) else None

    checker = Checker()
    for rel in missing_guides:
        checker.error(rel, "configured guide does not exist")
    if entry is not None and not entry.is_file():
        checker.warn(entry_rel if isinstance(entry_rel, str) else "README.md", "entry document does not exist")
    if not guides:
        checker.warn("seed.toml", "no Markdown guides found")
    check_modules(modules, project, guides, args.strict, args.private, checker)

    for problem in checker.problems:
        print(f"{problem.severity}: {problem.where}: {problem.message}", file=sys.stderr)
    errors = sum(1 for p in checker.problems if p.severity == "error")
    warnings = sum(1 for p in checker.problems if p.severity == "warning")
    print(f"seed doc: {len(modules)} modules, {sum(len(m.items) for m in modules)} items, "
          f"{len(guides)} guides, {errors} errors, {warnings} warnings")
    if args.check:
        return 1 if checker.has_errors(args.strict) else 0

    out_rel = args.out or meta.get("docs.out", "build/doc")
    out = Path(out_rel) if Path(out_rel).is_absolute() else project / out_rel
    generate(project, out, name, version, modules, guides, entry)
    print(f"seed doc: wrote {out}")
    if args.open:
        webbrowser.open((out / "index.html").as_uri())
    return 1 if checker.has_errors(args.strict) else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
