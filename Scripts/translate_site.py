#!/usr/bin/env python3
"""Writes Peel's site in every language it speaks.

docs/index.html is the English page, the only one written by hand. Localization/Site/<code>.json maps each English
piece of that page to its translation. From the two this script writes docs/<folder>/index.html for every other
language, and docs/sitemap.xml.

    python3 Scripts/translate_site.py            write the pages
    python3 Scripts/translate_site.py --check    write nothing; exit 1 when a file is out of date, a piece has no
                                                 translation, or a translation has no piece

A piece is the inner HTML of the outermost element that holds text of its own, or a plain text: an attribute a
person hears, a field of the structured data, a word the script says. A piece is its own key, so changing an
English sentence asks for its 17 translations again. The version and the download count are written {version} and
{downloads} in a key, since they change by themselves.
"""
import html
import json
import pathlib
import re
import sys
from html.parser import HTMLParser
from typing import NamedTuple

REPOSITORY = pathlib.Path(__file__).resolve().parent.parent
DOCS = REPOSITORY / "docs"
TRANSLATIONS = REPOSITORY / "Localization" / "Site"
SITE = "https://peel.tuguidragos.com/"


class Language(NamedTuple):
    code: str       # the file in Localization/Site, and the hreflang of the page
    folder: str     # where the page stands in docs
    tag: str        # the lang of the page
    locale: str     # the locale of the page for Open Graph
    thousands: str  # the mark between groups of three digits
    grouped: int    # the smallest number written with that mark
    stop: str       # the mark that ends a sentence

    @property
    def decimal(self):
        """The mark before the decimals: a point where the groups take a comma, a comma everywhere else."""
        return "." if self.thousands == "," else ","


# The marks follow the Unicode CLDR.
LANGUAGES = [
    Language("en", "", "en", "en_US", ",", 1000, "."),
    Language("ro", "ro", "ro", "ro_RO", ".", 1000, "."),
    Language("de", "de", "de", "de_DE", ".", 1000, "."),
    Language("fr", "fr", "fr", "fr_FR", " ", 1000, "."),
    Language("es", "es", "es", "es_ES", ".", 10000, "."),
    Language("pt", "pt", "pt-BR", "pt_BR", ".", 1000, "."),
    Language("it", "it", "it", "it_IT", ".", 10000, "."),
    Language("ja", "ja", "ja", "ja_JP", ",", 1000, "。"),
    Language("zh-Hans", "zh-hans", "zh-Hans", "zh_CN", ",", 1000, "。"),
    Language("zh-Hant", "zh-hant", "zh-Hant", "zh_TW", ",", 1000, "。"),
    Language("nl", "nl", "nl", "nl_NL", ".", 1000, "."),
    Language("ko", "ko", "ko", "ko_KR", ",", 1000, "."),
    Language("ru", "ru", "ru", "ru_RU", " ", 1000, "."),
    Language("pl", "pl", "pl", "pl_PL", " ", 10000, "."),
    Language("tr", "tr", "tr", "tr_TR", ".", 1000, "."),
    Language("sv", "sv", "sv", "sv_SE", " ", 1000, "."),
    Language("cs", "cs", "cs", "cs_CZ", " ", 1000, "."),
    Language("uk", "uk", "uk", "uk_UA", " ", 1000, "."),
]

VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"}
# Never a piece: code is typed as it is, and the rest holds no words.
OPAQUE = {"script", "style", "svg", "code"}
# Names that read the same in every language.
SAME = {"Peel", "peel", "GitHub", "Xcode", "Homebrew", "LinkedIn", "Credly", "X", "Bluesky", "Mastodon", "Threads",
        "Instagram", "YouTube", "Incandescence", "Buy Me a Coffee"}
SPOKEN = ("alt", "aria-label", "aria-roledescription")
CARDS = {("name", "description"), ("property", "og:title"), ("property", "og:description"),
         ("property", "og:image:alt"), ("name", "twitter:title"), ("name", "twitter:description"),
         ("name", "twitter:image:alt")}
