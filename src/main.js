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
const CLASS=[[1,1,2,'高等数学'],[1,5,6,'大学英语'],[1,9,11,'电影欣赏'],[2,3,4,'大学物理'],[2,7,8,'体育'],[3,1,2,'线性代数'],[3,5,7,'物理实验'],[4,3,4,'高等数学'],[4,5,6,'大学物理'],[4,9,10,'选修课'],[5,1,2,'程序设计'],[5,3,4,'线性代数']];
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

/* ---------- 做过的事 ---------- */
// 从第一天所在的周一排到最后一天所在的周日，做了东西的日子是按钮
const DAYS=[...document.querySelectorAll('#days li')],DAY=864e5,utc=s=>Date.parse(s+'T00:00:00Z'),iso=t=>new Date(t).toISOString().slice(0,10),dow=t=>(new Date(t).getUTCDay()+6)%7;let today=DAYS.length-1;
{const a=utc(DAYS[0].dataset.d),z=utc(DAYS.at(-1).dataset.d),from=a-dow(a)*DAY,to=z+(6-dow(z))*DAY,at=Object.fromEntries(DAYS.map((e,i)=>[e.dataset.d,i]));
 let h='<span></span>'+[...'一二三四五六日'].map(c=>`<span class="w">${c}</span>`).join('');
 for(let t=from;t<=to;t+=7*DAY){let c='',m='';for(let k=0;k<7;k++){const u=t+k*DAY,d=new Date(u),i=at[iso(u)],n=d.getUTCDate();if(n==1||t==from&&!k)m=d.getUTCMonth()+1+' 月';
   c+=i==null?`<span>${n}</span>`:`<button type="button" data-i="${i}" aria-label="${d.getUTCMonth()+1} 月 ${n} 日"><span>${n}</span></button>`}h+=`<span class="m">${m}</span>`+c}
 $('cal').innerHTML=h;$('log').classList.add('pick');$('flip').hidden=false}
const spot=i=>$('cal').querySelector(`[data-i="${i}"]`),orbit=()=>{const r=spot(0).getBoundingClientRect();return Math.min(r.width*.43,r.height*.37)};
function choose(i,tap){today=i;DAYS.forEach((e,k)=>e.classList.toggle('now',k==i));for(const b of $('cal').querySelectorAll('button'))b.setAttribute('aria-pressed',b.dataset.i==i);
  const[p,n]=$('flip').children;p.disabled=!i;n.disabled=i==DAYS.length-1;if(tap){reroute();ring(spot(i))}}
$('cal').onclick=e=>{const b=e.target.closest('button');if(b)choose(+b.dataset.i,1)};
$('flip').onclick=e=>{const k=[...$('flip').children].indexOf(e.target);if(k>=0)choose(lim(today+(k?1:-1),0,DAYS.length-1),1)};
// 点中的那一圈弹一下
function ring(b){if(still.matches)return;const q=box(b),x=(q.l+q.r)/2,y=(q.t+q.b)/2,r=orbit();for(let i=0;i<head;i++){const a=X[i]-x,c=Y[i]-y,d=Math.hypot(a,c);if(d>r*.6&&d<r*1.35){vx[i]+=a/d*210;vy[i]+=c/d*210}}calm=false;kick()}
choose(today);

/* ---------- 那条线 ---------- */
// 签名是一笔写成的 kael，单位是设计稿坐标，基线 y=0
const SIGN=[[-40,-2],[-12,-4],[18,-24],[48,-82],[72,-158],[84,-218],[74,-246],[56,-232],[47,-180],[42,-100],[38,-34],[37,-4],[42,-26],[56,-66],[80,-96],[104,-98],[110,-78],[94,-58],[68,-50],[88,-40],[106,-14],[130,-2],[158,-16],[184,-52],[210,-82],[236,-92],[238,-101],[222,-105],[199,-93],[180,-54],[180,-20],[196,-3],[218,-16],[238,-52],[248,-90],[244,-48],[250,-12],[268,-2],[292,-16],[318,-48],[336,-80],[330,-100],[312,-96],[301,-68],[302,-30],[318,-6],[342,-4],[366,-28],[392,-88],[414,-166],[424,-222],[414,-248],[397,-232],[388,-172],[384,-92],[388,-30],[404,-3],[430,-1],[466,-8],[510,-5]];
const HEART=[[-.5,.40],[-.22,.44],[0,.5],[-.2,.3],[-.42,.06],[-.5,-.2],[-.4,-.42],[-.2,-.46],[-.05,-.34],[0,-.16],[.06,-.34],[.22,-.47],[.42,-.42],[.5,-.2],[.42,.06],[.2,.3],[0,.5],[.24,.45],[.55,.42]];
const N={hero:900,t1:300,write:260,t2:300,gist:620,t3:300,week:420,t4:300,play:1300,t5:300,log:2100,idea:260,t6:300,heart:520},TOTAL=Object.values(N).reduce((a,b)=>a+b);
const X=new Float32Array(TOTAL),Y=new Float32Array(TOTAL),W=new Float32Array(TOTAL),need=new Float32Array(TOTAL),dx=new Float32Array(TOTAL),dy=new Float32Array(TOTAL),vx=new Float32Array(TOTAL),vy=new Float32Array(TOTAL);
// 向心 Catmull-Rom，转弯不打结；再按弧长均匀取 n 个点
function smooth(P,n){const D=[];const q=[[2*P[0][0]-P[1][0],2*P[0][1]-P[1][1]],...P,[2*P.at(-1)[0]-P.at(-2)[0],2*P.at(-1)[1]-P.at(-2)[1]]];
  for(let i=1;i<q.length-2;i++){const[a,b,c,d]=[q[i-1],q[i],q[i+1],q[i+2]],k=(u,v)=>Math.max(1e-3,Math.hypot(u[0]-v[0],u[1]-v[1])**.5),t1=k(a,b),t2=t1+k(b,c),t3=t2+k(c,d);
    for(let s=0;s<24;s++){const t=t1+(t2-t1)*s/24,o=[];for(const j of[0,1]){const A=a[j]*(t1-t)/t1+b[j]*t/t1,B=b[j]*(t2-t)/(t2-t1)+c[j]*(t-t1)/(t2-t1),C=c[j]*(t3-t)/(t3-t2)+d[j]*(t-t2)/(t3-t2),E=A*(t2-t)/t2+B*t/t2,F=B*(t3-t)/(t3-t1)+C*(t-t1)/(t3-t1);o[j]=E*(t2-t)/(t2-t1)+F*(t-t1)/(t2-t1)}D.push(o)}}
  D.push(P.at(-1));return even(D,n)}
