"""Pull the delegate briefs back out of the session transcript: python3 -I briefs.py <transcript.jsonl> <outdir>"""
import json
import os
import sys

src, outdir = sys.argv[1], sys.argv[2]
os.makedirs(outdir, exist_ok=True)
n = 0
with open(src, encoding="utf-8") as fh:
    for line in fh:
        if "delegate_task" not in line:
            continue
        try:
            rec = json.loads(line)
        except ValueError:
            continue
        content = (rec.get("message") or {}).get("content")
        if not isinstance(content, list):
            continue
        for part in content:
            if part.get("type") == "tool_use" and part.get("name", "").endswith("delegate_task"):
                inp = part.get("input", {})
                title = str(inp.get("title") or inp.get("name") or n)
                safe = "".join(c if c.isalnum() else "_" for c in title)[:40]
                n += 1
                path = os.path.join(outdir, f"{n:02d}_{safe}.txt")
                with open(path, "w", encoding="utf-8") as out:
                    for k, v in inp.items():
                        out.write(f"## {k}\n{v if isinstance(v, str) else json.dumps(v)}\n\n")
                print(path, len(json.dumps(inp)))
