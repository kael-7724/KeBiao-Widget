'use strict';
// 整个网站是一条线：签名、手迹的基线、Gist 圈的词、课表里的「现在」、结尾的心，都是同一笔。
const $=i=>document.getElementById(i),still=matchMedia('(prefers-reduced-motion:reduce)'),lim=(x,a,b)=>Math.min(b,Math.max(a,x));

/* ---------- Gist 选段 ---------- */
const TEXT='A good amplifier has two *virtues that *seldom go together. It *responds eagerly to the *faintest signal, yet it *refuses to *wander when nothing is said. Engineers call the first *gain and the second *stability; most of us would call it character. Anyone can be loud. What is *scarce is the *capacity to be moved by small things and still come back, every time, to where you stood.';
const WORDS={virtues:['n.','优点，长处','这里说的是放大器的好性能，不是道德上的“美德”。'],seldom:['adv.','很少，难得','放在动词前，和 rarely 同义。'],responds:['v.','作出反应，响应','respond to 后面接引起反应的东西。'],faintest:['adj.','最微弱的','faint 的最高级，形容信号弱到快听不见。'],refuses:['v.','拒绝，不肯','把电路当人写，意思是输出就是不漂。'],wander:['v.','游荡，偏离','对应电路里的“漂移”，没有输入时输出自己跑掉。'],gain:['n.','增益','电路里指放大倍数，不是“获得”。'],stability:['n.','稳定，稳定性','形容词是 stable。'],scarce:['adj.','稀缺的，难得的','比 rare 多一层“供不应求”的意思。'],capacity:['n.','能力','capacity to do，做某事的能力，不是“容量”。']};
let picked='faintest';
$('passage').innerHTML=TEXT.replace(/\*(\w+)/g,(_,w)=>`<button type="button" data-w="${w}">${w}</button>`);
function gloss(w){picked=w;const[p,m,n]=WORDS[w];for(const b of $('passage').querySelectorAll('button'))b.setAttribute('aria-pressed',b.dataset.w==w);$('gloss').innerHTML=`<b lang="en">${w}</b><span>${p} ${m}</span><i>${n}</i>`}
gloss(picked);
$('passage').onclick=e=>{const w=e.target.dataset?.w;if(w){gloss(w);reroute()}};

/* ---------- 课表 ---------- */
const SLOTS=[['08:30','09:15'],['09:20','10:05'],['10:25','11:10'],['11:15','12:00'],['13:50','14:35'],['14:40','15:25'],['15:45','16:30'],['16:35','17:20'],['18:20','19:05'],['19:10','19:55'],['20:00','20:45']].map(s=>s.map(t=>t.split(':').reduce((h,m)=>h*60+ +m)));
const CLASS=[[1,1,2,'模拟电路'],[1,5,6,'大学英语'],[1,9,11,'考研数学'],[2,3,4,'信号与系统'],[2,7,8,'体育'],[3,1,2,'半导体器件'],[3,5,7,'电路实验'],[4,3,4,'模拟电路'],[4,5,6,'信号与系统'],[4,9,10,'选修课'],[5,1,2,'数字电路'],[5,3,4,'半导体器件']];
const hm=m=>String(Math.floor(m/60)).padStart(2,'0')+':'+String(Math.floor(m%60)).padStart(2,'0'),row=p=>p+1+(p>4)+(p>8);
{let h='<span></span>';'一二三四五'.split('').forEach((d,i)=>h+=`<span class="d" data-d="${i+1}">${d}</span>`);
 SLOTS.forEach((s,i)=>{h+=`<span class="t" data-p="${i}" style="grid-area:${row(i+1)}/1">${hm(s[0])}</span>`;for(let d=1;d<6;d++)h+=`<span class="e" style="grid-area:${row(i+1)}/${d+1}"></span>`});
 CLASS.forEach(([d,a,b,n],i)=>h+=`<span class="c" data-i="${i}" style="grid-area:${row(a)}/${d+1}/${row(b)+1}">${n}</span>`);$('grid').innerHTML=h}
