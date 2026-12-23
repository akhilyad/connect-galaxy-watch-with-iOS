#!/usr/bin/env python3
"""Onyx's own watch faces.

Each face is a list of parts, described once and written twice: as Watch Face Format XML for the watch, and as a web page
for its picture. That keeps the picture in the iPhone app the same as what the watch shows.

  faces.py project <face> <colour> <folder>   the files of one face, ready for aapt2
  faces.py page <face> <colour>               the page its picture is taken from, on standard output
  faces.py list                               every face and colour
"""
import base64
import math
import pathlib
import shutil
import sys

HERE = pathlib.Path(__file__).parent
COLOURS = {"mint": "#7FE3B5", "sky": "#86C5FF", "coral": "#FF9385", "gold": "#F5C75F", "lilac": "#C7ADFF"}
NAMES = {"clear": "Clear", "stack": "Stack", "classic": "Classic", "photo": "Photo"}
# Raised whenever a face changes, so that the watch takes the new one.
VERSION = 1
PACKAGE = "app.watchlink.watchfacepush."
FAMILY = {"clear_digits": "Clear", "stack_digits": "Stack", "classic_digits": "Classic", "SYNC_TO_DEVICE": "system"}
WEIGHT = {"NORMAL": 400, "MEDIUM": 500, "SEMI_BOLD": 600}

DATE = ("%s %d", "[DAY_OF_WEEK_S]", "[DAY]"), "Wed 23"
STEPS = ("%d steps", "[STEP_COUNT]"), "3591 steps"
BATTERY = ("%d%%", "[BATTERY_PERCENT]"), "72%"


def text(content, x, y, w, h, size, color, weight="MEDIUM", ambient=255):
    return dict(kind="text", content=content, x=x, y=y, w=w, h=h, size=size, color=color, weight=weight, font="SYNC_TO_DEVICE", ambient=ambient)


def time(fmt, sample, x, y, w, h, size, color, font, ambient=255):
    return dict(kind="time", fmt=fmt, sample=sample, x=x, y=y, w=w, h=h, size=size, color=color, font=font, ambient=ambient)


def ring(inset, thickness, color, level=None, ambient=255):
    return dict(kind="ring", inset=inset, t=thickness, color=color, level=level, ambient=ambient)


def line(x1, y1, x2, y2, thickness, color, ambient=255):
    return dict(kind="line", p=(x1, y1, x2, y2), t=thickness, color=color, ambient=ambient)


def image(name, ambient=255):
    return dict(kind="image", name=name, ambient=ambient)


def hand(which, name, w, h, below, color, ambient=255):
    """A pointer whose picture reaches `below` pixels past the centre."""
    return dict(kind="hand", which=which, name=name, w=w, h=h, below=below, color=color, ambient=ambient)


def parts(face, accent):
    white, soft = "#FFFFFF", "#B9C0C6"
    if face == "clear":
        return [
            ring(14, 8, "#22282C", ambient=0), ring(14, 8, accent, level="[BATTERY_PERCENT]", ambient=0),
            text(DATE, 75, 88, 300, 50, 36, accent),
            time("hh:mm", "10:08", 0, 130, 450, 180, 140, white, "clear_digits"),
            text(STEPS, 75, 318, 300, 46, 32, white, ambient=0),
            text(BATTERY, 150, 364, 150, 40, 26, soft, ambient=0),
        ]
    if face == "stack":
        return [
            time("hh", "10", 0, 24, 450, 190, 218, white, "stack_digits"),
            time("mm", "08", 0, 200, 450, 190, 218, accent, "stack_digits"),
            text(DATE, 125, 394, 200, 38, 28, soft, ambient=0),
        ]
    if face == "classic":
        out = []
        for m in range(60):
            a = math.radians(m * 6)
            if m % 15 == 0:
                continue
            hour = m % 5 == 0
            r1, r2 = 214, 190 if hour else 206
            out.append(line(225 + r1 * math.sin(a), 225 - r1 * math.cos(a), 225 + r2 * math.sin(a), 225 - r2 * math.cos(a), 5 if hour else 2,
                            white if hour else "#7B848B", 255 if hour else 0))
        for label, x, y in (("12", 225, 50), ("3", 396, 225), ("6", 225, 400), ("9", 54, 225)):
            out.append(dict(text(((label,), label), x - 50, y - 34, 100, 68, 58, white), font="classic_digits", weight="NORMAL"))
        return out + [
            text(DATE, 145, 285, 160, 40, 28, accent),
            hand("HourHand", "hand_hour", 22, 140, 26, white),
            hand("MinuteHand", "hand_minute", 16, 208, 26, white),
            hand("SecondHand", "hand_second", 14, 236, 42, accent, ambient=0),
        ]
    if face == "photo":
        return [
            dict(kind="photo", color=accent),
            image("scrim", ambient=0),
            time("hh:mm", "10:08", 0, 252, 450, 120, 112, white, "clear_digits"),
            text(DATE, 100, 360, 250, 40, 30, accent),
        ]
    raise SystemExit(f"no face called {face}")


