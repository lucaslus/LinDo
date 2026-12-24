// Run with DevEco installed. Optional first argument is an older entry/src/main/ets directory.
// Use the actual ArkTS loader & bridge with deterministic transport, OS and ImageKit doubles.
// Times end at binding the image source. This does not simulate the display or frame rate.
const assert = require('node:assert/strict')
const path = require('node:path')
const devEco = process.env.DEVECO_HOME || '/Applications/DevEco-Studio.app/Contents'
const ts = require(path.join(devEco, 'tools/hvigor/hvigor/node_modules/typescript'))
const fs = require('fs'), crypto = require('crypto')
const root = path.resolve(process.argv[2] || path.join(__dirname,'../harmony-app/entry/src/main/ets')) + '/'
const legacy = !fs.existsSync(root+'core/network/ImageDownloadQueue.ets')
const read = name => fs.readFileSync(root + name + '.ets','utf8')
const noop = () => {}
const defaultMocks = new Proxy({}, {get:()=>noop})
const lib = {
  SessionStore:{saveSessionCookies:async()=>{}, refreshSavedAccountCookiesIfPresent:async()=>{}},
  util:{Base64Helper: class {}}, DiagnosticLogger:defaultMocks, EchGatewayBridge:defaultMocks,
  NotificationItem:class {}, sha256Hex:s=>crypto.createHash('sha256').update(s).digest('hex'),
  asRecord:x=>x, readNum:(o,k,d)=>o[k]??d
}
const singletonModules = new Set(['core/network/LindoCoreSyncDispatcher'])
const singletonModuleCache = new Map()
function load(name, src=read(name)) {
  if (singletonModules.has(name) && singletonModuleCache.has(name)) {
    return singletonModuleCache.get(name)
  }
  const code=ts.transpileModule(src,{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2021}}).outputText
  let exports={}
  new Function("exports","require","AppStorage",code)(exports,()=>lib,{get:()=>true})
  Object.assign(lib,exports)
  if (singletonModules.has(name)) {
    singletonModuleCache.set(name, exports)
  }
  return exports
}
let liveRustSyncCalls = 0
if (!legacy && fs.existsSync(root + 'core/network/LindoCoreSyncDispatcher.ets')) {
  const hostLindoCoreAddon = require('../crates/lindo-core/target/host-napi/lindo_core_host.node')
  const { LindoCoreSyncDispatcher: HostCoreSync } = load('core/network/LindoCoreSyncDispatcher')
  HostCoreSync.registerInvoker((cmd, argsJson) => {
    liveRustSyncCalls += 1
    return hostLindoCoreAddon.callCoreSync(cmd, argsJson)
  })
}
load('core/site/LinuxDoEmojiCatalog')
load('core/model/LinuxDoModels')
for (const dep of [
  'ui/layout/ScrollPhysics',
  'ui/layout/LayoutMetrics',
  'core/storage/SessionModels',
  'core/network/bridge/BridgeTypes',
  'core/network/discourse/DiscourseClientModels',
  'core/network/discourse/DiscourseMappers',
  'core/network/discourse/TopicBookmarkIdCache',
  'core/network/discourse/AvatarCache',
  'core/network/discourse/UploadShortUrlResolver',
  'core/network/discourse/NotificationReadQueue',
  'core/network/discourse/NotificationService',
  'core/network/discourse/SearchService',
  'core/network/discourse/AuthExchangeService',
  'core/network/policy/PolicyFallbackAdapters',
  'core/network/bridge/CookieJarGateway',
  'core/network/bridge/ChallengeLoopHint',
]) {
  if (fs.existsSync(root + dep + '.ets')) load(dep)
}
load('core/network/WebBridgeContract')
const {NetworkPolicyEngine:N}=load('core/network/NetworkPolicyEngine')
const {ArkWebApiBridge:B}=load('core/network/ArkWebApiBridge')
const {DiscourseClient:C}=load('core/network/DiscourseClient')
const state=load('state/AppState')
const part = (src,start,end) => {
  const a=src.indexOf(start), b=src.indexOf(end,a+start.length)
  assert.ok(a>=0 && b>a, start)
  return src.slice(a,b)
}
const tick=()=>new Promise(res=>setImmediate(res))
const {resolveAvatarUrl}=load('core/theme/LinDoPalette')
let store=new Map(), storeBytes=new Map(), log=[], hook=[], counts={}, start=1700000000000, now=start, seq=0, tasks=new Map(), shortWrite=false,failDecode=false,delay=100,peak=0,active=0,peakHost=0,hosts=new Map()
const data=Buffer.alloc(1200,1)
const fakePng=Buffer.concat([Buffer.from([0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a]),Buffer.alloc(128,7)])
const op=k=>counts[k]=(counts[k]||0)+1
const writeStoreBytes=(p,a)=>{
  const u8=a instanceof Uint8Array?new Uint8Array(a):new Uint8Array(a.slice(0))
  store.set(p,u8.byteLength);storeBytes.set(p,u8)
}
lib.fileIo={accessSync:p=>{op('access');return store.has(p)}, statSync:p=>{op('stat');return {size:store.get(p)||0}},
  openSync:p=>{op('open');return {fd:p}}, writeSync:(p,a)=>{op('write');writeStoreBytes(p,a);return a.byteLength},
  closeSync:()=>op('close'),renameSync:(p,q)=>{op('rename');store.set(q,store.get(p));store.delete(p);if(storeBytes.has(p)){storeBytes.set(q,storeBytes.get(p));storeBytes.delete(p)}},
  OpenMode:{READ_ONLY:0,CREATE:1,TRUNC:2,WRITE_ONLY:4}}
