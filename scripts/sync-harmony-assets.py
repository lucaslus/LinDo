#!/usr/bin/env python3
"""
Synchronize shared Lindo brand & icon assets into `harmony-app/`:
1. Generates typed `LinDoIconCatalog.ets` with all 156 icons from `shared/icons/lindo-icons.json`.
2. Keeps monochrome SVGs for compatibility where needed.
3. Copies brand mascot HD PNGs & expression SVGs from `design/brand-v3/`.
4. Copies Cloudflare/session probe scripts from `composeApp/src/androidMain/assets/` into `entry/src/main/resources/rawfile/`.
5. Generates HarmonyOS layered launcher icons (`foreground.png`, `background.png`) and `startIcon.png`.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import struct
import subprocess
import sys
import zlib
import xml.etree.ElementTree as ET
from pathlib import Path
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parent.parent
_env_main_root = os.environ.get("LINDO_MAIN_ROOT", "").strip()
MAIN_LINDO_ROOT = Path(_env_main_root).expanduser().resolve() if _env_main_root else ROOT
MAIN_LINDO_DRAWABLES = MAIN_LINDO_ROOT / "composeApp/src/commonMain/composeResources/drawable"
COMPOSE_DRAWABLES = ROOT / "composeApp/src/commonMain/composeResources/drawable"
ICONS_JSON = MAIN_LINDO_ROOT / "shared/icons/lindo-icons.json"
BRAND_DIR = MAIN_LINDO_ROOT / "design/brand-v3"
BRAND_V4_DIR = MAIN_LINDO_ROOT / "design/brand-v4"
CORE_ASSETS = MAIN_LINDO_ROOT / "crates/lindo-core/assets"
ANDROID_ASSETS = MAIN_LINDO_ROOT / "composeApp/src/androidMain/assets"

EXTRA_ICONS: dict[str, dict] = {
    "Wrench": {
        "viewBox": "0 0 24 24",
        "paths": [
            {
                "d": "M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z",
                "fill": "none",
                "stroke": "currentColor",
                "strokeWidth": 1.8,
                "strokeLinecap": "round",
                "strokeLinejoin": "round",
            }
        ],
    },
    "PanelRightClose": {
        "viewBox": "0 0 24 24",
        "paths": [
            {
                "d": "M5 4 H19 C20.1 4 21 4.9 21 6 V18 C21 19.1 20.1 20 19 20 H5 C3.9 20 3 19.1 3 18 V6 C3 4.9 3.9 4 5 4 Z M15 4 V20 M8 9 L11 12 L8 15",
                "fill": "none",
                "stroke": "currentColor",
                "strokeWidth": 1.85,
                "strokeLinecap": "round",
                "strokeLinejoin": "round",
            }
        ],
    },
    "PanelRightOpen": {
        "viewBox": "0 0 24 24",
        "paths": [
            {
                "d": "M5 4 H19 C20.1 4 21 4.9 21 6 V18 C21 19.1 20.1 20 19 20 H5 C3.9 20 3 19.1 3 18 V6 C3 4.9 3.9 4 5 4 Z M15 4 V20 M10 15 L7 12 L10 9",
                "fill": "none",
                "stroke": "currentColor",
                "strokeWidth": 1.85,
                "strokeLinecap": "round",
                "strokeLinejoin": "round",
            }
        ],
    },
}

APP_SCOPE_MEDIA = ROOT / "harmony-app/AppScope/resources/base/media"
ENTRY_MEDIA = ROOT / "harmony-app/entry/src/main/resources/base/media"
ENTRY_RAWFILE = ROOT / "harmony-app/entry/src/main/resources/rawfile"
CATALOG_ETS = ROOT / "harmony-app/entry/src/main/ets/core/icons/LinDoIconCatalog.ets"

ICON_EXPORTS: dict[str, str] = {
    "Home": "ic_lindo_home.svg",
    "HomeSelected": "ic_lindo_home_selected.svg",
    "Compass": "ic_lindo_compass.svg",
    "CompassSelected": "ic_lindo_compass_selected.svg",
    "Bell": "ic_lindo_bell.svg",
    "BellSelected": "ic_lindo_bell_selected.svg",
    "User": "ic_lindo_user.svg",
    "UserSelected": "ic_lindo_user_selected.svg",
    "Search": "ic_lindo_search.svg",
    "Refresh": "ic_lindo_refresh.svg",
    "MessageCircle": "ic_lindo_message_circle.svg",
    "Heart": "ic_lindo_heart.svg",
    "HeartFilled": "ic_lindo_heart_filled.svg",
    "Reply": "ic_lindo_reply.svg",
    "ArrowLeft": "ic_lindo_arrow_left.svg",
    "ExternalLink": "ic_lindo_external_link.svg",
    "QrCode": "ic_lindo_qr_code.svg",
}


def resolve_color(val: str | None, default: str) -> str:
    if not val:
        return default
    if val == "currentColor":
        return "#000000"
    return val


def build_svg(entry: dict) -> str:
    view_box = entry.get("viewBox", "0 0 24 24")
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{escape(str(view_box))}" width="24" height="24">'
    ]
    for path in entry.get("paths", []):
        d = path.get("d", "")
        if not d:
            continue
        attrs = [f'd="{escape(str(d))}"']
        fill = resolve_color(path.get("fill"), "none")
        stroke = resolve_color(path.get("stroke"), "none")
        attrs.append(f'fill="{escape(fill)}"')
        attrs.append(f'stroke="{escape(stroke)}"')
        if "fillOpacity" in path:
            attrs.append(f'fill-opacity="{path["fillOpacity"]}"')
        if "strokeWidth" in path and stroke != "none":
            attrs.append(f'stroke-width="{path["strokeWidth"]}"')
        if "strokeLinecap" in path and stroke != "none":
            attrs.append(f'stroke-linecap="{escape(str(path["strokeLinecap"]))}"')
        if "strokeLinejoin" in path and stroke != "none":
            attrs.append(f'stroke-linejoin="{escape(str(path["strokeLinejoin"]))}"')
        if "transform" in path:
            attrs.append(f'transform="{escape(str(path["transform"]))}"')
        parts.append(f"  <path {' '.join(attrs)}/>")
    parts.append("</svg>\n")
    return "\n".join(parts)


def ts_str(val: str) -> str:
    return "'" + val.replace("\\", "\\\\").replace("'", "\\'").replace("\n", " ") + "'"


def parse_viewbox(vb: str) -> tuple[float, float]:
    nums = [float(x) for x in str(vb).strip().split()]
    if len(nums) >= 4:
        return nums[2], nums[3]
    return 24.0, 24.0


def parse_translate(tf: str | None) -> tuple[float, float]:
    if not tf:
        return 0.0, 0.0
    m = re.search(r"translate\(\s*([+-]?[0-9.]+)[,\s]+([+-]?[0-9.]+)\s*\)", str(tf))
    if m:
        return float(m.group(1)), float(m.group(2))
    return 0.0, 0.0


def generate_catalog_ets(icons: dict[str, dict]) -> str:
    lines: list[str] = [
        "// GENERATED BY scripts/sync-harmony-assets.py from shared/icons/lindo-icons.json — DO NOT EDIT BY HAND.",
        "",
        "export class IconPathSpec {",
        "  d: string;",
        "  hasFill: boolean;",
        "  fillHex: string;",
        "  fillOpacity: number;",
        "  evenOdd: boolean;",
        "  hasStroke: boolean;",
        "  strokeHex: string;",
        "  strokeWidth: number;",
        "  tx: number;",
        "  ty: number;",
        "",
        "  constructor(",
        "    d: string,",
        "    hasFill: boolean,",
        "    fillHex: string,",
        "    fillOpacity: number,",
        "    evenOdd: boolean,",
        "    hasStroke: boolean,",
        "    strokeHex: string,",
        "    strokeWidth: number,",
        "    tx: number,",
        "    ty: number",
        "  ) {",
        "    this.d = d;",
        "    this.hasFill = hasFill;",
        "    this.fillHex = fillHex;",
        "    this.fillOpacity = fillOpacity;",
        "    this.evenOdd = evenOdd;",
        "    this.hasStroke = hasStroke;",
        "    this.strokeHex = strokeHex;",
        "    this.strokeWidth = strokeWidth;",
        "    this.tx = tx;",
        "    this.ty = ty;",
        "  }",
        "}",
        "",
        "export class IconVectorSpec {",
        "  viewBoxW: number;",
        "  viewBoxH: number;",
        "  paths: IconPathSpec[];",
        "",
        "  constructor(viewBoxW: number, viewBoxH: number, paths: IconPathSpec[]) {",
        "    this.viewBoxW = viewBoxW;",
        "    this.viewBoxH = viewBoxH;",
        "    this.paths = paths;",
        "  }",
        "}",
        "",
    ]

    entries = list(icons.items())
    chunk_size = 32
    chunk_names: list[str] = []

    for chunk_idx in range(0, len(entries), chunk_size):
        chunk = entries[chunk_idx : chunk_idx + chunk_size]
        fn_name = f"registerChunk{chunk_idx // chunk_size}"
        chunk_names.append(fn_name)
        lines.append(f"function {fn_name}(map: Map<string, IconVectorSpec>): void {{")
        for key, spec in chunk:
            vb_w, vb_h = parse_viewbox(spec.get("viewBox", "0 0 24 24"))
            path_exprs: list[str] = []
            for p in spec.get("paths", []):
                d = str(p.get("d", "")).strip()
                if not d:
                    continue
                raw_fill = p.get("fill")
                has_fill = raw_fill is not None and str(raw_fill).lower() != "none"
                fill_hex = str(raw_fill) if has_fill else ""
                fill_opacity = float(p.get("fillOpacity", 1.0)) if has_fill else 1.0
                even_odd = str(p.get("fillRule", "")).lower() == "evenodd"

                raw_stroke = p.get("stroke")
                has_stroke = raw_stroke is not None and str(raw_stroke).lower() != "none"
                stroke_hex = str(raw_stroke) if has_stroke else ""
                stroke_w = float(p.get("strokeWidth", 1.85)) if has_stroke else 0.0
                tx, ty = parse_translate(p.get("transform"))

                path_exprs.append(
                    f"new IconPathSpec({ts_str(d)}, {'true' if has_fill else 'false'}, {ts_str(fill_hex)}, "
                    f"{fill_opacity:g}, {'true' if even_odd else 'false'}, {'true' if has_stroke else 'false'}, "
                    f"{ts_str(stroke_hex)}, {stroke_w:g}, {tx:g}, {ty:g})"
                )
            lines.append(
                f"  map.set({ts_str(key)}, new IconVectorSpec({vb_w:g}, {vb_h:g}, [{', '.join(path_exprs)}]));"
            )
        lines.append("}")
        lines.append("")

    lines.append("let cachedCatalog: Map<string, IconVectorSpec> | null = null;")
    lines.append("")
    lines.append("function ensureCatalog(): Map<string, IconVectorSpec> {")
    lines.append("  if (cachedCatalog !== null) {")
    lines.append("    return cachedCatalog;")
    lines.append("  }")
    lines.append("  const map: Map<string, IconVectorSpec> = new Map<string, IconVectorSpec>();")
    for fn_name in chunk_names:
        lines.append(f"  {fn_name}(map);")
    lines.append("  cachedCatalog = map;")
    lines.append("  return map;")
    lines.append("}")
    lines.append("")
    lines.append("export function getLinDoIconSpec(name: string): IconVectorSpec | undefined {")
    lines.append("  return ensureCatalog().get(name);")
    lines.append("}")
    lines.append("")
    return "\n".join(lines)


def write_solid_png(path: Path, width: int, height: int, rgba: tuple[int, int, int, int]) -> None:
    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    row = b"\x00" + bytes(rgba) * width
    raw = row * height
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(raw, level=9))
        + chunk(b"IEND", b"")
    )
    path.write_bytes(png)


def resize_png(src: Path, dst: Path, size: int) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    if shutil.which("sips"):
        shutil.copyfile(src, dst)
        subprocess.run(
            ["sips", "-z", str(size), str(size), str(dst)],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    else:
        shutil.copyfile(src, dst)


def load_badge_icons() -> dict[str, dict]:
    badge_dir = COMPOSE_DRAWABLES if any(COMPOSE_DRAWABLES.glob("lindo_badge_*.xml")) else MAIN_LINDO_DRAWABLES
    ns = "{http://schemas.android.com/apk/res/android}"
    badges: dict[str, dict] = {}
    for xml_path in sorted(badge_dir.glob("lindo_badge_*.xml")):
        suffix = xml_path.stem.removeprefix("lindo_badge_")
        key = f"Badge_{suffix}"
        root = ET.parse(xml_path).getroot()
        vw = root.attrib.get(f"{ns}viewportWidth", "24")
        vh = root.attrib.get(f"{ns}viewportHeight", "24")
        paths: list[dict] = []

        def visit(node: ET.Element, acc_tx: float, acc_ty: float) -> None:
            for child in node:
                tag = child.tag.split("}")[-1]
                if tag == "group":
                    gx = float(child.attrib.get(f"{ns}translateX", "0"))
                    gy = float(child.attrib.get(f"{ns}translateY", "0"))
                    visit(child, acc_tx + gx, acc_ty + gy)
                elif tag == "path":
                    d = child.attrib.get(f"{ns}pathData", "").strip()
                    if not d:
                        continue
                    fill_rule = "evenodd" if child.attrib.get(f"{ns}fillType", "").lower() == "evenodd" else "nonzero"
                    entry: dict = {
                        "d": d,
                        "fill": "currentColor",
                        "fillRule": fill_rule,
                    }
                    if acc_tx != 0.0 or acc_ty != 0.0:
                        entry["transform"] = f"translate({acc_tx:g}, {acc_ty:g})"
                    paths.append(entry)

        visit(root, 0.0, 0.0)
        badges[key] = {
            "viewBox": f"0 0 {vw} {vh}",
            "paths": paths,
        }
    return badges


def copy_svg_ensuring_viewbox(src: Path, dst: Path) -> None:
    text = src.read_text(encoding="utf-8")
    svg_open = re.search(r"<svg\b([^>]*)>", text)
    if svg_open and "viewBox=" not in svg_open.group(1):
        w_m = re.search(r'\bwidth="([0-9.]+)"', svg_open.group(1))
        h_m = re.search(r'\bheight="([0-9.]+)"', svg_open.group(1))
        if w_m and h_m:
            vb = f' viewBox="0 0 {w_m.group(1)} {h_m.group(1)}"'
            text = text[: svg_open.end(1)] + vb + text[svg_open.end(1) :]
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(text, encoding="utf-8")


def render_launcher_foreground(
    mark_src: Path, expr_svg: Path | None, dst: Path, canvas_size: int, art_size: int
) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    swift_code = r"""
import AppKit
import Foundation

