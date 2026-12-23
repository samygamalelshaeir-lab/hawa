import json, sys, math
import uharfbuzz as hb
from fontTools.ttLib import TTFont
from fontTools.pens.basePen import BasePen

FONT = sys.argv[1]
WORDS = ["سلام", "مصر", "شكرا", "حب", "تمام", "اسمي", "الله", "صباح"]

blob = hb.Blob.from_file_path(FONT)
face = hb.Face(blob)
font = hb.Font(face)
tt = TTFont(FONT)
glyphSet = tt.getGlyphSet()
order = tt.getGlyphOrder()
upem = tt['head'].unitsPerEm

class Flatten(BasePen):
    def __init__(self, gs):
        super().__init__(gs)
        self.pts = []
    def _moveTo(self, p): self.pts.append([p])
    def _lineTo(self, p): self.pts[-1].append(p)
    def _curveToOne(self, p1, p2, p3):
        # sample cubic
        start = self.pts[-1][-1]
        for i in range(1, 7):
            t = i / 6
            mt = 1 - t
            x = mt**3*start[0] + 3*mt*mt*t*p1[0] + 3*mt*t*t*p2[0] + t**3*p3[0]
            y = mt**3*start[1] + 3*mt*mt*t*p1[1] + 3*mt*t*t*p2[1] + t**3*p3[1]
            self.pts[-1].append((x, y))
    def _closePath(self): pass
    def _endPath(self): pass

out = {"words": []}
for w in WORDS:
    buf = hb.Buffer()
    buf.add_str(w)
    buf.guess_segment_properties()
    hb.shape(font, buf)
    x = 0.0
    strokes = []
    for info, pos in zip(buf.glyph_infos, buf.glyph_positions):
        gname = order[info.codepoint]
        pen = Flatten(glyphSet)
        try:
            glyphSet[gname].draw(pen)
        except Exception:
            pass
        for contour in pen.pts:
            if len(contour) < 3:
                continue
            pts = [[ (px + x + pos.x_offset)/upem, -(py + pos.y_offset)/upem ] for px, py in contour]
            strokes.append(pts)
        x += pos.x_advance
    if strokes:
        # Arabic is written right to left: order the contours the same way a
        # pen would meet them, then keep the word as one continuous stroke.
        strokes.sort(key=lambda c: -max(px for px, py in c))
        flat = [p for c in strokes for p in c]
        out["words"].append({"t": w, "s": [flat]})
    print(w, "contours:", len(strokes))

json.dump(out, open("assets/templates.json", "w"), ensure_ascii=False)
print("wrote assets/templates.json", len(out["words"]), "words")