function even(D,n){const L=[0];for(let i=1;i<D.length;i++)L.push(L[i-1]+Math.hypot(D[i][0]-D[i-1][0],D[i][1]-D[i-1][1]));const o=[];let j=0;for(let i=0;i<n;i++){const s=L.at(-1)*i/n;while(j<L.length-2&&L[j+1]<s)j++;const u=(s-L[j])/(L[j+1]-L[j]||1);o.push([D[j][0]+(D[j+1][0]-D[j][0])*u,D[j][1]+(D[j+1][1]-D[j][1])*u])}return o}
function bez(a,b,c,d,n=40){const o=[];for(let i=0;i<n;i++){const t=i/n,u=1-t;o.push([0,1].map(j=>u*u*u*a[j]+3*u*u*t*b[j]+3*u*t*t*c[j]+t*t*t*d[j]))}return o}
let slim=3,fat=20,vw=0,vh=0,pageH=0;
// 球场尺寸：x 从左边量，高度从地面往上量
const rig=(w,h)=>{const r=lim(w*.044,23,50),big=w>700,rw=r*1.62,board=w-r*(big?4.6:3.1),rim=h*.56,pw=r*.46;return{r,rw,board,rim,cx:board-rw-r*.42,low:rim-r*.55,top:rim+r*4.1,half:r*3.5,pw,pole:board+r*(big?3.5:2.1)}};
// 支臂的下沿和上沿，都从篮板背后伸到立柱
const arms=({board,half,r,rim,pole,pw})=>{const j=board+half*.4,k=pole+pw,m=rim,L=[[pole,m-r*1.5],[pole,m+r*.2],[pole-(pole-j)*.35,m+r*1],[j,m+r*1.15]],U=[[j,m+r*2.7],[k-(k-j)*.35,m+r*2.5],[k,m+r*1.5],[k,m-r*.5]];return{L,U}};
let NET=1e9;const PLAY=Object.entries(N).slice(0,8).reduce((s,e)=>s+e[1],0);
const box=e=>{const r=(typeof e=='string'?$(e):e).getBoundingClientRect();return{l:r.left+scrollX,r:r.right+scrollX,t:r.top+scrollY,b:r.bottom+scrollY,w:r.width,h:r.height}};
function route(){
  const wrap=box('hero'),pad=parseFloat(getComputedStyle($('hero')).paddingLeft),L=wrap.l+pad,R=wrap.r-pad,out=Math.min(pad*.55,60),lx=L-out,rx=Math.min(vw-8,R+out),turns=[...document.querySelectorAll('[data-turn]')].map(box);
  // 从右边绕回左边：右侧下行，斜着回来，再贴着左边走到下一处
  const back=(from,T,y,open)=>{const rr=Math.min(46,out*1.1),y0=T.t+T.h*.12,ym=T.t+T.h*.5,y1=T.t+T.h*.88,mid=[(L+R)/2,ym],sl=T.h*.07,q=(R-L)*.3;
    return[...bez(from,[from[0]+(rx-from[0])*.7,from[1]],[rx,from[1]+rr*.3],[rx,from[1]+rr*1.1],24),...bez([rx,from[1]+rr*1.1],[rx,from[1]+rr*2],[rx,y0-rr],[rx,y0],24),
      ...bez([rx,y0],[rx,y0+T.h*.3],[mid[0]+q,mid[1]-sl],mid),...bez(mid,[mid[0]-q,mid[1]+sl],[lx,y1-T.h*.3],[lx,y1]),
      ...(open?[[lx,y1],[lx,y]]:[...bez([lx,y1],[lx,y1+rr],[lx,y-rr*2],[lx,y-rr],24),...bez([lx,y-rr],[lx,y-rr*.35],[lx+rr*.35,y],[lx+rr,y],14),[lx+rr,y]])]};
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
  // 球场：沿地面走到篮架，往上画出立柱和伸向篮板的臂，再下来接着走
  const fy=box('floor').t+8,court1=(()=>{const q=rig(R-L,box('court').h),Q=(x,h)=>[L+x,fy-h],o=q.pole,k=o+q.pw,A=arms(q),pl=[[start,fy],Q(o-12,0),...bez(Q(o-12,0),Q(o-4,0),Q(o,4),Q(o,12),8),...bez(...A.L.map(c=>Q(...c)),24)],arm=Q(...A.U[0]);
  pl.push(Q(...A.L[3]),arm,...bez(...A.U.map(c=>Q(...c)),24),Q(k,12),...bez(Q(k,12),Q(k,4),Q(k+4,0),Q(k+12,0),8),[R,fy]);const line=even(pl,N.play);
  {let at=0,b=1e9;line.forEach((c,i)=>{const d=Math.hypot(c[0]-arm[0],c[1]-arm[1]);if(d<b){b=d;at=i}});NET=PLAY+at}return line})();
  // 日历：一行一行来回走，路过做了东西的日子就绕一圈，走完再回到左边，拐去写灵感
  const cal=box('cal'),o=orbit(),xr=Math.min(vw-8,cal.r+Math.min(out,34)),iy=box('sill').t+8,cr=Math.min(46,out*1.1),c=Math.min(o*.95,xr-cal.r+o*.3),weeks={},ly=[];$('cal').style.setProperty('--o',o+'px');
  DAYS.forEach((_,i)=>{const b=box(spot(i)),y=(b.t+b.b)/2;(weeks[Math.round(y)]??=[]).push([(b.l+b.r)/2,y,i])});
  let side=-1,top0=0,low=0;const edge=s=>s<0?lx:xr;
  for(const W of Object.values(weeks)){const v=-side,x0=edge(side),x1=edge(v),y=W[0][1]+o;top0||=y-c;low=y+c;ly.push(...bez([x0,y-c],[x0,y-c*.4],[x0+v*c*.4,y],[x0+v*c,y],12));
    for(const[x,,i]of v>0?W:[...W].reverse()){const w=1+.05*Math.sin(i*2.4),u=1+.05*Math.cos(i*1.7);for(let k=0;k<=36;k++){const t=k/36,a=Math.PI/2-t*Math.PI*2;ly.push([x+v*(Math.cos(a)*o*w+(t-.5)*o*.16),y-o*u+Math.sin(a)*o*u])}}
    ly.push(...bez([x1-v*c,y],[x1-v*c*.4,y],[x1,y+c*.4],[x1,y+c],12),[x1,y+c]);side=v}
  if(side>0){const ye=low+c+6;ly.push(...bez([xr,low],[xr,low+c*.7],[xr-c*.35,ye],[xr-c,ye],14),...bez([xr-c,ye],[xr-(xr-lx)*.4,ye],[lx+(xr-lx)*.3,ye-8],[lx+c,ye],20),...bez([lx+c,ye],[lx+c*.35,ye],[lx,ye+c*.35],[lx,ye+c],14))}
  ly.push(...bez([lx,iy-cr],[lx,iy-cr*.35],[lx+cr*.35,iy],[lx+cr,iy],14),[lx+cr,iy]);
  const il=[];for(let i=0;i<=60;i++){const u=i/60;il.push([start+(R-start)*u,iy+Math.sin(u*8+1)*1.5*Math.sin(u*3.14)])}
  const h=box('heart'),z=Math.min(h.h*.92,h.w*.8),hx=L+Math.min(h.w*.5,z*1.1),hy=h.t+h.h*.48,ht=smooth([[start,hy+z*.42],...HEART.map(([x,y])=>[hx+x*z*1.12,hy+y*z]),[R,hy+z*.42],[vw+30,hy+z*.42]],N.heart);
  const P=[heroP,even(back(h1,turns[0],wy),N.t1),even(wr,N.write),even(back([R,wy],turns[1],gy),N.t2),gp,even(back(gp.at(-1),turns[2],ny),N.t3),even(kb,N.week),even(back([R,ny],turns[3],fy),N.t4),court1,even(back([R,fy],turns[4],top0,1),N.t5),even(ly,N.log),even(il,N.idea),even(back([R,iy],turns[5],hy+z*.42),N.t6),ht];
  // 笔画：往下走粗，往上走细，像真的笔
  slim=lim(vw*.0028,2.2,3.6);fat=lim(s.w*.027,8.5,27);const amp=[1,.3,.06,.3,.16,.3,.05,.3,.2,.3,.22,.06,.3,.62];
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
  if(head<goal){const was=head;head=still.matches?goal:Math.min(goal,head+Math.max(360,(goal-head)*2.1)*dt);if(was<NET&&head>=NET)wakeBall();dirty=true}
  if(!calm||hold.on){const k=Math.max(1,Math.round(dt*120));for(let i=0;i<k;i++)step(1/120);let v=0;for(let i=0;i<head;i+=5)v=Math.max(v,Math.abs(vx[i])+Math.abs(vy[i]));if(!hold.on&&drift<.05&&v<1){dx.fill(0);dy.fill(0);vx.fill(0);vy.fill(0);drift=0;calm=true}dirty=true}
  if(dirty||scrollY-cTop<vh*.12&&cTop>0||cTop+cH-scrollY-vh<vh*.12&&cTop+cH<pageH-1){dirty=false;paint()}
  if(head<goal||!calm||hold.on)raf=requestAnimationFrame(frame)}