# Attributes that name a file. A translated page stands one folder down, so each file is named from the root.
LINKED = ("href", "src", "srcset", "imagesrcset")
THEME = re.compile(r"The (\S+) theme in Terminal, (\d+) of (\d+)")
THEME_KEY = "The {name} theme in Terminal, {index} of {count}"
# Only a translated page says it, above the links to the documents.
DOCUMENTS = "The documents of Peel on GitHub are in English."
# A count cut short, such as 1.2k stars: only its decimal mark changes with the language.
COUNT = re.compile(r"\d+(\.\d)?[kM]")
TAG = re.compile(r"<(/?)([a-zA-Z][a-zA-Z0-9]*)([^<>]*)>")
PLACEHOLDER = re.compile(r"\{[a-z]+\}")


class Problem(Exception):
    pass


def address(language):
    return SITE + (f"{language.folder}/" if language.folder else "")


class Node:
    def __init__(self, tag, attributes, values, start, inner, parent):
        self.tag, self.attributes, self.values = tag, dict(attributes), values
        self.start, self.inner, self.close, self.parent = start, inner, inner, parent
        self.children = []

    def classes(self):
        return (self.attributes.get("class") or "").split()

    def elements(self):
        return [child for child in self.children if isinstance(child, Node)]


class Text:
    def __init__(self, raw, entity):
        self.raw, self.entity = raw, entity


class Tree(HTMLParser):
    """A page, or a piece of one, as a tree that remembers where each element and attribute stands in the source."""

    def __init__(self, source, name):
        super().__init__(convert_charrefs=False)
        self.name = name
        self.lines = [0] + [match.end() for match in re.finditer("\n", source)]
        self.root = Node("#root", [], {}, 0, 0, None)
        self.open, self.nodes = [self.root], []
        self.feed(source)
        self.close()

    def here(self):
        line, column = self.getpos()
        return self.lines[line - 1] + column

    def handle_starttag(self, tag, attributes):
        start, text = self.here(), self.get_starttag_text()
        values = {match.group(1).lower(): (start + match.start(2), start + match.end(2))
                  for match in re.finditer(r'([^\s"=<>/]+)="([^"]*)"', text)}
        node = Node(tag, attributes, values, start, start + len(text), self.open[-1])
        self.open[-1].children.append(node)
        self.nodes.append(node)
        if tag not in VOID and not text.endswith("/>"):
            self.open.append(node)

    def handle_startendtag(self, tag, attributes):
        self.handle_starttag(tag, attributes)

    def handle_endtag(self, tag):
        for index in range(len(self.open) - 1, 0, -1):
            if self.open[index].tag == tag:
                self.open[index].close = self.here()
                del self.open[index:]
                return
        raise Problem(f"{self.name}: </{tag}> closes nothing")

    def handle_data(self, data):
        self.open[-1].children.append(Text(data, False))

    def handle_entityref(self, name):
        self.open[-1].children.append(Text(f"&{name};", True))

    def handle_charref(self, name):
        self.open[-1].children.append(Text(f"&#{name};", True))


def has_words(node):
    return any(isinstance(child, Text) and not child.entity and any(letter.isalpha() for letter in child.raw)
               for child in node.children)


def plain(fragment):
    """What a fragment says with its tags taken out, for a field of the structured data."""
    return re.sub(r"\s+", " ", html.unescape(TAG.sub("", fragment))).strip()


def tags(fragment):
    """The tags of a fragment. Apple names its pages by language, so a link to one counts the same in each."""
    fragment = re.sub(r"support\.apple\.com/[a-z]{2}-[a-z]{2}/", "support.apple.com/", fragment)
    return sorted(f"{close}{name.lower()} {' '.join(rest.split())}" for close, name, rest in TAG.findall(fragment))


def in_markup(text):
    return html.escape(html.unescape(text), quote=False).replace(" ", "&nbsp;")


def in_attribute(text):
    return in_markup(text).replace('"', "&quot;")


def number(value, language):
    digits, groups = str(value), []
    if value < language.grouped:
        return digits
    while digits:
        groups.insert(0, digits[-3:])
        digits = digits[:-3]
    return language.thousands.join(groups)