const real=()=>{const d=new Date;return d.getHours()*60+d.getMinutes()};let clock=real(),peek=false;
function showTime(){
  const day=new Date().getDay(),wd=day>0&&day<6;
  for(const e of document.querySelectorAll('.d'))e.classList.toggle('today',+e.dataset.d==day);
  let live=null,next=null;
  for(const e of document.querySelectorAll('.c')){const[d,a,b,n]=CLASS[e.dataset.i],s=SLOTS[a-1][0],t=SLOTS[b-1][1],on=d==day&&clock>=s&&clock<t;
    e.classList.toggle('live',on);e.classList.toggle('past',!wd||d<day||d==day&&clock>=t);if(on)live=[n,t];if(d==day&&s>clock&&(!next||s<next[1]))next=[n,s]}
  const left=m=>m>=60?Math.floor(m/60)+' 小时'+(m%60?' '+m%60+' 分钟':''):m+' 分钟';
  $('time').textContent=hm(clock);$('now').textContent=!wd?'周末，没有课':live?`正在上${live[0]}，还有 ${left(live[1]-clock)}下课`:next?`${left(next[1]-clock)}后上${next[0]}`:'今天的课上完了';
}
// 时间和格子的位置互相换算
function rowsY(){return[...document.querySelectorAll('.t')].map(e=>{const r=e.getBoundingClientRect();return[r.top+scrollY,r.top+scrollY+42]})}
function yOf(m){const R=rowsY();if(m<=SLOTS[0][0])return R[0][0];for(let i=0;i<11;i++){const[a,b]=SLOTS[i];if(m<a){const p=SLOTS[i-1][1];return R[i-1][1]+(R[i][0]-R[i-1][1])*(m-p)/(a-p)}if(m<=b)return R[i][0]+42*(m-a)/(b-a)}return R[10][1]}
function mOf(y){const R=rowsY();if(y<=R[0][0])return SLOTS[0][0];for(let i=0;i<11;i++){if(y<R[i][0])return SLOTS[i-1][1]+(SLOTS[i][0]-SLOTS[i-1][1])*(y-R[i-1][1])/(R[i][0]-R[i-1][1]);if(y<=R[i][1])return SLOTS[i][0]+(SLOTS[i][1]-SLOTS[i][0])*(y-R[i][0])/42}return SLOTS[10][1]}
const look=e=>{peek=true;clock=Math.round(mOf(e.pageY));showTime();reroute()};
$('grid').addEventListener('pointermove',e=>{if(e.pointerType=='mouse')look(e)});$('grid').addEventListener('click',look);
$('grid').addEventListener('pointerleave',e=>{if(e.pointerType=='mouse'){peek=false;clock=real();showTime();reroute()}});
setInterval(()=>{if(!peek&&clock!=real()){clock=real();showTime();reroute()}},5000);showTime();