# --- For the watch -----------------------------------------------------------------------------------------------------

def dim(p):
    return "" if p["ambient"] == 255 else f'<Variant mode="AMBIENT" target="alpha" value="{p["ambient"]}"/>'


def part_xml(p):
    k = p["kind"]
    box = lambda x, y, w, h: f'x="{x}" y="{y}" width="{w}" height="{h}"'
    if k == "text":
        fmt, *values = p["content"][0]
        params = "".join(f'<Parameter expression="{v}"/>' for v in values)
        body = f"<Template>{fmt}{params}</Template>" if values else fmt
        return (f'<PartText {box(p["x"], p["y"], p["w"], p["h"])}>{dim(p)}<Text align="CENTER">'
                f'<Font family="{p["font"]}" size="{p["size"]}" weight="{p["weight"]}" color="{p["color"]}">{body}</Font></Text></PartText>')
    if k == "time":
        return (f'<DigitalClock {box(p["x"], p["y"], p["w"], p["h"])}><TimeText format="{p["fmt"]}" hourFormat="SYNC_TO_DEVICE" align="CENTER" '
                f'{box(0, 0, p["w"], p["h"])}>{dim(p)}<Font family="{p["font"]}" size="{p["size"]}" color="{p["color"]}"/></TimeText></DigitalClock>')
    if k == "ring":
        d = 450 - 2 * p["inset"]
        move = f'<Transform target="endAngle" value="{p["level"]} * 3.6"/>' if p["level"] else ""
        return (f'<PartDraw {box(0, 0, 450, 450)}>{dim(p)}<Arc centerX="225" centerY="225" width="{d}" height="{d}" startAngle="0" endAngle="360">'
                f'<Stroke color="{p["color"]}" thickness="{p["t"]}" cap="ROUND"/>{move}</Arc></PartDraw>')
    if k == "line":
        x1, y1, x2, y2 = (f"{v:.2f}" for v in p["p"])
        return (f'<PartDraw {box(0, 0, 450, 450)}>{dim(p)}<Line startX="{x1}" startY="{y1}" endX="{x2}" endY="{y2}">'
                f'<Stroke color="{p["color"]}" thickness="{p["t"]}" cap="ROUND"/></Line></PartDraw>')
    if k == "image":
        return f'<PartImage {box(0, 0, 450, 450)}>{dim(p)}<Image resource="{p["name"]}"/></PartImage>'
    if k == "photo":
        # WatchLink hands the photo over. Until one is chosen it shows its own drawing instead.
        return ('<ComplicationSlot x="0" y="0" width="450" height="450" slotId="0" displayName="photo" supportedTypes="PHOTO_IMAGE EMPTY" isCustomizable="FALSE">'
                '<Variant mode="AMBIENT" target="alpha" value="0"/>'
                '<BoundingOval x="0" y="0" width="450" height="450"/>'
                '<DefaultProviderPolicy primaryProvider="app.watchlink/app.watchlink.PhotoSource" primaryProviderType="PHOTO_IMAGE" '
                'defaultSystemProvider="EMPTY" defaultSystemProviderType="EMPTY"/>'
                f'<Complication type="PHOTO_IMAGE"><PartImage {box(0, 0, 450, 450)}><Image resource="[COMPLICATION.PHOTO_IMAGE]"/></PartImage></Complication>'
                f'<Complication type="EMPTY"><PartImage {box(0, 0, 450, 450)} tintColor="{p["color"]}"><Image resource="no_photo"/></PartImage></Complication>'
                '</ComplicationSlot>')
    if k == "hand":
        sweep = '<Sweep frequency="15"/>' if p["which"] == "SecondHand" else ""
        return (f'<AnalogClock {box(0, 0, 450, 450)}><{p["which"]} resource="{p["name"]}" {box(225 - p["w"] // 2, 225 - p["h"] + p["below"], p["w"], p["h"])} '
                f'pivotX="0.5" pivotY="{1 - p["below"] / p["h"]:.5f}" tintColor="{p["color"]}">{dim(p)}{sweep}</{p["which"]}></AnalogClock>')
    raise AssertionError(k)


def watch_xml(face, accent):
    body = "\n    ".join(part_xml(p) for p in parts(face, accent))
    clock = "ANALOG" if face == "classic" else "DIGITAL"
    return (f'<?xml version="1.0" encoding="utf-8"?>\n<WatchFace width="450" height="450">\n  <Metadata key="CLOCK_TYPE" value="{clock}"/>\n'
            f'  <Metadata key="PREVIEW_TIME" value="10:08:40"/>\n  <Scene backgroundColor="#000000">\n    {body}\n  </Scene>\n</WatchFace>\n')


