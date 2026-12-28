"""Print the declarations on an Apple documentation page, from Apple's own JSON.

    python3 -I appledoc.py realitykit/realityviewcameracontent [more/paths ...] [--deep] [--text]

For each page: title, platforms, abstract, its declaration, and one line per member (name and declaration
fragments). --deep also prints the declaration and abstract of each member page. --text prints the discussion.
"""
import json
import sys
import urllib.request

BASE = "https://developer.apple.com/tutorials/data/documentation/"


def fetch(path):
    req = urllib.request.Request(BASE + path.strip("/").lower() + ".json", headers={"User-Agent": "doc-reader"})
    with urllib.request.urlopen(req, timeout=30) as fh:
        return json.load(fh)


def text(parts):
    out = []
    for p in parts or []:
        t = p.get("type")
        if t == "text":
            out.append(p.get("text", ""))
        elif t == "codeVoice":
            out.append("`" + p.get("code", "") + "`")
        elif t == "reference":
            out.append("`" + p.get("identifier", "").rsplit("/", 1)[-1] + "`")
        elif "inlineContent" in p:
            out.append(text(p["inlineContent"]))
    return "".join(out)


def decl(doc):
    lines = []
    for sec in doc.get("primaryContentSections", []):
        if sec.get("kind") == "declarations":
            for d in sec.get("declarations", []):
                lines.append("".join(tok.get("text", "") for tok in d.get("tokens", [])))
    return lines


def discussion(doc):
    out = []
    for sec in doc.get("primaryContentSections", []):
        if sec.get("kind") == "content":
            for block in sec.get("content", []):
                if block.get("type") == "paragraph":
                    out.append(text(block.get("inlineContent")))
                elif block.get("type") == "codeListing":
                    out.append("```\n" + "\n".join(block.get("code", [])) + "\n```")
                elif block.get("type") == "heading":
                    out.append("## " + block.get("text", ""))
    return out


def show(path, deep, with_text):
    try:
        doc = fetch(path)
    except Exception as exc:                                    # a missing page is an answer too
        print(f"=== {path}: NOT FOUND ({exc})")
        return
    meta = doc.get("metadata", {})
    plats = ", ".join(f"{p.get('name')} {p.get('introducedAt')}" + (" (deprecated)" if p.get("deprecated") else "")
                      for p in meta.get("platforms", []) if p.get("name") in ("iOS", "visionOS"))
    print(f"=== {meta.get('title')} [{meta.get('roleHeading')}] {plats}")
    print("   ", text(doc.get("abstract")))
    for line in decl(doc):
        print("    DECL", line)
    if with_text:
        for line in discussion(doc):
            print("    |", line)
    refs = doc.get("references", {})
    for sec in doc.get("topicSections", []):
        print("  --", sec.get("title"))
        for ident in sec.get("identifiers", []):
            ref = refs.get(ident, {})
            frag = "".join(f.get("text", "") for f in ref.get("fragments", [])) or ref.get("title", ident)
            dep = " (deprecated)" if ref.get("deprecated") else ""
            print("     ", frag + dep, "::", text(ref.get("abstract"))[:110])
            if deep and ref.get("url", "").startswith("/documentation/"):
                try:
                    sub = fetch(ref["url"][len("/documentation/"):])
                    for line in decl(sub):
                        print("         DECL", line)
                except Exception:
                    pass


args = [a for a in sys.argv[1:] if not a.startswith("--")]
for a in args:
    show(a, "--deep" in sys.argv, "--text" in sys.argv)
