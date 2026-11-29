#!/usr/bin/env python3
# Generates the Polish narrator lines for the Show with Gemini speech. Usage: keys run gemini -- python3 Scripts/narrator.py
import base64, json, os, subprocess, sys, time, urllib.request, urllib.error

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Media", "Show")
KEYS = [k for k in os.environ.get("GEMINI_API_KEYS", os.environ.get("GEMINI_API_KEY", "")).split(",") if k]
VOICE = "Iapetus"
CALM = "Say in Polish, in a calm, neutral, unhurried voice with clear diction, like the narrator of a product film"
WHISPER = "Say in Polish, as a very soft, close whisper"
LINES = [
    ("n01", CALM, "Zamknij oczy. Przez kilka minut Twoje słuchawki pokażą, co naprawdę potrafią."),
    ("n02", CALM, "Zacznijmy od czegoś prostego. Mój głos jest teraz w samym środku Twojej głowy. Tak brzmi zwykły dźwięk mono."),
    ("n03", CALM, "A teraz wychodzę na zewnątrz."),
    ("n04", CALM, "Stoję przed Tobą. Obróć głowę w lewo. I w prawo. Ja zostaję na swoim miejscu, jak człowiek w pokoju."),
    ("n05", WHISPER, "Podejdę bliżej. To jest Twoje prawe ucho."),
    ("n06", WHISPER, "A to lewe."),
    ("n07", CALM, "Obejdę Cię dookoła. Posłuchaj kroków."),
    ("n08", CALM, "Nie ruszaj się. Coś tu lata."),
    ("n09", CALM, "Dźwięk może być też nad Tobą."),
    ("n10", CALM, "A teraz zabiorę Cię gdzie indziej. Jest lato, noc, siedzisz przy ognisku. Ogień masz przed sobą, świerszcze dookoła. A za plecami..."),
    ("n11", CALM, "Czas na muzykę. Przez sto lat brzmiała tak. Jeden głośnik."),
    ("n12", CALM, "Potem dwa."),
    ("n13", CALM, "A teraz wejdź do środka."),
    ("n14", CALM, "Wokal jest przed Tobą. Perkusja za plecami. Bas po lewej. Obróć głowę. Zespół stoi w miejscu."),
    ("n15", CALM, "To wszystko mieści się w dwóch małych słuchawkach. Otwórz oczy. Reszta czeka w laboratorium."),
]

def speak(style, text):
    body = {"contents": [{"parts": [{"text": f"{style}: {text}"}]}],
            "generationConfig": {"responseModalities": ["AUDIO"],
                                 "speechConfig": {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": VOICE}}}}}
    last = None
    for i in range(3 * len(KEYS)):
        req = urllib.request.Request("https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-preview-tts:generateContent",
                                     data=json.dumps(body).encode(), headers={"x-goog-api-key": KEYS[i % len(KEYS)], "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                data = json.load(r)
            return base64.b64decode(data["candidates"][0]["content"]["parts"][0]["inlineData"]["data"])
        except urllib.error.HTTPError as e:
            last = f"{e.code} {e.read().decode(errors='ignore')[:160]}"
        except Exception as e:
            last = str(e)
        time.sleep(4)
    raise RuntimeError(last)

os.makedirs(OUT, exist_ok=True)
for name, style, text in LINES:
    target = os.path.join(OUT, name + ".m4a")
    if os.path.exists(target):
        continue
    pcm = speak(style, text)
    raw = os.path.join(OUT, name + ".pcm")
    open(raw, "wb").write(pcm)
    subprocess.run(["nice", "-n", "10", "ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", "24000", "-ac", "1", "-i", raw,
                    "-af", "silenceremove=start_periods=1:start_threshold=-48dB:start_silence=0.05,areverse,silenceremove=start_periods=1:start_threshold=-48dB:start_silence=0.12,areverse,loudnorm=I=-19:TP=-2:LRA=9",
                    "-ar", "48000", "-ac", "1", "-c:a", "aac", "-b:a", "112k", target], check=True)
    os.remove(raw)
    print("ok", name, round(len(pcm) / 48000, 1), "s", flush=True)
    time.sleep(1)