def indented(data):
    lines = json.dumps(data, ensure_ascii=False, indent=2).split("\n")
    return "\n" + "\n".join("  " + line for line in lines) + "\n  "


class Page:
    """The English page: its pieces, and the places a translated page writes anew."""

    def __init__(self):
        self.source = (DOCS / "index.html").read_text(encoding="utf-8")
        self.tree = Tree(self.source, "docs/index.html")
        self.version = self.found(r"data-build>(\d+\.\d+\.\d+) ").group(1)
        self.downloads = int(self.found(r"data-downloads>\D*([\d,]+)").group(1).replace(",", ""))
        data = self.found(r'<script type="application/ld\+json">(.*?)</script>')
        self.data_span, self.graph = data.span(1), json.loads(data.group(1))
        words = self.found(r'<script type="application/json" id="words">(.*?)</script>')
        self.words_span, self.words = words.span(1), json.loads(words.group(1))
        self.modified = self.node("WebPage")["dateModified"]

    def found(self, pattern):
        match = re.search(pattern, self.source, re.S)
        if not match:
            raise Problem(f"docs/index.html: nothing like {pattern}")
        return match

    def node(self, kind, graph=None):
        return next(node for node in (graph or self.graph)["@graph"] if node["@type"] == kind)

    def key(self, node):
        """The piece an element holds, as Localization/Site names it, and the white space around it."""
        fragment = self.source[node.inner:node.close]
        if "data-downloads" in node.attributes:
            fragment = re.sub(r"\d[\d,]*", "{downloads}", fragment)
        fragment = fragment.replace(self.version, "{version}")
        if "visually-hidden" in node.classes():
            return fragment, "", ""
        piece = fragment.strip()
        return piece, fragment[:len(fragment) - len(fragment.lstrip())], fragment[len(fragment.rstrip()):]

    def pieces(self):
        """Every piece of the page: where it stands, its key, and how a translation is written there."""
        found = []

        def walk(node):
            if node.tag in OPAQUE or (node.tag != "html" and "lang" in node.attributes):
                return
            for name in SPOKEN:
                value = node.attributes.get(name)
                if not value or value in SAME or not any(letter.isalpha() for letter in value):
                    continue
                theme = THEME.fullmatch(value)
                if theme:
                    fields = dict(zip(("name", "index", "count"), theme.groups()))
                    found.append((node.values[name], THEME_KEY,
                                  lambda said, fields=fields: in_attribute(said.format(**fields))))
                else:
                    found.append((node.values[name], value, in_attribute))
            if node.tag == "meta" and any(node.attributes.get(name) == value for name, value in CARDS):
                found.append((node.values["content"], node.attributes["content"], in_attribute))
            if not has_words(node):
                for child in node.elements():
                    walk(child)
                return
            piece, lead, tail = self.key(node)
            if plain(piece) in SAME:
                return
            if "<" in piece or "&" in piece:
                found.append(((node.inner, node.close), piece,
                              lambda said, lead=lead, tail=tail: lead + said.replace(" ", "&nbsp;") + tail))
            else:
                found.append(((node.inner, node.close), piece,
                              lambda said, lead=lead, tail=tail: lead + in_markup(said) + tail))

        walk(self.tree.root)
        return found

    def questions(self):
        """Each question a person sees: its key, the keys of its answer, and whether the answer is a list."""
        asked = []
        for node in self.tree.nodes:
            if node.tag == "details":
                summary, answer = node.elements()[:2]
                points = answer.elements() if answer.tag == "ul" else [answer]
                asked.append((self.key(summary)[0], [self.key(point)[0] for point in points], answer.tag == "ul"))
        return asked


