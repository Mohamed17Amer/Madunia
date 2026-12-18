"""Draws the Madunia launcher / store / web icons from the same design as the
in-app BrandMark (primary rounded square, white home, small payments mark)."""
import re, os, json, cairocffi as cairo
from PIL import Image

PRIMARY = (0x0B/255, 0x6B/255, 0x59/255)
WHITE = (1, 1, 1)
HOME = "M10 19v-5h4v5c0 .55.45 1 1 1h3c.55 0 1-.45 1-1v-7h1.7c.46 0 .68-.57.33-.87L12.67 3.6c-.38-.34-.96-.34-1.34 0l-8.36 7.53c-.34.3-.13.87.33.87H5v7c0 .55.45 1 1 1h3c.55 0 1-.45 1-1z"

def path(ctx, d):
    toks = re.findall(r'[A-Za-z]|-?\d*\.?\d+(?:e-?\d+)?', d)
    i = 0; cx = cy = sx = sy = 0; cmd = None; lc = None
    def num():
        nonlocal i
        v = float(toks[i]); i += 1; return v
    while i < len(toks):
        if re.match(r'[A-Za-z]', toks[i]):
            cmd = toks[i]; i += 1
        rel = cmd.islower(); c = cmd.upper()
        if c == 'Z':
            ctx.close_path(); cx, cy = sx, sy; continue
        if c == 'M':
            x, y = num(), num()
            if rel: x += cx; y += cy
            ctx.move_to(x, y); cx, cy = sx, sy = x, y
            cmd = 'l' if rel else 'L'
        elif c == 'L':
            x, y = num(), num()
            if rel: x += cx; y += cy
            ctx.line_to(x, y); cx, cy = x, y
        elif c == 'H':
            x = num(); x = x + cx if rel else x; ctx.line_to(x, cy); cx = x
        elif c == 'V':
            y = num(); y = y + cy if rel else y; ctx.line_to(cx, y); cy = y
        elif c == 'C':
            a = [num() for _ in range(6)]
            if rel: a = [a[k] + (cx if k % 2 == 0 else cy) for k in range(6)]
            ctx.curve_to(*a); lc = (a[2], a[3]); cx, cy = a[4], a[5]
        elif c == 'S':
            a = [num() for _ in range(4)]
            if rel: a = [a[k] + (cx if k % 2 == 0 else cy) for k in range(4)]
            x1, y1 = (2*cx - lc[0], 2*cy - lc[1]) if lc else (cx, cy)
            ctx.curve_to(x1, y1, *a); lc = (a[0], a[1]); cx, cy = a[2], a[3]
        if c not in 'CS': lc = None

def rrect(ctx, x, y, w, h, r):
    ctx.new_sub_path()
    ctx.arc(x+w-r, y+r, r, -1.5708, 0); ctx.arc(x+w-r, y+h-r, r, 0, 1.5708)
    ctx.arc(x+r, y+h-r, r, 1.5708, 3.1416); ctx.arc(x+r, y+r, r, 3.1416, 4.7124); ctx.close_path()

def payments(ctx, x, y, s, color):
    """Small banknote mark (Material payments style) in a s*s box."""
    u = s / 24
    ctx.set_source_rgb(*color)
    rrect(ctx, x - 1*u, y + 5*u, 22*u, 13*u, 2.5*u); ctx.fill()
    ctx.set_source_rgb(*WHITE)
    ctx.arc(x + 10*u, y + 11.5*u, 3.2*u, 0, 6.2832); ctx.fill()
    ctx.arc(x + 3*u, y + 11.5*u, 1.1*u, 0, 6.2832); ctx.fill()
    ctx.arc(x + 17*u, y + 11.5*u, 1.1*u, 0, 6.2832); ctx.fill()

def glyphs(ctx, ox, oy, size, house=WHITE, mark=PRIMARY, cut=False):
    """BrandMark contents for a mark of `size` placed at (ox, oy)."""
    hs = size * 0.6
    ctx.save(); ctx.translate(ox + (size - hs)/2, oy + (size - hs)/2); ctx.scale(hs/24, hs/24)
    ctx.set_source_rgb(*house); path(ctx, HOME); ctx.fill()
    # close the door gap so the banknote reads clearly on a plain wall
    if not cut:
        ctx.rectangle(9.5, 13.5, 5, 6); ctx.fill()
    ctx.restore()
    ps = size * 0.22
    px, py = ox + (size - ps)/2, oy + size - size*0.22 - ps
    if cut:
        ctx.save(); ctx.set_operator(cairo.OPERATOR_CLEAR); rrect(ctx, px + ps/24, py + 4*ps/24, 21*ps/24, 16*ps/24, 2*ps/24); ctx.fill(); ctx.restore()
    else:
        payments(ctx, px, py, ps, mark)

