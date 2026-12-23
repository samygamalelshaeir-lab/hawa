import json, sys, random, math
import uharfbuzz as hb
from fontTools.ttLib import TTFont
from fontTools.pens.basePen import BasePen
FONT=sys.argv[1]; OUT=sys.argv[2]; SEED=int(sys.argv[3]) if len(sys.argv)>3 else 1
random.seed(SEED)
WORDS=["سلام","مصر","شكرا","حب","تمام","اسمي","الله","صباح"]
blob=hb.Blob.from_file_path(FONT); face=hb.Face(blob); font=hb.Font(face)
tt=TTFont(FONT); gs=tt.getGlyphSet(); order=tt.getGlyphOrder(); upem=tt['head'].unitsPerEm
class F(BasePen):
    def __init__(s,g):
        super().__init__(g); s.pts=[]
    def _moveTo(s,p): s.pts.append([p])
    def _lineTo(s,p): s.pts[-1].append(p)
    def _curveToOne(s,p1,p2,p3):
        st=s.pts[-1][-1]
        for i in range(1,7):
            t=i/6; mt=1-t
            s.pts[-1].append((mt**3*st[0]+3*mt*mt*t*p1[0]+3*mt*t*t*p2[0]+t**3*p3[0],
                              mt**3*st[1]+3*mt*mt*t*p1[1]+3*mt*t*t*p2[1]+t**3*p3[1]))
    def _closePath(s): pass
    def _endPath(s): pass
out={"words":[]}
for w in WORDS:
    buf=hb.Buffer(); buf.add_str(w); buf.guess_segment_properties(); hb.shape(font,buf)
    x=0.0; strokes=[]
    for info,pos in zip(buf.glyph_infos,buf.glyph_positions):
        gname=order[info.codepoint]; pen=F(gs)
        try: gs[gname].draw(pen)
        except Exception: pass
        for c in pen.pts:
            if len(c)<3: continue
            strokes.append([[(px+x+pos.x_offset)/upem, -(py+pos.y_offset)/upem] for px,py in c])
        x+=pos.x_advance
    strokes.sort(key=lambda c: -max(p[0] for p in c))
    flat=[p for c in strokes for p in c]
    # hand tremor and speed variation
    jitter=[[p[0]+random.gauss(0,0.004), p[1]+random.gauss(0,0.004)] for p in flat]
    out["words"].append({"t":w,"s":[jitter]})
json.dump(out, open(OUT,"w"), ensure_ascii=False)
print("wrote", OUT, len(out["words"]))