class Translation:
    def __init__(self, language, page):
        self.language, self.page, self.name = language, page, f"Localization/Site/{language.code}.json"
        try:
            self.said = json.loads((REPOSITORY / self.name).read_text(encoding="utf-8"))
        except (OSError, ValueError) as error:
            raise Problem(f"{self.name}: {error}") from error
        self.used, self.problems = set(), []

    def of(self, key):
        """The translation of a piece, with the version and the download count written in."""
        if COUNT.fullmatch(key):
            return key.replace(".", self.language.decimal)
        self.used.add(key)
        value = self.said.get(key)
        if value is None:
            self.problems.append(f"{self.name}: no translation of {key!r}")
            return key
        for form in value.values() if isinstance(value, dict) else [value]:
            if sorted(PLACEHOLDER.findall(form)) != sorted(PLACEHOLDER.findall(key)):
                self.problems.append(f"{self.name}: other placeholders than the English in {key!r}")
            if "<" in key and tags(form) != tags(key):
                self.problems.append(f"{self.name}: other tags than the English in {key!r}")
            # The page changes language in place piece by piece, and knows a piece by the words outside its tags.
            elif "<" in key and not has_words(Tree(form, f"{self.name}, {key!r}").root):
                self.problems.append(f"{self.name}: no word stands outside the tags in the translation of {key!r}")
        if isinstance(value, dict):
            return value
        return value.replace("{version}", self.page.version).replace(
            "{downloads}", number(self.page.downloads, self.language))

    def unused(self):
        return [f"{self.name}: {key!r} is no piece of the page" for key in self.said if key not in self.used]


def structured(page, translation):
    """The structured data in the page's language; its questions are the ones a person sees."""
    language = translation.language
    graph = json.loads(json.dumps(page.graph))
    web, app, asked = (page.node(kind, graph) for kind in ("WebPage", "SoftwareApplication", "FAQPage"))
    web["@id"], web["url"], web["inLanguage"] = address(language) + "#webpage", address(language), language.tag
    asked["@id"] = address(language) + "#questions"
    for node, fields in ((web, ("name", "description")),
                         (app, ("description", "operatingSystem", "softwareRequirements"))):
        for field in fields:
            node[field] = plain(translation.of(node[field]))
    app["featureList"] = [plain(translation.of(feature)) for feature in app["featureList"]]
    ends = (".", "!", "?", "。", "！", "？")
    asked["mainEntity"] = []
    for question, answer, listed in page.questions():
        said = [plain(translation.of(part)) for part in answer]
        if listed:
            # A point ends without a full stop on the page, and is a sentence like any other here.
            said = [point if point.endswith(ends) else point + language.stop for point in said]
        asked["mainEntity"].append({
            "@type": "Question", "name": plain(translation.of(question)),
            "acceptedAnswer": {"@type": "Answer", "text": ("" if language.stop == "。" else " ").join(said)}})
    return indented(graph)


def words(page, translation):
    """What the script says. A word that changes with a number has one form for each case of the language."""
    said = {}
    for name, english in page.words.items():
        if isinstance(english, dict):
            forms = translation.of(english["other"])
            forms = forms if isinstance(forms, dict) else {"other": forms}
            said[name] = {case: html.unescape(form) for case, form in forms.items()}
        else:
            said[name] = html.unescape(translation.of(english))
    return indented(said)


def translated(page, language):
    """The page in one language, and what stands in the way of writing it."""
    translation = Translation(language, page)
    source = page.source
    edits = [(*span, write(translation.of(key))) for span, key, write in page.pieces()]
    edits.append((*page.data_span, structured(page, translation)))
    edits.append((*page.words_span, words(page, translation)))

    def once(pattern, text):
        found = list(re.finditer(pattern, source, re.S))
        if len(found) != 1:
            raise Problem(f"docs/index.html: {pattern} is there {len(found)} times, not once")
        edits.append((*found[0].span(1), text))

    once(r'<html lang="([^"]*)">', language.tag)
    once(r'<link rel="canonical" href="([^"]*)">', address(language))
    once(r'<meta property="og:url" content="([^"]*)">', address(language))
    locales = [language.locale] + [other.locale for other in LANGUAGES if other != language]
    once(r'<meta property="og:locale" content="([^"]*)">', locales[0])
    alternates = list(re.finditer(r'<meta property="og:locale:alternate" content="([^"]*)">', source))
    edits += [(*match.span(1), locale) for match, locale in zip(alternates, locales[1:])]
    once(r'<a href="/#languages" hreflang="en"( aria-current="page")>', "")
    once(re.escape(f'<a href="/{language.folder}/#languages" hreflang="{language.code}"') + "()>",
         ' aria-current="page"')
    once(r'<footer>\s*<div class="wrap">()\n',
         f'\n      <p class="in-english">{in_markup(translation.of(DOCUMENTS))}</p>')

    edits.sort()
    if any(first[1] > second[0] for first, second in zip(edits, edits[1:])):
        raise Problem("docs/index.html: two changes of a translated page meet")
    for start, end, text in reversed(edits):
        source = source[:start] + text + source[end:]
    return source, list(dict.fromkeys(translation.problems)) + translation.unused()


