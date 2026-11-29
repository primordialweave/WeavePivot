# Reproducible WeavePivot texture master. Run with Python, NumPy, SciPy, Pillow.
# python generate-textures.py ./my-textures
from pathlib import Path
import sys
import scipy.ndimage as nd
import numpy as np
from PIL import Image
tex=Path(sys.argv[1] if len(sys.argv)>1 else "generated-textures")
tex.mkdir(parents=True,exist_ok=True)
texture_meta=[
 ('jade-vein','玉石细纹','JADE VEIN',16081,.72,.63,'空状态卡片与宽幅藤玉面板，保留微云和矿物层次'),
 ('paper-fibre','宣纸纤维','PAPER FIBRE',73741,.67,.56,'内容阅读背景、偏纸质的容器，减弱纸筋'),
 ('micro-grain','微噪声','MICRO GRAIN',94153,.68,.62,'给渐变和半透明容器消除大面积死平感，避免叠两重噪声'),
]
n=512
Y,X=np.indices((n,n),dtype=float);Y*=2*np.pi/n;X*=2*np.pi/n
def regularise(z):
 z=z-z.mean();return z/(z.std()+1e-7)
def gauss(seed,sig):
 return regularise(nd.gaussian_filter(seed,sig,mode='wrap'))
def genfield(slug,seed):
 rng=np.random.default_rng(seed)
 a=rng.normal(size=(n,n))
 b=rng.normal(size=(n,n))
 c=rng.normal(size=(n,n))
 if slug=='jade-vein':
  broad=gauss(a,24)
  warp= .6*np.sin(2*X+Y)+.34*np.sin(3*Y-X)+.16*gauss(c,22)
  k=2*Y+X+warp
  veins1=(.5+.5*np.cos(k))**35
  veins2=(.5+.5*np.cos(k*2.0+.78))**60
  mist=gauss(b,(11,27))
  z=.51*broad-.58*veins1+.24*veins2+.33*mist+.13*gauss(c,(2,4))+.075*a
 elif slug=='paper-fibre':
  body=.52*gauss(a,19)+.28*gauss(b,4.3)+.10*gauss(c,1.4)
  lines=gauss(a,(.60,6.5))
  shorts=gauss(b,(1.2,3.6))
  pulp=np.maximum(0,lines-1.30)*.51+np.maximum(0,shorts-1.55)*.29
  short_tufts=gauss(c,(3.5,.56))
  z=body-.37*pulp+.21*np.maximum(0,short_tufts-1.4)+.16*c
 else:
  z=.78*a+.21*gauss(b,.75)+.13*gauss(c,2.4)
 return regularise(z)

color_choices={
 'jade-vein':{'light':('#F3FFF4','#548274',55),'dark':('#A7D9BE','#081F17',49)},
 'paper-fibre':{'light':('#FFFDF3','#8B8575',45),'dark':('#C1CBAB','#0E231C',41)},
 'micro-grain':{'light':('#FEFFFA','#253C34',31),'dark':('#E0F2E6','#000E0A',27)},
}
def rgb(h):return tuple(bytes.fromhex(h.lstrip('#')))
def export_texture(slug,theme,z):
 hi,lo,cap=color_choices[slug][theme]
 a=np.zeros((n,n,4),dtype=np.uint8)
 a[:,:,:3]=np.where((z>=0)[:,:,None],rgb(hi),rgb(lo))
 a[:,:,3]=np.round(np.minimum(np.abs(z)/2.55,1)*cap).astype('uint8')
 p=tex/f'texture-{slug}-{theme}@2x.png'
 w=tex/f'texture-{slug}-{theme}@2x.webp'
 Image.fromarray(a).save(p,optimize=True)
 Image.fromarray(a).save(w,lossless=True,quality=82,method=6,exact=True)
 return p,w

for slug,_,_,seed,_,_,_ in texture_meta:
 z=genfield(slug,seed)
 for theme in ("light","dark"):
  export_texture(slug,theme,z)