function kick(){for(let i=0;calm&&i<TOTAL;i+=3)if(dx[i]||dy[i]||vx[i]||vy[i])calm=false;if(!raf){last=performance.now();raf=requestAnimationFrame(frame)}}
function near(x,y,r){let at=-1,m=r*r;for(let i=0;i<head;i++){const a=X[i]+dx[i]-x,b=Y[i]+dy[i]-y,d=a*a+b*b;if(d<m){m=d;at=i}}return at}
let px=0,py=0,sx=0,sy=0;
const busy=e=>e.target.closest?.('a,button,input,.grid,.court');
addEventListener('pointerdown',e=>{if(still.matches||busy(e)||e.button)return;const i=near(e.pageX,e.pageY,e.pointerType=='mouse'?34:44);if(i<0)return;hold.on=true;hold.i=i;hold.x=dx[i];hold.y=dy[i];sx=e.pageX-hold.x;sy=e.pageY-hold.y;calm=false;document.body.style.cursor='grabbing';if(e.pointerType=='mouse')e.preventDefault();kick()});
addEventListener('pointermove',e=>{const mx=e.pageX-px,my=e.pageY-py;px=e.pageX;py=e.pageY;if(still.matches)return;
  if(hold.on){const a=px-sx,b=py-sy,l=Math.hypot(a,b),c=l>260?260/l:1;hold.x=a*c;hold.y=b*c;return}
  if(e.pointerType!='mouse')return;const i=near(px,py,30),free=i>=0&&!busy(e);document.body.style.cursor=free?'grab':'';
  if(free&&Math.hypot(mx,my)<120){for(let j=-40;j<=40;j++){const n=i+j;if(n>=0&&n<head){const g=Math.exp(-j*j/300);vx[n]+=lim(mx,-14,14)*3*g;vy[n]+=lim(my,-14,14)*3*g}}calm=false;kick()}});
