"""Draw the 1920x1080 frame for the Play listing video: title text and a rounded slot for the
portrait screen recording. Usage: python tools/make_store_video_frame.py FONT_BOLD FONT_REGULAR
Writes landscape-bg.png and landscape-mask.png in the current directory; store/README.md has the
ffmpeg command that composes the video."""
import os
import sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_store_screenshots import starfield
from PIL import Image, ImageDraw, ImageFont, ImageFilter
W, H = 1920, 1080
VW, VH, VX, VY = 562, 1000, 250, 40
bold = ImageFont.truetype(sys.argv[1], 76)
reg = ImageFont.truetype(sys.argv[2], 40)
small = ImageFont.truetype(sys.argv[2], 27)
bg = starfield(W, H).convert('RGBA')
glow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
ImageDraw.Draw(glow).rounded_rectangle((VX - 8, VY - 8, VX + VW + 8, VY + VH + 8), radius=40, fill=(70, 130, 220, 90))
bg = Image.alpha_composite(bg, glow.filter(ImageFilter.GaussianBlur(24)))
d = ImageDraw.Draw(bg)
d.rounded_rectangle((VX - 3, VY - 3, VX + VW + 2, VY + VH + 2), radius=30, outline=(100, 145, 205), width=3)
x = 920
d.text((x, 330), 'Pale Blue Dot', font=bold, fill=(255, 255, 255))
d.text((x + 4, 440), 'Total solar eclipse from Luxor', font=reg, fill=(190, 218, 255))
d.text((x + 4, 495), '2 August 2027: 6 min 22 s of totality', font=reg, fill=(190, 218, 255))
cx = x + 4
for chip in ['1900 to 2100', 'Path of totality', 'Sky view']:
    tw = d.textlength(chip, font=small)
    d.rounded_rectangle((cx, 590, cx + tw + 40, 642), radius=26, fill=(18, 36, 66), outline=(90, 140, 210), width=2)
    d.text((cx + 20, 598), chip, font=small, fill=(225, 238, 255))
    cx += tw + 56
d.text((x + 4, 715), 'Every solar and lunar eclipse, simulated in the app', font=small, fill=(150, 175, 210))
d.text((x + 4, 757), 'with precise Sun and Moon positions.', font=small, fill=(150, 175, 210))
assert max(d.textlength(t, font=f) for t, f in [('2 August 2027: 6 min 22 s of totality', reg), ('Every solar and lunar eclipse, simulated in the app', small)]) + x + 4 < W - 50
assert cx < W - 50, cx
bg.convert('RGB').save('landscape-bg.png')
# Rounded-corner mask for the video.
m = Image.new('L', (VW, VH), 0)
ImageDraw.Draw(m).rounded_rectangle((0, 0, VW - 1, VH - 1), radius=28, fill=255)
m.save('landscape-mask.png')
print(VX, VY)