def render(px, kind):
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, px, px); c = cairo.Context(s)
    if kind == 'legacy':          # rounded square with a small margin
        m = px * 0.04; w = px - 2*m
        c.set_source_rgb(*PRIMARY); rrect(c, m, m, w, w, w*0.3); c.fill(); glyphs(c, m, m, w)
    elif kind == 'full':          # full square (iOS / store / maskable): the platform masks it
        c.set_source_rgb(*PRIMARY); c.paint(); glyphs(c, px*0.1, px*0.1, px*0.8)
    elif kind == 'web':           # rounded square, transparent corners
        c.set_source_rgb(*PRIMARY); rrect(c, 0, 0, px, px, px*0.3); c.fill(); glyphs(c, 0, 0, px)
    elif kind == 'fg':            # adaptive foreground (108dp canvas, visible ~72dp)
        v = px * 72/108; glyphs(c, (px - v)/2, (px - v)/2, v)
    elif kind == 'mono':          # themed icon: white house with the note cut out
        v = px * 72/108; glyphs(c, (px - v)/2, (px - v)/2, v, cut=True)
    return s

def render_status(px):
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, px, px); c = cairo.Context(s)
    glyphs(c, -px*0.2, -px*0.2, px*1.4, cut=True)
    return s

def save(surface, out, opaque=False):
    os.makedirs(os.path.dirname(out), exist_ok=True)
    tmp = out + '.tmp.png'; surface.write_to_png(tmp)
    im = Image.open(tmp)
    if opaque: im = im.convert('RGB')
    im.save(out); os.remove(tmp)

def main(root):
    res = f'{root}/android/app/src/main/res'
    for d, n in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
        save(render(n, 'legacy'), f'{res}/mipmap-{d}/ic_launcher.png')
        f = int(n * 108 / 48)
        save(render(f, 'fg'), f'{res}/mipmap-{d}/ic_launcher_foreground.png')
        save(render(f, 'mono'), f'{res}/mipmap-{d}/ic_launcher_monochrome.png')
        # status-bar icon for notifications: white silhouette, 24dp
        st = {48: 24, 72: 36, 96: 48, 144: 72, 192: 96}[n]
        save(render_status(st), f'{res}/drawable-{d}/ic_stat_madunia.png')
    os.makedirs(f'{res}/mipmap-anydpi-v26', exist_ok=True)
    open(f'{res}/mipmap-anydpi-v26/ic_launcher.xml', 'w').write('''<?xml version="1.0" encoding="utf-8"?>
<!-- Same mark as the in-app logo (BrandMark). Generated by tool/make_icons.py -->
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />
</adaptive-icon>
''')
    open(f'{res}/values/ic_launcher_colors.xml', 'w').write('''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#0B6B59</color>
</resources>
''')
    # iOS
    ios = f'{root}/ios/Runner/Assets.xcassets/AppIcon.appiconset'
    if os.path.isdir(ios):
        for img in json.load(open(f'{ios}/Contents.json'))['images']:
            n = round(float(img['size'].split('x')[0]) * int(img['scale'][0]))
            save(render(n, 'full'), f"{ios}/{img['filename']}", opaque=True)
    # web
    save(render(16, 'web'), f'{root}/web/favicon.png')
    save(render(192, 'web'), f'{root}/web/icons/Icon-192.png')
    save(render(512, 'web'), f'{root}/web/icons/Icon-512.png')
    save(render(192, 'full'), f'{root}/web/icons/Icon-maskable-192.png')
    save(render(512, 'full'), f'{root}/web/icons/Icon-maskable-512.png')
    # the in-app logo (BrandMark) uses this exact picture
    save(render(512, 'web'), f'{root}/assets/images/app_logo.png')
    # store listing (Google Play needs 512x512)
    save(render(512, 'full'), f'{root}/docs/store/icon-512.png', opaque=True)

if __name__ == '__main__':
    import sys; main(sys.argv[1] if len(sys.argv) > 1 else '.')