/* ---------- 那条线 ---------- */
// 签名是一笔写成的 kael，单位是设计稿坐标，基线 y=0
const SIGN=[[-40,-2],[-12,-4],[18,-24],[48,-82],[72,-158],[84,-218],[74,-246],[56,-232],[47,-180],[42,-100],[38,-34],[37,-4],[42,-26],[56,-66],[80,-96],[104,-98],[110,-78],[94,-58],[68,-50],[88,-40],[106,-14],[130,-2],[158,-16],[184,-52],[210,-82],[236,-92],[238,-101],[222,-105],[199,-93],[180,-54],[180,-20],[196,-3],[218,-16],[238,-52],[248,-90],[244,-48],[250,-12],[268,-2],[292,-16],[318,-48],[336,-80],[330,-100],[312,-96],[301,-68],[302,-30],[318,-6],[342,-4],[366,-28],[392,-88],[414,-166],[424,-222],[414,-248],[397,-232],[388,-172],[384,-92],[388,-30],[404,-3],[430,-1],[466,-8],[510,-5]];
const HEART=[[-.5,.40],[-.22,.44],[0,.5],[-.2,.3],[-.42,.06],[-.5,-.2],[-.4,-.42],[-.2,-.46],[-.05,-.34],[0,-.16],[.06,-.34],[.22,-.47],[.42,-.42],[.5,-.2],[.42,.06],[.2,.3],[0,.5],[.24,.45],[.55,.42]];
const N={hero:900,t1:300,write:260,t2:300,gist:620,t3:300,week:420,t4:300,heart:520},TOTAL=Object.values(N).reduce((a,b)=>a+b);
const X=new Float32Array(TOTAL),Y=new Float32Array(TOTAL),W=new Float32Array(TOTAL),need=new Float32Array(TOTAL),dx=new Float32Array(TOTAL),dy=new Float32Array(TOTAL),vx=new Float32Array(TOTAL),vy=new Float32Array(TOTAL);
// 向心 Catmull-Rom，转弯不打结；再按弧长均匀取 n 个点
function smooth(P,n){const D=[];const q=[[2*P[0][0]-P[1][0],2*P[0][1]-P[1][1]],...P,[2*P.at(-1)[0]-P.at(-2)[0],2*P.at(-1)[1]-P.at(-2)[1]]];
  for(let i=1;i<q.length-2;i++){const[a,b,c,d]=[q[i-1],q[i],q[i+1],q[i+2]],k=(u,v)=>Math.max(1e-3,Math.hypot(u[0]-v[0],u[1]-v[1])**.5),t1=k(a,b),t2=t1+k(b,c),t3=t2+k(c,d);
    for(let s=0;s<24;s++){const t=t1+(t2-t1)*s/24,o=[];for(const j of[0,1]){const A=a[j]*(t1-t)/t1+b[j]*t/t1,B=b[j]*(t2-t)/(t2-t1)+c[j]*(t-t1)/(t2-t1),C=c[j]*(t3-t)/(t3-t2)+d[j]*(t-t2)/(t3-t2),E=A*(t2-t)/t2+B*t/t2,F=B*(t3-t)/(t3-t1)+C*(t-t1)/(t3-t1);o[j]=E*(t2-t)/(t2-t1)+F*(t-t1)/(t2-t1)}D.push(o)}}
  D.push(P.at(-1));return even(D,n)}