let args = CommandLine.arguments
let markPath = args[1]
let exprPath = args[2]
let outPath = args[3]
let canvas = Int(args[4])!
let art = CGFloat(Int(args[5])!)

guard let markImg = NSImage(contentsOfFile: markPath) else {
    fputs("Failed to load launcher artwork\n", stderr)
    exit(1)
}
let exprImg = exprPath.isEmpty ? nil : NSImage(contentsOfFile: exprPath)
if !exprPath.isEmpty && exprImg == nil {
    fputs("Failed to load launcher expression\n", stderr)
    exit(1)
}
guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: canvas,
    pixelsHigh: canvas,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    exit(1)
}
rep.size = NSSize(width: canvas, height: canvas)
NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
ctx.imageInterpolation = .high
NSGraphicsContext.current = ctx
NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: canvas, height: canvas).fill()
let offset = (CGFloat(canvas) - art) / 2.0
let destRect = NSRect(x: offset, y: offset, width: art, height: art)
markImg.draw(in: destRect, from: .zero, operation: .sourceOver, fraction: 1.0)
exprImg?.draw(in: destRect, from: .zero, operation: .sourceOver, fraction: 1.0)
NSGraphicsContext.restoreGraphicsState()
guard let pngData = rep.representation(using: .png, properties: [:]) else {
    exit(1)
}
try pngData.write(to: URL(fileURLWithPath: outPath))
"""
    subprocess.run(
        ["/usr/bin/swift", "-", str(mark_src), str(expr_svg) if expr_svg else "", str(dst), str(canvas_size), str(art_size)],
        input=swift_code,
        text=True,
        check=True,
    )


def generate_launcher_icons() -> None:
    mark = BRAND_DIR / "sources/mark-transparent.png"
    # The launcher applies its own mask. Keep enough room for the mask without
    # adding the large inset from the old Android adaptive-icon canvas.
    canvas_size, artwork_size = 1024, 752
    LEGACY_ARTWORKS = ("happy", "classic", "wink", "surprised", "sleepy", "official")
    LEGACY_BACKGROUNDS = {
        "system": "icon_bg_system",
        "white": "icon_bg_white",
        "black": "icon_bg_black",
        "amber": "icon_bg_amber",
    }
    BRAND_V4_VARIANTS = ("amber", "ceramic", "sunset", "champagne")

    # Default launcher icon (`app_layered_image` / `layered_image`):
    # Brand v4 `Lin · 双叶 Pro` adaptive auto (`lin-ceramic` light / `lin-amber` dark).
    v4_light_dir = BRAND_V4_DIR / "harmonyos/lin-ceramic"
    v4_dark_dir = BRAND_V4_DIR / "harmonyos/lin-amber"
    for target in (APP_SCOPE_MEDIA, ENTRY_MEDIA):
        target.mkdir(parents=True, exist_ok=True)
        dark_media = target.parent.parent / "dark/media"
        dark_media.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(v4_light_dir / "background.png", target / "background.png")
        shutil.copyfile(v4_light_dir / "foreground.png", target / "foreground.png")
        shutil.copyfile(v4_dark_dir / "background.png", dark_media / "background.png")
        shutil.copyfile(v4_dark_dir / "foreground.png", dark_media / "foreground.png")

    # Legacy solid backgrounds for optional classic/mascot alternate icons.
    app_dark_media = APP_SCOPE_MEDIA.parent.parent / "dark/media"
    app_dark_media.mkdir(parents=True, exist_ok=True)
    write_solid_png(APP_SCOPE_MEDIA / "icon_bg_system.png", canvas_size, canvas_size, (250, 251, 253, 255))
    write_solid_png(app_dark_media / "icon_bg_system.png", canvas_size, canvas_size, (18, 18, 18, 255))
    colors = {"white": (255, 255, 255, 255), "black": (18, 18, 18, 255), "amber": (246, 183, 60, 255)}
    for name, color in colors.items():
        write_solid_png(APP_SCOPE_MEDIA / (LEGACY_BACKGROUNDS[name] + ".png"), canvas_size, canvas_size, color)

    alternate_icons = []
    # Brand v4 fixed variants placed first in alternateIcons (default `""` is `lin_auto`).
    for variant in BRAND_V4_VARIANTS:
        v_dir = BRAND_V4_DIR / "harmonyos" / f"lin-{variant}"
        bg_res = f"icon_bg_lin_{variant}"
        fg_res = f"icon_fg_lin_{variant}"
        shutil.copyfile(v_dir / "background.png", APP_SCOPE_MEDIA / f"{bg_res}.png")
        shutil.copyfile(v_dir / "foreground.png", APP_SCOPE_MEDIA / f"{fg_res}.png")
        name = f"lin_{variant}"
        resource = f"launcher_{name}"
        layer = {"layered-image": {
            "background": "$media:" + bg_res,
            "foreground": "$media:" + fg_res,
        }}
        (APP_SCOPE_MEDIA / f"{resource}.json").write_text(json.dumps(layer, indent=2) + "\n", encoding="utf-8")
        alternate_icons.append({"name": name, "icon": "$media:" + resource})

    # Keep all legacy mascot & LINUX DO alternate icons available incrementally.
    for artwork in LEGACY_ARTWORKS:
        expression = BRAND_DIR / "expressions" / (artwork + ".svg")
        source = BRAND_DIR / "linuxdo-mark.svg" if artwork == "official" else mark
        foreground = "icon_fg_" + artwork
        render_launcher_foreground(source, expression if expression.is_file() else None,
                                   APP_SCOPE_MEDIA / (foreground + ".png"), canvas_size, artwork_size)
        for background, background_resource in LEGACY_BACKGROUNDS.items():
            if background == "amber" and artwork != "classic":
                continue
            name = artwork + "_" + background
            resource = "launcher_" + name
            layer = {"layered-image": {
                "background": "$media:" + background_resource,
                "foreground": "$media:" + foreground,
            }}
            (APP_SCOPE_MEDIA / (resource + ".json")).write_text(json.dumps(layer, indent=2) + "\n", encoding="utf-8")
            alternate_icons.append({"name": name, "icon": "$media:" + resource})

    manifest = APP_SCOPE_MEDIA.parents[2] / "app.json5"
    config = json.loads(manifest.read_text(encoding="utf-8"))
    config["app"]["alternateIcons"] = alternate_icons
    manifest.write_text(json.dumps(config, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def main() -> int:
    if sys.argv[1:] == ["--launcher-only"]:
        generate_launcher_icons()
        return 0
    APP_SCOPE_MEDIA.mkdir(parents=True, exist_ok=True)
    ENTRY_MEDIA.mkdir(parents=True, exist_ok=True)
    ENTRY_RAWFILE.mkdir(parents=True, exist_ok=True)
    CATALOG_ETS.parent.mkdir(parents=True, exist_ok=True)

    # 1. Generate full ArkTS icon catalog (156+ UI icons + 34 local badge vectors)
    manifest = json.loads(ICONS_JSON.read_text(encoding="utf-8"))
    base_icons = manifest.get("icons", manifest)
    badge_icons = load_badge_icons()
    icons: dict[str, dict] = {**base_icons, **EXTRA_ICONS, **badge_icons}
    CATALOG_ETS.write_text(generate_catalog_ets(icons), encoding="utf-8")

    # 2. Sync brand SVGs & expressions (ensuring explicit viewBox for clean ArkUI Image scaling)
    brand_copies = {
        BRAND_DIR / "linuxdo-mark.svg": ENTRY_MEDIA / "linuxdo_mark.svg",
        BRAND_DIR / "expressions/happy.svg": ENTRY_MEDIA / "mascot_expr_happy.svg",
        BRAND_DIR / "expressions/wink.svg": ENTRY_MEDIA / "mascot_expr_wink.svg",
        BRAND_DIR / "expressions/sleepy.svg": ENTRY_MEDIA / "mascot_expr_sleepy.svg",
        BRAND_DIR / "expressions/surprised.svg": ENTRY_MEDIA / "mascot_expr_surprised.svg",
    }
    for src, dst in brand_copies.items():
        if src.exists():
            copy_svg_ensuring_viewbox(src, dst)

    # 3. Export HD brand transparent PNG (legacy mascot choices) + Brand v4 Lin in-app icons
    mark_src = BRAND_DIR / "sources/mark-transparent.png"
    resize_png(mark_src, ENTRY_MEDIA / "lindo_mark.png", 256)
    for variant in ("amber", "ceramic", "sunset", "champagne"):
        shutil.copyfile(
            BRAND_V4_DIR / "harmonyos" / f"lin-{variant}/preview-256.png",
            ENTRY_MEDIA / f"lindo_lin_{variant}.png",
        )

    # 4. Sync rawfile WebView probe scripts from canonical crates/lindo-core/assets (and Android login-frame-layout.js)
    for script_name in ("visible-forum-page.js", "visible-login-session.js", "login-frame-layout.js"):
        core_src = CORE_ASSETS / script_name
        src = core_src if core_src.exists() else (ANDROID_ASSETS / script_name)
        shutil.copyfile(src, ENTRY_RAWFILE / script_name)
        if core_src.exists() and ANDROID_ASSETS.is_dir():
            shutil.copyfile(core_src, ANDROID_ASSETS / script_name)

    # 5. Generate the launcher and start-window resources (Brand v4 Lin default: ceramic light / amber dark).
    generate_launcher_icons()
    entry_dark_media = ENTRY_MEDIA.parent.parent / "dark/media"
    entry_dark_media.mkdir(parents=True, exist_ok=True)
    resize_png(BRAND_V4_DIR / "desktop/macos/lin-ceramic-1024.png", ENTRY_MEDIA / "startIcon.png", 512)
    resize_png(BRAND_V4_DIR / "desktop/macos/lin-amber-1024.png", entry_dark_media / "startIcon.png", 512)

    print(
        f"Generated LinDoIconCatalog.ets ({len(icons)} icons: {len(base_icons)}+{len(EXTRA_ICONS)} base + {len(badge_icons)} badges), "
        f"Brand v4 Lin default/alternate HarmonyOS launcher & start icons (legacy icons preserved)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