const drop=()=>{if(hold.on){hold.on=false;document.body.style.cursor=''}};addEventListener('pointerup',drop);addEventListener('pointercancel',drop);
addEventListener('scroll',kick,{passive:true});
const again=()=>{place(false);fit();inkSize();kick()};addEventListener('resize',()=>{if(document.documentElement.clientWidth!=vw||Math.abs(innerHeight-vh)>140)again()});
matchMedia('(prefers-color-scheme:dark)').addEventListener('change',()=>{color=getComputedStyle(cv).color;kick();demo.draw(1);spark.draw(1);drawBall()});

/* ---------- 手迹 ---------- */
// 字形骨架来自「手迹」里用的开源字体数据，见 /hand/credits.txt
const B=Object.fromEntries([...'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_'].map((c,i)=>[c,i])),shelf={};let abc=null;
const get=u=>shelf[u]??=fetch(u).then(r=>{if(!r.ok)throw 0;return r.json()}).catch(()=>{delete shelf[u];return{}});
const han=c=>/[\u3400-\u9fff]/.test(c);
function bone(s){const T=[];let i=1;const v=()=>(B[s[i++]]*64+B[s[i++]]-1400)/1000;while(i<s.length){const n=B[s[i++]],p=[];for(let k=0;k<n;k++){const x=v(),y=v();p.push([x,y,(B[s[i++]]*2+20)/100])}T.push(p)}return T}
const rnd=()=>Math.random()*2-1;
// 一块会写字的画布；lines 行以内自动折行
function pen(el,lines){const ic=el.getContext('2d');let rows=[],raf=0,run=0,iw=0,ih=0,ready=false;
  async function write(text){const id=++run,cs=[...text.trim()];const src=c=>han(c)?`/hand/lc/${c.charCodeAt(0)%64}.json`:'/hand/latin.json';
    const G=(await Promise.all(cs.map(async c=>{if(c==' ')return{T:[],w:.35,l:0};const FW={'，':',','。':'.','？':'?','！':'!','：':':','；':';','（':'(','）':')'},d=FW[c]||c,s=(await get(src(d)))[d];if(!s)return null;const T=bone(s),xs=T.flat().map(p=>p[0]),l=Math.min(...xs);return{T,l,w:Math.max(...xs)-l}}))).filter(Boolean);
    if(id!=run)return;const est=G.reduce((s,g)=>s+g.w+.13,0),n=lim(Math.round(Math.sqrt(est*ih/iw*1.1)),1,lines),cap=est/n*1.04;rows=[];let row=[],x=.05;const end=()=>{if(row.length)rows.push({S:row,w:x});row=[];x=.05};
    for(const g of G){if(x+g.w*.6>cap&&rows.length<n-1)end();const k=1+rnd()*.07,dy=rnd()*.035,sh=rnd()*.06,bend=rnd()*.05,q=rnd()*3;for(const p of g.T){const a=rnd()*.018,b=rnd()*.018;row.push(p.map(([u,v,w])=>[x+((u-g.l)+sh*-v+bend*Math.sin(v*4+q)*.4+a)*k,(v+dy+b+bend*Math.sin(u*4+q)*.4)*k,w]))}x+=g.w*k+.1+Math.random()*.06}
    end();ready=true;draw(still.matches?1:0)}
  function draw(done){cancelAnimationFrame(raf);const n=rows.reduce((s,r)=>s+r.S.reduce((a,p)=>a+p.length,0),0);if(!n){ic.clearRect(0,0,el.width,el.height);return}const t0=performance.now(),dur=lim(n*5,500,2600),col=getComputedStyle(el).color,last=rows.at(-1).S.flat(),low=Math.max(.1,...last.map(p=>p[1]+.04)),top=Math.max(.95,...rows[0].S.flat().map(p=>.04-p[1])),gap=1.12,em=Math.min(ih/(top+low+gap*(rows.length-1)),iw/Math.max(...rows.map(r=>r.w)));
    const f=t=>{const u=done?1:lim((t-t0)/dur,0,1);ic.setTransform(1,0,0,1,0,0);ic.clearRect(0,0,el.width,el.height);ic.lineCap='round';ic.strokeStyle=col;let m=n*u;
      rows.forEach((r,j)=>{ic.setTransform(em*dpr,0,0,em*dpr,0,(ih-em*(low+gap*(rows.length-1-j)))*dpr);for(const p of r.S){if(m<=0)break;const L=p.length;for(let i=1;i<L&&m>0;i++,m--){const e=Math.min(1,.45+i/L*4,.22+(L-i)/L*3.2);ic.lineWidth=.05*(p[i][2]+p[i-1][2])/2*e*1.15;ic.beginPath();ic.moveTo(p[i-1][0],p[i-1][1]);ic.lineTo(p[i][0],p[i][1]);ic.stroke()}m--}});
      if(u<1)raf=requestAnimationFrame(f)};raf=requestAnimationFrame(f)}
  const size=()=>{iw=el.clientWidth;ih=el.clientHeight;el.width=iw*dpr;el.height=ih*dpr;if(ready)draw(1)};
  return{write,size,draw}}
