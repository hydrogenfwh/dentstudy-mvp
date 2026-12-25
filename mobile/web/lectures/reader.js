'use strict';
const $=id=>document.getElementById(id);
const api='/api/v1/teeth/lectures/';
const mobile=()=>matchMedia('(max-width:820px)').matches;
let books,book,page=1,me,seq=0,searchSeq=0,expiry,poll,debounce,toastTimer,selection,marks=[],mode=false,authEpoch=0;
const read=(key,fallback)=>{try{return JSON.parse(localStorage.getItem('lectures-v1:'+key))??fallback}catch{return fallback}};
function write(key,data){try{localStorage.setItem('lectures-v1:'+key,JSON.stringify(data));return true}catch{return false}}
const node=(tag,text,cls)=>{const n=document.createElement(tag);if(text!=null)n.textContent=text;if(cls)n.className=cls;return n};
function jump(id,p=1,anchor=''){return '#/'+id+'/'+p+(anchor?'/'+anchor:'')}
function link(href,label){const a=node('a',label);a.href=href;return a}
function toast(msg){clearTimeout(toastTimer);$('toast').hidden=false;$('toast').textContent=msg;toastTimer=setTimeout(()=>$('toast').hidden=true,2350)}
function errorText(e){return e.status===429?'操作较快，稍等几秒再试。':'暂时无法加载，请检查网络后重试。'}
async function req(path){
 const r=await fetch(api+path,{headers:{'X-DentStudy-Reader':'1'},credentials:'same-origin',cache:'no-store',signal:AbortSignal.timeout(15000)});
 if(!r.ok&&r.status!==403)throw Object.assign(Error('unavailable'),{status:r.status});
 const d=await r.json();if(d.error&&d.error!=='vip_required')throw Error('denied');return d
}
function dismiss(){
 for(const d of document.querySelectorAll('dialog[open]'))d.close();
 $('hits').replaceChildren();$('caption').textContent='';$('zoom').firstElementChild.removeAttribute('src');
 $('commit').hidden=true;selection=null;searchSeq++;clearTimeout(debounce);
}
let resumePosition;
function forget(){
 if(!$('reader').hidden && !$('page').hidden && me){
  resumePosition={hash:location.hash,viewer:me.viewer,y:window.scrollY};
 }
 dismiss();clearTimeout(expiry);clearTimeout(poll);seq++;authEpoch++;
 $('page').replaceChildren();marks=[];$('reader').hidden=true;$('shelf').hidden=true;
}
function same(a,b){return a&&b&&a.vip===b.vip&&String(a.viewer)===String(b.viewer)}
function adopt(d){
 me={viewer:d.viewer,vip:d.vip,trial:d.trial};
 clearTimeout(expiry);clearTimeout(poll);
 if(me.vip)expiry=setTimeout(refresh,Math.max(1000,Math.min(1800000,d.remainingSeconds*1000)));
 poll=setTimeout(validate,45000);
}
async function validate(){
 if(document.hidden)return;
 const check=authEpoch;
 try{
  const d=await req('access');if(check!==authEpoch)return;
  if(!same(me,d))return refresh();
  adopt(d)
 }catch{if(check===authEpoch&&me?.vip)refresh()}
}
function refresh(){forget();if(!document.hidden)route()}
window.addEventListener('pagehide',forget);
window.addEventListener('pageshow',e=>{if(e.persisted)refresh()});
document.addEventListener('visibilitychange',()=>{if(document.hidden)forget();else route()});
window.addEventListener('storage',e=>{if(!e.key||/flutter\.(?:userId|token|email)/.test(e.key))refresh()});
function water(parent){
 let grid=parent.querySelector('.water');
 if(!grid){grid=node('div',null,'water');grid.setAttribute('aria-hidden','true');parent.append(grid)}
 const fill=()=>{
  const cells=Math.max(1,Math.ceil(parent.offsetWidth/150))*Math.ceil((parent.offsetHeight+150)/135);
  if(cells===grid.childElementCount)return;
  grid.replaceChildren(...Array.from({length:cells},()=>node('span','dentstudy.uno')))
 };
 new ResizeObserver(fill).observe(parent);fill()
}
water($('paper'));water($('photo'));
function shelf(){
 $('reader').hidden=true;$('shelf').hidden=false;$('size').hidden=true;$('langs').hidden=true;
 document.title='八科讲义 · 齿间 DentStudy';
 $('introText').textContent=me.vip?'VIP 已包含全部讲义，点击学科开始阅读。':'每科可免费阅读前 20 页，VIP 已包含完整讲义。';
 $('books').replaceChildren(...books.map((b,i)=>{
   const a=link(jump(b.id)),group=node('div');
   group.append(node('b',b.name),node('small','第 '+b.ed+' 版 · '+b.pages+' 页 · '+b.figures+' 幅图表'));
   a.append(node('span',String(i+1).padStart(2,'0'),'badge'),group,node('i','›'));return a
 }));
}
function updateMenu(){
 const list=[['','使用说明',1,'intro'],['','章节目录',2,'contents'],...book.toc];
 const active=list.filter(v=>v[2]<=page).at(-1);
 $('chapters').replaceChildren(...list.map(row=>{
   let [n,label,p,id]=row;
   const a=link(jump(book.id,p,id));a.append(node('small',(p>me.trial&&!me.vip?'VIP · ':'')+p),node('span',(n?n+'　':'')+label));
   if(active===row)a.classList.add('active');return a
 }));
}
function jumpTo(id){
 if(!id){window.scrollTo(0,0);return}
 const dest=id==='highlight'?$('page').querySelector('mark'):$(id);
 if(!dest||!$('page').contains(dest)){window.scrollTo(0,0);return}
 const item=dest.closest('.unit')||(dest.classList.contains('anchor')?dest.nextElementSibling:dest);
 const focus=item||dest;focus.classList.add('target');
 requestAnimationFrame(()=>{if(focus.isConnected)focus.scrollIntoView({block:'start'})});
 setTimeout(()=>focus.classList.remove('target'),2350)
}
// A saved pre-split URL may have an old page number and a stable block ID.
// Current URLs win. Only retry if the requested anchor isn't on that page.
function formerLink(p,target){
 let shifted=p;
 for(const [source,,ids] of book.splits||[]){
  if(source<p)shifted++;
  if(source===p && ids.includes(target))return shifted+1;
 }
 return shifted
}
async function route(){
 if(document.hidden)return;
 const current=++seq;authEpoch++;dismiss();
 $('status').hidden=true;$('toc').hidden=mobile();$('page').replaceChildren();$('locked').hidden=true;
 $('reader').hidden=true;$('shelf').hidden=true;
 const wait=setTimeout(()=>{if(current===seq){$('status').hidden=false;$('status').textContent='正在打开讲义…'}},290);
 try{
  const [id,n,target]=location.hash.slice(1).split('/').slice(1);
  if(!books||!id){
   const d=await req('catalog');if(current!==seq)return;books=d.books;adopt(d)
  }
  book=books.find(e=>e.id===id);
  if(!book){shelf();window.scrollTo(0,0);return}
  page=clamp(Math.floor(Number(n))||1,1,book.pages);
  const requested=page;
  const chapter=target && book.toc.find(entry=>entry[3]===target);
  if(chapter)page=chapter[2];
  let d=await req(book.id+'/page/'+page);if(current!==seq)return;
  if(!d.error && target && !chapter && /^[bgwsi][0-9-]+$/.test(target) &&
     !d.body.includes('id="'+target+'"')){
   const shifted=formerLink(page,target);
   if(shifted!==page && shifted<=book.pages){
    const moved=await req(book.id+'/page/'+shifted);if(current!==seq)return;
    if(moved.error || moved.body.includes('id="'+target+'"')){d=moved;page=shifted}
   }
  }
  if(page!==requested)history.replaceState(history.state,'',jump(id,page,target));
  adopt(d);
  document.title=book.name+' · '+page+' / '+book.pages+' · 齿间';
  $('reader').hidden=false;$('size').hidden=false;$('langs').hidden=false;
  $('course').textContent=book.name;
  $('access').textContent=me.vip?'VIP · 完整阅读':'试读前 '+me.trial+' 页';
  $('num').max=book.pages;$('num').value=page;$('total').textContent=book.pages;
  $('prev').disabled=page<=1;$('next').disabled=page>=book.pages||!!d.error;
  $('markBtn').disabled=!!d.error;
  $('locked').hidden=!d.error;$('trial').href=jump(id,me.trial);
  $('page').hidden=!!d.error;updateMenu();
  if(d.error){highlightMode(false);window.scrollTo(0,0);return}
  // Only the private build script's allowlisted, page-scoped HTML is inserted here.
  $('page').innerHTML=d.body;
  marks=loadMarks(page);
  renderMarks();highlightMode(mode);
  const saved=resumePosition;
  resumePosition=null;
  if(saved && saved.hash===location.hash && saved.viewer===me.viewer){
   requestAnimationFrame(()=>{if(seq===current)window.scrollTo(0,saved.y)})
  }else jumpTo(target)
 }catch(e){
  if(current!==seq)return;
  $('status').hidden=false;$('status').textContent=errorText(e);
  const b=node('button','重新加载');b.onclick=route;$('status').append(b)
 }finally{clearTimeout(wait);if(current===seq&&(!$('reader').hidden||!$('shelf').hidden))$('status').hidden=true}
}
const clamp=(v,lo,hi)=>Math.max(lo,Math.min(hi,v));
function go(p){location.hash=jump(book.id,clamp(Math.round(p),1,book.pages))}
window.addEventListener('hashchange',route);
$('prev').onclick=()=>go(page-1);$('next').onclick=()=>go(page+1);
$('num').onchange=()=>{if(+$('num').value>0)go(+$('num').value);else $('num').value=page};
$('num').onkeydown=e=>{if(e.key==='Enter')e.target.blur()};
$('tocBtn').onclick=()=>{$('toc').hidden=!$('toc').hidden};
$('closeToc').onclick=()=>$('toc').hidden=true;
function theme(on){document.documentElement.classList.toggle('dark',on);$('theme').textContent=on?'日间':'夜间';write('dark',on)}
theme(read('dark',matchMedia('(prefers-color-scheme:dark)').matches));
$('theme').onclick=()=>theme(!document.documentElement.classList.contains('dark'));
const sizes=[16,17,19,21,23];let size=read('size',1);
function resize(){document.documentElement.style.setProperty('--size',sizes[size]+'px');write('size',size)}
resize();$('size').onclick=()=>{size=(size+1)%sizes.length;resize();toast('正文字号 '+sizes[size])};
function lang(zh){
 document.documentElement.classList.toggle('noEnglish',zh);$('langs').textContent=zh?'中文':'中英';$('langs').setAttribute('aria-pressed',String(zh));write('zh',zh)
}
lang(read('zh',false));$('langs').onclick=()=>lang(!document.documentElement.classList.contains('noEnglish'));
document.addEventListener('click',e=>{
 const a=e.target.closest('a');
 if(e.target.closest('[data-close]'))e.target.closest('dialog').close();
 if(mobile()&&!e.target.closest('#tocBtn')&&(!e.target.closest('#toc')||a))$('toc').hidden=true;
 if(a&&a.hash&&a.hash===location.hash){e.preventDefault();dismiss();jumpTo(a.hash.split('/')[3])}
});
function showPhoto(pic){
 const image=$('zoom').querySelector('img');image.src=pic.src;image.alt=pic.alt;image.className='';
 $('caption').textContent=pic.closest('figure')?.querySelector('figcaption')?.textContent||pic.alt;
 $('photo').showModal()
}
$('zoom').onclick=e=>{if(e.target.tagName==='IMG')e.target.classList.toggle('large')};
$('photo').onclose=()=>$('zoom').firstElementChild.removeAttribute('src');
$('page').onkeydown=e=>{if(e.target.matches('.plate')&&['Enter',' '].includes(e.key)){e.preventDefault();showPhoto(e.target.querySelector('img'))}};
for(const dialog of document.querySelectorAll('dialog'))dialog.addEventListener('click',e=>{
 if(e.target!==dialog)return;const r=dialog.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)dialog.close()
});
function searchPanel(){
 $('panelTitle').textContent='查找 · '+book.name;
 $('filters').hidden=false;$('query').value='';$('kind').value='';
 for(const [id,label,options] of [['school','全部院校',book.schools],['year','全部年份',book.years]])
  $(id).replaceChildren(...['',...options].map(x=>new Option(x||label,x)));
 $('hits').replaceChildren();$('resultInfo').textContent=me.vip?'可按关键词、院校或年份查找。':'搜索范围为本学科前 20 页。';
 $('panel').showModal();$('query').focus()
}
$('searchBtn').onclick=searchPanel;
async function find(){
 const request=++searchSeq;
 const params=new URLSearchParams({q:$('query').value.trim(),kind:$('kind').value,school:$('school').value,year:$('year').value});
 $('hits').replaceChildren();
 if(![...params.values()].some(Boolean)){$('resultInfo').textContent='输入关键词或选择筛选项。';return}
 try{
  const d=await req(book.id+'/find?'+params);
  if(request!==searchSeq||!$('panel').open)return;
  if(!same(me,d))return refresh();
  $('resultInfo').textContent=(me.vip?'全文':'试读区')+' · '+(d.results.length===50?'显示前 50 条':d.results.length+' 条结果');
  for(const [p,id,txt,tag] of d.results){
   const a=link(jump(book.id,p,id));a.append(node('b','第 '+p+' 页 · '+({exam:'历年考点',term:'英汉术语',text:'正文'}[tag])),node('span',txt));$('hits').append(a)
  }
 }catch(e){if(request===searchSeq)$('resultInfo').textContent=errorText(e)}
}
$('query').oninput=()=>{clearTimeout(debounce);searchSeq++;debounce=setTimeout(find,300)};
for(const key of ['kind','year','school'])$(key).onchange=()=>{clearTimeout(debounce);if(key==='kind'&&$('kind').value==='term'){$('year').value='';$('school').value=''}else if(key!=='kind')$('kind').value='exam';find()};
// Keep the original device-local highlights. A page split can bisect a range.
// Read only the matching slice of v1 until this viewer edits the new page.
const originalKey=p=>'marks:'+me.viewer+':'+book.id+':'+p;
const keyFor=p=>book.splits?'chapter:'+originalKey(p):originalKey(p);
function ranges(value){
 return Array.isArray(value)?value.filter(r=>Array.isArray(r)&&Number.isInteger(r[0])&&Number.isInteger(r[1])&&r[0]>=0&&r[0]<r[1]):[]
}
function loadMarks(p){
 const current=read(keyFor(p),null);
 if(current!==null || !book.splits)return ranges(current);
 let old=p,start=0,end=Infinity;
 for(const [i,[source,cut]] of book.splits.entries()){
  const next=source+i+1;
  if(next>p){if(next===p+1)end=cut;break}
  old--;
  if(next===p)start=cut;
 }
 return ranges(read(originalKey(old),[])).filter(([s,e])=>s<end&&e>start)
  .map(([s,e])=>[Math.max(start,s)-start,Math.min(end,e)-start])
}
function highlightMode(on){
 mode=on;$('page').classList.toggle('marking',on);$('markBtn').setAttribute('aria-pressed',String(on));
 $('hint').hidden=!on;$('commit').hidden=true;selection=null;
 if(!on)window.getSelection()?.removeAllRanges()
}
$('markBtn').onclick=()=>highlightMode(!mode);
function renderMarks(){
 const root=$('page');
 for(const mark of root.querySelectorAll('mark[data-i]'))mark.replaceWith(...mark.childNodes);
 root.normalize();
 const walker=document.createTreeWalker(root,NodeFilter.SHOW_TEXT);const nodes=[];
 for(let part;part=walker.nextNode();)nodes.push(part);
 let pos=0;
 for(const n of nodes){
  const length=n.length;
  for(let i=marks.length-1;i>=0;i--){
   const [s,e]=marks[i];if(s>=pos+length||e<=pos)continue;
   const r=document.createRange();r.setStart(n,Math.max(0,s-pos));r.setEnd(n,Math.min(length,e-pos));
   const m=node('mark');m.dataset.i=i;r.surroundContents(m)
  }
  pos+=length
 }
}
function getOffsets(r){
 const before=document.createRange();before.selectNodeContents($('page'));before.setEnd(r.startContainer,r.startOffset);
 const pos=before.toString().length;return [pos,pos+r.toString().length]
}
function storeMarks(){
 window.getSelection()?.removeAllRanges();selection=null;$('commit').hidden=true;
 marks.sort((a,b)=>a[0]-b[0]);
 marks=marks.reduce((list,m)=>{const last=list.at(-1);if(last&&last[1]>=m[0])last[1]=Math.max(last[1],m[1]);else list.push(m);return list},[]);
 renderMarks();
 if(!write(keyFor(page),marks))toast('本设备无法存储，划线仅本次可见。')
}
function addMark(r){if(r&&r[1]>r[0]){marks.push(r);storeMarks()}}
document.addEventListener('selectionchange',()=>{
 if(!mode)return;const s=window.getSelection();
 if(!s||!s.rangeCount||s.isCollapsed||!$('page').contains(s.anchorNode)||!$('page').contains(s.focusNode)){
  $('commit').hidden=true;selection=null;return
 }
 const r=s.getRangeAt(0);
 if(r.toString().length>480){s.removeAllRanges();toast('请分段选择要标记的文字。');return}
 selection=getOffsets(r);$('commit').hidden=false
});
$('commit').onpointerdown=e=>{e.preventDefault();addMark(selection)};
$('commit').onclick=()=>addMark(selection);
$('page').onclick=e=>{
 const el=e.target;
 const pic=el.closest('.plate')?.querySelector('img');if(pic){showPhoto(pic);return}
 if(el.closest('a,summary,button')||!window.getSelection()?.isCollapsed)return;
 const existing=el.closest('mark');
 if(existing){marks.splice(Number(existing.dataset.i),1);storeMarks();toast('已移除高光');return}
 if(!mode)return;
 const hit=el.closest('p,.blk,h1,h2,h3,td,th,figcaption');if(!hit)return;
 const r=document.createRange();r.selectNodeContents(hit);if(r.toString().length<=480)addMark(getOffsets(r))
};
$('marksBtn').onclick=()=>{
 dismiss();$('filters').hidden=true;$('panelTitle').textContent='我的划线 · '+book.name;
 let count=0;
 for(let i=1;i<=(me.vip?book.pages:me.trial);i++){
   const m=loadMarks(i);if(!m.length)continue;count+=m.length;
   const a=link(jump(book.id,i,'highlight'));a.textContent='第 '+i+' 页　·　'+m.length+' 处高光';$('hits').append(a)
 }
 $('resultInfo').textContent=count?'本机保存了 '+count+' 处高光。':'轻点「高光」后选择正文或点按整段。';
 $('panel').showModal()
};
function isInput(e){return e.target.closest?.('input,textarea,select')}
for(const action of ['copy','cut','paste','contextmenu','dragstart'])document.addEventListener(action,e=>{if(!isInput(e))e.preventDefault()});
document.addEventListener('keydown',e=>{
 if(e.key==='Escape')$('toc').hidden=true;
 if((e.ctrlKey||e.metaKey)&&!isInput(e)&&['a','s','c','x','v','p'].includes(e.key.toLowerCase()))e.preventDefault();
 if(isInput(e)||e.metaKey||e.ctrlKey||e.altKey||$('reader').hidden||document.querySelector('dialog[open]'))return;
 if(e.key==='ArrowLeft'&&!$('prev').disabled)go(page-1);
 if(e.key==='ArrowRight'&&!$('next').disabled)go(page+1)
});
route();