function even(D,n){const L=[0];for(let i=1;i<D.length;i++)L.push(L[i-1]+Math.hypot(D[i][0]-D[i-1][0],D[i][1]-D[i-1][1]));const o=[];let j=0;for(let i=0;i<n;i++){const s=L.at(-1)*i/n;while(j<L.length-2&&L[j+1]<s)j++;const u=(s-L[j])/(L[j+1]-L[j]||1);o.push([D[j][0]+(D[j+1][0]-D[j][0])*u,D[j][1]+(D[j+1][1]-D[j][1])*u])}return o}
function bez(a,b,c,d,n=40){const o=[];for(let i=0;i<n;i++){const t=i/n,u=1-t;o.push([0,1].map(j=>u*u*u*a[j]+3*u*u*t*b[j]+3*u*t*t*c[j]+t*t*t*d[j]))}return o}
let slim=3,fat=20,vw=0,vh=0,pageH=0;
const box=e=>{const r=(typeof e=='string'?$(e):e).getBoundingClientRect();return{l:r.left+scrollX,r:r.right+scrollX,t:r.top+scrollY,b:r.bottom+scrollY,w:r.width,h:r.height}};
function route(){
  const wrap=box('hero'),pad=parseFloat(getComputedStyle($('hero')).paddingLeft),L=wrap.l+pad,R=wrap.r-pad,out=Math.min(pad*.55,60),lx=L-out,rx=Math.min(vw-8,R+out),turns=[...document.querySelectorAll('[data-turn]')].map(box);
  // 从右边绕回左边：右侧下行，斜着回来，再贴着左边走到下一处
  const back=(from,T,y)=>{const rr=Math.min(46,out*1.1),y0=T.t+T.h*.12,ym=T.t+T.h*.5,y1=T.t+T.h*.88,mid=[(L+R)/2,ym],sl=T.h*.07,q=(R-L)*.3;
    return[...bez(from,[from[0]+(rx-from[0])*.7,from[1]],[rx,from[1]+rr*.3],[rx,from[1]+rr*1.1],24),...bez([rx,from[1]+rr*1.1],[rx,from[1]+rr*2],[rx,y0-rr],[rx,y0],24),
      ...bez([rx,y0],[rx,y0+T.h*.3],[mid[0]+q,mid[1]-sl],mid),...bez(mid,[mid[0]-q,mid[1]+sl],[lx,y1-T.h*.3],[lx,y1]),
      ...bez([lx,y1],[lx,y1+rr],[lx,y-rr*2],[lx,y-rr],24),...bez([lx,y-rr],[lx,y-rr*.35],[lx+rr*.35,y],[lx+rr,y],14),[lx+rr,y]]};
  const s=box('sign'),k=s.w/540,ox=s.l+24*k,oy=s.t+262*k,S=SIGN.map(([x,y])=>[ox+x*k,oy+y*k]);
  const heroP=smooth([[-20,oy-2],[Math.min(-10,S[0][0]-20)+4,oy-2],...S,[Math.max(R-30,S.at(-1)[0]+20),oy-3*k]],N.hero),h1=heroP.at(-1);
  for(let z=0;z<26;z++)for(const o of[0,1]){let a=heroP[0][o];for(let i=1;i<N.hero-1;i++){const c=heroP[i][o];heroP[i][o]=(a+2*c+heroP[i+1][o])/4;a=c}}
  const ru=box('rule'),wy=ru.t+8,start=lx+Math.min(46,out*1.1);
  const wr=[];for(let i=0;i<=60;i++){const u=i/60;wr.push([start+(R-start)*u,wy+Math.sin(u*9)*1.6*Math.sin(u*3.14)])}
  // Gist：沿着那个词所在的行走，到词上绕一圈，再接着走完这一行
  const w=box($('passage').querySelector('[aria-pressed=true]')),gy=w.b-w.h*.02+3,ex=w.w/2+Math.max(9,w.h*.24),ey=w.h*.56,cx=(w.l+w.r)/2,cy=(w.t+w.b)/2,g=[[start,gy]];
  const a0=Math.max(start+2,cx-ex-30);g.push([a0,gy]);const loop=[];for(let i=0;i<=30;i++){const a=2.2-i/30*(Math.PI*2+.55),q=1+.05*Math.sin(i*.4);loop.push([cx+Math.cos(a)*ex*q,cy+Math.sin(a)*ey*q])}
  const gp=smooth([[start,gy],[start+(a0-start)*.5,gy],...loop.reverse().map(([x,y])=>[x,y]),...(cx+ex+34<R?[[cx+ex+20,gy+1],[R,gy]]:[[R+2,gy]])],N.gist);
  const ny=yOf(clock),kb=[];for(let i=0;i<=40;i++)kb.push([start+(R-start)*i/40,ny]);
  const h=box('heart'),z=Math.min(h.h*.92,h.w*.8),hx=L+Math.min(h.w*.5,z*1.1),hy=h.t+h.h*.48,ht=smooth([[start,hy+z*.42],...HEART.map(([x,y])=>[hx+x*z*1.12,hy+y*z]),[R,hy+z*.42],[vw+30,hy+z*.42]],N.heart);
  const P=[heroP,even(back(h1,turns[0],wy),N.t1),even(wr,N.write),even(back([R,wy],turns[1],gy),N.t2),gp,even(back(gp.at(-1),turns[2],ny),N.t3),even(kb,N.week),even(back([R,ny],turns[3],hy+z*.42),N.t4),ht];
  // 笔画：往下走粗，往上走细，像真的笔
  slim=lim(vw*.0028,2.2,3.6);fat=lim(s.w*.027,8.5,27);const amp=[1,.3,.06,.3,.16,.3,.05,.3,.62];
  const F=[],V=[];P.forEach((p,j)=>p.forEach((q,i)=>{const n=p[i+1]||p[i],o=p[i-1]||p[i],a=Math.atan2(n[1]-o[1],n[0]-o[0]),down=Math.max(0,Math.sin(a+.28));F.push(q);V.push(slim+(fat-slim)*down**1.7*amp[j])}));
  for(let z=0;z<9;z++)for(let i=1;i<V.length-1;i++)V[i]=(V[i-1]+2*V[i]+V[i+1])/4;return{F,V}}
let built=false;
function place(morph){vw=document.documentElement.clientWidth;vh=innerHeight;pageH=document.body.offsetHeight;const{F,V}=route();let m=0;for(let i=0;i<TOTAL;i++){if(morph&&i<head){dx[i]+=X[i]-F[i][0];dy[i]+=Y[i]-F[i][1]}else if(!morph)dx[i]=dy[i]=vx[i]=vy[i]=0;X[i]=F[i][0];Y[i]=F[i][1];W[i]=V[i];m=Math.max(m,F[i][1]);need[i]=m}built=true;dirty=true;kick()}
const reroute=()=>{if(built)place(!still.matches)};