const feed=(input,go)=>{let t=0;input.oninput=e=>{if(e.isComposing)return;clearTimeout(t);t=setTimeout(go,180)};input.addEventListener('compositionend',()=>{clearTimeout(t);go()})};
const once=(el,go)=>new IntersectionObserver((es,o)=>{if(es[0].isIntersecting){o.disconnect();go()}},{rootMargin:'0px 0px -12% 0px'}).observe(el);
const demo=pen($('ink'),1),spark=pen($('note'),3);
feed($('text'),()=>demo.write($('text').value));$('form').onsubmit=e=>{e.preventDefault();demo.write($('text').value)};once($('ink'),()=>demo.write($('text').value));

/* ---------- 灵感 ---------- */
const MAIL='kael@kkpcenluv.fun',hello='会自己浇水的花盆？';
once($('note'),()=>{if(!$('spark').value)spark.write(hello)});feed($('spark'),()=>{$('sent').textContent='会打开你的邮件应用，内容已经填好。';spark.write($('spark').value||hello)});
$('send').onsubmit=e=>{e.preventDefault();const t=$('spark').value.trim();if(!t){$('sent').textContent='先写一句你的灵感。';$('spark').focus();return}location.href=`mailto:${MAIL}?subject=${encodeURIComponent('一个灵感')}&body=${encodeURIComponent('Kael，我有个灵感：\n\n'+t+'\n\n')}`;$('sent').textContent=`没有弹出邮件的话，直接写到 ${MAIL} 也行。`};
$('copy').onclick=async()=>{try{await navigator.clipboard.writeText(MAIL);$('copy').textContent='已复制'}catch{$('copy').textContent=MAIL}setTimeout(()=>$('copy').textContent='复制邮箱',2400)};

/* ---------- 球场 ---------- */
let ballRaf=0,ballLast=0;const wakeBall=()=>{if(!ballRaf){ballLast=performance.now();ballRaf=requestAnimationFrame(roll)}};
/* 球：一个真的在转的球面，缝线和颗粒都贴在球面上 */
const ball=$('ball'),bc=ball.getContext('2d'),grab=$('grab'),court=$('court');
const sph=(lon,lat)=>[Math.sin(lon)*Math.cos(lat),Math.sin(lat),Math.cos(lon)*Math.cos(lat)],unit=v=>{const l=Math.hypot(...v);return v.map(x=>x/l)};
const SEAM=[];{const ring=(f,a,b)=>{const p=[];for(let i=0;i<=72;i++)p.push(unit(f(a+(b-a)*i/72)));SEAM.push(p)};
  ring(a=>[Math.cos(a),0,Math.sin(a)],0,6.2832);ring(a=>[0,Math.cos(a),Math.sin(a)],0,6.2832);
  for(const k of[-1,1])ring(a=>[k*(.86+.2*Math.cos(2*a)),Math.sin(a)*.95,Math.cos(a)*.62],0,6.2832)}
const PEB=Array.from({length:230},(_,i)=>{const y=1-2*(i+.5)/230,a=i*2.39996,q=Math.sqrt(1-y*y);return[Math.cos(a)*q,y,Math.sin(a)*q]});
const mul=(a,b)=>[a[3]*b[0]+a[0]*b[3]+a[1]*b[2]-a[2]*b[1],a[3]*b[1]-a[0]*b[2]+a[1]*b[3]+a[2]*b[0],a[3]*b[2]+a[0]*b[1]-a[1]*b[0]+a[2]*b[3],a[3]*b[3]-a[0]*b[0]-a[1]*b[1]-a[2]*b[2]],norm=q=>{const l=Math.hypot(...q);return q.map(x=>x/l)};
const HOME=norm([.16,-.1,.2,1]);let quat=[...HOME];
const turn=a=>{const s=Math.sin(a/2);quat=norm(mul([.12*s,.42*s,-.9*s,Math.cos(a/2)],quat))};
let bw=0,bh=0,sky=0,G=rig(900,400),bx=0,by=0,ux=0,uy=0,mode='rest',net=0,netV=0,squash=0,back=false,score5=0,fresh=1,trail=[];
try{score5=Math.max(0,parseInt(localStorage.getItem('made'))||0)}catch{}
const floorY=()=>sky+bh+8,GRAV=2300;
function sphere(x,y,r,ink,paper,sq){const[a,b,c,d]=quat,M=[1-2*(b*b+c*c),2*(a*b-c*d),2*(a*c+b*d),2*(a*b+c*d),1-2*(a*a+c*c),2*(b*c-a*d),2*(a*c-b*d),2*(b*c+a*d),1-2*(a*a+b*b)],P=([u,v,w])=>[(M[0]*u+M[1]*v+M[2]*w)*r,-(M[3]*u+M[4]*v+M[5]*w)*r,M[6]*u+M[7]*v+M[8]*w];
  bc.save();bc.translate(x,y);bc.scale(1+sq*.7,1-sq);bc.beginPath();bc.arc(0,0,r,0,7);bc.fillStyle=ink;bc.fill();bc.clip();
  bc.fillStyle=paper;bc.globalAlpha=.42;for(const p of PEB){const[u,v,w]=P(p);if(w>.12){bc.beginPath();bc.arc(u,v,r*.017*w+.15,0,7);bc.fill()}}bc.globalAlpha=1;
  bc.strokeStyle=paper;bc.lineCap='round';const line=(L,k,f)=>{let p=P(L[0]);for(let i=1;i<L.length;i++){const q=P(L[i]);if(q[2]>.02&&p[2]>.02){bc.lineWidth=r*k*(.35+.65*q[2])*(f?f(i,L):1);bc.beginPath();bc.moveTo(p[0],p[1]);bc.lineTo(q[0],q[1]);bc.stroke()}p=q}};
  for(const L of SEAM)line(L,.062);
  // 暗面用排线，像钢笔画的
  bc.strokeStyle=paper;bc.lineWidth=Math.max(.8,r*.022);bc.globalAlpha=.8;for(let i=0;i<7;i++){const q=.97-i*.05,l=.62-i*.075;bc.beginPath();bc.arc(0,0,r*q,.85-l,.85+l);bc.stroke()}
  bc.restore()}
