let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;
    constant float ASPECT = 1.77777778, CAM = 3.2;
    struct Vtx { float4 pos, nrm, uv; };
    struct Inst { float4 pos, fwd, up, misc; };           // pos.w scale, fwd.w flap phase, up.w flap strength, misc: alpha, seed, isFeather, -
    struct U { float4 time, env, env2, flags, head, headR, eyeL, eyeR, eyeLs, eyeRs, skin, light; };
    // time: t, clock, reveal, bodyLight | env: genjutsu, smoke, bgMix, eyeGlow | env2: vignette, ember, spin, layer | flags: hasPlate, costume, hasMask, intro
    // head: centre xy (frame heights, y up), scale, roll | headR: yaw, pitch, confidence, body roll | eye: centre xy, half width, angle | eyes: open up, open down, iris xy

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
    float3 sharingan(float2 q, float spin, float glow, float3 live){ // q: iris units
      float r=length(q); float3 c=mix(float3(.95,.05,.03),float3(.50,.0,.01),smoothstep(.15,1.,r)); c*=.86+.22*vnoise(float2(atan2(q.y,q.x)*9,r*2.));
      c=mix(c,float3(.03,0,0),smoothstep(.80,.98,r)); c=mix(c,float3(.05,0,0),smoothstep(.045,.0,abs(r-.60))*.65); float k=1-smoothstep(.20,.26,r);
      for(int i=0;i<3;i++){ float a=spin+i*2.0943951; float2 t=rot(q,a)-float2(.60,0); k=max(k,1-smoothstep(.125,.18,length(t)));
        float an=atan2(rot(q,a).y,rot(q,a).x); float tl=saturate(an/.85); if(an>0&&an<.85){ float rr=.60+.17*tl; k=max(k,1-smoothstep(.10*(1-tl),.10*(1-tl)+.055,abs(r-rr))); } }
      c=mix(c,float3(.012,0,0),k); c*=1+glow*.9; float hl=smoothstep(.62,.95,lum(live)); return c+hl*.8+.30*smoothstep(.26,.10,length(q-float2(-.34,.40))); }

    fragment PO dressFS(FS in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> live [[texture(0)]], texture2d<float> mask [[texture(1)]], texture2d<float> cloud [[texture(2)]]){
      float3 L=live.sample(smp,in.uv).rgb; float raw=u.flags.z>0?mask.sample(smp,in.uv).r:0.; float m=smoothstep(.25,.72,raw); float K=u.headR.z*u.flags.y; PO o; if(K<.01){ o.c=float4(L,1); o.m=m; return o; }
      float2 p=in.uv*float2(ASPECT,1); float S=u.head.z; float2 q=rot(p-u.head.xy,u.head.w)/S; float yaw=u.headR.x; 
      float2 neck=u.head.xy+rot(float2(-sin(yaw)*.75,-2.35),-u.head.w)*S; float2 b=rot(p-neck,u.headR.w)/S; b.y-=2.35; // body frame: x=0 spine, chin about -1.9
      float3 c=L; float px=1.5/(1080*S);
      // darken the wearer's own hair so it blends with the wig
      float hair=m*smoothstep(.55,.8,q.y)+m*smoothstep(1.12,1.3,abs(q.x))*smoothstep(-1.6,-1.2,q.y); hair=saturate(hair)*smoothstep(-1.9,-1.5,q.y); c=mix(c,float3(.018,.017,.022)+lum(L)*float3(.16,.15,.18),hair);
      float under=smoothstep(.30,.56,q.y)*smoothstep(.75,.60,q.y), sideS=smoothstep(.72,1.12,abs(q.x+sin(yaw)*.25))*smoothstep(-1.5,-1.0,q.y)*smoothstep(.75,.4,q.y); c*=1-float3(.36,.42,.44)*max(under*.75,sideS)*m;
      // tear troughs
      for(int s=-1;s<=1;s+=2){ float2 a=float2(.24*s+sin(yaw)*.12,-.20), e=float2(.53*s+sin(yaw)*.10,-.68), d=e-a; float h=saturate(dot(q-a,d)/dot(d,d)); float2 k=q-a-d*h; k.x-=.035*s*sin(h*3.14); float w=.020*(1-h*.8); c*=1-float3(.36,.44,.44)*smoothstep(w+.030,w*.2,length(k))*m*(1-.5*h); }
      // Sharingan
      for(int i=0;i<2;i++){ float4 E=i==0?u.eyeL:u.eyeR, Es=i==0?u.eyeLs:u.eyeRs; if(E.z<=0) continue; float2 e=rot(p-E.xy,E.w)/E.z; if(abs(e.x)>3||abs(e.y)>3) continue;
        float in_=eyeShape(e,Es)*smoothstep(.10,.25,Es.x+Es.y); float ir=.47; float2 iq=(e-Es.zw)/ir; float r=length(iq); float g=u.env.w;
        float3 white=c*mix(1.,.93,in_); white=mix(white,white*float3(1.04,.93,.92),in_); c=mix(c,white,in_);
        float3 sh=sharingan(iq,u.env2.z,g,L); float lid=smoothstep(-.02,.24,Es.x*pow(saturate(1-e.x*e.x),.75)-e.y); sh*=.55+.45*lid; c=mix(c,sh,in_*(1-smoothstep(.93,1.05,r)));
        c+=float3(1.,.05,.02)*exp(-dot(e,e)*1.6)*g*.55*smoothstep(.1,.2,Es.x+Es.y); }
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
      // high collar, open at the front with its red lining showing
      float h=saturate((y+3.05)/1.62); float W=mix(1.22,1.36,h)+.05*sin(h*3.14), top=-1.50+.10*ax-.5*pow(max(0.,ax-.95),2.)*2.; float O=.03+.50*pow(h,1.35); float cx=x+sin(yaw)*.12;
      float col=smoothstep(px*2,-px*2,ax-W)*smoothstep(px*2,-px*2,y-top)*smoothstep(-3.09,-3.05,y)*smoothstep(-px*2,px*2,abs(cx)-O);
      float inside=step(abs(cx),O+.02)*smoothstep(px*2,-px*2,y-top-.02)*smoothstep(-3.09,-3.05,y); c=mix(c,float3(.20,.012,.018)*amb*(.35+.9*h),inside*(1-m)*K);   // back of the collar
      float cn=ax/W; float3 kc=float3(.056,.052,.064)*(.30+1.05*sqrt(saturate(1-cn*cn)))*amb*1.45*weave*(.72+.4*h); kc+=float3(.05,.055,.07)*amb*pow(saturate(1-abs(cn-.52)*3.),2.);
      float band=smoothstep(.13+.05*h,.10+.05*h,abs(cx)-O); kc=mix(kc,float3(.50,.022,.030)*amb*(.65+.5*h),band); kc*=1-.6*smoothstep(.03,.0,abs(abs(cx)-O-.13-.05*h)); kc+=.10*amb*smoothstep(.05,.0,abs(y-top+.03));
      float sh=smoothstep(.0,-.45,abs(cx)-O-.0)*0+smoothstep(.22,.0,O-abs(cx))*step(abs(cx),O)*smoothstep(-3.1,-2.8,y)*smoothstep(top+.12,top-.2,y); c*=1-.5*sh*K*m;  // shadow on neck and jaw
      float throat=step(abs(cx),O)*smoothstep(-2.25,-2.4,y)*smoothstep(-3.1,-3.0,y); c=mix(c,float3(.035,.010,.014)*amb*2.,throat*K*(1-isSkin*.9));
      c=mix(c,kc,col*K); o.c=float4(c,1); o.m=max(m,max(ck,max(col,inside))*K); return o; }

    // wig and headband: strips around a head ellipsoid, in eye-distance units with the eyes at z=0
    struct HV { float4 p [[position]]; float3 n, t; float4 uv; float kind; float z; float keep; };
    vertex HV headVS(uint vid [[vertex_id]], const device Vtx* V [[buffer(0)]], constant U& u [[buffer(1)]]){
      Vtx v=V[vid]; float cy=cos(u.headR.x), sy=sin(u.headR.x), cp=cos(u.headR.y), sp=sin(u.headR.y); float3x3 Y=float3x3(float3(cy,0,-sy),float3(0,1,0),float3(sy,0,cy)), P=float3x3(float3(1,0,0),float3(0,cp,sp),float3(0,-sp,cp)); float3x3 R=Y*P;
      float3 q=v.pos.xyz; bool strand=v.pos.w>4.5; float loose=(v.pos.w==1||strand)?smoothstep(.7,-1.7,q.y):0; q.x+=loose*(.022*sin(u.time.y*1.3+q.y*1.5)+.010*sin(u.time.y*2.3+v.uv.z*6)*float(strand)+u.env2.w*(.8+.4*v.uv.z*float(strand))); float3 onHead=normalize((v.pos.xyz-float3(0,.15,-1.25))/float3(1.49,3.42,2.40)); q=R*q; q.xy*=1/(1-q.z*.045);
      float2 p=u.head.xy+rot(q.xy,-u.head.w)*u.head.z; HV o; o.p=float4(p.x/ASPECT*2-1,-(p.y*2-1),saturate(.5-q.z*.12),1); float3 n=R*(strand?onHead:v.nrm.xyz); float3 tn=R*v.nrm.xyz; tn=float3(rot(tn.xy,-u.head.w),tn.z); float cover=1;
      if(strand){ float2 d=tn.xy/max(length(tn.xy),.001); float px=mix(.0105,.0012,pow(v.uv.x,2.5))*u.head.z*1080, wide=max(px,1.15); cover=min(1.,px/wide); p+=float2(-d.y,d.x)*v.uv.y*wide*.5/1080; o.p=float4(p.x/ASPECT*2-1,-(p.y*2-1),saturate(.5-q.z*.12),1); } 
      o.n=float3(rot(n.xy,-u.head.w),n.z); o.t=tn; o.uv=v.uv; o.kind=v.pos.w; o.z=q.z; o.keep=u.headR.z*u.flags.y*(strand?cover:1.); return o; }
    PO shadeHead(HV in, constant U& u, texture2d<float> plate){
      float amb=clamp(u.skin.z,.25,1.); float3 N=normalize(in.n); if(N.z<0) N=-N; float3 Lk=normalize(float3(-.35,.65,.7)); float3 c; float a=1;
      if(in.kind<.5) { return {float4(0),float4(0)}; }
      if(in.kind<1.5){ // hair lock
        float v=in.uv.y, x=in.uv.x; float st=vnoise(float2(v*9+in.uv.z*80,x*2.2)), st2=vnoise(float2(v*26+in.uv.z*33,x*3.)); float w=(1-pow(x,4.5))*(.95-.08*in.uv.z); float ed=w-.20*st2*smoothstep(.3,1.,x)-.06*st2; a=smoothstep(ed,ed-.22,abs(v));
        float s=dot(N,normalize(Lk+float3(0,0,1))); float band=pow(saturate(1-abs(s-.86-.07*(st-.5))*4.2),3.); float round=sqrt(saturate(1-v*v*.75));
        c=float3(.020,.019,.024)*(.55+1.1*st)*(.55+.55*round); c+=float3(.15,.16,.20)*band*(.30+1.1*st2)*amb*round; c+=float3(.05,.05,.065)*st*st2*amb; c*=.65+.5*amb; c*=in.uv.w; }
      else if(in.kind>4.5){ // single hair: two highlights along the strand, light glowing through from behind
        float3 T=normalize(in.t), V=float3(0,0,1), H=normalize(Lk+V); float t=in.uv.x, id=in.uv.z, tone=in.uv.w; float3 T1=normalize(T+N*(.10+.16*(id-.5))), T2=normalize(T-N*(.16+.22*(id-.5)));
        float th1=dot(T1,H), th2=dot(T2,H), tl=dot(T,Lk); float s1=pow(sqrt(saturate(1-th1*th1)),150.), s2=pow(sqrt(saturate(1-th2*th2)),32.); float face=smoothstep(-.35,.55,dot(N,Lk)), dif=sqrt(saturate(1-tl*tl))*(.35+.65*face);
        float deep=.42+.58*smoothstep(0.,.22,t); deep*=.62+.38*saturate(N.z*1.3+.1); float3 dye=mix(float3(.017,.015,.017),float3(.040,.031,.029),saturate(tone-.55));
        c=dye*(.35+1.5*dif)*tone; c+=float3(.30,.31,.36)*s1*face*.62*(.35+tone*.65); c+=float3(.115,.092,.085)*s2*face*.55*tone; c+=dye*2.2*pow(1-saturate(N.z),2.); c*=deep*(.30+.95*amb);
        c+=float3(.45,.04,.025)*u.env.x*pow(1-saturate(N.z),2.)*.6; }
      else if(in.kind>3.5){ // scalp under the wig
        if(in.uv.x<.98&&in.uv.y>-1.15) discard_fragment(); if(in.uv.x<-.45) discard_fragment(); c=float3(.017,.016,.021)*(.6+.5*amb)*(.7+.5*N.z); }
      else if(in.kind<2.5){ // cloth band
        float wv=.85+.3*hash(floor(in.uv.xy*float2(260,60))); float w=.5+.5*sin(in.uv.x*34+in.uv.y*2.5)*.25; c=float3(.035,.042,.075)*wv*(.35+1.3*saturate(dot(N,Lk)))*w*2.*amb; c*=1-.5*pow(abs(in.uv.y),6.); a=smoothstep(1.,.95,abs(in.uv.y)); }
      else { float4 t=plate.sample(smp,float2(in.uv.x,in.uv.y*.5+.5)); float nh=saturate(dot(N,normalize(Lk+float3(0,0,1)))); float refl=.5+.5*sin(N.x*5.5+N.y*7+1.2); c=t.rgb*(.30+.55*saturate(dot(N,Lk))+.35*refl)*(.35+.85*amb)+float3(.9,.95,1.)*pow(nh,46.)*.38*t.r; c+=float3(.35,.03,.02)*u.env.x*pow(1-N.z,2.)*2; a=t.a; }
      a*=in.keep; if(a<.02) discard_fragment(); return {float4(c*a,a),float4(a)}; }

    fragment PO headFS(HV in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> plate [[texture(0)]]){ return shadeHead(in,u,plate); }
    // Hairs are blended instead of dithered, so tips thin out smoothly.
    struct SO { float4 c [[color(0)]]; float4 m [[color(1)]]; };
    fragment SO strandFS(HV in [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> plate [[texture(0)]]){ float k=in.keep; if(k<.03) discard_fragment(); HV h=in; h.keep=1; PO o=shadeHead(h,u,plate); return {float4(o.c.rgb,k),float4(1,1,1,k)}; }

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