def sitemap(page):
    places = "".join(f"  <url>\n    <loc>{address(language)}</loc>\n    <lastmod>{page.modified}</lastmod>\n  </url>\n"
                     for language in LANGUAGES)
    return ('<?xml version="1.0" encoding="UTF-8"?>\n<?xml-stylesheet type="text/css" href="/sitemap.css"?>\n'
            f'<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n{places}</urlset>\n')


def written_by_hand(page):
    """What the English page has to say itself for the other pages to be found."""
    problems = []
    links = [f'<link rel="alternate" hreflang="{language.code}" href="{address(language)}">' for language in LANGUAGES]
    links.append(f'<link rel="alternate" hreflang="x-default" href="{SITE}">')
    if re.findall(r'<link rel="alternate" hreflang=[^>]*>', page.source) != links:
        problems.append("docs/index.html: its hreflang links are not one for each language, then x-default")
    locales = re.findall(r'<meta property="og:locale(?::alternate)?" content="([^"]*)">', page.source)
    if locales != [language.locale for language in LANGUAGES]:
        problems.append("docs/index.html: its og:locale lines are not one for each language, in order")
    listed = re.findall(r"\]\((" + re.escape(SITE) + r"[a-z-]*/?)\)", (DOCS / "llms.txt").read_text(encoding="utf-8"))
    if listed != [address(language) for language in LANGUAGES]:
        problems.append("docs/llms.txt: it does not list the page of each language, in order")
    for node in page.tree.nodes:
        for name in LINKED:
            start, end = node.values.get(name, (0, 0))
            links = [part.split()[0] for part in page.source[start:end].split(",") if part.split()]
            if "srcset" not in name:
                links = [page.source[start:end]] if end > start else []
            if any(not re.match(r"https?:|mailto:|data:|/|#", link) for link in links):
                problems.append(f"docs/index.html: {page.source[start:end]!r} is not named from the root of the site")
    spans = [span for span, key, write in page.pieces()]
    for node in page.tree.nodes:
        if any(name in node.attributes for name in SPOKEN) and any(low < node.start < high for low, high in spans):
            problems.append(f"docs/index.html: <{node.tag}> is heard inside a sentence, where no translation reaches")
    stickers = re.findall(r'<li lang="([^"]*)"><a href="([^"]*)" hreflang="([^"]*)"', page.source)
    if stickers != [(language.tag, address(language)[len(SITE) - 1:] + "#languages", language.code)
                    for language in LANGUAGES]:
        problems.append("docs/index.html: its language stickers are not one link for each language, in order")
    return problems


def main():
    check = sys.argv[1:] == ["--check"]
    if sys.argv[1:] and not check:
        raise SystemExit(__doc__)
    page = Page()
    problems, files = written_by_hand(page), {DOCS / "sitemap.xml": sitemap(page)}
    for language in LANGUAGES[1:]:
        text, wrong = translated(page, language)
        problems += wrong
        files[DOCS / language.folder / "index.html"] = text
    stale = [path for path, text in files.items() if not path.exists() or path.read_text(encoding="utf-8") != text]
    if check:
        problems += [f"{path.relative_to(REPOSITORY)} is out of date: run Scripts/translate_site.py" for path in stale]
    for line in problems:
        print(line, file=sys.stderr)
    if problems:
        raise SystemExit(1)
    for path in stale:
        path.parent.mkdir(exist_ok=True)
        path.write_text(files[path], encoding="utf-8")
        print("wrote", path.relative_to(REPOSITORY))


if __name__ == "__main__":
    try:
        main()
    except Problem as problem:
        raise SystemExit(str(problem))