// 斜着看的篮架：X 往右，H 往上，Z 往里。篮板朝左，正对投篮的人
let grown=0,tilt=0,tiltV=0;
const at3=(X,H,Z)=>[X+Z*.4,floorY()-H-Z*.27],sag=(X,H)=>H+tilt*(G.board-X);
function path(P,w,k=1){const n=(P.length-1)*k;if(n<=0)return;bc.lineWidth=w;bc.beginPath();bc.moveTo(...P[0]);for(let i=1;i<=Math.ceil(n);i++){const u=Math.min(1,n-i+1);bc.lineTo(P[i-1][0]+(P[i][0]-P[i-1][0])*u,P[i-1][1]+(P[i][1]-P[i-1][1])*u)}bc.stroke()}
const shut=(P,f)=>{bc.beginPath();P.forEach((p,i)=>i?bc.lineTo(...p):bc.moveTo(...p));bc.closePath();bc[f]()};
function drawBoard(c,paper){const{r,board:x,low,top,half:z,rim,pole,pw}=G,g=k=>lim(grown*2.2-k,0,1),t=r*.22;bc.lineCap=bc.lineJoin='round';bc.strokeStyle=c;
  // 立柱下半截的护垫
  const a=pole-r*.26,b=pole+pw+r*.26,h=r*3.3*g(0),y=floorY();if(h>1){bc.fillStyle=c;bc.beginPath();bc.roundRect(a,y-h-r*.25,b-a,h,r*.16);bc.fill();}
  // 两条臂之间的斜杆
  const A=arms(G),lo=bez(...A.L,20).reverse(),hi=bez(...A.U,20),T=[lo[1],hi[4],lo[7],hi[10],lo[14]].map(p=>[p[0],y-p[1]]);path(T,r*.055,g(.2));
  const F=(Z,H)=>at3(x,H,Z),B=[F(-z,low),F(-z,top),F(z,top),F(z,low)];
  // 玻璃板：正面、厚度、反光
  bc.globalAlpha=g(.5);bc.fillStyle=paper;shut(B,'fill');bc.fillStyle=c;bc.globalAlpha=.1*g(.5);shut(B,'fill');bc.globalAlpha=1;
  bc.save();bc.beginPath();B.forEach((p,i)=>i?bc.lineTo(...p):bc.moveTo(...p));bc.closePath();bc.clip();bc.globalAlpha=.5;for(let i=0;i<6;i++){const u=.42+i*.075;path([F(z*(u-.28),top-r*.3),F(z*(u+.34),top-r*(1.5-i*.09))],r*.026,g(1))}bc.globalAlpha=1;bc.restore();
  bc.globalAlpha=g(.6);bc.fillStyle=c;shut([B[3],B[0],[B[0][0],B[0][1]+t*.9],[B[3][0],B[3][1]+t*.9]],'fill');bc.globalAlpha=1;
  path([...B,B[0]],r*.1,g(.2));
  const s=r*1.15,H0=rim+r*.42,H1=rim+r*2.05;path([F(-s,H0),F(-s,H1),F(s,H1),F(s,H0),F(-s,H0)],r*.075,g(.7));
  // 篮筐和篮板之间的座
  const e=G.cx+G.rw;bc.fillStyle=c;bc.globalAlpha=g(.8);shut([at3(x,rim+r*.3,-r*.42),at3(x,rim+r*.3,r*.42),at3(x,rim-r*.3,r*.42),at3(x,rim-r*.3,-r*.42)],'fill');shut([at3(e-r*.1,sag(e,rim),-r*.34),at3(e-r*.1,sag(e,rim),r*.34),at3(x,rim,r*.4),at3(x,rim,-r*.4)],'fill');bc.globalAlpha=1}
const CORD=14,LEV=[1,.88,.76,.67,.61,.62],DEEP=2.35;
// 球穿过时把网撑开；net 是左右摆，后半圈先画，前半圈盖在球上
function drawNet(c,front){const g=lim(grown*2.2-1.1,0,1);if(!g)return;const m=LEV.length-1,cy=by+G.r;bc.strokeStyle=bc.fillStyle=c;bc.lineCap='round';
  const pt=(i,j)=>{const t=j/m*g,a=(i+(j%2)/2)/CORD*Math.PI*2+.1,H=sag(G.cx,G.rim)-G.r*DEEP*t*(1-Math.min(.34,Math.abs(net)*.16)*t);let q=G.rw*(1+(LEV[j]-1)*g);const d=(cy-H)/G.r;let sx=0;if(j&&Math.abs(d)<1&&cy<G.rim+G.r&&Math.abs(bx-G.cx)<G.rw*.7){q=Math.max(q,G.r*1.05*Math.sqrt(1-d*d));}if(cy<G.rim+G.r&&Math.abs(bx-G.cx)<G.rw)sx=(bx-G.cx)*.6*t*Math.exp(-d*d*.35);return[at3(G.cx+q*Math.cos(a)+net*t*t*G.r*.55+sx,H,q*Math.sin(a)),Math.sin(a)]};
  const w=Math.max(1,G.r*(front?.052:.034));bc.globalAlpha=front?1:.55;bc.lineWidth=w;bc.beginPath();const K=[];
  for(let j=0;j<m;j++)for(let i=0;i<CORD;i++){const[a,za]=pt(i,j);for(const o of j%2?[0,1]:[-1,0]){const[b,zb]=pt(i+o,j+1);if((za+zb<0)==front){bc.moveTo(...a);bc.lineTo(...b);if(j<m-1)K.push(b)}}}
  bc.stroke();bc.beginPath();for(const k of K){bc.moveTo(k[0]+w*.95,k[1]);bc.arc(k[0],k[1],w*.95,0,7)}bc.fill();bc.globalAlpha=1}