const cv=$('line'),cx=cv.getContext('2d');let head=0,cTop=0,cH=0,dpr=1,dirty=true,raf=0,last=0,color='';
function fit(){dpr=Math.min(2,devicePixelRatio||1);cH=Math.min(pageH,Math.ceil(vh*1.8));cv.width=vw*dpr;cv.height=cH*dpr;cv.style.width=vw+'px';cv.style.height=cH+'px';color=getComputedStyle(cv).color;dirty=true}
function paint(){
  cTop=lim(scrollY-(cH-vh)/2,0,Math.max(0,pageH-cH));cv.style.transform=`translateY(${cTop}px)`;
  cx.setTransform(dpr,0,0,dpr,0,-cTop*dpr);cx.clearRect(0,cTop,vw,cH);cx.lineCap='round';cx.strokeStyle=color;const n=Math.floor(head),a=cTop-60,b=cTop+cH+60;
  // 顺着线把左右两条边连成长条再填满，拐急弯的地方断开、补一个圆
  cx.beginPath();const q=n<TOTAL?i=>W[i]/2*Math.min(1,.35+(n-i)/40):i=>W[i]/2,px=i=>X[i]+dx[i],py=i=>Y[i]+dy[i],dot=i=>{const x=px(i),y=py(i),r=q(i);cx.moveTo(x+r,y);cx.arc(x,y,r,0,6.2832)};
  let run=[],ux=0,uy=0;const flush=()=>{if(run.length>1){dot(run[0][4]);dot(run.at(-1)[4]);cx.moveTo(run[0][0],run[0][1]);for(let i=1;i<run.length;i++)cx.lineTo(run[i][0],run[i][1]);for(let i=run.length-1;i>=0;i--)cx.lineTo(run[i][2],run[i][3]);cx.closePath()}run=[]};
  const side=(i,nx,ny)=>{const x=px(i),y=py(i),r=q(i);run.push([x-nx*r,y-ny*r,x+nx*r,y+ny*r,i])};
  for(let i=0;i<n-1;i++){const y=py(i);if(y<a||y>b){flush();continue}const ex=px(i+1)-px(i),ey=py(i+1)-y,l=Math.hypot(ex,ey);if(l<.01)continue;const nx=-ey/l,ny=ex/l;
    if(run.length){const c=nx*ux+ny*uy;if(c<.9992)dot(i);if(c<.93){side(i,ux,uy);flush();side(i,nx,ny)}else{const h=Math.hypot(nx+ux,ny+uy);side(i,(nx+ux)/h,(ny+uy)/h)}}else side(i,nx,ny);ux=nx;uy=ny}
  if(run.length)side(n-1,ux,uy);flush();cx.fillStyle=color;cx.fill()
}
// 每个点都拴在原位上，也拴在前后两个点上，所以扯一处会荡开，最后回到零
const hold={on:false,i:0,x:0,y:0};let drift=0,calm=true;
function step(h){const n=Math.floor(head);let e=0;
  for(let i=0;i<n;i++){const l=i?i-1:i,r=i<n-1?i+1:i;vx[i]+=(-240*dx[i]+3000*(dx[l]+dx[r]-2*dx[i])-5.2*vx[i])*h;vy[i]+=(-240*dy[i]+3000*(dy[l]+dy[r]-2*dy[i])-5.2*vy[i])*h}
  for(let i=0;i<n;i++){dx[i]+=vx[i]*h;dy[i]+=vy[i]*h}
  if(hold.on)for(let j=-110;j<=110;j++){const i=hold.i+j;if(i<0||i>=n)continue;const g=Math.exp(-j*j/1500);dx[i]+=(hold.x*g-dx[i])*g;dy[i]+=(hold.y*g-dy[i])*g;vx[i]*=1-g;vy[i]*=1-g}
  for(let i=0;i<n;i++){const d=Math.abs(dx[i])+Math.abs(dy[i]);if(d>e)e=d}drift=e;return e}