Object.assign(lib.fileIo,{
  stat:async p=>{op('asyncStat'); if(!store.has(p))throw Error('ENOENT');return {size:store.get(p)}},
  open:async p=>{op('asyncOpen');return {fd:p}},
  read:async (p,buf,opts)=>{
    op('asyncRead')
    const raw=storeBytes.get(p)
    if(!raw)return 0
    const off=opts?.offset||0
    const len=Math.min(opts?.length||buf.byteLength,buf.byteLength,Math.max(0,raw.byteLength-off))
    if(len<=0)return 0
    new Uint8Array(buf).set(raw.subarray(off,off+len),0)
    return len
  },
  write:async (p,a)=>{op('asyncWrite');writeStoreBytes(p,a);return a.byteLength-Number(shortWrite)},
  close:async()=>op('asyncClose'),rename:async(p,q)=>{op('asyncRename');store.set(q,store.get(p));store.delete(p);if(storeBytes.has(p)){storeBytes.set(q,storeBytes.get(p));storeBytes.delete(p)}},
  unlink:async p=>{store.delete(p);storeBytes.delete(p)},listFileSync:()=>[...store.keys()].map(p=>path.basename(p)),unlinkSync:p=>{store.delete(p);storeBytes.delete(p)}
})
lib.image={createImageSource:()=>({
  getImageInfo:async()=>({size:{width:144,height:144}}),
  createPixelMap:async()=>{op('decode');if(failDecode)throw Error('decode');return {getPixelBytesNumber:()=>144*144*4,release:async()=>{}}},
  release:async()=>op('release')
}),createImagePacker:()=>({
  packToFile:async(_pm,fd)=>{op('pack');writeStoreBytes(fd,fakePng)},
  release:async()=>{}
})}
lib.fileUri={getUriFromPath:p=>{op('uri');return 'file://'+p}}
lib.util.Base64Helper=class{decodeSync(s){return Buffer.from(s,'base64')}}
lib.EchGatewayBridge={__proto__:defaultMocks,setBusyChecker:noop,extractHostFromUrl:s=>new URL(s).hostname,isGatewayActive:()=>false}
const {DiagnosticLogger:logger}=load('core/diagnostics/DiagnosticLogger')
logger.recordMediaObservation=(status,ms,via)=>hook.push({status,ms,via})
logger.warn=logger.debug=logger.info=noop
const mockReq=async url=>{
  let m={url,dispatched:now-start}
  log.push(m)
  const host=new URL(url).hostname
  hosts.set(host,(hosts.get(host)||0)+1)
  peakHost=Math.max(peakHost,hosts.get(host))
  peak=Math.max(peak,++active)
  await new Promise(r=>setTimeout(r,delay))
  hosts.set(host,hosts.get(host)-1)
  active--
  m.returned=now-start
}
lib.http={createHttp:()=>({request:async(url,opts)=>{await mockReq(url);return {responseCode:200,result:data.buffer,header:{'content-type':'image/png'}}},destroy:noop}),RequestMethod:{GET:'GET'},HttpDataType:{ARRAY_BUFFER:1}}
if(!legacy){
  load('core/network/AvatarMemoryCache')
  load('core/network/ImageDownloadQueue')
  if(fs.existsSync(root+'core/render/SvgRasterNormalizer.ets'))load('core/render/SvgRasterNormalizer')
}
const {EchImageCache:K}=load('core/network/EchImageCache')
const ui=read('components/EchImage')
const {Cell}=load('ui','import {ArkWebApiBridge,EchImageCache,fileUri,AvatarTiming,DiagnosticLogger} from "native"; export class Cell {'+
  part(ui,'  aboutToDisappear()', '  private onForegroundChanged(')+
  (legacy?'':part(ui,'  private onMediaRecoveryEpochChanged()', '  private cancelRequest('))+
  part(ui,legacy?'  private trySyncCachedUri(':'  private cancelRequest(', '  private revealDecodedImage(')+'}')
const {Avatar}=load('avatar','import {resolveAvatarUrl,normalizeAbsoluteLinuxDoUrl,DiscourseClient} from "mock"; export class Avatar {'+
  part(read('components/SmartAvatar'),'  private avatarUrl()', '  private showingMotion(')+'}')
