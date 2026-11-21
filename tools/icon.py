# Regenerates .claude-plugin/icon.png (needs Pillow): python tools/icon.py .claude-plugin/icon.png
import sys, math
from PIL import Image, ImageDraw
S = 1024; SS = 4  # supersample for smooth edges
W = S * SS
img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
fg = (255, 248, 240, 255)
d.rounded_rectangle([0, 0, W - 1, W - 1], radius=220 * SS, fill=(217, 119, 87, 255))
c = W / 2; r = 300 * SS; w = 76 * SS
start, end = -40, 228
d.arc([c - r - w / 2, c - r - w / 2, c + r + w / 2, c + r + w / 2], start=start, end=end, fill=fg, width=w)
a = math.radians(end)
px, py = c + r * math.cos(a), c + r * math.sin(a)
tx, ty = -math.sin(a), math.cos(a)        # direction of travel (angles grow clockwise)
nx, ny = math.cos(a), math.sin(a)         # outward normal
L, H = 118 * SS, 92 * SS
d.polygon([(px + tx * L, py + ty * L), (px + nx * H, py + ny * H), (px - nx * H, py - ny * H)], fill=fg)
t = 128 * SS
d.polygon([(c - t * 0.62, c - t), (c - t * 0.62, c + t), (c + t * 1.1, c)], fill=fg)
img.resize((S, S), Image.LANCZOS).save(sys.argv[1], optimize=True)