def project(face, colour, folder):
    out = pathlib.Path(folder)
    used = {p.get("font") for p in parts(face, "#FFFFFF")} | {p.get("name") for p in parts(face, "#FFFFFF")}
    if face == "photo":
        used.add("no_photo")
    for f in list((HERE / "res/font").glob("*.ttf")) + list((HERE / "res/drawable-nodpi").glob("*.png")):
        if f.stem in used:
            to = out / "res" / f.parent.name
            to.mkdir(parents=True, exist_ok=True)
            shutil.copy(f, to)
    for d in ("raw", "xml", "values", "drawable-nodpi"):
        (out / "res" / d).mkdir(parents=True, exist_ok=True)
    shutil.copy(HERE / f"previews/{face}-{colour}.png", out / "res/drawable-nodpi/preview.png")
    (out / "res/raw/watchface.xml").write_text(watch_xml(face, COLOURS[colour]))
    (out / "res/xml/watch_face_info.xml").write_text('<?xml version="1.0" encoding="utf-8"?>\n<WatchFaceInfo>\n  <Preview value="@drawable/preview"/>\n'
                                                     '  <Category value="CATEGORY_EMPTY"/>\n  <AvailableInRetail value="false"/>\n  <Editable value="false"/>\n</WatchFaceInfo>\n')
    (out / "res/values/strings.xml").write_text(f'<?xml version="1.0" encoding="utf-8"?>\n<resources>\n  <string name="name">Onyx {NAMES[face]}</string>\n  <string name="photo">Photo</string>\n</resources>\n')
    (out / "AndroidManifest.xml").write_text(f'''<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="{PACKAGE}{face}" android:versionCode="{VERSION}" android:versionName="{VERSION}">
  <uses-sdk android:minSdkVersion="33" android:targetSdkVersion="33"/>
  <uses-feature android:name="android.hardware.type.watch"/>
  <application android:label="@string/name" android:hasCode="false">
    <meta-data android:name="com.google.android.wearable.standalone" android:value="true"/>
    <property android:name="com.google.wear.watchface.format.version" android:value="1"/>
  </application>
</manifest>
''')


# --- For its picture ---------------------------------------------------------------------------------------------------

def part_html(p):
    k = p["kind"]
    if k in ("text", "time"):
        sample = p["content"][1] if k == "text" else p["sample"]
        weight = WEIGHT[p["weight"]] if k == "text" and p["font"] == "SYNC_TO_DEVICE" else 400
        return (f'<div style="left:{p["x"]}px;top:{p["y"]}px;width:{p["w"]}px;height:{p["h"]}px;font:{weight} {p["size"]}px {FAMILY[p["font"]]};color:{p["color"]}"><span>{sample}</span></div>')
    svg = lambda inner: f'<svg width="450" height="450">{inner}</svg>'
    if k == "ring":
        r = 225 - p["inset"]
        c = 2 * math.pi * r
        share = 0.72 if p["level"] else 1
        return svg(f'<circle cx="225" cy="225" r="{r}" fill="none" stroke="{p["color"]}" stroke-width="{p["t"]}" stroke-linecap="round" stroke-dasharray="{c * share} {c}" transform="rotate(-90 225 225)"/>')
    if k == "line":
        x1, y1, x2, y2 = p["p"]
        return svg(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{p["color"]}" stroke-width="{p["t"]}" stroke-linecap="round"/>')
    file = lambda n: "data:image/png;base64," + base64.b64encode((HERE / f"res/drawable-nodpi/{n}.png").read_bytes()).decode()   # a page can't mask with a file
    if k == "image":
        return f'<img src="{file(p["name"])}">'
    tint = lambda n, style: f'<i style="background:{p["color"]};-webkit-mask:url({file(n)}) 0 0/100% 100%;{style}"></i>'
    if k == "photo":
        return tint("no_photo", "left:0;top:0;width:450px;height:450px")
    if k == "hand":
        angle = {"HourHand": 304, "MinuteHand": 48, "SecondHand": 240}[p["which"]]
        return tint(p["name"], f'left:{225 - p["w"] // 2}px;top:{225 - p["h"] + p["below"]}px;width:{p["w"]}px;height:{p["h"]}px;'
                               f'transform-origin:50% {p["h"] - p["below"]}px;transform:rotate({angle}deg)')
    raise AssertionError(k)


def page(face, colour):
    fonts = "".join(f'@font-face{{font-family:{FAMILY[f.stem]};src:url({f.as_uri()})}}' for f in (HERE / "res/font").glob("*.ttf"))
    body = "".join(part_html(p) for p in parts(face, COLOURS[colour]))
    return (f'<style>{fonts}body{{margin:0;background:transparent}}main{{position:relative;width:450px;height:450px;background:#000;border-radius:50%;overflow:hidden}}'
            f'main>*{{position:absolute}}div{{display:flex;align-items:center;justify-content:center;white-space:nowrap}}</style><main>{body}</main>').replace("system;", "Outfit,Roboto,sans-serif;")


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["list"]:
        print("\n".join(f"{f} {c}" for f in NAMES for c in COLOURS))
    elif a[:1] == ["page"] and len(a) == 3:
        print(page(a[1], a[2]))
    elif a[:1] == ["project"] and len(a) == 4:
        project(*a[1:])
    else:
        raise SystemExit(__doc__)
