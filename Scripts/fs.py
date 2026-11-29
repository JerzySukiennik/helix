#!/usr/bin/env python3
# Finds CC0 recordings on Freesound and downloads their previews. Usage: fs.py search wanted.json found.json | fs.py fetch picks.json outdir
import json, re, sys, time, html, subprocess, urllib.parse, urllib.request, os

UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

def get(url, timeout=30):
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except Exception as e:
            if attempt == 3:
                raise
            time.sleep(6 * (attempt + 1))

def search(query, lo, hi):
    params = {"q": query, "f": f'license:"Creative Commons 0" duration:[{lo} TO {hi}]', "s": "Rating (highest first)"}
    page = get("https://freesound.org/search/?" + urllib.parse.urlencode(params)).decode("utf-8", "ignore")
    out = []
    for block in page.split('class="bw-search__result"')[1:]:
        def attr(name):
            m = re.search(name + r'="([^"]*)"', block)
            return html.unescape(m.group(1)) if m else ""
        tags = re.findall(r'/browse/tags/([^/"]+)/', block)
        out.append({"id": attr("data-sound-id"), "user": attr("data-username"), "title": attr("data-title"),
                    "duration": float(attr("data-duration") or 0), "downloads": int(attr("data-num-downloads") or 0),
                    "mp3": attr("data-mp3").replace("-lq.mp3", "-hq.mp3"), "spectrum": attr("data-spectrum"),
                    "tags": sorted(set(tags))[:12]})
    return out

def main():
    mode = sys.argv[1]
    if mode == "search":
        wanted = json.load(open(sys.argv[2]))
        found = json.load(open(sys.argv[3])) if os.path.exists(sys.argv[3]) else {}
        for item in wanted:
            if item["name"] in found:
                continue
            try:
                found[item["name"]] = search(item["q"], item.get("min", 3), item.get("max", 120))[:8]
            except Exception as e:
                found[item["name"]] = []
                print("fail", item["name"], e, flush=True)
            json.dump(found, open(sys.argv[3], "w"), indent=1, ensure_ascii=False)
            print(item["name"], len(found[item["name"]]), flush=True)
            time.sleep(3)
    elif mode == "fetch":
        picks = json.load(open(sys.argv[2]))
        outdir = sys.argv[3]
        os.makedirs(outdir, exist_ok=True)
        for name, p in picks.items():
            target = os.path.join(outdir, name + ".m4a")
            if os.path.exists(target):
                continue
            raw = os.path.join(outdir, name + ".src.mp3")
            open(raw, "wb").write(get(p["mp3"], 90))
            args = ["ffmpeg", "-v", "error", "-y", "-threads", "1"]
            if p.get("start"):
                args += ["-ss", str(p["start"])]
            args += ["-i", raw]
            if p.get("length"):
                args += ["-t", str(p["length"])]
            filters = []
            if p.get("highpass"):
                filters.append(f"highpass=f={p['highpass']}")
            filters.append("loudnorm=I=%s:TP=-2:LRA=11" % p.get("lufs", -23))
            args += ["-af", ",".join(filters), "-ac", str(p.get("channels", 1)), "-ar", "48000", "-c:a", "aac", "-b:a", "112k" if p.get("channels", 1) == 1 else "160k", target]
            subprocess.run(["nice", "-n", "10"] + args, check=True)
            os.remove(raw)
            print("ok", name, flush=True)
            time.sleep(1.5)

main()