function drawRim(c,paper,front){const g=lim(grown*2.2-.9,0,1),P=[];for(let i=0;i<=32;i++){const a=(front?Math.PI:0)+i/32*Math.PI,X=G.cx+G.rw*Math.cos(a);P.push(at3(X,sag(X,G.rim),G.rw*Math.sin(a)))}bc.lineCap=front?'round':'butt';bc.strokeStyle=c;path(P,G.r*.21,g);bc.strokeStyle=paper;bc.globalAlpha=.8;path(P.map(p=>[p[0],p[1]-G.r*.03]),G.r*.035,g);bc.globalAlpha=1}
// 正字：一横、一竖、短横、短竖、长横
const ZH=[[.12,.1,.9,.07],[.52,.1,.5,.9],[.53,.46,.86,.44],[.22,.46,.21,.9],[.02,.93,1,.89]],jit=n=>{const x=Math.sin(n*127.1+31)*43758.5;return(x-Math.floor(x)-.5)};
function drawScore(c){const s=lim(bw*.05,30,56),gap=s*1.3,per=Math.max(1,Math.floor((G.cx-G.rw-s*.6)/gap)),all=Math.ceil(score5/5),skip=Math.max(0,all-per*2);bc.fillStyle=c;
  for(let i=skip*5;i<score5;i++){const g=Math.floor(i/5)-skip,x=(g%per)*gap+2,y=sky+10+Math.floor(g/per)*s*1.4,[a,b,e,f]=ZH[i%5],u=i==score5-1?fresh:1,j=k=>jit(i*7+k)*.07,p=[a+j(1),b+j(2)],q=[e+j(3),f+j(4)],nx=-(q[1]-p[1]),ny=q[0]-p[0],l=Math.hypot(nx,ny),bow=jit(i+99)*.09;
    for(let k=0;k<=30*u;k++){const t=k/30,m=Math.sin(t*Math.PI)*bow,w=s*(.044+.03*Math.cos(t*2.6)**2)*Math.min(1,.5+t*6,(1-t)*5+.45);bc.beginPath();bc.arc(x+(p[0]+(q[0]-p[0])*t+nx/l*m)*s,y+(p[1]+(q[1]-p[1])*t+ny/l*m)*s,w,0,7);bc.fill()}}}
// 从现在的位置投到筐里要多大的初速度
function aim(){const top=Math.max(by,G.rim)+bh*.3,v=Math.sqrt(2*GRAV*(top-by)),t=v/GRAV+Math.sqrt(2*(top-G.rim)/GRAV);return[(G.cx-bx)/t,v,t]}
const hung=()=>head>=NET;
function drawBall(){if(!bw)return;const cs=getComputedStyle(ball).color,paper=getComputedStyle(document.body).backgroundColor,fl=floorY();bc.setTransform(dpr,0,0,dpr,0,0);bc.clearRect(0,0,bw,sky+bh+16);
  drawScore(cs);
  const up=hung();if(up&&mode=='rest'&&!score5){const[a,b,t]=aim();bc.fillStyle=cs;bc.globalAlpha=.5;for(let i=3;i<24;i++){const q=t*i/24.5;bc.beginPath();bc.arc(bx+a*q,fl-G.r-(by+b*q-GRAV*q*q/2),1.5+i*.05,0,7);bc.fill()}bc.globalAlpha=1}
  if(up){drawBoard(cs,paper);drawRim(cs,paper,false);drawNet(cs,false)}
  sphere(bx,fl-1-G.r-by+squash*G.r*.8,G.r,cs,paper,squash);if(up){drawNet(cs,true);if(Math.abs(bx-G.cx)<G.rw+G.r&&by<G.rim&&by>G.rim-G.r*4){bc.save();bc.beginPath();bc.arc(bx,fl-1-G.r-by,G.r,0,7);bc.clip();drawNet(paper,true);bc.restore()}drawRim(cs,paper,true)}
  grab.style.transform=`translate(${bx-G.r*1.25}px,${bh+8-G.r*2.25-by}px)`}
function thump(x,y,power){if(still.matches||!built)return;const c=box('court'),i0=PLAY,tx=c.l+x,ty=c.b+8-y;let at=-1,m=1e9;for(let i=i0;i<Math.min(head,i0+N.play);i++){const d=(X[i]-tx)**2+(Y[i]-ty)**2;if(d<m){m=d;at=i}}if(at<0||m>2500)return;for(let j=-60;j<=60;j++){const n=at+j;if(n>=0&&n<head)vy[n]+=power*Math.exp(-j*j/420)}calm=false;kick()}
function goal(){score5++;fresh=0;netV+=9;ux*=.3;uy*=.55;try{localStorage.setItem('made',score5)}catch{}$('made').textContent=`进了，一共 ${score5} 个`}
function shoot(){if(mode=='held')return;const[a,b]=aim(),sure=Math.random()<.72,e=((sure?(Math.random()-.5)*.3:Math.random()<.75?-1.05-Math.random()*.25:1.5+Math.random()*.5)*G.rw)/Math.max(60,Math.abs(G.cx-bx));ux=a*(1+e);uy=b;back=false;mode='fly';wakeBall()}
function fly(h){uy-=GRAV*h;const old=by;bx+=ux*h;by+=uy*h;turn(ux*h/G.r);const cy=by+G.r,oc=old+G.r;
  if(uy<0&&oc>=G.rim&&cy<G.rim&&Math.abs(bx-G.cx)<G.rw*.72)goal();
  // 筐沿两点、篮板
  if(uy<0||cy>G.rim)for(const x of[G.cx-G.rw,G.cx+G.rw]){const a=bx-x,b=cy-G.rim,l=Math.hypot(a,b);if(l<G.r*.96&&l>0&&(b>-G.r*.2)){const nx=a/l,ny=b/l,v=ux*nx+uy*ny;bx=x+nx*G.r*.96;by=G.rim+ny*G.r*.96-G.r;if(v<0){ux-=1.5*v*nx;uy-=1.5*v*ny;netV+=ux>0?2:-2;tiltV-=lim(-v*.0022,.2,2)*(x<G.cx?1:.4)}}}
  if(cy>G.low&&cy<G.top&&ux>0&&bx+G.r>G.board&&bx-ux*h<G.board){bx=G.board-G.r;ux*=-.55;tiltV+=.5}
  if(bx<G.r){bx=G.r;ux=Math.abs(ux)*.6}if(bx>bw-G.r){bx=bw-G.r;ux=-Math.abs(ux)*.6}
  if(by<=0){by=0;if(uy<-90){thump(bx,0,lim(-uy*.34,60,460));squash=lim(-uy/9000,0,.17);uy*=-.7}else uy=0;ux*=.965;if(!uy)ux*=1-1.5*h;if(!uy&&Math.abs(ux)<14){ux=0;mode='rest'}}}