function frame(t){raf=0;const dt=Math.min(.034,(t-last)/1000||.016);last=t;
  if(document.body.offsetHeight!=pageH||document.documentElement.clientWidth!=vw){place(false);fit()}
  const edge=scrollY+vh>=pageH-4?1e9:scrollY+vh*.8;let goal=0;{let a=0,b=TOTAL;while(a<b){const m=a+b>>1;need[m]<=edge?a=m+1:b=m}goal=a}
  if(head<goal){head=still.matches?goal:Math.min(goal,head+Math.max(360,(goal-head)*2.1)*dt);dirty=true}
  if(!calm||hold.on){const k=Math.max(1,Math.round(dt*120));for(let i=0;i<k;i++)step(1/120);let v=0;for(let i=0;i<head;i+=5)v=Math.max(v,Math.abs(vx[i])+Math.abs(vy[i]));if(!hold.on&&drift<.05&&v<1){dx.fill(0);dy.fill(0);vx.fill(0);vy.fill(0);drift=0;calm=true}dirty=true;$('drift').textContent=drift.toFixed(1)}
  if(dirty||scrollY-cTop<vh*.12&&cTop>0||cTop+cH-scrollY-vh<vh*.12&&cTop+cH<pageH-1){dirty=false;paint()}
  if(head<goal||!calm||hold.on)raf=requestAnimationFrame(frame)}
function kick(){for(let i=0;calm&&i<TOTAL;i+=3)if(dx[i]||dy[i]||vx[i]||vy[i])calm=false;if(!raf){last=performance.now();raf=requestAnimationFrame(frame)}}
function near(x,y,r){let at=-1,m=r*r;for(let i=0;i<head;i++){const a=X[i]+dx[i]-x,b=Y[i]+dy[i]-y,d=a*a+b*b;if(d<m){m=d;at=i}}return at}
let px=0,py=0,sx=0,sy=0;
const busy=e=>e.target.closest?.('a,button,input,.grid');
addEventListener('pointerdown',e=>{if(still.matches||busy(e)||e.button)return;const i=near(e.pageX,e.pageY,e.pointerType=='mouse'?34:44);if(i<0)return;hold.on=true;hold.i=i;hold.x=dx[i];hold.y=dy[i];sx=e.pageX-hold.x;sy=e.pageY-hold.y;calm=false;document.body.style.cursor='grabbing';if(e.pointerType=='mouse')e.preventDefault();kick()});
addEventListener('pointermove',e=>{const mx=e.pageX-px,my=e.pageY-py;px=e.pageX;py=e.pageY;if(still.matches)return;
  if(hold.on){const a=px-sx,b=py-sy,l=Math.hypot(a,b),c=l>260?260/l:1;hold.x=a*c;hold.y=b*c;return}
  if(e.pointerType!='mouse')return;const i=near(px,py,30),free=i>=0&&!busy(e);document.body.style.cursor=free?'grab':'';
  if(free&&Math.hypot(mx,my)<120){for(let j=-40;j<=40;j++){const n=i+j;if(n>=0&&n<head){const g=Math.exp(-j*j/300);vx[n]+=lim(mx,-14,14)*3*g;vy[n]+=lim(my,-14,14)*3*g}}calm=false;kick()}});
const drop=()=>{if(hold.on){hold.on=false;document.body.style.cursor=''}};addEventListener('pointerup',drop);addEventListener('pointercancel',drop);
addEventListener('scroll',kick,{passive:true});
const again=()=>{place(false);fit();inkSize();kick()};addEventListener('resize',()=>{if(document.documentElement.clientWidth!=vw||Math.abs(innerHeight-vh)>140)again()});
matchMedia('(prefers-color-scheme:dark)').addEventListener('change',()=>{color=getComputedStyle(cv).color;kick();redraw(1)});

