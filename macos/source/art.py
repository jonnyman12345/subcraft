from PIL import Image,ImageDraw,ImageFilter
import numpy as np, random, os
from pathlib import Path
r=random.Random(413); g=np.random.default_rng(12)
W,H=2560,1440; L=930
Y,X=np.mgrid[0:L,:W]; t=Y/L
sky=np.stack([np.interp(t,[0,.38,.73,1],v) for v in [[49,123,246,255],[90,154,176,216],[125,176,142,154]]],axis=-1)
d=((X-1660)**2+(Y-615)**2)**.5
sky+=np.exp(-d[:,:,None]/350)*[100,55,12];sky[d<82]=[255,249,207]
im=Image.fromarray(sky.clip(0,255).astype('uint8'));draw=ImageDraw.Draw(im,'RGBA')
for n in range(105):
 x=r.randrange(W); y=r.randint(100,600); w=r.randint(30,390);draw.ellipse([x-w,y,x+w,y+r.randint(1,11)],(255,221,189,r.randint(3,22)))
for j,(c,h) in enumerate([('#cd8f81',[530,390,420,570,320,570,680,720,615,450,510]),('#987888',[490,545,560,610,490,630,750,765,630,590,470]),('#706782',[430,480,610,630,700,720,810,820,765,630,560]),('#455775',[520,650,720,735,840,875,893,858,780,760,660]),('#263e58',[620,750,760,825,876,950,940,920,880,850,730]),('#112c40',[750,800,910,945,970,970,970,980,945,914,810])]):
 x=np.arange(W); ridge=np.interp(x,np.linspace(0,W,len(h)),h)
 for n,a in [(25,37),(60,20),(150,9),(440,4),(1250,2)]:ridge+=np.interp(x,np.linspace(0,W,n),g.normal(0,a,n))*(1-.11*j)
 draw.polygon([(0,L)]+list(zip(x.tolist(),ridge.tolist()))+[(W,L)],fill=c)
 if j>=3:
  for i in range(0,W,3):
   y=ridge[i]+3;a=r.uniform(4,12)*(j-2);draw.polygon([(i-a*.2,y),(i,y-a),(i+a*.2,y)],fill=c)
for i in range(8):
 x=r.randrange(920,1360);y=r.randrange(302,455);a=r.randrange(7,18);draw.line([(x-a,y-4),(x,y+2),(x+a,y-6)],fill='#394555',width=3)
scene=Image.new('RGB',(W,H));scene.paste(im); a=np.asarray(im);y,x=np.mgrid[0:H-L,:W];m=y/(H-L); q=(g.random((H-L,1))-.5)*(4+90*m);u=(x+q+g.normal(0,2,x.shape)).astype(int).clip(0,W-1);v=(L-1-y*1.17+q*.32+g.normal(0,1.7,x.shape)).clip(0,L-1).astype(int)
water=a[v,u]*(.88-.46*m[:,:,None])+[8,17,28];water+=((g.random(x.shape)>.53)&(abs(x-1660)<g.random(x.shape)*(80+m*280))&(g.random((H-L,1))>.6))[:,:,None]*[65,52,29]
scene.paste(Image.fromarray(water.clip(0,255).astype('uint8')),(0,L));d=ImageDraw.Draw(scene,'RGBA')
for i in range(1800):
 x=r.randrange(W);y=r.randrange(L,H);d.line([(x,y),(x+r.randint(3,150),y)],(255,232,205,r.randint(6,39)),r.randint(1,2))
for x,y,s in [(1490,1030,1),(1770,974,.37)]:
 def poly(pts,color):d.polygon([(x+u*s,y+v*s) for u,v in pts],color)
 poly([(-59,0),(62,-4),(44,11),(-38,11)],'#162d42');poly([(-5,-148),(-5,-9),(-48,-9)],'#fff0cc');poly([(0,-128),(0,-12),(53,-12)],'#facf96');d.line((x-2*s,y,x-2*s,y-155*s),'#374351',max(1,int(3*s)))
 for i in range(26):
  z=r.randint(14,120);w=r.randint(3,28);t=r.randint(-30,10);d.line((x+t*s,y+z*s,x+(t+w)*s,y+z*s),(255,218,154,90),2)
scene=Image.fromarray((np.asarray(scene)+g.normal(0,1.8,(H,W,1))).clip(0,255).astype('uint8'));scene.save('lake.jpg',quality=96)
p=Path('SubCraft.iconset');p.mkdir(exist_ok=True);ic=Image.new('RGBA',(1024,1024));d=ImageDraw.Draw(ic);d.rounded_rectangle((82,82,942,942),198,fill='#1676EB');d.rounded_rectangle((211,286,813,736),83,outline='white',width=42);d.polygon([(466,378),(466,547),(613,462)],'white');d.rounded_rectangle((300,600,440,642),19,'white');d.rounded_rectangle((470,600,724,642),19,'white')
for n in (16,32,128,256,512):
 for k in [1,2]:ic.resize((n*k,n*k),Image.Resampling.LANCZOS).save(p/('icon_%dx%d%s.png'%(n,n,'@2x' if k==2 else '')))