function roll(t){ballRaf=0;const dt=Math.min(.025,(t-ballLast)/1000||.016);ballLast=t;let busy=false;
  if(mode=='fly'){for(let i=0;i<4&&mode=='fly';i++)fly(dt/4);busy=true}
  if(mode=='held')busy=true;
  if(mode=='rest'){
    if(back||bx>G.cx-G.rw*2.4){back=true;const o=bx,to=bw*.24;bx+=(to-bx)*(still.matches?1:Math.min(1,dt*2.6));turn((bx-o)/G.r);if(Math.abs(bx-to)<1.5)back=false;busy=true}
    {by=0;const d=back?1:quat.reduce((s,x,i)=>s+x*HOME[i],0),g=d<0?-1:1;if(Math.abs(d)<.9999){quat=norm(quat.map((x,i)=>x+(HOME[i]*g-x)*Math.min(1,dt*4)));busy=true}}}
  squash*=Math.exp(-dt*16);if(squash<.002)squash=0;else busy=true;
  netV+=(-190*net-7*netV)*dt;net+=netV*dt;if(Math.abs(net)+Math.abs(netV)*.05<.004)net=netV=0;else busy=true;
  if(hung()&&grown<1){grown=still.matches?1:Math.min(1,grown+dt*.85);busy=true}
  tiltV+=(-900*tilt-11*tiltV)*dt;tilt+=tiltV*dt;if(Math.abs(tilt)+Math.abs(tiltV)*.03<.0008)tilt=tiltV=0;else busy=true;
  if(fresh<1){fresh=still.matches?1:Math.min(1,fresh+dt*3.2);busy=true}
  drawBall();if(busy)ballRaf=requestAnimationFrame(roll)}
court.onclick=e=>{if(e.target!=grab||!e.detail)shoot()};
const at=e=>{const c=court.getBoundingClientRect();return[e.clientX-c.left,c.bottom+8-e.clientY-G.r]};let gx=0,gy=0,moved=0;
grab.onpointerdown=e=>{if(e.button)return;e.preventDefault();grab.setPointerCapture(e.pointerId);const[x,y]=at(e);gx=bx-x;gy=by-y;moved=0;back=false;mode='held';trail=[[e.timeStamp,x,y]];wakeBall()};
grab.onpointermove=e=>{if(mode!='held')return;const[x,y]=at(e),o=bx;moved+=Math.hypot(x-trail.at(-1)[1],y-trail.at(-1)[2]);bx=lim(x+gx,G.r,bw-G.r);by=lim(y+gy,0,bh+sky*.5);turn((bx-o)/G.r*.6);trail.push([e.timeStamp,x,y]);while(trail.length>2&&e.timeStamp-trail[0][0]>90)trail.shift()};
grab.onpointerup=e=>{if(mode!='held')return;mode='fly';if(moved<6){shoot();return}const a=trail[0],b=trail.at(-1),d=Math.max(.016,(e.timeStamp-a[0])/1000),k=lim(2400/(Math.hypot(b[1]-a[1],b[2]-a[2])/d||1),0,1);ux=(b[1]-a[1])/d*k;uy=(b[2]-a[2])/d*k;
  // 方向大致对就帮一把，手机上也投得进
  const s=aim();if(uy>300&&ux>0&&bx<G.cx){const T=uy/GRAV+Math.sqrt(Math.max(0,uy*uy/GRAV**2-2*(G.rim-by)/GRAV)),land=bx+ux*T;if(uy*uy>2*GRAV*Math.max(0,G.rim-by)&&Math.abs(land-G.cx)<bw*.3)ux+=((G.cx-bx)/T-ux)*.88}};
grab.onpointercancel=()=>{if(mode=='held'){ux=uy=0;mode='fly'}};
function ballSize(){const o=bw;bw=court.clientWidth;bh=court.clientHeight;sky=Math.round(bh*.55);G=rig(bw,bh);ball.style.width=bw+'px';ball.style.height=sky+bh+16+'px';ball.width=bw*dpr;ball.height=(sky+bh+16)*dpr;grab.style.width=grab.style.height=G.r*2.5+'px';bx=o?lim(bx*bw/o,G.r,bw-G.r):bw*.2;if(mode=='rest')by=0;drawBall()}

const inkSize=()=>{demo.size();spark.size();ballSize()};
place(false);fit();inkSize();
document.fonts?.ready.then(()=>{place(false);kick()});
