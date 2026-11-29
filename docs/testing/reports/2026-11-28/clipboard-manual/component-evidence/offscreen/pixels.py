from pathlib import Path
import json
from PIL import Image, ImageDraw
p=Path(__file__).resolve().parent
checks=[]
for mode in ("notch","external"):
    names=("default","flash","hidden","reduced","opaque")
    imgs={name:Image.open(p/("island-"+mode+"-"+name+".png")).convert("RGBA") for name in names}
    def different(a,b):
        return sum(max(abs(u-v) for u,v in zip(x,y))>3 for x,y in zip(imgs[a].getdata(),imgs[b].getdata()))
    if mode=="notch":
        points=[(x,y) for x in range(520,656) for y in range(0,3)]
        n=sum(imgs['default'].getpixel(pos)==(0,0,0,255) for pos in points)
        checks.append(dict(case="MT-14 black optical seam inside notch at top three physical rows",passed=n==len(points),black=n,sampled=len(points)))
    flash=different("default","flash")
    hidden=different("default","hidden")
    reduced=different("default","reduced")
    checks.extend([dict(case=mode+" peak flash differs from static edge",passed=flash>0,changed=flash),
        dict(case=mode+" reduce motion suppresses flash",passed=reduced==0,changed=reduced),
        dict(case=mode+" hidden mode removes visible edge",passed=hidden>0,changed=hidden)])
    if mode=="external":
        x,y=588,28
        normalAlpha=imgs['flash'].getpixel((x,y))[-1]
        reducedAlpha=imgs['opaque'].getpixel((x,y))[-1]
        checks.append(dict(case="MT-26 detached body interior alpha in normal and reduced transparency",passed=reducedAlpha==255 and reducedAlpha>normalAlpha,normal=normalAlpha,opaque=reducedAlpha))
print(json.dumps({"checks":checks,"passed":sum(c['passed'] for c in checks),"total":len(checks)},ensure_ascii=False,indent=2))
n=['weft-before-scroll','weft-after-scroll','weft-two-selected','weft-ocr-search','weft-mist','weft-pinned-ghost']
out=Image.new('RGB',(1120,len(n)*198),'#bbbcb8')
for i,name in enumerate(n):
    im=Image.open(p/(name+'.png')).convert('RGBA')
    im.thumbnail((1120,176))
    out.paste(im,(0,i*198+20),im)
    ImageDraw.Draw(out).text((8,i*198+3),name,fill='black')
out.save(p/'contact-sheet.jpg',quality=90)
im=Image.open(p/'weft-before-scroll.png').convert('RGBA')
background=Image.new('RGB',im.size,'#b4b4b4')
background.paste(im,(0,0),im)
d=ImageDraw.Draw(background)
for x,color in [(24,'#ba2020'),(100,'#ba2020'),(1420,'#176137')]:
    px,py=2*x,150
    d.line((px-12,py,px+12,py),fill=color,width=3)
    d.line((px,py-12,px,py+12),fill=color,width=3)
    d.text((max(2,px-50),py+16),f'({x}, 75)',fill=color,stroke_width=1,stroke_fill='#ffffff')
background.thumbnail((1440,208))
background.save(p/'weft-hit-annotated.png')
