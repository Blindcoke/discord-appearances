let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;
    constant float ASPECT = 1.77777778, CAM = 3.2;
    struct Vtx { float4 pos, nrm, uv; };
    struct Inst { float4 pos, fwd, up, misc; };           // pos.w scale, fwd.w flap phase, up.w flap strength, misc: alpha, seed, isFeather, -
    struct U { float4 time, env, env2, flags, head, headR, eyeL, eyeR, eyeLs, eyeRs, skin, light, power, ball, spell, view, kaneki, claw, chud, chudPlay, button, teach, teacher; };
    // time: t, clock, reveal, bodyLight | env: genjutsu, smoke, bgMix, eyeGlow | env2: vignette, ember, spin, layer | flags: hasPlate, costume, hasMask, intro
    // head: centre xy (frame heights, y up), scale, roll | headR: yaw, pitch, confidence, body roll | eye: centre xy, half width, angle | eyes: open up, open down, iris xy

    // power: black flames, their clock, fireball, hands visible | ball: centre xy, radius, seconds alight
    // spell: red moon world radius, its clock, eye close-up, Mangekyo | view: centre xy, 1/zoom, push speed
    // kaneki: worn, seconds since the look began to change (-1 if not), kagune, its clock | claw: level, lean, hand size, kakugan close-up

    float hash(float2 p){ p=fract(p*float2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
    float vnoise(float2 p){ float2 i=floor(p),f=fract(p); f=f*f*(3-2*f); return mix(mix(hash(i),hash(i+float2(1,0)),f.x),mix(hash(i+float2(0,1)),hash(i+1),f.x),f.y); }
    float fbm(float2 p, int n){ float s=0,a=.5; for(int i=0;i<n;i++){ s+=a*vnoise(p); p=float2x2(1.6,1.2,-1.2,1.6)*p+17.3; a*=.5; } return s; }
    float lum(float3 c){ return dot(c,float3(.299,.587,.114)); }
    constexpr sampler smp(filter::linear, address::clamp_to_edge);

    struct FS { float4 p [[position]]; float2 uv; };
    vertex FS fullVS(uint i [[vertex_id]]){ float2 q=float2((i<<1)&2,i&2); FS o; o.p=float4(q.x*2-1,q.y*2-1,0,1); o.uv=q; o.p.y=o.p.y; 
      // NDC +1 is row 0; textures keep y=0 in row 0 (Core Image order), so flip here
      o.p.y=-o.p.y; return o; }

    // ---------- blood moon sky ----------
    fragment float4 skyFS(FS in [[stage_in]], constant U& u [[buffer(0)]]){
      float2 p=(in.uv-.5)*float2(ASPECT,1); float T=u.time.y; float2 m=float2(0,.13); float2 d=p-m; float r=length(d), R=.315;
      float3 c=mix(float3(.30,.018,.022),float3(.028,.002,.008),smoothstep(0.,1.05,r+.12*fbm(p*2.,3)));
      c+=float3(.85,.10,.05)*exp(-max(r-R,0.)*5.5)*.55;
      if(r<R+.004){ float z=sqrt(max(0.,1-r*r/(R*R))); float2 q=d/R/(.62+.38*z);
        float maria=smoothstep(.42,.68,fbm(q*1.7+3.1,5)); float fine=fbm(q*9.,4); 
        float cr=0; for(int i=0;i<9;i++){ float2 k=float2(hash(float2(i,3.7)),hash(float2(i,9.1)))*1.7-.85; float s=.05+.11*hash(float2(i,1.3)); float x=length(q-k)/s; cr+=smoothstep(1.25,1.,x)*smoothstep(.7,1.,x)*.22-smoothstep(1.,.2,x)*.09; }
        float3 mc=mix(float3(1.,.30,.16),float3(.56,.055,.045),maria*.8)*(.72+.5*fine+cr); mc*=.55+.5*z; 
        c=mix(c,mc,smoothstep(R+.002,R-.003,r)); }
      for(int k=0;k<3;k++){ float f=k; float2 q=p*float2(1.5+f*.7,4.2+f*1.6)+float2(T*(.05+.035*f)+f*7.7,f*3.1); float n=fbm(q+.6*fbm(q*1.3,3),5); float a=smoothstep(.46,.78,n)*(.72-.12*f);
        float glow=exp(-abs(r-R*.6)*3.2); float edge=smoothstep(.46,.56,n)*smoothstep(.70,.56,n);
        c=mix(c,float3(.055,.006,.012)+float3(.55,.07,.04)*glow*(.18+.8*edge),a); }
      c+=float3(.14,.012,.014)*smoothstep(.1,-.5,p.y)*fbm(p*float2(2.2,5)+float2(-T*.12,0),4);
      return float4(c,1); }

    // ---------- crows ----------
    struct CV { float4 p [[position]]; float3 w, n; float4 uv; float part; float alpha; float seed; };
    vertex CV crowVS(uint vid [[vertex_id]], uint iid [[instance_id]], const device Vtx* V [[buffer(0)]], const device Inst* I [[buffer(1)]]){
      Vtx v=V[vid]; Inst s=I[iid]; float3 q=v.pos.xyz, n=v.nrm.xyz; float side=v.nrm.w;
      if(side!=0){ float ph=s.fwd.w, amp=s.up.w, z=abs(q.z), L=.38, z0=.06;
        float a1=.16+amp*(.82*sin(ph)+.06), a2=-.13+amp*.62*sin(ph-1.15), fold=amp*max(0.,cos(ph));
        float k=max(z-z0,0.), outer=max(k-L,0.), bend=smoothstep(L-.10,L+.10,k);
        q.x-=.42*fold*outer; float o2=outer*(1-.30*fold); float inner=min(k,L)*(1-.10*fold);
        float A=a1+a2*bend; float2 c1=float2(cos(a1),sin(a1)), c2=float2(cos(a1+a2),sin(a1+a2));
        float2 zy=min(z,z0)*float2(1,0)+c1*inner+c2*o2; float h=q.y; 
        q.z=side*(zy.x-sin(A)*h); q.y=.055+zy.y+cos(A)*h;
        float nz=n.z*side; float ny=n.y*cos(A)+nz*sin(A), nz2=nz*cos(A)-n.y*sin(A); n=float3(n.x,ny,nz2*side);
        q.y+=.05*sin(ph-2.)*amp*smoothstep(.0,-.4,q.x)*smoothstep(.0,.3,k); }
      float3 f=s.fwd.xyz, r=normalize(cross(f,s.up.xyz)), up=cross(r,f);
      float3 w=s.pos.xyz+s.pos.w*(q.x*f+q.y*up+q.z*r); CV o; o.w=w; o.n=n.x*f+n.y*up+n.z*r; o.uv=v.uv; o.part=v.pos.w; o.alpha=s.misc.x; o.seed=s.misc.y;
      float W=max((CAM-w.z)/CAM,.02); o.p=float4(w.x/ASPECT,-w.y,saturate((3.2-w.z)/20.)*W,W); return o; }

    struct CO { float4 c [[color(0)]]; };
    fragment CO crowFS(CV in [[stage_in]], constant U& u [[buffer(0)]]){
      float3 V=normalize(float3(0,0,CAM)-in.w), N=normalize(in.n); if(dot(N,V)<0) N=-N; float a=in.alpha; float3 base=float3(.020,.021,.029); float gloss=.5, ao=1;
      float3 key=normalize(float3(-.45,.75,.65)), moonL=normalize(float3(0.,.25,-1.)-in.w*.12);
      if(in.part<.5){ float2 g=float2(in.uv.x*46,in.uv.y*7.6); g.x+=.5*fmod(floor(g.y),2.); float2 f=fract(g)-.5; float sc=smoothstep(.55,.1,length(f*float2(1,.8)+float2(.18,0))); base*=.55+.9*sc; gloss=.35*sc; N=normalize(N+.22*float3(f.x,f.y,0)); }
      else if(in.part<1.5){ float x=in.uv.x, y=in.uv.y, ay=abs(y);
        float w=smoothstep(-.02,.16,x)*sqrt(saturate(1-pow(x,5.)))*(y>0?.98:.80);
        float split=smoothstep(.80,1.,vnoise(float2(x*15+in.uv.z*50,sign(y)*3+in.uv.z*9)))*smoothstep(.25,1.,ay)*.45;
        float aa=fwidth(ay)+.02; a*=1-smoothstep(w-split-aa,w-split,ay);
        float barb=.5+.5*sin((x*85-ay*22)+in.uv.z*20); float fade=saturate(1.6-fwidth(x*85)); barb=mix(.5,barb,fade);
        float shaft=smoothstep(.07,.025,ay)*(1-x*.7); base=base*(.62+.55*barb+in.uv.w*2.2)+shaft*.035; gloss=.55+.45*barb; ao=.55+.45*smoothstep(0.,.35,x);
        N=normalize(N+(barb-.5)*.12); }
      else if(in.part<2.5){ base=float3(.030,.029,.031); gloss=1.5; }
      else { float s=pow(saturate(dot(N,normalize(key+V))),30.); return {float4(float3(.75,.02,.015)+s,1)*a}; }
      if(a<.02) discard_fragment();
      float3 H=normalize(key+V); float nh=saturate(dot(N,H)), fr=pow(1-saturate(dot(N,V)),3.);
      float3 irid=mix(float3(.10,.16,.36),float3(.26,.12,.34),.5+.5*sin(dot(N,V)*7+in.seed*6));
      float3 L1=u.light.rgb; float3 c=base*(.35+1.1*saturate(dot(N,key)))*ao*mix(float3(1.6),L1*2.,.3);
      c+=irid*pow(nh,18.)*gloss*.42*ao + float3(.5,.55,.7)*pow(nh,70.)*gloss*.22;
      float back=saturate(dot(-V,moonL)*.5+.5); c+=L1*fr*(.16+.55*back)*ao; c+=float3(.10,.12,.18)*saturate(N.y*.6+.4)*.16*ao;
      if(in.part>.5&&in.part<1.5) c+=L1*.045*saturate(dot(-N,moonL))*u.light.w;       // light through the feathers
      float dist=saturate((-in.w.z-1.5)/9.); c=mix(c,L1*.22,dist*.45*u.light.w);
      return {float4(c*a,a)}; }
    fragment float4 copyFS(FS in [[stage_in]], texture2d<float> t [[texture(0)]], constant float& k [[buffer(0)]]){ return t.sample(smp,in.uv)*k; }

    // ---------- costume ----------
    float2 rot(float2 p,float a){ float c=cos(a),s=sin(a); return float2(c*p.x+s*p.y,-s*p.x+c*p.y); }   // into a frame turned by a
    struct PO { float4 c [[color(0)]]; float4 m [[color(1)]]; };
    float eyeShape(float2 e, float4 es){ float x=saturate(1-e.x*e.x); float hi=es.x*pow(x,.75), lo=-es.y*x; float a=.045; return smoothstep(-a,a,hi-e.y)*smoothstep(-a,a,e.y-lo)*step(abs(e.x),1.); }
    float3 sharingan(float2 q, float spin, float glow, float3 live){ // q: iris units — photorealistic jewel-crimson Sharingan
      float r=length(q), ang=atan2(q.y,q.x);
      float fib=.78+.34*vnoise(float2(ang*16.,r*3.2))+.14*vnoise(float2(ang*34.,r*5.));
      float3 c=mix(float3(1.,.09,.045),float3(.42,.005,.012),smoothstep(.18,1.,r))*fib;
      c+=float3(1.,.24,.10)*exp(-pow((r-.30)*9.,2.))*.45;  // luminous scarlet corona around pupil
      c=mix(c,float3(.02,0,.005),smoothstep(.76,.98,r));    // velvety dark limbal ring
      c=mix(c,float3(.04,0,0),smoothstep(.042,.0,abs(r-.59))*.72);
      float k=1-smoothstep(.19,.25,r);
      for(int i=0;i<3;i++){ float a=spin+i*2.0943951; float2 t=rot(q,a)-float2(.59,0); k=max(k,1-smoothstep(.120,.172,length(t)));
        float an=atan2(rot(q,a).y,rot(q,a).x); float tl=saturate(an/.85); if(an>0&&an<.85){ float rr=.59+.17*tl; k=max(k,1-smoothstep(.095*(1-tl),.095*(1-tl)+.050,abs(r-rr))); } }
      c=mix(c,float3(.010,0,.004),k); c*=1+glow*.95;
      // Dual wet corneal catchlights: crisp upper-left window glint + subtle lower-right bounce
      float hl=smoothstep(.64,.96,lum(live));
      float glint1=smoothstep(.24,.08,length(q-float2(-.35,.40)))*.68;
      float glint2=smoothstep(.14,.04,length(q-float2(.30,-.28)))*.24;
      return c+hl*.55+float3(1.,.96,.94)*glint1+float3(1.,.80,.78)*glint2; }

    fragment PO dressFS(FS in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> live [[texture(0)]], texture2d<float> mask [[texture(1)]], texture2d<float> cloud [[texture(2)]], texture2d<float> handT [[texture(3)]]){
      float3 L=live.sample(smp,in.uv).rgb; float raw=u.flags.z>0?mask.sample(smp,in.uv).r:0.; float m=smoothstep(.25,.72,raw); float K=u.headR.z*u.flags.y; PO o; if(K<.01){ o.c=float4(L,1); o.m=m; return o; }
      float2 p=in.uv*float2(ASPECT,1); float S=u.head.z; float2 q=rot(p-u.head.xy,u.head.w)/S; float yaw=u.headR.x; 
      float2 neck=u.head.xy+rot(float2(-sin(yaw)*.75,-2.35),-u.head.w)*S; float2 b=rot(p-neck,u.headR.w)/S; b.y-=2.35; // body frame: x=0 spine, chin about -1.9
      float3 c=L; float px=1.5/(1080*S);
      // darken the wearer's own hair so it blends seamlessly with the raven-black wig
      float hair=m*smoothstep(.58,.84,q.y)+m*smoothstep(1.10,1.28,abs(q.x))*smoothstep(-1.6,-1.2,q.y); hair=saturate(hair)*smoothstep(-1.9,-1.5,q.y); c=mix(c,float3(.014,.014,.020)+lum(L)*float3(.14,.14,.18),hair);
      // realistic cast shadow under the Konoha headband & along the cheekbones from Itachi's framing bangs
      float under=smoothstep(.42,.68,q.y)*smoothstep(.88,.68,q.y), sideS=smoothstep(.70,1.08,abs(q.x+sin(yaw)*.25))*smoothstep(-1.65,-.95,q.y)*smoothstep(.82,.38,q.y);
      c*=1-float3(.40,.45,.48)*max(under*.82,sideS*.78)*m;
      // photorealistic aristocratic tear troughs: delicate shadow crease + faint warm bounce highlight on outer ridge
      for(int s=-1;s<=1;s+=2){ float2 a=float2(.24*s+sin(yaw)*.12,-.22), e=float2(.48*s+sin(yaw)*.10,-.64), d=e-a; float h=saturate(dot(q-a,d)/dot(d,d)); float2 k=q-a-d*h; k.x-=.026*s*sin(h*3.14); float w=.009*(1-h*.75);
        c*=1-float3(.20,.26,.28)*smoothstep(w+.018,w*.2,length(k))*m*(1-.55*h);
        float2 kr=k-float2(.024*s,0); c+=float3(.05,.04,.035)*smoothstep(.022,.004,length(kr))*m*(1-.6*h); }
      // Piercing photorealistic Sharingan with 3D upper-eyelid shadow and natural sclera corner shading
      for(int i=0;i<2;i++){ float4 E=i==0?u.eyeL:u.eyeR, Es=i==0?u.eyeLs:u.eyeRs; if(E.z<=0) continue; float2 e=rot(p-E.xy,E.w)/E.z; if(abs(e.x)>3||abs(e.y)>3) continue;
        float open_=smoothstep(.10,.25,Es.x+Es.y);
        float in_=eyeShape(e,Es)*open_; float ir=.46; float2 iq=(e-Es.zw)/ir; float r=length(iq); float g=u.env.w;
        float hiY=Es.x*pow(saturate(1-e.x*e.x),.75);
        float lash=smoothstep(.20,.0,abs(e.y-hiY-.035))*smoothstep(1.14,.72,abs(e.x))*open_;
        c*=1-lash*.52;
        float lidSh=smoothstep(-.02,.32,hiY-e.y);
        float cornerSh=1-.22*smoothstep(.55,1.02,abs(e.x));
        float3 white=c*mix(1.,.90,in_)*(.72+.28*lidSh)*cornerSh; c=mix(c,white,in_);
        float3 sh=sharingan(iq,u.env2.z,g,L)*(.42+.58*lidSh);
        c=mix(c,sh,in_*(1-smoothstep(.92,1.04,r)));
        c+=float3(1.,.05,.02)*exp(-dot(e,e)*1.75)*g*.48*open_; }
      // ---- Akatsuki cloak ----
      float x=b.x, y=b.y, ax=abs(x); float below=-y; 
      float dn=max(0.,-2.45-y); float sw=mix(1.10,3.35,1-exp(-dn*1.75))+max(0.,-3.7-y)*.17+.015*sin(y*7.);
      float body=smoothstep(px*2,-px*2,ax-sw)*smoothstep(-2.42,-2.5,y);
      float2 ch=float2(L.r-L.g,L.g-L.b), cs=u.skin.xy; float isSkin=smoothstep(.055,.028,length(ch-cs))*smoothstep(.12,.25,lum(L)); // hands stay visible in front of the cloak
      float hands=isSkin*m*smoothstep(-3.0,-3.35,y)*u.skin.w; float worn=m*max(smoothstep(-2.7,-2.85,y),smoothstep(1.0,1.12,ax)*smoothstep(-1.95,-2.1,y)); float ck=max(body,worn)*(1-hands);
      float nx=clamp(x/max(sw,.1),-1.,1.); float folds=fbm(float2(x*1.5+.35*sin(y*1.1),y*.42+3),4)-.5; float dx=fbm(float2(x*1.5+.09+.35*sin(y*1.1),y*.42+3),4)-.5; float sl=(dx-folds)*7.;
      float wr=0; if(raw>.4){ float l0=lum(live.sample(smp,in.uv+float2(.006,.006)).rgb), l1=lum(live.sample(smp,in.uv-float2(.006,.006)).rgb); wr=clamp(l0-l1,-.25,.25)*.45*m; }
      float amb=clamp(u.skin.z,.25,1.); float lit=(.50+.50*sqrt(saturate(1-nx*nx*.9)))*(1+sl*.75+wr*2.)*(.75+.35*smoothstep(-6.5,-2.8,y)); lit=clamp(lit,.12,1.25)*amb*1.25; 
      float weave=.94+.12*hash(floor(p*900)); float3 cl=float3(.052,.049,.060)*lit*weave; cl+=float3(.05,.055,.075)*pow(saturate(.5+sl*.6),3.)*amb;
      const float3 pos[6]={float3(-1.72,-3.72,1.12),float3(1.55,-4.12,1.22),float3(-2.85,-5.05,1.2),float3(-.72,-5.25,1.0),float3(2.95,-5.2,1.2),float3(.95,-6.0,1.1)};
      for(int i=0;i<6;i++){ float2 k=(b-pos[i].xy)/pos[i].z; k.x*=1+.10*abs(nx); k+=.018*float2(sl,wr*2.); if(i%2) k.x=-k.x; float2 t=k*float2(.5,.72)+.5; if(all(t>0)&&all(t<1)){ float4 s=cloud.sample(smp,t); cl=mix(cl,s.rgb/max(s.a,.001)*(.10+min(lit,1.)*.80)*weave,s.a); } }
      float seam=smoothstep(.035,.0,abs(x+.02*sin(y*3)))*smoothstep(-2.6,-2.8,y); cl*=1-.7*seam; cl+=float3(.10)*amb*smoothstep(.022,.0,abs(x-.045+.02*sin(y*3)))*smoothstep(-2.6,-2.8,y);
      cl*=1-.6*smoothstep(.5,.0,abs(y+3.0))*smoothstep(1.7,1.05,ax);                                           // collar shadow on the shoulders
      c=mix(c,cl,ck*K);
      // sleek angled Akatsuki high collar, open at the front with deep crimson lining
      float h=saturate((y+3.05)/1.52); float W=mix(1.24,1.42,h)+.04*sin(h*3.14), top=-1.58+.18*ax-.55*pow(max(0.,ax-.98),2.)*2.; float O=.04+.54*pow(h,1.25); float cx=x+sin(yaw)*.12;
      float col=smoothstep(px*2,-px*2,ax-W)*smoothstep(px*2,-px*2,y-top)*smoothstep(-3.09,-3.05,y)*smoothstep(-px*2,px*2,abs(cx)-O);
      float inside=step(abs(cx),O+.02)*smoothstep(px*2,-px*2,y-top-.02)*smoothstep(-3.09,-3.05,y); c=mix(c,float3(.20,.012,.018)*amb*(.35+.9*h),inside*(1-m)*K);   // back of the collar
      float cn=ax/W; float3 kc=float3(.056,.052,.064)*(.30+1.05*sqrt(saturate(1-cn*cn)))*amb*1.45*weave*(.72+.4*h); kc+=float3(.05,.055,.07)*amb*pow(saturate(1-abs(cn-.52)*3.),2.);
      float band=smoothstep(.13+.05*h,.10+.05*h,abs(cx)-O); kc=mix(kc,float3(.50,.022,.030)*amb*(.65+.5*h),band); kc*=1-.6*smoothstep(.03,.0,abs(abs(cx)-O-.13-.05*h)); kc+=.10*amb*smoothstep(.05,.0,abs(y-top+.03));
      float sh=smoothstep(.0,-.45,abs(cx)-O-.0)*0+smoothstep(.22,.0,O-abs(cx))*step(abs(cx),O)*smoothstep(-3.1,-2.8,y)*smoothstep(top+.12,top-.2,y); c*=1-.5*sh*K*m;  // shadow on neck and jaw
      float throat=step(abs(cx),O)*smoothstep(-2.25,-2.4,y)*smoothstep(-3.1,-3.0,y); c=mix(c,float3(.035,.010,.014)*amb*2.,throat*K*(1-isSkin*.9));
      c=mix(c,kc,col*K); if(u.power.w>0) c=mix(c,L,handT.sample(smp,in.uv).r); o.c=float4(c,1); o.m=max(m,max(ck,max(col,inside))*K); return o; }

    // ---------- Ken Kaneki (One-Eyed Ghoul) ----------
    // Photorealistic + anime Kakugan: wet obsidian-black sclera, luminous multi-layered crimson iris, 3D lid shadow & dual catchlights.
    float3 kakugan(float3 c, float2 e, float4 Es, float glow, float amb){
      float open_=smoothstep(.10,.25,Es.x+Es.y);
      float4 wide=float4(Es.x*1.06,Es.y*1.20,Es.z,Es.w);
      float in_=eyeShape(e,wide)*open_;
      float hiY=wide.x*pow(saturate(1-e.x*e.x),.75);
      float lash=smoothstep(.22,.0,abs(e.y-hiY-.03))*smoothstep(1.18,.70,abs(e.x))*open_;
      c*=1-lash*.62;
      if(in_<=.001) return c;
      float2 iq=(e-Es.zw)/.45; float r=length(iq), an=atan2(iq.y,iq.x);
      float3 scl=float3(.010,.007,.014)+float3(.26,.010,.018)*exp(-r*1.85)*(.70+.75*glow);
      scl+=float3(.22,.24,.28)*smoothstep(.58,.14,length(e-float2(-.38,.26)))*.55;  // wet glass sky reflection on black sclera
      float fib=.72+.36*vnoise(float2(an*16.,r*3.0))+.16*vnoise(float2(an*32.,r*5.));
      float3 ir=mix(float3(1.,.13,.07),float3(.44,.005,.014),smoothstep(.20,.96,r))*fib;
      ir+=float3(1.,.32,.14)*exp(-pow((r-.34)*8.,2.))*.55;  // blazing inner scarlet ring
      ir=mix(ir,float3(.008,.002,.006),max(smoothstep(.29,.21,r),smoothstep(.82,1.,r)));
      ir*=.70+.48*amb+glow*.95;
      float lid=smoothstep(-.02,.32,hiY-e.y);
      float3 eyeCol=mix(scl,ir,1-smoothstep(.89,1.03,r))*(.42+.58*lid);
      // Dual photorealistic corneal catchlights
      eyeCol+=float3(1.,.97,.95)*.78*smoothstep(.22,.07,length(iq-float2(-.35,.40)));
      eyeCol+=float3(1.,.65,.62)*.28*smoothstep(.14,.04,length(iq-float2(.30,-.28)));
      return mix(c,eyeCol,in_); }
    // Fine crimson RC-cell veins radiating tightly from the outer corner of Kaneki's left eye (flares during Kakugan / Kagune).
    float ghoulVeins(float2 e){
      float r=length(e); if(r<.95||r>2.65) return 0.;
      float a=atan2(e.y,e.x);
      float mask=smoothstep(.96,1.22,r)*smoothstep(2.55,1.40,r)*smoothstep(.35,-.20,e.y)*smoothstep(-.65,.20,e.x);
      float v=0;
      for(int i=0;i<3;i++){ float fi=i, a0=-.85+fi*.52; float bend=a0+.18*sin(r*5.2+fi*2.3)+.10*(vnoise(float2(r*6.,fi*7.))-.5);
        float d=abs(a-bend)*r; v=max(v,smoothstep(.055,.010,d));
        float br=abs(a-(bend+.22*smoothstep(1.3,2.1,r)))*r; v=max(v,smoothstep(.042,.008,br)*smoothstep(1.25,1.55,r)*.7); }
      return v*mask; }
    // Broken-glass pattern: distance to the nearest crack, a random number per piece, and the way the piece tilts.
    float4 glass(float2 p){ float2 g=floor(p), f=fract(p), mr=0; float d=9, id=0; for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++){ float2 o=float2(x,y), r=o+float2(hash(g+o),hash(g+o+37.7))*.9-f; float e=dot(r,r); if(e<d){ d=e; mr=r; id=hash(g+o+11.3); } }
      float b=9; for(int y=-2;y<=2;y++) for(int x=-2;x<=2;x++){ float2 o=float2(x,y), r=o+float2(hash(g+o),hash(g+o+37.7))*.9-f; if(dot(r-mr,r-mr)>.0001) b=min(b,dot(.5*(mr+r),normalize(r-mr))); } return float4(b,id,fract(id*17.3)-.5,fract(id*53.9)-.5); }

    fragment PO kanekiFS(FS in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> live [[texture(0)]], texture2d<float> mask [[texture(1)]], texture2d<float> cloud [[texture(2)]], texture2d<float> handT [[texture(3)]]){
      float3 L=live.sample(smp,in.uv).rgb; float raw=u.flags.z>0?mask.sample(smp,in.uv).r:0.; float m=smoothstep(.25,.72,raw), K=u.headR.z; PO o; if(K<.01){ o.c=float4(L,1); o.m=m; return o; }
      float2 p=in.uv*float2(ASPECT,1); float S=u.head.z; float2 q=rot(p-u.head.xy,u.head.w)/S; float yaw=u.headR.x;
      float2 neck=u.head.xy+rot(float2(-sin(yaw)*.75,-2.35),-u.head.w)*S; float2 b=rot(p-neck,u.headR.w)/S; b.y-=2.35; float3 c=L; float px=1.5/(1080*S), amb=clamp(u.skin.z,.25,1.);
      // lighten the wearer's own hair so it blends cleanly into Kaneki's platinum-white hair
      float own=saturate(m*smoothstep(.70,1.02,q.y)+m*smoothstep(1.06,1.24,abs(q.x))*smoothstep(-1.4,-.95,q.y))*smoothstep(-1.6,-1.2,q.y);
      c=mix(c,(float3(.60,.63,.70)+lum(L)*float3(.26,.28,.32))*(.45+.62*amb),own);
      // realistic cast shadows on skin: under Kaneki's sweeping white bangs & hugging the leather mask cutout border
      float bangS=smoothstep(.18,.58,q.y)*smoothstep(1.05,.52,q.y), sideS=smoothstep(.80,1.12,abs(q.x+sin(yaw)*.25))*smoothstep(-1.25,-.75,q.y)*smoothstep(.85,.35,q.y);
      float cutoutRim=smoothstep(-.08,-.36,q.y)*smoothstep(-.58,-.30,q.y)*smoothstep(.12,.38,q.x)*smoothstep(1.05,.72,q.x);
      c*=1-float3(.28,.30,.34)*max(max(bangS*.68,sideS*.62),cutoutRim*.55)*m;
      // Piercing Kakugan (left eye only, viewer's right): clean skin in idle, veins flare only when power surges
      if(u.eyeR.z>0){ float4 E=u.eyeR, Es=u.eyeRs; float2 e=rot(p-E.xy,E.w)/E.z;
        if(abs(e.x)<2.8&&abs(e.y)<2.8){
          float surge=saturate(u.kaneki.z+u.claw.w);
          float kgGlow=.32+.80*u.kaneki.z+.70*u.claw.w;
          // subtle cool-dark under-eye shadow for an intense, sharp anime gaze
          float rimShadow=exp(-dot((e-float2(.05,-.22))*float2(.72,1.35),(e-float2(.05,-.22))*float2(.72,1.35))*1.15)*smoothstep(.65,1.15,length(e));
          c*=1-float3(.14,.18,.20)*rimShadow*m;
          if(surge>.02){ float vn=ghoulVeins(e)*m*surge; c=mix(c,float3(.48,.015,.032)*(.45+.65*amb),vn*.75); }
          c=kakugan(c,e,Es,kgGlow,amb);
          c+=float3(1.,.05,.04)*exp(-dot(e,e)*1.55)*kgGlow*.45*smoothstep(.10,.22,Es.x+Es.y); } }
      // ---- Kaneki's sleek fitted black ghoul battle suit ----
      float x=b.x, y=b.y, ax=abs(x);
      float dn=max(0.,-2.42-y), sw=mix(1.04,3.35,1-exp(-dn*1.85))+max(0.,-3.7-y)*.15;
      float body=smoothstep(px*2,-px*2,ax-sw)*smoothstep(-2.38,-2.46,y);
      float2 ch=float2(L.r-L.g,L.g-L.b); float skinK=smoothstep(.055,.028,length(ch-u.skin.xy))*smoothstep(.12,.25,lum(L));
      float hands=skinK*m*smoothstep(-3.0,-3.35,y)*u.skin.w;
      float worn=m*max(smoothstep(-2.64,-2.78,y),smoothstep(.96,1.08,ax)*smoothstep(-1.95,-2.10,y)), ck=max(body,worn)*(1-hands);
      float weave=.94+.12*hash(floor(p*950));
      if(ck>.001){
        float nx=clamp(x/max(sw,.1),-1.,1.); float2 fp=float2(x*1.6+.30*sin(y*1.1),y*.44+5.);
        float f0=fbm(fp,4), f1=fbm(fp+float2(.09,0),4), sl=(f1-f0)*6.5;
        float lit=clamp((.42+.58*sqrt(saturate(1-nx*nx*.9)))*(1+sl*.75)*(.74+.34*smoothstep(-6.5,-2.8,y)),.12,1.28)*amb*1.25;
        float3 cl=float3(.032,.033,.040)*lit*weave+float3(.05,.055,.068)*pow(saturate(.5+sl*.6),3.)*amb;
        // sleek angled leather shoulder harness & chest armor seams
        float strap=smoothstep(.032,.008,abs(ax-.68-.28*max(0.,-2.75-y)))*smoothstep(-2.65,-2.85,y)*smoothstep(-4.8,-4.3,y);
        float chestPanel=smoothstep(1.20,1.12,ax)*smoothstep(-2.80,-2.90,y)*smoothstep(-4.45,-4.35,y);
        cl=mix(cl,cl*1.32+float3(.018,.019,.024)*amb,chestPanel*.35);
        cl*=1-.65*strap; cl+=float3(.14,.15,.18)*amb*smoothstep(.018,.0,abs(ax-.72-.28*max(0.,-2.75-y)))*smoothstep(-2.65,-2.85,y)*smoothstep(-4.8,-4.3,y)*.5;
        float zip=smoothstep(.032,.005,abs(x+.012*sin(y*3.)))*smoothstep(-2.55,-2.70,y);
        cl=mix(cl,float3(.20,.22,.26)*(.45+.7*amb)*(.6+.4*sin(y*62.)),zip*.72);
        cl*=1-.55*smoothstep(.45,.0,abs(y+2.85))*smoothstep(1.5,0.9,ax);
        c=mix(c,cl,ck*K); }
      // sleek contoured high turtleneck / angled tactical collar hugging the neck naturally (not a boxy cylinder)
      float h=saturate((y+2.96)/1.08), W=mix(1.06,.78,pow(h,.85)), top=-1.92-.10*ax*ax, cx=x+sin(yaw)*.12;
      float col=smoothstep(px*2,-px*2,ax-W)*smoothstep(px*2,-px*2,y-top)*smoothstep(-3.00,-2.94,y);
      if(col>.001){
        float cn=clamp(ax/max(W,.1),0.,1.);
        float3 kc=float3(.036,.037,.045)*(.34+1.02*sqrt(saturate(1-cn*cn)))*amb*1.42*weave*(.78+.32*h);
        kc+=float3(.10,.11,.13)*amb*smoothstep(.045,.0,abs(y-top+.03));
        kc*=1-.45*smoothstep(.04,.0,abs(cx))*smoothstep(-2.85,-2.15,y);
        c=mix(c,kc,col*K); }
      if(u.power.w>0) c=mix(c,L,handT.sample(smp,in.uv).r);
      o.c=float4(saturate(c),1); o.m=max(m,max(ck,col)*K); return o; }

    // wig and headband: strips around a head ellipsoid, in eye-distance units with the eyes at z=0
    struct HV { float4 p [[position]]; float3 n, t; float4 uv; float kind; float z; float keep; };
    vertex HV headVS(uint vid [[vertex_id]], const device Vtx* V [[buffer(0)]], constant U& u [[buffer(1)]]){
      Vtx v=V[vid]; float cy=cos(u.headR.x), sy=sin(u.headR.x), cp=cos(u.headR.y), sp=sin(u.headR.y); float3x3 Y=float3x3(float3(cy,0,-sy),float3(0,1,0),float3(sy,0,cy)), P=float3x3(float3(1,0,0),float3(0,cp,sp),float3(0,-sp,cp)); float3x3 R=Y*P;
      float3 q=v.pos.xyz; bool strand=v.pos.w>4.5&&v.pos.w<5.5; float loose=(v.pos.w==1||strand)?smoothstep(.7,-1.7,q.y):0; q.x+=loose*(.022*sin(u.time.y*1.3+q.y*1.5)+.010*sin(u.time.y*2.3+v.uv.z*6)*float(strand)+u.env2.w*(.8+.4*v.uv.z*float(strand))); float3 onHead=normalize((v.pos.xyz-float3(0,.15,-1.25))/float3(1.49,3.42,2.40)); q=R*q; q.xy*=1/(1-q.z*.045);
      float2 p=u.head.xy+rot(q.xy,-u.head.w)*u.head.z; HV o; o.p=float4(p.x/ASPECT*2-1,-(p.y*2-1),saturate(.5-q.z*.12),1); float3 n=R*(strand?onHead:v.nrm.xyz); float3 tn=R*v.nrm.xyz; tn=float3(rot(tn.xy,-u.head.w),tn.z); float cover=1;
      if(strand){ float2 d=tn.xy/max(length(tn.xy),.001); float px=mix(.0105,.0012,pow(v.uv.x,2.5))*u.head.z*1080, wide=max(px,1.15); cover=min(1.,px/wide); p+=float2(-d.y,d.x)*v.uv.y*wide*.5/1080; o.p=float4(p.x/ASPECT*2-1,-(p.y*2-1),saturate(.5-q.z*.12),1); } 
      o.n=float3(rot(n.xy,-u.head.w),n.z); o.t=tn; o.uv=v.uv; o.kind=v.pos.w; o.z=q.z; o.keep=u.headR.z*u.flags.y*(strand?cover:1.); return o; }
    PO shadeHead(HV in, constant U& u, texture2d<float> plate){
      float amb=clamp(u.skin.z,.25,1.); float3 N=normalize(in.n); if(N.z<0) N=-N; float3 Lk=normalize(float3(-.35,.65,.7)); float3 c; float a=1;
      if(in.kind<.5) { return {float4(0),float4(0)}; }
      bool kn=u.kaneki.x>.5; float3 V0=float3(0,0,1);
      if(in.kind>5.5){ // Kaneki's 3D black leather ghoul mask + eyepatch + gums/teeth + metallic zipper & bolts
        float4 t=plate.sample(smp,in.uv.xy); a=t.a; if(a<.03) discard_fragment();
        float3 base=t.rgb/max(a,.001);
        float3 Hh=normalize(Lk+V0); float ndl=saturate(dot(N,Lk)), nh=saturate(dot(N,Hh)), fr=pow(1-saturate(N.z),2.4);
        float metal=smoothstep(.30,.54,lum(base))*smoothstep(.09,.03,abs(base.r-base.b));
        float teeth=smoothstep(.34,.54,lum(base))*smoothstep(.02,.08,base.r-base.b);
        float gums=smoothstep(.10,.22,base.r-max(base.g,base.b));
        float leather=saturate(1-max(metal,max(teeth,gums)));
        float grain=.92+.16*hash(floor(in.uv.xy*float2(280.,210.)));
        c=base*(.34+.82*ndl)*(.42+.74*amb)*mix(1.,grain,leather);
        c+=float3(.24,.26,.31)*pow(nh,20.)*leather*(.38+.78*amb)+float3(.16,.18,.22)*fr*leather*(.45+.65*amb);
        c+=float3(.95,.97,1.)*pow(nh,48.)*metal*.78+float3(.48,.52,.58)*(.5+.5*sin(N.x*6.+N.y*7.))*metal*.26*amb;
        c+=float3(1.,.98,.95)*pow(nh,32.)*teeth*.38+float3(.95,.45,.48)*pow(nh,26.)*gums*.22;
        c+=float3(.85,.04,.07)*(u.kaneki.z+u.claw.w*.5)*fr*.75; }
      else if(in.kind<1.5){ // hair lock: crisp anisotropic sheen + deep ambient-occlusion crevices between sculpted locks
        float v=in.uv.y, x=in.uv.x; float st=vnoise(float2(v*9+in.uv.z*80,x*2.2)), st2=vnoise(float2(v*26+in.uv.z*33,x*3.)); float w=(1-pow(x,4.5))*(.95-.08*in.uv.z); float ed=w-.18*st2*smoothstep(.3,1.,x)-.05*st2; a=smoothstep(ed,ed-.20,abs(v));
        float s=dot(N,normalize(Lk+float3(0,0,1))); float band=pow(saturate(1-abs(s-.86-.07*(st-.5))*4.2),3.); float round=sqrt(saturate(1-v*v*.82));
        c=float3(.015,.016,.022)*(.50+1.05*st)*(.52+.58*round); c+=float3(.20,.22,.30)*band*(.40+1.15*st2)*amb*round; c+=float3(.05,.055,.08)*st*st2*amb; c*=.65+.5*amb; c*=in.uv.w;
        if(kn){ float3 wBase=mix(float3(.20,.24,.34),float3(.84,.87,.92),smoothstep(.04,.55,x));
          c=wBase*(.42+.60*st)*(.40+.60*round)*(.44+.58*amb)*(.58+in.uv.w*.48);
          c+=float3(.98,.99,1.)*band*(.35+.55*st2)*amb*round*.46; } }
      else if(in.kind>4.5){ // single hair: Kajiya-Kay dual specular highlights + silky translucency
        float3 T=normalize(in.t), V=float3(0,0,1), H=normalize(Lk+V); float t=in.uv.x, id=in.uv.z, tone=in.uv.w; float3 T1=normalize(T+N*(.10+.16*(id-.5))), T2=normalize(T-N*(.16+.22*(id-.5)));
        float th1=dot(T1,H), th2=dot(T2,H), tl=dot(T,Lk); float s1=pow(sqrt(saturate(1-th1*th1)),150.), s2=pow(sqrt(saturate(1-th2*th2)),32.); float face=smoothstep(-.35,.55,dot(N,Lk)), dif=sqrt(saturate(1-tl*tl))*(.35+.65*face);
        float deep=.40+.60*smoothstep(0.,.24,t); deep*=.60+.40*saturate(N.z*1.3+.1); float3 dye=mix(float3(.012,.013,.019),float3(.032,.028,.038),saturate(tone-.55));
        if(kn){ dye=mix(float3(.42,.47,.58),float3(.95,.97,1.),saturate(tone-.46))*(.60+.44*smoothstep(0.,.38,t));
          c=dye*(.44+.86*dif); c+=float3(1.,1.,1.)*s1*face*.48; c+=float3(.72,.78,.90)*s2*face*.28;
          c+=dye*.20*pow(1-saturate(N.z),2.); c*=mix(.48,1.,deep)*(.44+.60*amb);
          c+=float3(.90,.04,.07)*u.kaneki.z*pow(1-saturate(N.z),2.)*.85; }
        else { c=dye*(.32+1.55*dif)*tone; c+=float3(.38,.40,.48)*s1*face*.75*(.35+tone*.65); c+=float3(.13,.11,.15)*s2*face*.58*tone; c+=dye*2.2*pow(1-saturate(N.z),2.); c*=deep*(.30+.95*amb);
          c+=float3(.45,.04,.025)*u.env.x*pow(1-saturate(N.z),2.)*.6; } }
      else if(in.kind>3.5){ // scalp under the wig
        if(in.uv.x<.98&&in.uv.y>-1.15) discard_fragment(); if(in.uv.x<-.45) discard_fragment(); c=(kn?float3(.38,.42,.52):float3(.014,.014,.020))*(.48+.55*amb)*(.72+.40*N.z); }
      else if(in.kind<2.5){ // cloth band
        float wv=.85+.3*hash(floor(in.uv.xy*float2(260,60))); float w=.5+.5*sin(in.uv.x*34+in.uv.y*2.5)*.25; c=float3(.035,.042,.075)*wv*(.35+1.3*saturate(dot(N,Lk)))*w*2.*amb; c*=1-.5*pow(abs(in.uv.y),6.); a=smoothstep(1.,.95,abs(in.uv.y)); }
      else { float4 t=plate.sample(smp,float2(in.uv.x,in.uv.y*.5+.5)); float nh=saturate(dot(N,normalize(Lk+float3(0,0,1)))); float refl=.5+.5*sin(N.x*5.5+N.y*7+1.2); c=t.rgb*(.30+.55*saturate(dot(N,Lk))+.35*refl)*(.35+.85*amb)+float3(.9,.95,1.)*pow(nh,46.)*.38*t.r; c+=float3(.35,.03,.02)*u.env.x*pow(1-N.z,2.)*2; a=t.a; }
      a*=in.keep; if(a<.02) discard_fragment(); return {float4(c*a,a),float4(a)}; }

    // The wearer's real hand, from tracked joints: it belongs in front of the wig and cloak.
    struct Bone { float4 ends, radius; };
    fragment float4 handFS(FS in [[stage_in]], constant U& u [[buffer(0)]], constant Bone* B [[buffer(1)]], constant int& n [[buffer(2)]], texture2d<float> live [[texture(0)]]){
      float2 p=in.uv*float2(ASPECT,1); float d=1, arm=0; for(int i=0;i<n;i++){ float2 a=B[i].ends.xy, ab=B[i].ends.zw-a; float h=saturate(dot(p-a,ab)/max(dot(ab,ab),1e-6)); float e=length(p-a-ab*h)-mix(B[i].radius.x,B[i].radius.y,h); if(e<d){ d=e; arm=B[i].radius.z*smoothstep(.0,.25,h); } }
      float k=smoothstep(.003,-.003,d); if(k>0&&u.skin.w>.5){ float3 L=live.sample(smp,in.uv).rgb; k*=mix(1.,smoothstep(.20,.10,length(float2(L.r-L.g,L.g-L.b)-u.skin.xy)),max(arm,smoothstep(-.016,-.004,d))); } return k; }
    float behindHand(float4 pos, constant U& u, texture2d<float> t){ return u.power.w>0?t.sample(smp,pos.xy/float2(1920,1080)).r:0.; }

    fragment PO headFS(HV in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> plate [[texture(0)]], texture2d<float> handT [[texture(1)]]){ in.keep*=1-behindHand(in.p,u,handT); return shadeHead(in,u,plate); }
    // Hairs are blended instead of dithered, so tips thin out smoothly.
    struct SO { float4 c [[color(0)]]; float4 m [[color(1)]]; };
    fragment SO strandFS(HV in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> plate [[texture(0)]], texture2d<float> handT [[texture(1)]]){ float k=in.keep*(1-behindHand(in.p,u,handT)); if(k<.03) discard_fragment(); HV h=in; h.keep=1; PO o=shadeHead(h,u,plate); return {float4(o.c.rgb,k),float4(1,1,1,k)}; }

    // ---------- powers ----------
    float h31(float3 p){ p=fract(p*.1031); p+=dot(p,p.zyx+31.32); return fract((p.x+p.y)*p.z); }
    float n3(float3 p){ float3 i=floor(p), f=fract(p); f=f*f*f*(f*(f*6-15)+10); float2 e=float2(0,1);
      return mix(mix(mix(h31(i),h31(i+e.yxx),f.x),mix(h31(i+e.xyx),h31(i+e.yyx),f.x),f.y),mix(mix(h31(i+e.xxy),h31(i+e.yxy),f.x),mix(h31(i+e.xyy),h31(i+e.yyy),f.x),f.y),f.z); }
    float fbm3(float3 p,int n){ float s=0,a=.5; for(int i=0;i<n;i++){ s+=a*n3(p); p=p.yzx*2.03+11.7; a*=.5; } return s; }
    // How far black fire reaches: v > .5 is burning. y is height over the root, tall the reach of an average tongue.
    float tongues(float2 p, float y, float tall, float T, float seed, thread float& detail){ float h=max(y,0.)/max(tall,.02); detail=.5; if(h>2.3) return -1; // above every tongue
      float2 sway=float2(fbm(float2(p.x*2.3+seed,y*2.0-T*.9),3)-.47,fbm(float2(p.x*3.1-seed,y*2.6-T*1.3+9.),3)-.47); float x=p.x+sway.x*(.10+.22*h)*(.35+.65*saturate(h));
      float a=fbm(float2(x*5.2+seed,y*1.25-T*1.05),3), b=fbm(float2(x*13.+seed*3.,y*2.9-T*2.1)+sway*3.,4), c=fbm(float2(x*31.,y*7.5-T*3.6)+sway*6.,3); detail=b*.6+c*.5;
      float n=(a-.44)*2.3+(b-.47)*1.25+(c-.44)*.42; return .5+n*(.35+.75*saturate(h*1.3))+.46-.62*h-.16*h*h; }
    // Black flames as height fields (r behind the person, g in front); edges are cut at full resolution later.
    fragment float4 blackFireFS(FS in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> soft [[texture(0)]]){
      float2 p=(in.uv-float2(.5,0))*float2(ASPECT,1); float A=u.power.x, T=u.power.y, side=abs(p.x)/(ASPECT*.5), d1, d2, d3;
      float back=tongues(p,p.y,A*(.34+.42*side*side),T,3.1,d1)-(1-saturate(A*3.));
      // fire climbing off the shoulders and head
      float wob=(d1-.5)*.10; float s=0; for(int i=0;i<=5;i++) s=max(s,soft.sample(smp,in.uv-float2(wob*i*.35,.034*i)).r*(1-.13*i));
      float up=s<.02?-1.:tongues(p,(1-s)*.36,.20*A+.02,T*1.1,8.4,d3)-(1-saturate(A*2.))-smoothstep(.12,.0,s); if(up>back){ back=up; d1=d3; }
      float front=tongues(p*float2(1.15,1),p.y+.02,A*(.10+.22*pow(side,2.2)),T*1.12,17.7,d2)-(1-saturate(A*3.));
      return float4(back,front,d1,d2); }
    // Fireball: glowing gas marched front to back. Hot core, cooler folds, tongues torn off the top.
    fragment float4 fireballFS(FS in [[stage_in]], constant U& u [[buffer(0)]]){
      float2 q=(in.uv*float2(ASPECT,1)-u.ball.xy)/max(u.ball.z,.001); float T=u.ball.w, P=u.power.z; float3 c=0; float a=0;
      if(abs(q.x)<1.9&&q.y>-1.5&&q.y<3.2){ const int N=28; float dz=2.6/N, jit=hash(in.uv*911.+fract(T)*17.);
        for(int i=0;i<N&&a<.98;i++){ float z=1.3-(i+jit*.7)*dz; float3 x=float3(q,z); float up=max(0.,x.y); 
          float bend=(n3(float3(x.y*1.3-T*2.2,4.,T*.4))-.5)*.75*up; float3 w=float3((x.x+bend)*(1+.42*up),x.y>0?x.y*.50:x.y,x.z*(1+.42*up)); float r=length(w); if(r>1.35) continue;
          float an=T*1.9+2.6*(1-r); float3 k=float3(cos(an)*x.x+sin(an)*x.z,x.y,-sin(an)*x.x+cos(an)*x.z); k=mix(float3(x.x+bend,x.y,x.z),k,smoothstep(1.05,.3,r)*.8);
          float3 m=float3(k.x,k.y*.72,k.z)*2.1-float3(0,T*2.6,0); m+=1.5*(float3(n3(m*.9+3),n3(m*.9+17),n3(m*.9+31))-.5); float n=fbm3(m*1.35,4); 
          float d=saturate((1.02-r+(n-.50)*mix(.5,2.1,smoothstep(.35,1.1,r)))*2.6); d*=smoothstep(1.35,1.08,r)*smoothstep(1.9,1.6,abs(q.x)); if(d<=0) continue;
          float fold=1-abs(2*fbm3(m*2.3+5,2)-.75)*1.7; float heat=saturate(.95-r*.78+(n-.46)*1.7+(fold-.62)*.42-.05*up)*smoothstep(0.,.35,d);
          float3 e=float3(1.05,.10,.008)*smoothstep(.02,.38,heat)+float3(1.05,.52,.035)*smoothstep(.34,.70,heat)+float3(.75,.95,.50)*smoothstep(.66,1.05,heat);
          float s=1-exp(-d*dz*(2.2+3.2*n)*2.1); c+=(1-a)*s*e*1.12; a+=(1-a)*s; } }
      // sparks thrown upwards
      for(int i=0;i<26;i++){ float id=i, life=.7+.7*hash(float2(id,2.1)), ph=T/life+hash(float2(id,7.7)); float k=fract(ph), g=floor(ph); float2 r=float2(hash(float2(id,g)),hash(float2(g,id+3.)))-.5;
        float2 at=float2(r.x*1.3+sin(k*7+id)*.16*k+r.x*1.2*k,-.2+r.y+k*(2.2+1.6*r.y)); float2 v=normalize(float2(r.x*1.2+cos(k*7+id)*.5,2.4)); float2 d=q-at; float al=dot(d,v), ac=dot(d,float2(-v.y,v.x)); float sz=.020*(1-k)+.005;
        c+=float3(3.2,1.25,.28)*exp(-(ac*ac)/(sz*sz)-(al*al)/(sz*sz*9))*(1-k)*smoothstep(0.,.08,k); }
      return float4(c,a)*smoothstep(0.,.25,P); }
    // Itachi's Mangekyo: three curved blades around a red centre
    float3 mangekyo(float2 q, float spin, float glow){ float r=length(q), a=atan2(q.y,q.x)+spin; float3 c=mix(float3(.98,.05,.03),float3(.52,.0,.012),smoothstep(.15,1.,r)); c*=.88+.20*vnoise(float2(a*9,r*2.));
      float twist=a+1.55*pow(saturate((r-.12)/.8),.8), w=abs(fract(twist/2.0943951)-.5)*2.; float arm=mix(.80,.04,smoothstep(.16,.86,r)); float aa=.05/max(r,.12); float k=smoothstep(1-arm-aa,1-arm+aa,w)*smoothstep(.93,.87,r)*smoothstep(.17,.21,r);
      float disc=smoothstep(.36,.32,r)*smoothstep(.17,.21,r); k=max(k,disc); c=mix(c,float3(.012,0,0),k); c=mix(c,float3(.02,0,0),smoothstep(.86,.97,r)); return c*(1+glow*.7)+.26*smoothstep(.24,.10,length(q-float2(-.36,.42))); }
    // The eyes again, at the zoomed-in resolution
    float3 sharpEyes(float3 c, float2 p, constant U& u){ float K=smoothstep(.2,.7,u.headR.z); for(int i=0;i<2;i++){ float4 E=i==0?u.eyeL:u.eyeR, Es=i==0?u.eyeLs:u.eyeRs; if(E.z<=0) continue; float2 e=rot(p-E.xy,E.w)/E.z; if(abs(e.x)>1.2||abs(e.y)>1.2) continue;
        float in_=eyeShape(e,Es)*smoothstep(.10,.25,Es.x+Es.y)*K, r; float2 iq=(e-Es.zw)/.47; r=length(iq); float M=u.spell.w; float pulse=exp(-pow((M-.5)*5.,2.)); iq*=1+.25*pulse; 
        float3 white=mix(c,float3(lum(c))*float3(1.,.86,.84),.6); white=mix(white,float3(.60,.52,.51)*(.45+.6*u.skin.z),smoothstep(1.55,1.25,r)*.92); c=mix(c,white,in_*smoothstep(.95,1.1,r)); float3 s=mix(sharingan(iq,u.env2.z,.45,float3(0)),mangekyo(iq,u.env2.z*.6+u.time.y*.5,.45),smoothstep(.35,.65,M));
        float lid=smoothstep(-.02,.24,Es.x*pow(saturate(1-e.x*e.x),.75)-e.y); s*=.5+.5*lid; s+=float3(1.,.25,.15)*pulse*.8; c=mix(c,s,in_*(1-smoothstep(.95,1.02,r))); } return c; }
    float moonMarks(float2 q, float spin){ float r=length(q), k=smoothstep(.016,.004,abs(r-.60)); k=max(k,smoothstep(.17,.155,r)); for(int i=0;i<3;i++){ float2 z=rot(q,spin+i*2.0943951); k=max(k,smoothstep(.125,.110,length(z-float2(.60,0)))); float an=atan2(z.y,z.x), tl=saturate(an/.85); if(an>0&&an<.85) k=max(k,1-smoothstep(.10*(1-tl),.10*(1-tl)+.018,abs(r-.60-.17*tl))); } return k; }
    float3 burn(float3 c, float v, float n, float aa){ // one layer of black fire over c
      float e=.5, body=smoothstep(e-aa,e+aa,v), halo=smoothstep(e-.42,e,v)*(1-body), rim=smoothstep(e-.01,e+.02,v)*smoothstep(e+.10,e+.015,v), veil=smoothstep(e+.08,e+.22,v)*smoothstep(e+.75,e+.25,v);
      c=mix(c,c*float3(.34,.14,.22),halo*.8)+float3(.26,.012,.075)*halo*halo*.45;
      float hot=smoothstep(.36,.68,n); float3 k=float3(.006,.003,.009)+float3(.085,.007,.040)*veil*smoothstep(.46,.72,n)+(float3(.55,.025,.13)+float3(.42,.22,.26)*hot*hot)*rim*(.12+.88*hot); return mix(c,k,body*.99); }
    fragment float4 powerFS(FS in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> scene [[texture(0)]], texture2d<float> mask [[texture(1)]], texture2d<float> black [[texture(2)]], texture2d<float> fire [[texture(3)]], texture2d<float> sky [[texture(4)]]){
      float2 uv=u.view.xy+(in.uv-.5)*u.view.z, p=uv*float2(ASPECT,1); float A=u.power.x, P=u.power.z, T=u.time.y; float2 at=uv; float2 q=(p-u.ball.xy)/max(u.ball.z,.001);
      if(P>.001){ float hot=P*exp(-q.x*q.x*.55)*smoothstep(-.8,.6,q.y)*smoothstep(5.,1.,q.y); at+=hot*.0050*(float2(vnoise(p*34.-float2(0,T*7.)),vnoise(p*34.+float2(9,-T*7.)))-.5); } // hot air shimmers
      float3 c=scene.sample(smp,at).rgb; float m=smoothstep(.25,.75,mask.sample(smp,at).r); float Z=u.spell.z;
      if(Z>.001){ if(u.view.w>.01){ float3 b=0; float j=hash(in.uv*713.); for(int i=0;i<14;i++) b+=scene.sample(smp,u.view.xy+(at-u.view.xy)*(1-.021*(i+j)*u.view.w)).rgb; c=b/14.; } // rushing in
        else { float2 o=float2(.0011,0); float3 b=(scene.sample(smp,at+o).rgb+scene.sample(smp,at-o).rgb+scene.sample(smp,at+o.yx*1.78).rgb+scene.sample(smp,at-o.yx*1.78).rgb)*.25; c+=(c-b)*.55*Z; } }
      if(u.spell.x>.001){ float R=u.spell.x; float2 o=u.headR.z>.1?u.head.xy:float2(ASPECT*.5,.6); float d=length(p-o)+.07*(fbm((p-o)*5.+T*.6,4)-.47); float w=smoothstep(R,R-.035,d), band=exp(-abs(d-R)*20.);
        float2 mc=float2(.5,.63); float3 s=sky.sample(smp,mc+(uv-mc)/1.5).rgb; float2 mq=(p-float2(ASPECT*.5,.63))/(.315*1.5); float marks=length(mq)<1.?moonMarks(mq,-u.spell.y*.55)*smoothstep(1.6,3.,u.spell.y):0.; s=mix(s,float3(.05,.0,.006),marks*.86);
        float g=lum(c), l1=mask.sample(smp,uv+float2(.006,0)).r, l2=mask.sample(smp,uv-float2(.006,0)).r, l3=mask.sample(smp,uv+float2(0,.010)).r; float rim=saturate(m*3-l1-l2-l3), wide=0; for(int i=1;i<=6;i++) wide+=saturate(m-mask.sample(smp,uv+float2(0,.008*i)).r)*(1-i/7.)*.28;
        float3 me=mix(c,float3(g)*float3(1.05,.50,.46),.62*(1-smoothstep(.12,.40,c.r-max(c.g,c.b)*1.5))); me=me*(.40+.75*smoothstep(.0,.75,g))+float3(1.,.17,.08)*(rim*.85+wide*.35);
        me=mix(me,c,.55*exp(-pow(length((p-o)*float2(.8,1.5))/max(u.head.z*1.1,.01),2.))); c=mix(c,mix(s,me,m),w); c=mix(c,1-c,saturate(band*1.1)*.85)+float3(1.,.10,.05)*band*.75; c*=1-.45*w*smoothstep(.45,1.1,length((uv-.5)*float2(1.3,1.1))); }
      if(Z>.001){ c=sharpEyes(c,p,u); float2 v=(in.uv-.5)*float2(ASPECT,1); float g=lum(c); float ex=0; for(int i=0;i<2;i++){ float4 E=i==0?u.eyeL:u.eyeR; if(E.z>0){ float2 e=(p-E.xy)/E.z; ex+=exp(-dot(e,e)*.45); } } ex=saturate(ex)*u.headR.z;
        float3 cold=mix(float3(g),c,.45)*float3(.62,.40,.42); c=mix(c,mix(cold,c,ex),Z*.85); c+=float3(1.,.04,.02)*ex*(1-saturate(lum(c)*1.5))*.10*Z; c+=float3(1.,.12,.08)*exp(-pow((u.spell.w-.5)*6.,2.))*.22*Z*step(.01,u.spell.w)*step(u.spell.w,.99);
        c*=1-.75*Z*smoothstep(.45,1.05,length(v*float2(.9,1.25))); float bar=.115*smoothstep(.2,1.,Z); c*=smoothstep(bar-.002,bar+.002,min(in.uv.y,1-in.uv.y)); }
      if(A>.001){ float4 b=black.sample(smp,uv); float d=saturate(A*1.6); float g=lum(c);
        float3 bg=mix(c,float3(.62,.055,.095)*pow(g,1.25)+float3(.022,.0,.006),.86*d), me=mix(c,c*float3(.80,.55,.62),d);
        float edge=saturate(m*3-mask.sample(smp,uv+float2(.004,0)).r-mask.sample(smp,uv-float2(.004,0)).r-mask.sample(smp,uv+float2(0,.007)).r); me+=float3(.75,.06,.20)*edge*d*.55;
        float aa=fwidth(b.r)*.75+.008; bg=burn(bg,b.r,b.b,min(aa,.06)); c=mix(bg,me,m);
        float glow=0; if(u.flags.y*u.headR.z>.1) for(int i=0;i<2;i++){ float4 E=i==0?u.eyeL:u.eyeR, Es=i==0?u.eyeLs:u.eyeRs; if(E.z>0){ float2 e=(p-E.xy)/E.z; float iris=smoothstep(.35,.75,length(e)); glow+=(exp(-dot(e,e)*.6)*.34*iris+exp(-abs(e.y)*9.-abs(e.x)*.6)*.30*iris)*smoothstep(.1,.25,Es.x+Es.y); } } c+=float3(1.,.04,.03)*glow*d;
        c=burn(c,b.g,b.a,min(fwidth(b.g)*.75+.008,.06));
        for(int i=0;i<40;i++){ float id=i, sp=.10+.16*hash(float2(id,1.7)), ph=T*sp+hash(float2(id,5.3)); float k=fract(ph), g2=floor(ph); float2 a=float2(hash(float2(id,g2+.5))*ASPECT+.05*sin(k*9+id),k*1.1-.05); float z=.0012+.0026*hash(float2(id,8.8)); float l=length((p-a)*float2(1,.7)); c=mix(c,i%3?float3(.01,.004,.01):float3(.95,.12,.25),smoothstep(z,z*.4,l)*(1-k)*d); }
        c*=1-.42*d*smoothstep(.35,1.05,length((uv-.5)*float2(1.25,1.1))); }
      if(P>.001){ float fl=P*(.86+.22*vnoise(float2(T*9,3))+.08*sin(T*31)); float r=length(q*float2(1,.86)-float2(0,.3)); 
        c*=1-.34*P; c+=c*float3(1.75,.62,.12)*fl*(1.25/(1+r*r*.42))*mix(.55,1.,m); c+=float3(1.,.27,.03)*fl*(exp(-r*1.5)*.34+exp(-r*.55)*.06);
        float4 f=fire.sample(smp,uv); c=c*(1-f.a*.96)+f.rgb; }
      if(P>.001||A>.001||u.spell.x>.001||Z>.001){ float3 o=max(c-.78,0.); c=min(c,.78)+.22*(1-exp(-o/.22)); }
      return float4(saturate(c),1); }

    // ---------- Kaneki powers: crimson shatter, Rinkaku kagune, RC claw and "1000 minus 7" kakugan ----------
    constant int PIECES=30;
    float2 pieceAt(int i, float2 o){ float a=i*2.39996+.7*hash(float2(i,4.2)), r=1.25*pow((i+.5)/PIECES,.75); return o+float2(cos(a)*r,sin(a)*r*.8); }
    // One ferocious Rinkaku kagune tentacle: glossy dark-obsidian armored scales with glowing neon-crimson RC-cell fissures.
    float4 rinkaku(float2 p, float2 root, float angle, float len, float baseW, float curve, float wave, float T, float seed){
      float2 d=p-root; float2 dir=float2(cos(angle),sin(angle)), nrm=float2(-dir.y,dir.x);
      float along=dot(d,dir), across=dot(d,nrm);
      float s=along/max(len,.001);
      if(s<-.08||s>1.08) return float4(0);
      float st=saturate(s);
      float bend=curve*st*st+wave*sin(st*4.6-T*2.7+seed)*pow(st,.85)+wave*.32*sin(st*8.5-T*4.1+seed*2.)*st;
      float off=across-bend;
      float w=baseW*(.64+.48*sin(min(1.,st*1.8)*1.57))*pow(saturate(1-pow(st,2.2)),.62)*smoothstep(-.04,.06,s);
      float ridge=1.+.13*sin(st*26.-T*3.2+seed*4.)*smoothstep(0.,.22,st);
      w*=ridge;
      float dist=abs(off)-w;
      float body=smoothstep(.0035,-.0035,dist)*step(0.,s)*step(s,1.);
      float halo=exp(-max(dist,0.)*19.)*smoothstep(-.04,.08,s)*smoothstep(1.06,.88,s);
      float nx=clamp(off/max(w,.001),-1.,1.), nz=sqrt(saturate(1-nx*nx));
      // Organic glossy obsidian-crimson Rinkaku scales + sinuous pulsing arterial veins (no artificial stripes)
      float organic=fbm(float2(st*9.-T*1.1+seed*3.,nx*2.6+st*2.),3);
      float scales=smoothstep(.30,.78,organic);
      float vein1=exp(-pow((nx-.26*sin(st*7.5-T*2.8+seed)-.14*(organic-.5))*6.5,2.))*(.55+.45*sin(st*10.-T*4.2+seed));
      float vein2=exp(-pow((nx+.28*cos(st*9.2-T*3.4+seed*2.))*8.0,2.))*.65;
      float spec=pow(saturate(nx*-.38+nz*.86),24.);
      float3 col=mix(float3(.026,.002,.006),float3(.36,.010,.022),nz*.68+.32*scales);
      col+=float3(1.,.07,.06)*((vein1+vein2)*1.05+pow(1-nz,2.2)*.90+smoothstep(.68,1.,st)*.55);
      col+=float3(1.,.76,.72)*spec*.70;
      float3 glowCol=float3(.95,.03,.06)*halo*.58;
      return float4(mix(glowCol,col,body),max(body,halo*.42)); }
    // Swirling Tokyo Ghoul obsidian & crimson mist sky + 4 Rinkaku kagune tentacles, at half resolution for speed.
    fragment float4 ghoulSkyFS(FS in [[stage_in]], constant U& u [[buffer(0)]]){
      float2 p=in.uv*float2(ASPECT,1), face=u.headR.z>.1?u.head.xy:float2(ASPECT*.5,.6), d=p-face-float2(0,-.04); float T=u.time.y, r=length(d), a=atan2(d.y,d.x);
      float burstK=(u.kaneki.y>=1.1&&u.kaneki.x>.5)?smoothstep(.0,.28,u.kaneki.y-1.1)*(1-smoothstep(.95,2.25,u.kaneki.y-1.1)):0.;
      float kg=max(u.kaneki.z,burstK);
      float sw=a+1.7/(r+.38)-T*.20; float2 w=float2(cos(sw),sin(sw))*r;
      float n=fbm(w*2.5+4.,4), n2=fbm(w*5.2+n*1.9-T*.06,3);
      float3 sky=mix(float3(.012,.003,.006),float3(.22,.012,.024),smoothstep(.28,.75,n));
      sky+=float3(.55,.025,.045)*pow(n2,2.6)*1.15;
      sky+=float3(.68,.035,.055)*exp(-abs(r-.50)*5.5)*(.25+.75*n);
      float reach=smoothstep(0.,.55,kg); float2 back=face+float2(0,-.34);
      const float ang[4]={2.38,.76,2.92,.22};
      const float crv[4]={-.28,.28,.22,-.22};
      const float wav[4]={.072,-.072,.088,-.088};
      const float lns[4]={.82,.82,.90,.90};
      const float sx[4]={-.10,.10,-.14,.14};
      for(int i=0;i<4;i++){
        float4 tn=rinkaku(p,back+float2(sx[i],i<2?.02:-.10),ang[i],lns[i]*reach,.056,crv[i],wav[i],T,float(i)*2.1+.7);
        sky=mix(sky,tn.rgb,tn.a*kg); }
      return float4(sky,n); }
    fragment float4 ghoulFS(FS in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> scene [[texture(0)]], texture2d<float> mask [[texture(1)]], texture2d<float> broken [[texture(2)]], texture2d<float> clouds [[texture(3)]]){
      float Z=u.claw.w;
      float2 uv=Z>.001?(u.view.xy+(in.uv-.5)*u.view.z):in.uv, p=uv*float2(ASPECT,1), at=uv;
      float T=u.time.y, B=smoothstep(0.,1.,u.claw.x), kg=u.kaneki.z, ct=u.kaneki.y;
      float2 face=u.headR.z>.1?u.head.xy:float2(ASPECT*.5,.6);
      float3 c=scene.sample(smp,at).rgb; float m=smoothstep(.25,.75,mask.sample(smp,at).r);
      if(Z>.001){ // "1000 minus 7" — dramatic camera rush into Kaneki's kakugan with noir & scarlet palette
        if(u.view.w>.01){ float3 b=0; float j=hash(in.uv*713.); for(int i=0;i<14;i++) b+=scene.sample(smp,u.view.xy+(at-u.view.xy)*(1-.021*(i+j)*u.view.w)).rgb; c=b/14.; }
        else { float2 o=float2(.0009,0); float3 b=(scene.sample(smp,at+o).rgb+scene.sample(smp,at-o).rgb+scene.sample(smp,at+o.yx*1.78).rgb+scene.sample(smp,at-o.yx*1.78).rgb)*.25; c=max(c+clamp(c-b,-.08,.08)*.45*Z,0.); }
        float g=max(lum(c),0.), redKeep=smoothstep(.08,.28,c.r-max(c.g,c.b)*1.15);
        float skinHere=smoothstep(.16,.34,g);
        float3 noir=mix(float3(pow(g,1.12))*.90,c,max(redKeep*.95,.16));
        noir=mix(noir,noir*float3(1.06,.92,.94),smoothstep(.2,.8,g));
        c=mix(c,noir,Z*.88);
        if(u.headR.z>.2&&u.eyeR.z>0){ float4 E=u.eyeR, Es=u.eyeRs; float2 e=rot(p-E.xy,E.w)/E.z;
          if(abs(e.x)<3.2&&abs(e.y)<3.2){
            float pulse=.5+.5*sin(T*5.5);
            float vn=ghoulVeins(e)*m*Z*skinHere;
            c=mix(c,float3(.62,.015,.035)+float3(.35,.02,.03)*pulse,vn*.88);
            c=kakugan(c,e,Es,1.15+.35*pulse,clamp(u.skin.z,.3,1.));
            c+=float3(1.,.04,.05)*(exp(-dot(e,e)*1.1)*.42+exp(-abs(e.y)*6.5-abs(e.x)*.35)*.50)*Z*smoothstep(.10,.22,Es.x+Es.y); } }
        // drifting crimson spider-lily embers during the close-up
        for(int i=0;i<18;i++){ float id=i+40, h1=hash(float2(id,1.7)), h2=hash(float2(id,5.9));
          float k=fract(T*(.18+.16*h1)+h2); float2 pt=float2(fract(h1+k*.18+.04*sin(k*8.+id))*ASPECT,1.08-k*1.16);
          float2 d=rot(p-pt,k*5.+id); float sz=.0028+.0035*h2; float dd=length(d*float2(1.,3.8));
          c=mix(c,float3(.95,.05,.09),smoothstep(sz,sz*.3,dd)*(1-k*.5)*Z*.82); }
        float2 v=(in.uv-.5)*float2(ASPECT,1);
        c*=1-.72*Z*smoothstep(.45,1.05,length(v*float2(.9,1.25)));
        float bar=.115*smoothstep(.2,1.,Z); c*=smoothstep(bar-.002,bar+.002,min(in.uv.y,1-in.uv.y)); }
      if(kg>.001){ // Unleash Rinkaku Kagune: dark crimson world + 4 writhing crimson tentacles + spider lily petals
        float2 d=p-face-float2(0,-.05); float r=length(d);
        float open=kg>.92?1.:smoothstep(kg*2.35,kg*2.35-.38,r+.24*(fbm(d*4.+T*.2,3)-.47));
        float3 sky=clouds.sample(smp,uv).rgb;
        float3 me=mix(c,c*float3(1.04,.86,.88),.55);
        float l1=mask.sample(smp,uv+float2(.005,0)).r, l2=mask.sample(smp,uv-float2(.005,0)).r, l3=mask.sample(smp,uv+float2(0,.008)).r;
        me+=float3(.95,.06,.10)*saturate(m*3-l1-l2-l3)*.85;
        c=mix(c,mix(sky,me,m),open);
        c+=float3(.95,.05,.08)*exp(-abs(r-kg*2.35+.16)*18.)*(1-smoothstep(.85,1.,kg))*.65;
        // glowing Kakugan flare during Kagune
        if(u.headR.z>.1&&u.eyeR.z>0){ float2 e=(p-u.eyeR.xy)/u.eyeR.z;
          c+=float3(1.,.04,.05)*(exp(-dot(e,e)*.75)*.38+exp(-abs(e.y)*7.5-abs(e.x)*.45)*.35)*kg*smoothstep(.1,.25,u.eyeRs.x+u.eyeRs.y); }
        // drifting crimson spider-lily petals and wisps (curved thin petals keeping the face clear)
        for(int i=0;i<18;i++){ float id=i, h1=hash(float2(id,2.3)), h2=hash(float2(id,8.1)), h3=hash(float2(id,5.7));
          float an=T*(.32+.30*h1)+id*2.4, R=(.42+.56*h2)*(.4+.6*kg);
          float3 k=float3(cos(an)*R,(h3-.5)*.78+sin(an*1.3)*.12,sin(an));
          float near_=k.z*.5+.5; float2 e=rot(p-face-k.xy,an*1.8+id*3.);
          float z=(.007+.013*h1)*(.55+.65*near_); float dd=length(float2(e.x/(z*.24),e.y/z));
          float faceClear=smoothstep(.16,.34,length(p-face));
          float sh=smoothstep(1.08,.80,dd)*kg*(k.z<0?1-m:faceClear);
          if(sh>.001){ float3 pet=mix(float3(.48,.012,.03),float3(1.,.12,.14),.5+.5*sin(an*3.+id)); c=mix(c,pet,sh*.88); } }
        c*=1-.38*kg*smoothstep(.45,1.1,length((uv-.5)*float2(1.3,1.1))); }
      if(B>.001){ // Open palm: crimson Rinkaku kagune claw rising from the hand
        float bs=max(u.claw.z,.01), lean=u.claw.y;
        float2 dir=float2(sin(lean),cos(lean)), nrm=float2(dir.y,-dir.x);
        float2 root=u.ball.xy+dir*bs*.95+float2(0,.005*sin(T*2.0));
        float len=min(bs*3.8,max(bs*1.2,(.97-root.y)/max(dir.y,.3)))*B;
        float2 bl=float2(dot(p-root,nrm),dot(p-root,dir));
        float s=bl.y/max(len,.001);
        float sway=bs*.22*sin(s*5.2-T*3.2)*pow(saturate(s),.9)+bs*.12*s*s;
        float off=bl.x-sway;
        float jag=.016*bs*(abs(fract(s*8.-T*.5)-.5)-.25)*4.;
        float half_=bs*(.14+.11*smoothstep(0.,.18,s))*sqrt(saturate(1-pow(saturate(s),2.8)))*smoothstep(-.02,.06,s)+jag*step(0.,s)*step(s,.92);
        float inB=smoothstep(.0016,-.0016,abs(off)-half_)*step(0.,s)*step(s,1.);
        float nx=clamp(off/max(half_,.0005),-1.,1.), nz=sqrt(saturate(1-nx*nx));
        float scales=.5+.5*sin(s*28.-T*3.5+abs(nx)*3.);
        float vein=exp(-pow((nx-.22*sin(s*10.-T*4.))*5.5,2.))*(.5+.5*sin(s*14.-T*5.));
        float3 k=mix(float3(.06,.004,.010),float3(.48,.016,.028),nz*.7+.3*scales);
        k+=float3(1.,.08,.07)*(vein*1.1+pow(1-nz,2.2)*.75+smoothstep(.70,1.,s)*.45);
        k+=float3(1.,.65,.60)*pow(saturate(nx*-.3+nz*.9),20.)*.45;
        c=mix(c,k,inB*.97);
        float al=clamp(bl.y,0.,len), dist=length(float2(off,bl.y-al));
        float gl=exp(-max(dist-half_,0.)/bs*3.2)*(1-inB);
        c+=float3(.95,.04,.07)*gl*.55*B*(.88+.12*sin(T*2.8));
        c+=c*float3(.95,.12,.14)*exp(-length(p-u.ball.xy)/bs*.48)*.55*B;
        // crimson RC-cell wisps orbiting the palm
        for(int i=0;i<9;i++){ float an=T*1.8+i*.698, R=bs*.62; float2 e=bl-float2(cos(an)*R,sin(an)*R*.24+bs*.05); e=rot(e,cos(an)*.9); float z=bs*(.13+.05*sin(an+3.14)), dd=abs(e.x)/(z*.42)+abs(e.y)/z; float sh=smoothstep(1.08,.92,dd)*B; if(sin(an)>0) sh*=1-inB; c=mix(c,mix(float3(.42,.01,.03),float3(1.,.14,.16),e.x>0?.85:.25),sh*.92); } }
      if(ct>=0.){ const float BR=1.1; float2 o=face;
        bool toKaneki=(ct<BR)?(u.kaneki.x<.5):(u.kaneki.x>.5);
        if(ct<BR){ // Phase 1: anime knuckle-crack impact frame, Tokyo Ghoul noir drain, chromatic split & crimson lightning cracks
          float shake=(.003+.009*pow(ct/BR,2.))*(toKaneki?1.:.55);
          float2 jit=float2(sin(ct*95.),cos(ct*113.))*shake;
          float2 pSh=p+jit; float2 uvSh=uv+jit/float2(ASPECT,1);
          float distO=length(pSh-o);
          // Split-second sakuga anime impact shockwave ring right after the knuckle crack (0.0 - 0.20 s)
          float ring=toKaneki?exp(-pow((distO-ct*8.5)*14.,2.))*smoothstep(.26,.04,ct):0.;
          float2 w=pSh+.012*(float2(vnoise(pSh*22.),vnoise(pSh*22.+9.))-.5);
          float d1=9,d2=9; int a1=0,a2=0;
          for(int i=0;i<PIECES;i++){ float2 k=w-pieceAt(i,o); float d=dot(k,k); if(d<d1){ d2=d1; a2=a1; d1=d; a1=i; } else if(d<d2){ d2=d; a2=i; } }
          float e=(d2-d1)/(2*max(distance(pieceAt(a1,o),pieceAt(a2,o)),.001));
          float grow=2.0*pow(ct/BR,1.55), on=smoothstep(grow,grow-.14,distO+.11*vnoise(pSh*7.));
          float2 sh=(float2(hash(float2(a1,1.)),hash(float2(a1,2.)))-.5)*.026*on*(ct/BR);
          float2 baseUV=uvSh+sh+normalize(pSh-o+1e-4)*ring*.025;
          float chr=(.002+.008*pow(ct/BR,2.))*(toKaneki?1.:.5);
          float3 sRGB=float3(scene.sample(smp,baseUV+float2(chr,0)).r,scene.sample(smp,baseUV).g,scene.sample(smp,baseUV-float2(chr,0)).b);
          float gL=max(lum(sRGB),0.);
          // Drain into stark Tokyo Ghoul black-and-white noir with vivid crimson kept alive
          float redKeep=smoothstep(.08,.25,sRGB.r-max(sRGB.g,sRGB.b)*1.15);
          float3 noir=mix(float3(pow(gL,1.25))*.78,sRGB,max(redKeep,.12));
          c=mix(sRGB,noir,smoothstep(.04,.65,ct/BR)*(toKaneki?.90:.65));
          // High-contrast anime manga impact flash on the crack moment
          float impact=toKaneki?exp(-pow((ct-.055)/.042,2.)):0.;
          c=mix(c,mix(float3(1)-float3(step(.42,gL)),float3(1.,.08,.10),.35),impact*.72);
          float front=exp(-abs(distO-grow)*9.);
          float3 crackCol=toKaneki?float3(1.,.06,.10):float3(.78,.04,.07);
          c+=on*(float3(1.,.94,.94)*smoothstep(.0036,.0008,e)*.92+crackCol*exp(-e*65.)*(.30+1.35*front+.55*(ct/BR)));
          c+=float3(1.,.12,.16)*ring*.95;
          if(toKaneki){ // crimson spider-lily petals starting to whip upward before the shatter
            for(int i=0;i<16;i++){ float id=i+60, h1=hash(float2(id,2.7)), h2=hash(float2(id,9.1));
              float2 pt=float2(h1*ASPECT+.06*sin(ct*9.+id),fract(h2+ct*(.75+.6*h1))*1.1-.05);
              float2 dp=rot(p-pt,ct*6.+id); float sz=.0035+.0045*h2;
              c=mix(c,float3(.95,.05,.10),smoothstep(sz,sz*.3,length(dp*float2(1.,3.5)))*smoothstep(.15,.75,ct)*.85); } } }
        else { // Phase 2: explosive Unravel shatter, anime radial speed lines, flaring Kagune wisps & Kakugan streak
          float k=ct-BR; float3 under=c;
          if(toKaneki){
            // Brief crimson Kagune tendrils & dark crimson aura flaring behind Kaneki right as the glass explodes
            float kFlare=smoothstep(.0,.22,k)*(1-smoothstep(.95,2.25,k));
            if(kFlare>.001){
              float3 sky=clouds.sample(smp,uv).rgb;
              float l1=mask.sample(smp,uv+float2(.005,0)).r, l2=mask.sample(smp,uv-float2(.005,0)).r, l3=mask.sample(smp,uv+float2(0,.008)).r;
              float3 rimMe=under+float3(1.,.06,.10)*saturate(m*3-l1-l2-l3)*kFlare*1.1;
              under=mix(under,mix(sky,rimMe,m),kFlare*.88); }
            // Dramatic anime radial speed lines around the frame edges on the burst
            float speedFade=exp(-k*2.3);
            if(speedFade>.02){ float2 dp=p-o; float ang=atan2(dp.y,dp.x), rad=length(dp);
              float lines=pow(vnoise(float2(ang*44.,1.7)),3.)*smoothstep(.28,.95,rad)*speedFade;
              under+=float3(1.,.18,.20)*lines*.85; }
            // Blazing scarlet light streak across Kaneki's left Kakugan eye as he is revealed
            if(u.headR.z>.1&&u.eyeR.z>0){ float2 e=(p-u.eyeR.xy)/u.eyeR.z; float streak=exp(-abs(e.y)*6.5-abs(e.x)*.24)*smoothstep(.0,.18,k)*(1-smoothstep(.75,1.85,k));
              under+=float3(1.,.08,.09)*(streak*.95+exp(-dot(e,e)*1.0)*streak*.6); }
            // Expanding crimson shockwave halo at impact
            float burstRing=exp(-pow((length(p-o)-k*4.2)*10.,2.))*exp(-k*4.5);
            under+=float3(1.,.14,.18)*burstRing*.95; }
          c=under*(1+.16*exp(-k*3.2))+float3(.65,.04,.07)*exp(-k*4.8)*.55;
          for(int i=PIECES-1;i>=0;i--){ float id=i, h1=hash(float2(id,3.1)), h2=hash(float2(id,6.7)); float2 at0=pieceAt(i,o), away=at0-o; float t=max(0.,k-.08*length(away)-.04*h1); float2 mv=away*(1.75*t+1.9*t*t)+float2((h1-.5)*.40*t,.22*t-1.10*t*t); float z=1+(.42+1.25*h2)*t; float a=(h1-.5)*3.8*t; float fl=cos((1.4+3.8*h2)*t); fl=abs(fl)<.12?(fl<0?-.12:.12):fl; float fade=1-smoothstep(1.00,1.70,t); if(fade<=0.) continue;
            float2 q=rot(p-at0-mv,a)/z; if(length(q)>.95) continue; q.x/=fl; q+=at0; float2 w=q+.012*(float2(vnoise(q*22.),vnoise(q*22.+9.))-.5); float2 d0=w-at0; float mine=dot(d0,d0), e=9; bool out_=false; for(int j=0;j<PIECES;j++){ if(j==i) continue; float2 sj=pieceAt(j,o), kk=w-sj; float gap_=(dot(kk,kk)-mine)/(2*distance(sj,at0)); if(gap_<0.){ out_=true; break; } e=min(e,gap_); }
            float2 quv=q/float2(ASPECT,1); if(out_||any(quv<0.)||any(quv>1.)) continue; float3 g=broken.sample(smp,quv).rgb*(.52+.48*abs(fl)); float glint=pow(saturate(1-abs(fl-.72)*3.),3.)*smoothstep(.0,.14,t); g=mix(g,g*float3(.90,.42,.46)+float3(.08,.008,.015),smoothstep(0.,.45,t)); g+=float3(1.,.26,.28)*(glint*.52+smoothstep(.007,.001,e)*.85+exp(-e*55.)*.24); c=mix(c,g,fade*.97); }
          // Swirling crimson Higanbana petals & embers bursting across the screen
          for(int i=0;i<44;i++){ float id=i+100, h1=hash(float2(id,1.9)), h2=hash(float2(id,7.3)); float a=h1*6.283; float2 v=float2(cos(a),sin(a))*(.32+1.15*h2); float2 g=o+v*(.14+k*1.05)+float2(.12*k,-.45*k*k); float z=.0020+.0038*h2; float2 d=rot(p-g,a+k*6.5); float dd=length(float2(d.x/z,d.y/(z*3.2))); c=mix(c,toKaneki?float3(1.,.08,.12):float3(.05,.01,.02)+float3(.9,.08,.08)*float(i%2),smoothstep(1.1,.4,dd)*(1-smoothstep(.9,2.1,k))*.92); } } }
      float3 ov=max(c-.80,0.); c=min(c,.80)+.20*(1-exp(-ov/.20)); return float4(saturate(c),1); }

    // ---------- final composite ----------
    fragment float4 finalFS(FS in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> dressed [[texture(0)]], texture2d<float> mask [[texture(1)]], texture2d<float> bgT [[texture(2)]],
       texture2d<float> back [[texture(3)]], texture2d<float> front [[texture(4)]], texture2d<float> near [[texture(5)]], texture2d<float> soft [[texture(6)]]){
      float2 uv=in.uv, p=(uv-.5)*float2(ASPECT,1); float T=u.time.y; float gen=u.env.x, smoke=u.env.y, mixB=u.env.z;
      float3 D=dressed.sample(smp,uv).rgb; float m=u.flags.w>1.5?0.:saturate(mask.sample(smp,uv).r); float3 bg=bgT.sample(smp,uv).rgb; 
      if(u.flags.x>.5) { float l=lum(bg); float3 g=float3(.95,.10,.07)*pow(l,1.35)*1.05+float3(.035,.0,.006); bg=mix(bg,g,gen*.88); }
      float3 c=mix(bg,D,mixB);
      float4 b=back.sample(smp,uv); c=c*(1-b.a)+b.rgb;
      float s=soft.sample(smp,uv).r; float2 fl=0; float n=0; bool smoky=smoke>.001&&s>.02, forming=mixB<1&&m>.001; 
      if(smoky||forming) fl=float2(fbm(p*2.6+float2(T*.22,-T*.5),4),fbm(p*2.6+float2(4.-T*.2,T*.33),4)); if(smoky) n=fbm(p*float2(4.2,3.4)+fl*2.1+float2(0,-T*.75),5);
      float sm=smoothstep(.36,.80,n+.42*s-.14)*smoothstep(.02,.42,s)*smoke; c=mix(c,float3(.012,.008,.012)+u.light.rgb*.05*n,saturate(sm));
      // the body knits together from feathers, bottom to top, with a glowing edge
      float2 fq=p*float2(9,15); float fn=forming?fbm(fq+fl*1.5,4)*.62+fbm(p*31.,2)*.22:0.; float thr=u.time.z*1.55-(uv.y*.62+fn*.88)+.02; float vis=smoothstep(0.,.05,thr)*m; float rimE=smoothstep(-.015,.03,thr)*smoothstep(.17,.03,thr)*m*u.env2.y;
      float light=u.time.w; float ml=mask.sample(smp,uv+float2(0,.012)).r, mr=mask.sample(smp,uv+float2(.008,.004)).r, m3=mask.sample(smp,uv+float2(-.008,.004)).r; float rim=saturate(m*3-ml-mr-m3)*(1-light); 
      float3 dark=D*float3(.10,.045,.05)+u.light.rgb*rim*.55; float3 P=mix(dark,D,light); 
      // keep the eyes burning in the silhouette
      float2 pp=uv*float2(ASPECT,1); float eg=0; if(u.flags.y*u.headR.z>.1){ for(int i=0;i<2;i++){ float4 E=i==0?u.eyeL:u.eyeR; if(E.z>0){ float2 e=(pp-E.xy)/E.z; eg+=exp(-dot(e,e)*2.2)*.9+exp(-abs(e.y)*7-abs(e.x)*.75)*.35; } } } P=mix(P,D,saturate(eg)*(1-light)*u.env.w); 
      float show=mix(vis,1.,mixB*step(1.,mixB)); c=mix(c,P,show*(mixB<1?1.:0.)); c+=float3(1.,.05,.02)*eg*u.env.w*(1-light)*.55*vis; if(rimE>.001) c+=float3(1.,.16,.05)*rimE*(.35+.9*fbm(p*40,2));
      float4 f=front.sample(smp,uv); float shd=front.sample(smp,uv+float2(.006,.014)).a; c*=1-.35*shd*(1-f.a)*m*max(vis,step(1.,mixB)); c=c*(1-f.a)+f.rgb; float4 nr=near.sample(smp,uv); c=c*(1-nr.a)+nr.rgb;
      float v=dot(p,p); c*=1-u.env2.x*smoothstep(.12,1.05,v)*.85; c+=(hash(uv*float2(1920,1080)+fract(T)*91.)-.5)*.022*u.env2.x; return float4(saturate(c),1); }
    """