/* ---------- 手迹 ---------- */
// 字形骨架来自「手迹」里用的开源字体数据，见 /hand/credits.txt
const B=Object.fromEntries([...'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_'].map((c,i)=>[c,i])),shelf={};let abc=null;
const get=u=>shelf[u]??=fetch(u).then(r=>{if(!r.ok)throw 0;return r.json()}).catch(()=>{delete shelf[u];return{}});
const han=c=>/[\u3400-\u9fff]/.test(c);
function bone(s){const T=[];let i=1;const v=()=>(B[s[i++]]*64+B[s[i++]]-1400)/1000;while(i<s.length){const n=B[s[i++]],p=[];for(let k=0;k<n;k++){const x=v(),y=v();p.push([x,y,(B[s[i++]]*2+20)/100])}T.push(p)}return T}
const ink=$('ink'),ic=ink.getContext('2d');let strokes=[],inkRaf=0,run=0,iw=0,ih=0;
function inkSize(){iw=ink.clientWidth;ih=ink.clientHeight;ink.width=iw*dpr;ink.height=ih*dpr;if(seen)redraw(1)}
const rnd=()=>Math.random()*2-1;
async function compose(text){const id=++run,cs=[...text];await Promise.all(cs.map(c=>c==' '?0:get(han(c)?`/hand/lc/${c.charCodeAt(0)%64}.json`:'/hand/latin.json')));
  const G=await Promise.all(cs.map(async c=>{if(c==' ')return{T:[],w:.35,l:0};const s=(await get(han(c)?`/hand/lc/${c.charCodeAt(0)%64}.json`:'/hand/latin.json'))[c];if(!s)return null;const T=bone(s),xs=T.flat().map(p=>p[0]),l=Math.min(...xs);return{T,l,w:Math.max(...xs)-l}}));
  if(id!=run)return;const ok=G.filter(Boolean),out=[];let x=.05;
  for(const g of ok){const k=1+rnd()*.07,dy=rnd()*.035,sh=rnd()*.06,bend=rnd()*.05,q=rnd()*3;for(const p of g.T){const a=rnd()*.018,b=rnd()*.018;out.push(p.map(([u,v,w])=>[x+((u-g.l)+sh*-v+bend*Math.sin(v*4+q)*.4+a)*k,(v+dy+b+bend*Math.sin(u*4+q)*.4)*k,w]))}x+=g.w*k+.1+Math.random()*.06}
  strokes=out;strokes.w=x;strokes.low=Math.max(.1,...out.flat().map(p=>p[1]+.04));strokes.top=Math.max(.95,...out.flat().map(p=>.04-p[1]));strokes.miss=cs.length-ok.length;redraw(still.matches?1:0)}
function redraw(k){cancelAnimationFrame(inkRaf);const n=strokes.reduce((s,p)=>s+p.length,0);if(!n){ic.clearRect(0,0,ink.width,ink.height);return}const t0=performance.now(),dur=lim(n*5,500,2600),col=getComputedStyle(ink).color;
  const f=t=>{const u=k?1:lim((t-t0)/dur,0,1),em=Math.min(ih/(strokes.top+strokes.low),iw/strokes.w);ic.setTransform(em*dpr,0,0,em*dpr,0,(ih-em*strokes.low)*dpr);ic.clearRect(-1,-9,iw/em+2,12);ic.lineCap='round';ic.strokeStyle=col;let m=n*u;
    for(const p of strokes){const L=p.length;for(let i=1;i<L&&m>0;i++,m--){const e=Math.min(1,.45+i/L*4,.22+(L-i)/L*3.2);ic.lineWidth=.05*(p[i][2]+p[i-1][2])/2*e*1.15;ic.beginPath();ic.moveTo(p[i-1][0],p[i-1][1]);ic.lineTo(p[i][0],p[i][1]);ic.stroke()}m--;if(m<=0)break}
    if(u<1)inkRaf=requestAnimationFrame(f)};inkRaf=requestAnimationFrame(f)}
let seen=false,typing=0;
$('text').oninput=e=>{if(e.isComposing)return;clearTimeout(typing);typing=setTimeout(()=>compose($('text').value),160)};$('text').addEventListener('compositionend',()=>{clearTimeout(typing);compose($('text').value)});
$('form').onsubmit=e=>{e.preventDefault();compose($('text').value)};
new IntersectionObserver((es,o)=>{if(es[0].isIntersecting){o.disconnect();seen=true;compose($('text').value)}},{rootMargin:'0px 0px -12% 0px'}).observe(ink);

place(false);fit();inkSize();
if(matchMedia('(pointer:coarse)').matches)$('hint').textContent='横着扯一下这条线，松手后它会回到原位。';
document.fonts?.ready.then(()=>{place(false);kick()});