const b=B.shared()
b.originReady=true
b.controller={runJavaScript:async script=>{
 const location={origin:'https://linux.do'},window={location,LinDoJsBridge:{onBinaryResult:(id,ok,msg)=>b.completeBinaryRequest(id,ok,msg)}}
 const fetch=async(url,opts)=>{await mockReq(url);return {ok:true,status:200,headers:{get:()=>null},blob:async()=>({size:data.length})}}
 class FileReader{readAsDataURL(){this.result='data:image/png;base64,'+data.toString('base64');this.onloadend()}}
 new Function('window','location','fetch','FileReader',script)(window,location,fetch,FileReader)
}}
global.setTimeout=(fn,ms)=>{let id=++seq;tasks.set(id,{id,t:now+ms,fn});return id}
global.clearTimeout=id=>tasks.delete(id)
Date.now=()=>now
K.cacheDir='/mock'
const urls=(type,n)=>Array.from({length:n},(_,i)=> type==='avatar'?resolveAvatarUrl('/user_avatar/linux.do/test'+i+'/{size}/1.png',144):
 type==='emoji'?'https://linux.do/images/emoji/twemoji/test'+i+'.png?v=12':
 type==='cdnemoji'?'https://cdn.ldstatic.com/images/emoji/twemoji/test'+i+'.png?v=12':
 type==='motion'?'https://linux.do/user_avatar/linux.do/test'+i+'/original/1.gif':
 type==='post'?'https://linux.do/uploads/default/test'+i+'.png': 'https://cdn.ldstatic.com/photos/img'+i+'.png')
const get=(url,cb,autoComplete=true)=>{
 let cell=Object.assign(new Cell(),{url,fallbackUrl:'',localUri:'',loadSeq:0,showLoadingIcon:false,
   staticAvatar:url.startsWith('https://cdn.ldstatic.com/user_avatar/'),fadeTimerId:-1,shimmerTimerId:-1,
   onLoadFailed:noop,onLoadFailureDetailed:noop})
 Object.defineProperty(cell,'loaded',{set(f){if(f){cb(now-start);if(!legacy && autoComplete)cell.reportAvatar(true)}}})
 cell.startLoad(true)
 return cell
}
async function drain(){
 for(let i=0;i<2000;i++){
   await tick()
   if(!tasks.size)return
   let task=[...tasks.values()].sort((a,b)=>a.t-b.t||a.id-b.id)[0]
   tasks.delete(task.id)
   now=task.t
   task.fn()
 }
 throw Error('timer overflow')
}
function reset(warm='cold',fg=true) {
  assert.equal(tasks.size,0)
  start=now+=30000
  counts={};log=[];hook=[];peak=0;peakHost=0
  if(warm!=='warm'){K.memoryUriMap.clear();K.pathMap.clear();K.nonSvgImgPathSet?.clear();lib.AvatarMemoryCache?.clear()}
  if(warm==='cold'){store.clear();storeBytes.clear()}
  K.writesSincePrune=0
  N.resetForTest()
  logger.clear()
  b.lastForegroundFinishedAtMs=fg?now:0
}
function settled() {
  assert.equal(K.inFlight.size,0)
  assert.equal(active,0)
  if(!legacy){
    assert.equal(K.queue.waiting.length,0)
    assert.equal(K.queue.active.length,0)
    assert.ok(peak<=8 && peakHost<=6)
  } else assert.equal(K.activeCount,0)
}
async function scenario(name,type,n,fg=true,warm='cold',abandon=false) {
  reset(warm,fg)
  const pre=urls(type,n),target=urls('avatar',6)
  const others=pre.map(url=>get(url,noop))
  // Let requests start, then leave the old list before the first response.
  await tick()
  if(abandon)others.forEach(c=>c.aboutToDisappear())
  const waits=[]
  const cells=target.map(url=>get(url,t=>waits.push(t)))
  await drain()
  settled()
  assert.equal(waits.length,6)
  assert.ok(hook.every(item=>item.ms===delay))
  if(!legacy){
    assert.ok(cells.every(c=>c.avatarPixels))
    for (const key of ['access','stat','open','write','close','rename']) assert.equal(counts[key]||0,0)
    if(warm==='warm'){
      assert.equal(counts.asyncStat||0,0)
      assert.equal(counts.decode||0,0)
    }
    if(warm!=='cold')assert.equal(log.length,0)
    if(type==='emoji')assert.ok(log.every(r=>r.url.startsWith('https://cdn.ldstatic.com/')))
    if(abandon)assert.ok(log.length<=12)
    if(warm==='cold')assert.ok(waits.at(-1)<=(name==='stale'?delay+80:delay*3))
    assert.equal(counts.decode,counts.release)
  }
  console.log(name,JSON.stringify({first:waits[0],last:waits.at(-1),requests:log.length,peak,peakHost,counts}))
  if(!legacy && name==='body')console.log('diagnostic',logger.summarizeAvatars(now))
}
async function mixed(){
  reset()
  const ready=[],thumbs=urls('avatar',6),animated=urls('motion',6)
  for(let i=0;i<6;i++){
    const row=Object.assign(new Avatar(),{visible:true,motionEnabled:true,foreground:true,animatedAvatar:animated[i],
      avatarTemplate:thumbs[i],sizeVp:38,palette:{isLightweight:false},decodedStatic:'',failedStatic:''})
    let started=false
    const animate=()=>{if(!started&&row.motionUrl()){started=true;get(row.motionUrl(),noop)}}
    get(row.avatarUrl(),t=>{ready.push(t);row.decodedStatic=thumbs[i];animate()})
    animate()
  }
  await drain()
  settled()
  assert.equal(log.length,12)
  assert.equal(ready.length,6)
  if(!legacy)assert.equal(ready.at(-1),delay)
  console.log('mixed motion',JSON.stringify({ready,requests:log.length}))
}
async function checkInline() {
  const chat=read('components/ChatPanelOverlay'), post=read('components/PostRichContent')
  const visible=source=>'changeVisibility(visible:boolean){'+part(source,'.onVisibleAreaChange([0], (visible: boolean) => {','\n    })').split('=> {')[1]+'}'
  const {Chat,Post}=load('inline',`
    import {EchImageCache} from "native"
    export class Chat {
      ${part(chat,'  private cancelEmojiRequests(): void {','  private generation:')}
      ${part(chat,'  private loadEmojis(): void {','  build() {')}
      ${visible(chat)}
    }
    export class Post {
      ${part(post,'  private cancelEmojiRequests(): void {','  aboutToDisappear(): void {')}
      ${part(post,'  private prefetchEmojisFromCurrentBlocks(): void {','  private toggleKeyInList')}
      ${visible(post)}
    }`)
  const [a,b,c]=urls('emoji',3)
  const chatRow=Object.assign(new Chat(),{emojiRequests:new Set(),spans:[a,a,b].map(emojiUrl=>({emojiUrl})),images:new Map()})
  const block=url=>({spans:[{kind:'emoji',url}],listItems:[],tableHeaderRich:[],tableRowsRich:[],innerBlocks:[]})
  const postRow=Object.assign(new Post(),{cachedEmojiUris:new Map(),failedEmojiUrls:new Set(),loadingEmojiUrls:new Map(),emojiRefreshTick:0,
    computeRichBlocks:()=>[block(a),block(b)],expandedQuoteBlocks:new Map([['quote',[block(c)]]])})
  reset()
  chatRow.loadEmojis()
  postRow.prefetchEmojisFromCurrentBlocks()
  postRow.scanBlockListForEmojis([block(c)])
  assert.equal(K.inFlight.size,3)
  assert.equal(chatRow.emojiRequests.size,2)
  chatRow.changeVisibility(false)
  postRow.changeVisibility(false)
  assert.equal(K.inFlight.size,0)
  await drain()
  settled()
  assert.equal(log.length,0)
  chatRow.changeVisibility(true)
  postRow.changeVisibility(true)
  assert.equal(K.inFlight.size,3)
  await drain()
  settled()
  assert.equal(log.length,3)
  assert.equal(chatRow.images.size,2)
  assert.equal(postRow.cachedEmojiUris.size,3)
  assert.equal(postRow.emojiRefreshTick,3)
  assert.equal(chatRow.emojiRequests.size,0)
  assert.equal(postRow.loadingEmojiUrls.size,0)
  console.log('PASS inline chat, post and expanded quote cancellation + resume')
}

async function checks(){
  reset()
  const url=urls('avatar',1)[0]
  let bound=0
  const cells=Array.from({length:10},()=>get(url,()=>bound++))
  cells[0].aboutToDisappear()
  await drain()
  assert.equal(bound,9)
  assert.equal(log.length,1)
  console.log('10 subscribers',JSON.stringify({bound,requests:log.length,counts}))
  if(legacy)return
  assert.equal(counts.asyncStat,1)
  assert.equal(counts.decode,1)
  assert.equal(counts.asyncWrite,1)
  settled()
  // Losing the last subscriber before storage lookup finishes must skip network.
  reset()
  const gone=get(url,()=>assert.fail('detached image bound'))
  gone.aboutToDisappear()
  await drain()
  assert.equal(log.length,0)
  settled()
  reset()
  let displayed=0
  const paused=get(url,()=>displayed++)
  paused.changeVisibility(false)
  await drain()
  assert.equal(displayed,0)
  paused.changeVisibility(true)
  await drain()
  assert.equal(displayed,1)
  settled()

  // A corrupt on-disk hit gets one network replacement, never a retry loop.
  reset()
  store.set(K.buildDiskPath(url),1200)
  failDecode=true
  const corrupt=get(url,noop,false)
  await drain()
  assert.equal(log.length,0)
  assert.equal(corrupt.localUri,'file://'+K.buildDiskPath(url))
  corrupt.handleDecodeError(corrupt.localUri,corrupt.loadSeq)
  await drain()
  assert.equal(log.length,1)
  corrupt.handleDecodeError(corrupt.localUri,corrupt.loadSeq)
  await drain()
  assert.equal(log.length,1)
  assert.equal(corrupt.failed,true)
  assert.equal(store.size,0)
  failDecode=false
  settled()

  // New arrivals cannot starve ordinary images or exceed the global limit.
  reset()
  const streaming=urls('avatar',60),regular=urls('cdnemoji',20),external=urls('image',5)
    .map(s=>s.replace('cdn.ldstatic.com','example.test'))
  let complete=0
  for(const item of [...streaming,...regular,...external]) get(item,()=>complete++)
  await drain()
  settled()
  assert.equal(complete,85)
  assert.equal(peak,8)
  assert.equal(peakHost,6)
  // The initial eight slots include two other-host requests. After four more
  // avatars on this busy host the next eligible ordinary request must run.
  const firstRegular=log.findIndex(r=>r.url===regular[0])
  assert.ok(firstRegular>=0 && firstRegular<=8+4)
  assert.ok(log.findIndex(r=>r.url===regular[5])<log.findIndex(r=>r.url===streaming.at(-1)))
  console.log('mixed load',JSON.stringify({complete,peak,peakHost}))

  // A reused cell ignores old URLs, including a late callback from a slow request.
  reset()
  const pair=urls('avatar',2), results=[]
  const reused=get(pair[0],()=>results.push(reused.localUri))
  await tick()
  reused.url=pair[1]
  reused.startLoad(false)
  await drain()
  assert.deepEqual(results,['file://'+K.buildDiskPath(pair[1])])
  settled()
  const memory=lib.AvatarMemoryCache
  assert.ok(memory.byteCount>0)
  K.clearDiskCache()
  assert.equal(memory.byteCount,0)
  assert.equal(K.peekAvatar(pair[1]),undefined)
  reset()
  const inflight=K.request(url,true)
  await tick()
  K.clearDiskCache()
  await drain()
  assert.equal((await inflight.result).uri,'')
  assert.equal(memory.byteCount,0)
  assert.equal(store.size,0)
  settled()
  // Private uploaded images must not seed the public PixelMap pool or survive an owner change.
  reset()
  const privateUrl='https://linux.do/uploads/default/1.png'
  const old=K.request(privateUrl,true)
  await tick()
  b.sessionGen++
  await drain()
  assert.equal((await old.result).uri,'')
  assert.equal(store.size,0)
  const other=K.request(privateUrl,true)
  await drain()
  assert.ok((await other.result).uri)
  assert.equal(memory.byteCount,0)
  settled()
  // Short writes never promote a corrupt file. A decoder mismatch uses the file URI.
  reset()
  shortWrite=true
  const broken=K.request(url,true)
  await drain()
  shortWrite=false
  assert.equal((await broken.result).uri,'')
  assert.equal(store.size,0)
  failDecode=true
  const retry=K.request(url,true)
  await drain()
  failDecode=false
  assert.ok((await retry.result).uri)
  assert.equal((await retry.result).pixels,undefined)
  assert.equal(counts.release,1)
  settled()
  // Test LRU pressure and explicit invalidation without keeping a real bitmap alive.
  reset()
  const px={getPixelBytesNumber:()=>288*288*4}
  for(let i=0;i<25;i++)memory.put('k'+i,px)
  memory.get('k0')
  memory.put('k25',px)
  assert.equal(memory.get('k0'),px)
  assert.equal(memory.get('k1'),undefined)
  assert.ok(memory.byteCount<=8*1024*1024)
  assert.equal(memory.entries.size,25)
  memory.clear()
  assert.equal(memory.byteCount,0)
  assert.equal(K.normalizeImageUrl('/images/emoji/twemoji/smile.png?v=12'),
    'https://cdn.ldstatic.com/images/emoji/twemoji/smile.png?v=12')
  for (const path of ['/uploads/site/emoji.png','/secure-uploads/x.png','/images/emoji/../private/file.png',
    '/images/emoji/twemoji/smile.png?signature=x','/images/emoji/twemoji/smile.png?X-Amz-Signature=x']){
    assert.equal(K.normalizeImageUrl(path),'https://linux.do'+path)
  }
  reset()
  // CDN routing must obey the same cooldowns as origin media, even after switching transport.
  for (const block of [()=>N.noteMediaRateLimit(false,'5'),()=>N.recordServerRateLimit(5000),()=>{b.verifyingActive=true}]) {
    reset()
    block()
    const blocked=[K.request('/images/emoji/twemoji/smile.png?v=12'),K.request(url,true)]
    await drain()
    assert.equal(log.length,0)
    for (const ticket of blocked) assert.equal((await ticket.result).uri,'')
    settled()
    b.verifyingActive=false
  }
  reset()
  const before=K.request('/images/emoji/twemoji/smile.png?v=12')
  const again=K.request('https://cdn.ldstatic.com/images/emoji/twemoji/smile.png?v=12')
  await drain()
  assert.equal(log.length,1)
  assert.equal((await before.result).uri,(await again.result).uri)
  const testRow=Object.assign(new Avatar(),{visible:true,motionEnabled:true,foreground:true,animatedAvatar:'https://linux.do/uploads/test.gif',
    avatarTemplate:url,sizeVp:38,palette:{isLightweight:false},decodedStatic:'',failedStatic:''})
  assert.equal(testRow.motionUrl(),'')
  testRow.failedStatic=url
  assert.equal(testRow.motionUrl(),testRow.animatedAvatar)
  testRow.foreground=false
  assert.equal(testRow.motionUrl(),'')
  testRow.foreground=true
  testRow.palette.isLightweight=true
  assert.equal(testRow.motionUrl(),'')
  const metric=new lib.AvatarTiming()
  Object.assign(metric,{queueMs:20,networkMs:71,diskMs:6,decodeMs:9,networkAttempts:1,decoded:true})
  logger.recordAvatarWork(metric)
  logger.recordAvatar(metric,110,4,true)
  const summary=logger.getAvatarSummary60s()
  assert.match(summary,/totalP95Ms=110 avgMs\[queue=20 fetch=71 io=6 decode=9 render=4\]/)
  assert.ok(!summary.includes('https:')&&!summary.includes('test0'))
  assert.equal(logger.summarizeAvatars(now+60001),'')
  logger.clear()
  assert.equal(logger.summarizeAvatars(now),'')
  console.log('PASS subscriptions, reuse, account isolation, clear, short writes, fallback, LRU, CDN scope, cooldowns and metrics')
}
async function verifyAvatarRaces(){
  const [url,other,third]=urls('avatar',3)
  for(const cancel of [false,true]){
    reset()
    urls('cdnemoji',4).forEach(url=>K.request(url))
    const ordinary=K.request(url)
    await tick()
    assert.equal(K.queue.waiting.length,1)
    const promoted=K.request(url,true)
    if(cancel)promoted.cancel()
    await tick()
    assert.equal(K.queue.waiting.length,0)
    assert.equal(log[4].dispatched,0)
    await drain()
    assert.equal(log.length,5)
    assert.ok((await ordinary.result).uri)
    assert.equal(!!K.peekAvatar(url),!cancel)
    assert.equal(counts.decode||0,cancel?0:1)
    if(!cancel){
      const stats=counts.asyncStat
      get(url,noop)
      assert.equal(counts.asyncStat,stats)
    }
    settled()
  }
  for(const cancel of [false,true]){
    reset()
    store.set(K.buildDiskPath(url),1200)
    failDecode=true
    const cells=Array.from({length:10},()=>get(url,noop,false))
    if(cancel) cells.shift().aboutToDisappear()
    await drain()
    failDecode=false
    const fail=c=>c.handleDecodeError(c.localUri,c.loadSeq)
    fail(cells[4])
    fail(cells[2])
    await drain()
    // Delivery of a decode error can lag behind installation of the replacement.
    cells.filter((_,i)=>i!==4&&i!==2).reverse().forEach(fail)
    await drain()
    assert.equal(log.length,1)
    assert.ok(cells.every(c=>c.avatarPixels&&!c.failed))
    assert.ok(store.has(K.buildDiskPath(url)))
    assert.ok(K.peekAvatar(url))
    settled()
  }
  reset()
  const cells=Array.from({length:10},()=>get(url,noop))
  cells[0].aboutToDisappear()
  await drain()
  assert.match(logger.summarizeAvatars(now),/ok=9\/9 .*net=1 decoded=1 shared=9 .*fetch=\d+ io=\d+ decode=\d+/)
  const original=lib.http.createHttp, gateway=lib.EchGatewayBridge
  try{
    lib.EchGatewayBridge={...gateway,isGatewayActive:()=>true,shouldMitmHost:()=>true,
      getCaCertPath:()=>'',getListenPort:()=>1,isEchDirectActive:()=>true,rotateStickyIp:noop}
    for (const mode of ['429','verify','retry-after']){
      reset()
      const traffic=[]
      lib.http.createHttp=()=>({destroy:noop,request:async(url)=>{
        const i=traffic.length
        traffic.push(now-start)
        await new Promise(resolve=>setTimeout(resolve,i===0?50:100))
        if(!i&&mode==='verify')b.verifyingActive=true
        return {responseCode:i===0?(mode==='429'?429:200):502,result:data.buffer,
          header:(i===0&&mode==='429')||(i===1&&mode==='retry-after')?{'retry-after':'30'}:{'content-type':'image/png'}}
      }})
      get(url,noop)
      get(other,noop)
      await drain()
      assert.equal(traffic.length,2)
      if(mode==='429'){
        const fresh=get(third,noop)
        await drain()
        assert.equal(fresh.lastFailureTransient,true)
        assert.match(logger.summarizeAvatars(now),/net=2 /)
        assert.equal(traffic.length,2)
      }
      b.verifyingActive=false
      settled()
    }
  } finally {
    lib.http.createHttp=original
    lib.EchGatewayBridge=gateway
    b.verifyingActive=false
  }
  for(const mode of ['visible','hidden','session','source']){
    reset()
    N.noteMediaRateLimit(false,'30')
    const subscribers=Array.from({length:3},()=>Object.assign(get(url,noop),{appInForeground:true,
      visible:true,allowRecoveryAutoResume:true,autoResumeCountForUrl:0}))
    await tick()
    assert.ok(subscribers.every(c=>c.failed&&c.lastFailureTransient))
    assert.equal(log.length,0)
    if(mode==='hidden')subscribers.forEach(c=>c.changeVisibility(false))
    if(mode==='session')b.sessionGen++
    if(mode==='source')subscribers.forEach(c=>{c.url='file://local.png';c.startLoad(true)})
    await drain()
    assert.equal(log.length,mode==='visible'?1:0)
    if(mode==='visible'){
      assert.ok(log[0].dispatched>=30000)
      assert.ok(subscribers.every(c=>!c.failed&&c.avatarPixels))
      subscribers.forEach(c=>c.onMediaRecoveryEpochChanged())
      await drain()
      assert.equal(log.length,1)
    }
    settled()
  }
  console.log('PASS late decode, promotion, shared work, cooldown and visible-only resume')
}
let completed=false
process.once('beforeExit',()=>{
  if (!completed && !process.exitCode) {
    console.error('Replay exited with an unresolved promise')
    process.exitCode=1
  }
})
;(async()=>{
  delay=Number(process.env.LINDO_AVATAR_MOCK_MS||100)
  assert.ok(delay>=25 && delay<=1000)
  console.log('mode',legacy?'baseline':'optimized','delayMs',delay)
  await scenario('only','',0)
  await scenario('warm','',0,true,'warm')
  await scenario('disk','',0,true,'disk')
  await scenario('emoji','emoji',6)
  await scenario('body','post',6)
  await scenario('gif','motion',6)
  await scenario('stale','post',12,true,'cold',true)
  await scenario('scroll','image',24,false,'cold',true)
  await mixed()
  await checks()
  if(!legacy){
    await checkInline()
    await verifyAvatarRaces()
    // @username normalization in DiscourseClient avatar cache
    C.cacheUserAvatar('@Alice', '/user_avatar/linux.do/alice/{size}/1_2.png')
    assert.equal(C.getCachedUserAvatar('alice'), '/user_avatar/linux.do/alice/{size}/1_2.png')
    assert.equal(C.getCachedUserAvatar('@alice'), '/user_avatar/linux.do/alice/{size}/1_2.png')
    // Transient status=0 failure with zero cooldown auto-retries at 900ms and recovers
    reset()
    const origHttp=lib.http.createHttp
    let attempts=0
    try{
      const retryUrl=urls('avatar',1)[0]
      lib.http.createHttp=()=>({destroy:noop,request:async(u)=>{
        attempts++
        await mockReq(u)
        if(attempts<=2)throw new Error('transient_socket_reset')
        return {responseCode:200,result:data.buffer,header:{'content-type':'image/png'}}
      }})
      const retryCell=Object.assign(new Cell(),{url:retryUrl,fallbackUrl:'',localUri:'',loadSeq:0,showLoadingIcon:false,
        staticAvatar:true,fadeTimerId:-1,shimmerTimerId:-1,recoveryTimerId:-1,visible:true,appInForeground:true,
        allowRecoveryAutoResume:true,autoResumeCountForUrl:0,onLoadFailed:noop,onLoadFailureDetailed:noop})
      retryCell.startLoad(true)
      await drain()
      assert.equal(attempts,3)
      assert.ok(retryCell.avatarPixels && !retryCell.failed)
      settled()
    }finally{
      lib.http.createHttp=origHttp
    }

    // BDD Scenario: Topic 3379845 Floor 16 giant raster-to-SVG posters offscreen-rasterize once (Stage A + Stage B),
    // warm scroll recycle does 0 re-rasterizations while keeping raw .svg for PostSignatureView,
    // pre-upgrade cached .svg migrates locally with 0 network fetches, and >48KB corrupt SVG never falls back raw.
    async function verifyGiantSvgRasterCache() {
      const origHttp2 = lib.http.createHttp
      const origImage2 = lib.image
      const origCtrl2 = b.controller
      const svgAUrl = 'https://cdn3.ldstatic.com/original/4X/7/b/d/7bddfe372c8035267f7b22aa520542e8dc92be3d.svg'
      const svgBUrl = 'https://cdn3.ldstatic.com/original/4X/c/e/b/cebf630c0c4d6093bacb901d15ff10926752cc7b.svg'
      const corruptSvgUrl = 'https://cdn3.ldstatic.com/original/4X/0/0/0/corrupt_giant_poster.svg'
      const smallSvgUrl = 'https://cdn3.ldstatic.com/original/4X/1/1/1/small_badge.svg'
      const padPath = '<path d="M0 0 L529 750 Z"/>'.repeat(26000) // ~700 KB
      const svgABuf = Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 529 750">' + padPath + '</svg>', 'utf8')
      const svgBBuf = Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 529 750"><style>.p{fill:#c8922d}</style>' + padPath + '</svg>', 'utf8')
      const corruptSvgBuf = Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 529 750">' + padPath + '</svg>', 'utf8')
      const smallSvgBuf = Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 80 20"><rect width="80" height="20"/></svg>', 'utf8')
      assert.ok(svgABuf.length > 500 * 1024 && svgBBuf.length > 500 * 1024)

      let stageACalls = 0
      let stageBCalls = 0
      let stageANormHeader = ''
      let stageBNormHeader = ''
      let forceFailBothStages = false
      let rasterBusyPeak = 0
      let rasterBusyActive = 0

      try {
        lib.http.createHttp = () => ({
          destroy: noop,
          request: async (u) => {
            await mockReq(u)
            let payload = svgABuf
            if (u === svgBUrl) payload = svgBBuf
            else if (u === corruptSvgUrl) payload = corruptSvgBuf
            else if (u === smallSvgUrl) payload = smallSvgBuf
            return {
              responseCode: 200,
              result: payload.buffer.slice(payload.byteOffset, payload.byteOffset + payload.byteLength),
              header: { 'content-type': 'image/svg+xml' }
            }
          }
        })
        lib.image = {
          createImageSource: (srcArg) => ({
            getImageInfo: async () => ({ size: { width: 1016, height: 1440 } }),
            createPixelMap: async (opts) => {
              rasterBusyPeak = Math.max(rasterBusyPeak, ++rasterBusyActive)
              try {
                if (srcArg instanceof ArrayBuffer) {
                  stageACalls++
                  stageANormHeader = Buffer.from(srcArg.slice(0, 180)).toString('utf8')
                }
                if (forceFailBothStages) throw new Error('corrupt_svg_imagekit')
                assert.equal(opts.desiredSize.width, 1016)
                assert.equal(opts.desiredSize.height, 1440)
                return { getPixelBytesNumber: () => 1016 * 1440 * 4, release: async () => {} }
              } finally {
                rasterBusyActive--
              }
            },
            release: async () => {}
          }),
          createImagePacker: () => ({
            packToFile: async (_pm, fd, opts) => {
              assert.equal(opts.format, 'image/png')
              writeStoreBytes(fd, fakePng)
            },
            release: async () => {}
          })
        }
        b.controller = {
          runJavaScript: async (script) => {
            const location = { origin: 'https://linux.do' }
            const window = { location, LinDoJsBridge: { onBinaryResult: (id, ok, msg) => b.completeBinaryRequest(id, ok, msg) } }
            class MockImage {
              set src(u) {
                if (!u) return
                setTimeout(() => {
                  const buf = b.consumeLocalSvgRasterPayload(u)
                  if (!buf || forceFailBothStages) {
                    if (this.onerror) this.onerror()
                    return
                  }
                  stageBCalls++
                  stageBNormHeader = Buffer.from(buf.slice(0, 180)).toString('utf8')
                  if (this.onload) this.onload()
                }, 10)
              }
            }
            const document = {
              createElement: () => ({
                width: 0,
                height: 0,
                getContext: () => ({ clearRect: noop, drawImage: noop }),
                toDataURL: () => 'data:image/png;base64,' + fakePng.toString('base64')
              })
            }
            new Function('window', 'location', 'Image', 'document', script)(window, location, MockImage, document)
          }
        }

        // 1. Cold load Floor 16: two giant SVGs simultaneously (A -> Stage A ImageKit, B with <style> -> Stage B ArkWeb)
        reset('cold', true)
        const cellA = get(svgAUrl, noop, false)
        const cellB = get(svgBUrl, noop, false)
        await drain()
        settled()
        assert.equal(log.length, 2)
        assert.equal(stageACalls, 1)
        assert.equal(stageBCalls, 1)
        assert.equal(rasterBusyPeak, 1)
        assert.ok(stageANormHeader.includes('width="1016" height="1440"'))
        assert.ok(stageBNormHeader.includes('width="1016" height="1440"'))
        assert.ok(cellA.localUri.endsWith('.svg.raster.png'), cellA.localUri)
        assert.ok(cellB.localUri.endsWith('.svg.raster.png'), cellB.localUri)
        // Raw .svg stays intact for PostSignatureView.getCachedFilePath, while display/save path points to .raster.png
        assert.ok(K.getCachedFilePath(svgAUrl).endsWith('.svg'))
        assert.ok(K.getCachedDisplayFilePath(svgAUrl).endsWith('.svg.raster.png'))
        assert.ok(K.getCachedFilePath(svgBUrl).endsWith('.svg'))
        assert.ok(K.getCachedDisplayFilePath(svgBUrl).endsWith('.svg.raster.png'))

        // 2. Warm LazyForEach scroll recycle: 0 network, 0 re-rasterizations, instant .svg.raster.png
        reset('disk', true)
        stageACalls = 0
        stageBCalls = 0
        const cellA2 = get(svgAUrl, noop, false)
        const cellB2 = get(svgBUrl, noop, false)
        await drain()
        settled()
        assert.equal(log.length, 0)
        assert.equal(stageACalls, 0)
        assert.equal(stageBCalls, 0)
        assert.ok(cellA2.localUri.endsWith('.svg.raster.png'))
        assert.ok(cellB2.localUri.endsWith('.svg.raster.png'))

        // 3. Pre-upgrade warm .svg disk migration (raw .svg exists without sibling .raster.png): 0 network fetches!
        reset('disk', true)
        const rawPathA = K.getCachedFilePath(svgAUrl)
        const rasterPathA = rawPathA + '.raster.png'
        store.delete(rasterPathA)
        storeBytes.delete(rasterPathA)
        K.memoryUriMap.clear()
        K.pathMap.clear()
        stageACalls = 0
        const cellMigrated = get(svgAUrl, noop, false)
        await drain()
        settled()
        assert.equal(log.length, 0)
        assert.equal(stageACalls, 1)
        assert.ok(cellMigrated.localUri.endsWith('.svg.raster.png'))
        assert.ok(store.has(rasterPathA))

        // 4. Hard safety cap: corrupt >48KB SVG failing both Stage A & Stage B NEVER returns raw .svg;
        //    small <=48KB SVG failing both stages safely falls back to raw .svg.
        reset('cold', true)
        forceFailBothStages = true
        const corruptPromise = K.resolveLocalUriDetailed(corruptSvgUrl)
        const smallPromise = K.resolveLocalUriDetailed(smallSvgUrl)
        await drain()
        const corruptOutcome = await corruptPromise
        const smallOutcome = await smallPromise
        assert.equal(corruptOutcome.uri, '')
        assert.ok(smallOutcome.uri.endsWith('.svg'), smallOutcome.uri)
        settled()
        console.log('PASS giant SVG offscreen raster cache (Stage A + Stage B + warm migration + 48KB cap)')
      } finally {
        lib.http.createHttp = origHttp2
        lib.image = origImage2
        b.controller = origCtrl2
      }
    }
    await verifyGiantSvgRasterCache()
  }
  completed=true
  console.log('PASS avatar replay')
})().catch(e=>{console.error(e.stack);process.exitCode=1})
