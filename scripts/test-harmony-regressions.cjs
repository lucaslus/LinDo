// Offline HarmonyOS ArkTS regression suite (runs from monorepo root with TypeScript compiler; no device or network).
const assert = require('node:assert/strict')
const path = require('node:path')
const fs = require('fs'), crypto = require('crypto')
const { ts, loadArkTsModule, loadFreshHostLindoCoreAddon } = require('./harmony-ets-loader.cjs')
const root = process.argv[2] || path.join(__dirname,'../harmony-app/entry/src/main/ets/')
const read = name => fs.readFileSync(root + name + '.ets','utf8')
const noop = () => {}
const defaultMocks = new Proxy({}, {get:()=>noop})
const lib = {
  SessionStore:{saveSessionCookies:async()=>{}, refreshSavedAccountCookiesIfPresent:async()=>{}, loadLastUsername:()=>''},
  util:{Base64Helper: class {}}, DiagnosticLogger:defaultMocks, EchGatewayBridge:defaultMocks,
  NotificationItem:class {},
  asRecord:x=>x, readNum:(o,k,d)=>o[k]??d
}
const singletonModules = new Set(['core/network/LindoCoreSyncDispatcher'])
const singletonModuleCache = new Map()
function load(name) {
  if (singletonModules.has(name) && singletonModuleCache.has(name)) {
    return singletonModuleCache.get(name)
  }
  const exports = loadArkTsModule({
    rootDir: root,
    relPath: name,
    lib,
    appStorage: { get: () => true, setOrCreate: noop, set: noop },
  })
  Object.assign(lib, exports)
  if (singletonModules.has(name)) {
    singletonModuleCache.set(name, exports)
  }
  return exports
}
const hostLindoCoreAddon = loadFreshHostLindoCoreAddon()
let liveRustSyncCalls = 0
const hostRustInvoker = (cmd, argsJson) => {
  liveRustSyncCalls += 1
  return hostLindoCoreAddon.callCoreSync(cmd, argsJson)
}
lib.default = hostLindoCoreAddon
load('core/site/LinuxDoEmojiCatalog')
load('core/site/LinuxDoSiteRules')
load('core/links/FeatureLinks')
load('core/copy/LinDoCopy')
load('core/theme/LinDoPalette')
load('core/model/LinuxDoModels')
load('ui/layout/ScrollPhysics')
load('ui/layout/LayoutMetrics')
load('core/ui/TopicDetailCache')
load('core/storage/SessionModels')
load('core/compose/ComposerUploadGuard')
load('core/network/bridge/BridgeTypes')
load('core/network/discourse/DiscourseClientModels')
load('core/network/discourse/DiscourseMappers')
load('core/network/discourse/TopicBookmarkIdCache')
load('core/network/discourse/AvatarCache')
load('core/network/discourse/UploadShortUrlResolver')
load('core/network/discourse/NotificationReadQueue')
load('core/network/discourse/NotificationService')
load('core/network/discourse/SearchService')
load('core/network/discourse/AuthExchangeService')
const { LindoCoreSyncDispatcher: HostCoreSync } = load('core/network/LindoCoreSyncDispatcher')
HostCoreSync.registerInvoker(hostRustInvoker)
load('core/network/LindoCoreBridge')
load('core/network/LindoDiscourseClient')
load('core/network/WebBridgeContract')
load('core/network/NetworkHistory')
load('core/network/PostLoginSettlePolicy')
load('core/network/DirectChatUnread')
load('core/network/HarmonyLindoWebViewHost')
load('core/network/bridge/CookieJarGateway')
load('core/network/bridge/ChallengeLoopHint')
const {NetworkPolicyEngine:N}=load('core/network/NetworkPolicyEngine')
const {ArkWebApiBridge:B}=load('core/network/ArkWebApiBridge')
const {DiscourseClient:C}=load('core/network/DiscourseClient')
const state=load('ui/layout/LayoutMetrics')
const outcomes = {}
const Report = (k,v) => { outcomes[k] = v; console.log(k,JSON.stringify(v)) }
const tick=()=>new Promise(res=>setImmediate(res))
const vm=require('node:vm')
const makeBrowser=()=>{
  N.resetForTest()
  const bridge=new B()
  B.shared=()=>bridge
  const host=lib.HarmonyLindoWebViewHost.shared()
  host.isAsyncBridgeReady=()=>true
  host.awaitAsyncBridgeReady=async ()=>true
  const calls=[]
  Object.assign(bridge,{originReady:true,isAppInForeground:()=>true,readCookies:()=>'_t=fake',
    hasAuthCookie:()=>true,persistAuthCookiesToStore:async()=>{}})
  lib.LindoDiscourseClient.invokeCoreAsync=async (_cmd,args)=>{
    const url=String(args?.url||'')
    const path=new URL(url).pathname
    const headers=args?.headers||{}
    let body
    if(args?.form){
      if(typeof args.form.__lindo_json_body__==='string') body=args.form.__lindo_json_body__
      else body=new URLSearchParams(args.form).toString()
    }
    const call={path,url,options:{method:args?.method||'GET',headers,body,referrer:headers['X-LinDo-Referer']||headers.Referer}}
    calls.push(call)
    const reply=await new Promise(resolve=>{call.reply=resolve})
    const status=reply.status??200
    const hdrs=new Headers(reply.headers??{})
    const isChallenge=(hdrs.get('cf-mitigated')||'').toLowerCase().includes('challenge')
    const isUnauthenticated=(hdrs.get('discourse-logged-out')||'').toLowerCase()==='true'
    const retryAfter=hdrs.get('retry-after')||''
    const rateLimitedMs=retryAfter?Math.max(0,Number(retryAfter)*1000||0):0
    return {
      ok:true,
      data:{
        status,
        body:reply.body??'',
        isChallenge,
        isUnauthenticated,
        rateLimitedMs,
        diag:{
          retryAfter,
          cfRay:hdrs.get('cf-ray')||'',
          responseSource:'target',
          targetDispatched:true
        }
      },
      errorCode:'',
      errorMessageZh:'',
      status,
      retryable:false,
      isChallenge,
      isUnauthenticated
    }
  }
  const wait=async path=>{
    for(let i=0;i<250;i++){
      const hit=calls.find(c=>c.path===path&&!c.consumed)
      if(hit){hit.consumed=true;return hit}
      await new Promise(r=>setTimeout(r,4))
    }
    throw Error('No '+path+' in '+calls.map(c=>c.path))
  }
  return {bridge,calls,wait}
}

// Exercise the real storage and migration methods. The platform adapters here are
// in-memory doubles, with Node AES-GCM used for authenticated round trips.
async function verifyProtectedStorage() {
  const values = new Map(), assets = new Map()
  let locked = false
  const prefs = {
    getAllSync: () => Object.fromEntries(values),
    getSync: (k, d) => values.get(k) ?? d,
    putSync: (k, v) => values.set(k, v), deleteSync: k => values.delete(k),
    flushSync: noop, flush: async () => {}
  }
  const alias = attrs => Buffer.from(attrs.get('alias')).toString()
  lib.asset = {
    Tag: { ALIAS: 'alias', SECRET: 'secret' }, Accessibility: {}, ConflictResolution: {}, ReturnType: {},
    query: async attrs => {
      if (locked) throw new Error('locked')
      return assets.has(alias(attrs)) ? [assets.get(alias(attrs))] : []
    },
    add: async attrs => {
      if (locked) throw new Error('locked')
      assets.set(alias(attrs), attrs)
    },
    remove: async attrs => assets.delete(alias(attrs))
  }
  lib.util = {
    Base64Helper: class {
      encodeToStringSync(raw) { return Buffer.from(raw).toString('base64') }
      decodeSync(s) { return Buffer.from(s, 'base64') }
    },
    TextEncoder: class { encodeInto(s) { return Buffer.from(s) } },
    TextDecoder: { create: () => ({ decodeToString: raw => Buffer.from(raw).toString() }) }
  }
  lib.cryptoFramework = {
    CryptoMode: { ENCRYPT_MODE: 1, DECRYPT_MODE: 2 },
    createRandom: () => ({ generateRandomSync: n => ({ data: crypto.randomBytes(n) }) }),
    createSymKeyGenerator: () => ({ convertKeySync: blob => blob.data }),
    createCipher: alg => ({
      initSync(mode, key, params) {
        assert.equal(alg, 'AES256|GCM|NoPadding')
        this.encrypt = mode === 1
        this.c = (this.encrypt ? crypto.createCipheriv : crypto.createDecipheriv)('aes-256-gcm', key, params.iv.data)
        this.c.setAAD(params.aad.data)
        if (!this.encrypt) this.c.setAuthTag(params.authTag.data)
      },
      doFinalSync({data}) {
        const bytes = [this.c.update(data), this.c.final()]
        if (this.encrypt) bytes.push(this.c.getAuthTag())
        return { data: Buffer.concat(bytes) }
      }
    })
  }
  load('core/storage/PreferenceBackend')
  load('core/storage/PreferencesStore')
  load('core/storage/ReadingHistoryStore')
  load('core/storage/LocalDraftStore')
  load('core/storage/AccountVault')
  const {SessionStore:S, LocalDraftEntry, accountCookieSnapshot} = load('core/storage/SessionStore')
  assert.equal(accountCookieSnapshot('cf_clearance=old; _t=t==; _forum_session=f; other=no'), '_t=t==; _forum_session=f')
  assert.equal(accountCookieSnapshot('_t=; _forum_session=  ; another_t=bad'), '')
  S.pref=prefs
  assert.equal(S.loadPreferences().lightweight,false)
  S.saveEnableAnimations(true)
  S.saveLightweight(true)
  assert.equal(S.loadPreferences().lightweight,true)
  S.saveLightweight(false)
  assert.equal(S.loadPreferences().enableAnimations,true)
  assert.equal(S.browserAgentChanged('a'),false)
  assert.equal(S.browserAgentChanged('a'),false)
  assert.equal(S.browserAgentChanged('b'),true)
  assert.equal(S.browserAgentChanged('b'),false)
  values.set(S.KEY_DRAFTS, '[]')
  values.set(S.KEY_FALLBACK_COOKIES, 'legacy-value')
  await S.initializeVault(prefs)
  assert.ok(values.get(S.KEY_DRAFTS).startsWith(S.ENVELOPE))
  assert.equal(S.readProtected(prefs, S.KEY_FALLBACK_COOKIES), 'legacy-value')
  await verifyAccountIsolation(S)
  const draft = Object.assign(new LocalDraftEntry(), {owner:'one', draftKey:'topic_12', raw:'私人内容🌲', updatedAtMs:Date.now()})
  assert.ok(S.saveDraft(draft))
  const first = values.get(S.KEY_DRAFTS)
  assert.ok(!first.includes(draft.raw))
  assert.ok(S.saveDraft(draft))
  assert.notEqual(values.get(S.KEY_DRAFTS), first)
  assert.equal(S.getDraft('one', 'topic_12').raw, draft.raw)
  assert.equal(S.getDraft('two', 'topic_12'), null)
  assert.throws(() => S.open('different', first))
  const corrupt = first.slice(0, -8) + (first.at(-8) === 'A' ? 'B' : 'A') + first.slice(-7)
  values.set(S.KEY_DRAFTS, corrupt)
  assert.equal(S.saveDraft(draft), false)
  assert.equal(values.get(S.KEY_DRAFTS), corrupt)
  const long = 'long-value-'.repeat(260)
  assert.ok(await S.writeAssetSecret('login', 'old', 'fallback'))
  locked = true
  assert.equal(await S.writeAssetSecret('login', 'new', 'fallback'), false)
  assert.equal(values.has('fallback'), false)
  assert.equal(Buffer.from(assets.get('login').get('secret')).toString(), 'old')
  locked = false
  assert.ok(await S.writeAssetSecret('login', long, 'fallback'))
  assert.equal(assets.has('login'), false)
  assert.ok(!values.get('fallback').includes('long-value'))
  assert.equal(S.readProtected(prefs,'fallback'), long)
  await Promise.all([S.saveSessionCookies('sample'), S.clearSessionCookies()])
  assert.equal(assets.has(S.ASSET_ALIAS_COOKIES), false)
  S.vaultKey = null
  assets.clear()
  await S.initializeVault(prefs)
  assert.equal(S.vaultKey, null)
  assert.equal(await S.writeAssetSecret('login', long, 'fallback'), false)
  Report('protected_storage',{migration:true,isolated:true,authenticated:true,failClosed:true})
}

async function verifyAccountIsolation(S) {
  const shared=B.shared, originalLoad=S.loadSessionCookies
  const setup=()=>{
    const env=makeBrowser(), b=env.bridge
    const jar=new Map([['_t','test-one'],['_forum_session','fs-one']])
    const readJar=()=>[...jar.entries()].map(([k,v])=>k+'='+v).join('; ')
    lib.webview={WebCookieManager:{
      clearAllCookiesSync:()=>jar.clear(),fetchCookieSync:readJar,saveCookieAsync:async()=>{},
      configCookieSync:(_,v)=>{const [name,value]=v.split(';')[0].split('=');value?jar.set(name,value):jar.delete(name)}
    }}
    for(const method of ['persistAuthCookiesToStore','readCookies','hasAuthCookie'])delete b[method]
    b.setCsrfOwner('one')
    b.clearSubdomainCookies=async()=>{}
    b.reloadOriginDocument=noop
    return {...env,jar}
  }
  const {TopicTimingsQueue:q}=load('pages/topic/TopicTimingsQueue')
  try {
    const one='_t=test-one; _forum_session=fs-one'
    for (const [status,expected] of [[200,'two'],[302,'two'],[302,'wrong'],[302,''],[200,'expired']]) {
      const {bridge,wait,jar,calls}=setup()
      await S.saveSessionCookies(one)
      for(const [username,cookies] of [['one',one],['two','_t=previous']]) {
        await S.upsertSavedAccount(Object.assign(new lib.SavedAccountEntry(),{username,cookies,needsLogin:false}))
      }
      const login=C.exchangeUserApiKeyOtp('fake','',expected==='expired'?'two':expected)
      const otp=await wait('/session/otp/fake')
      jar.set('_t','test-two')
      jar.set('_forum_session','fs-two')
      otp.reply({status})
      const check=await wait('/session/current.json')
      if(expected==='wrong'){
        const jarApi=lib.webview.WebCookieManager
        const configure=jarApi.configCookieSync
        let failed=false
        jarApi.configCookieSync=(origin,spec)=>{
          if(!failed&&spec.startsWith('_t=test-one;')){failed=true;throw Error('temporary CookieManager failure')}
          configure(origin,spec)
        }
      }
      assert.equal((await C.fetchCurrentUser()).ok,false)
      await bridge.persistAuthCookiesToStore()
      assert.equal(await S.loadSessionCookies(),one)
      assert.equal(calls.length,2)
      check.reply({body:'{"current_user":{"id":2,"username":"two"}}',
        headers:expected==='expired'?{'discourse-logged-out':'true'}:{}})
      const success=expected==='two'||expected===''
      assert.equal((await login).ok,success)
      assert.equal(bridge.isSigningIn(),false)
      assert.equal(bridge.accountOwner(),success?'two':'one')
      const saved=Object.fromEntries((await S.loadSavedAccounts()).map(a=>[a.username,a.cookies]))
      assert.equal(saved.one,one)
      assert.equal(saved.two,success?'_t=test-two; _forum_session=fs-two':'_t=previous')
      assert.equal(bridge.getAuthCookiePair(),success?saved.two:one)
      assert.equal(await S.loadSessionCookies(),bridge.getAuthCookiePair())
    }
    for(const mode of ['logout','switch','rotate','heal']){
      const {bridge,wait,jar,calls}=setup()
      jar.clear()
      let release
      S.loadSessionCookies=()=>new Promise(r=>{release=r})
      const loading=C.fetchTopicDetail(18)
      ;(await wait('/t/18.json')).reply({status:404})
      for(let i=0;!release&&i<150;i++)await new Promise(r=>setTimeout(r,4))
      assert.ok(release)
      if(mode==='logout') assert.equal(await bridge.clearAllSessionData(),true)
      if(mode==='switch') assert.equal(await bridge.applyAccountCookies('_t=test-two'),true)
      if(mode==='rotate') jar.set('_t','fresh')
      release(one)
      if(mode==='heal') (await wait('/t/18.json')).reply({body:'{"id":18,"post_stream":{"posts":[],"stream":[]}}'})
      await loading
      assert.equal(calls.length,mode==='heal'?2:1)
      assert.equal(jar.get('_t'),({logout:undefined,switch:'test-two',rotate:'fresh',heal:'test-one'})[mode])
    }
    S.loadSessionCookies=originalLoad
    await tick()
    const {bridge,calls}=setup()
    q.syncOwner(true,'one')
    const oldGen=bridge.getSessionGen()
    q.consolidateBatch(9,1300,new Map([[4,1300]]))
    let resume,entered
    const swapping=new Promise(r=>entered=r)
    lib.webview.WebCookieManager.saveCookieAsync=async()=>{
      if (!resume) await new Promise(r=>{resume=r;entered()})
    }
    const switching=bridge.applyAccountCookies('_t=test-two')
    await swapping
    assert.ok(bridge.accountGateWriterActive)
    assert.equal(bridge.readCookies(),'_t=test-two')
    const sending=q.drain()
    await tick()
    assert.equal(bridge.accountGateReaderWaiters.length,0)
    resume()
    assert.equal(await switching,true)
    bridge.setCsrfOwner('two')
    q.clearPendingTimings()
    await sending
    bridge.setCsrfOwner('one')
    await C.sendTopicTimingsWithResult(9,1300,new Map([[4,1300]]),'one',oldGen)
    assert.equal(calls.length,0)
    // A batch that was valid when it entered executeHttp may be stale
    // when awaitAsyncBridgeReady resolves after an account round-trip, even if username repeats.
    const queued=setup()
    let releaseReady
    lib.HarmonyLindoWebViewHost.shared().awaitAsyncBridgeReady=()=>new Promise(r=>{releaseReady=r})
    q.syncOwner(true,'one')
    q.consolidateBatch(9,1300,new Map([[4,1300]]))
    const draining=q.drain()
    await tick()
    assert.ok(q.drainInFlight)
    assert.ok(await queued.bridge.applyAccountCookies('_t=test-two'))
    queued.bridge.setCsrfOwner('two')
    assert.ok(await queued.bridge.applyAccountCookies(one))
    queued.bridge.setCsrfOwner('one')
    releaseReady(true)
    lib.HarmonyLindoWebViewHost.shared().awaitAsyncBridgeReady=async ()=>true
    await draining
    assert.equal(q.hasPending(),false)
    assert.equal(queued.calls.length,0)
    const reaction=C.toggleReaction(4,'heart',false)
    ;(await queued.wait('/discourse-reactions/posts/4/custom-reactions/heart/toggle.json')).reply({body:'<html>login</html>'})
    assert.equal((await reaction).ok,false)
    assert.equal(queued.calls.filter(req=>req.options.method==='PUT').length,1)
    Report('account_isolation',{otp:5,restore:4,oldTimingPosts:calls.length,htmlReaction:false})
  } finally {
    S.loadSessionCookies=originalLoad
    B.shared=shared
    q.clearPendingTimings()
    N.resetForTest()
  }
}

// Android v1.1.66-beta.2, FeedToolbar.kt and CommunityPostFloor. Check ArkTS math and
// control declarations separately. This is an offline guard, not a screenshot comparison.
function verifyMobileUi() {
  const {feedActionWidth,feedSortSpacing}=load('ui/FeedToolbar')
  const {getLinDoIconSpec}=load('core/icons/LinDoIconCatalog')
  for(const icon of ['AppsGrid','FaTag','Refresh','LayoutCards','LayoutCompact','Heart','HeartFilled','BoostRocket',
    'MoreHoriz','Reply','BookmarkFilled','Check','Inbox','Edit','Layers','Sparkles','HomeSelected']) {
    assert.ok(getLinDoIconSpec(icon)?.paths.length,icon)
  }
  const scrollSources={DRAG:0,FLING:1,OTHER_USER_INPUT:3,SCROLL_BAR:4,SCROLLER:6,SCROLLER_ANIMATION:7}
  lib.ScrollSource=scrollSources
  const {FeedTabView:Filters}=load('pages/FeedTabView')
  const filters=Object.assign(new Filters(),{categoryBarExpanded:false,tagBarExpanded:false,
    topics:[],loadMoreError:false,hasMore:false,getBodyTopics:()=>[],
    getUIContext:()=>({vp2px:value=>value*2}),
    runSafeAnimateTo:(_,fn)=>fn(),onSetTagBar:v=>{filters.tagBarExpanded=v}})
  for(const [tag, catOpen, tagOpen] of [[false,true,false],[true,false,true],[false,true,false],[false,false,false],
    [true,false,true],[true,false,false]]) {
    filters.toggleFilter(tag)
    assert.deepEqual([filters.categoryBarExpanded,filters.tagBarExpanded],[catOpen,tagOpen])
  }
  for(const tag of [false,true]) {
    filters.toggleFilter(tag)
    // Inserting the panel changes the visible index and can move the header spacer.
    filters.handleScrollIndex(2,4)
    filters.handleFilterScroll(100,scrollSources.SCROLLER_ANIMATION)
    filters.handleFilterScroll(100,scrollSources.FLING)
    assert.deepEqual([filters.categoryBarExpanded,filters.tagBarExpanded],[!tag,tag])
    filters.handleFilterScroll(10,scrollSources.DRAG)
    assert.deepEqual([filters.categoryBarExpanded,filters.tagBarExpanded],[!tag,tag])
    filters.handleFilterScroll(3,scrollSources.DRAG)
    assert.deepEqual([filters.categoryBarExpanded,filters.tagBarExpanded],[false,false])
  }
  Report('home_filter_input',{toggles:6,layoutAndProgrammaticScrollKeptOpen:2,dragDismissed:2})
  const {localTagPool,feedTagSuggestions,cleanFeedTag}=load('ui/FeedTagFilterPanel')
  const pool=localTagPool([{tags:['Alpine','Linux','Docker']},{tags:['#linux','LINUX','Docker']}])
  assert.deepEqual(pool.slice(0,3),['Linux','Docker','Alpine'])
  assert.equal(cleanFeedTag('  ##Linux '),'Linux')
  const merged=feedTagSuggestions(pool,[{name:'Docker',count:8},{name:'Linux',count:12},{name:'linux',count:1},{name:'line',count:4}],'lin')
  assert.deepEqual(merged.map(v=>[v.name,v.count]),[['Linux',12],['Docker',8],['line',4]])
  assert.equal(feedTagSuggestions(Array.from({length:80},(_,i)=>String(i)),[], '').length,24)
  assert.deepEqual(feedTagSuggestions(['rLIN','Linux'],[], 'lin').map(v=>v.name),['Linux','rLIN'])
  assert.deepEqual(feedTagSuggestions([], [{name:'stale',count:1}], ''), [])
  const {PostFloorCard:Reaction}=load('components/PostFloorCard')
  for (const post of [{canLike:true},{canLike:false},{likedByMe:true},{myReactionId:'heart'},
    {canLike:true,yours:true},{canLike:true,username:'ME'},{canLike:true,postType:3},{canLike:true,deletedAtIso:'today'}]) {
    const row={username:'other',postType:1,myReactionId:'',deletedAtIso:'',...post}
    const view=Object.assign(new Reaction(),{post:row,currentUsername:'me',topicArchived:false,
      isChildLiked:()=>!!row.likedByMe,isDeletedPost:()=>!!row.deletedAtIso})
    const allowed=!!(row.canLike||row.likedByMe)&&!row.yours&&row.username==='other'&&row.postType===1&&!row.deletedAtIso
    assert.equal(view.canReactToPost(),allowed||row.myReactionId==='heart')
    assert.equal(view.canReactToChild(row),allowed)
    view.topicArchived=true
    assert.equal(view.canReactToPost(),false)
    assert.equal(view.canReactToChild(row),false)
  }
  for (const [id,name,own] of [[9,'oldname',true],[10,'me',false],[0,'ME',true],[0,'other',false]]) {
    const post={userId:id,username:name,canLike:true,myReactionId:'',deletedAtIso:'',postType:1}
    const view=Object.assign(new Reaction(),{post,currentUserId:9,currentUsername:'me',topicArchived:false,
      isDeletedPost:()=>false,isChildLiked:()=>false})
    assert.equal(view.canReactToPost(),!own)
    assert.equal(view.canReactToChild(post),!own)
  }
  const {chatBubbleLimit}=load('components/ChatPanelOverlay')
  const {FloatingBottomNav:Dock}=load('components/FloatingBottomNav')
  let toolbarChecks=0,bubbleChecks=0,dockChecks=0
  for (const width of [240,280,320,344,344.5,345,346,360,375,390,412,432,480,600,768,820,1024]) {
    for (const wide of [false,true]) {
      assert.equal(feedActionWidth(width,wide),width<345?33:wide?40:36)
      assert.equal(feedSortSpacing(width,wide),width<345?8:wide?16:11)
      toolbarChecks++
      for (const lite of [false,true]) {
        for (const trailing of (wide ? [0,48,104,172] : [0])) {
          const dock=Object.assign(new Dock(),{palette:{isLightweight:lite},containerWidthVp:width,
            isWideSplit:wide,trailingActionsWidthVp:trailing})
          const flat=lite&&trailing===0
          const inner=flat?width:width-48
          const available=Math.max(0,inner-trailing)
          const w=flat?width:Math.min(432,available)
          assert.equal(dock.computedDockMaxWidth(),w)
          assert.equal((inner-w)/2+dock.wideCollisionOffsetVp(),Math.min((inner-w)/2,available-w))
          dockChecks++
        }
      }
    }
    const bubble=chatBubbleLimit(width)
    assert.equal(bubble,Math.min(520,(width-30)*.82,width-75))
    assert.ok(bubble+42<=width-30)
    bubbleChecks++
  }
  assert.equal(chatBubbleLimit(0),0)
  const {BRAND_THEMES,buildLinDoPalette}=load('core/theme/LinDoPalette')
  let paletteChecks=0
  for(const theme of BRAND_THEMES) for(const dark of [true,false]) {
    const lite=buildLinDoPalette(dark,theme.key,true)
    assert.equal(lite.isLightweight,true)
    assert.equal(lite.canvas,dark?'#111214':'#FFFFFF')
    assert.equal(lite.brandGold,dark?theme.darkChipText:theme.lightChipText)
    assert.match(lite.activeChipBg,/^#[a-f0-9]{6}$/i)
    assert.equal(buildLinDoPalette(dark,theme.key).isLightweight,false)
    paletteChecks++
  }
  Report('mobile_ui',{toolbarChecks,dockChecks,bubbleChecks,paletteChecks,filterToggles:6})
}

// Exercise the same ArkTS modifiers as the app. Pre-26 runtimes have neither
// apiAvailable nor uiMaterial, so accessing either there must fail this test.
function verifyImmersiveGlass() {
  const src=read('core/theme/ImmersiveGlass')
  const run=ts.transpileModule(src,{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2021}}).outputText
  let checks=0
  for(const [version,capability,enabled] of [
    [12,'absent',false],[15,'absent',false],[25,'absent',false],[26,'unsupported',false],
    [26,'disabled',false],[26,'throws',false],[26,'native',true],[27,'native',true]
  ]) {
    const api={}, calls=[], deviceInfo={sdkApiVersion:version}
    let probes=0
    if(version>=26) deviceInfo.apiAvailable=v=>v==='26.0.0'
    const uiMaterial=version<26?undefined:{
      isImmersiveMaterialSupported:()=>{
        probes++
        if(capability==='throws') throw Error('unavailable')
        return capability!=='unsupported'
      },
      getMaterialInfo:()=>({state:capability==='disabled'?2:0}),MaterialState:{DISABLE:2},
      Material:{empty:'off'},ImmersiveStyle:{THIN:'thin',REGULAR:'regular',THICK:'thick'},
      ImmersiveMaterial:class {constructor(options={}){this.options=options}}
    }
    new Function('exports','require','BlurStyle','ThemeColorMode',run)(
      api,()=>({deviceInfo,uiMaterial}),{Thin:'blur',NONE:'none'},{DARK:'dark',LIGHT:'light'})
    const component={}
    for (const op of ['systemMaterial','backgroundColor','backgroundBlurStyle','shadow','border']) {
      component[op]=(...args)=>{calls.push([op,...args]);return component}
    }
    assert.equal(api.useImmersiveGlass(true),false)
    assert.equal(probes,0)
    for(const lite of [false,true,false]) {
      const native=enabled&&!lite
      const palette={isLightweight:lite,isDark:true}
      assert.equal(api.useImmersiveGlass(lite),native)
      assert.equal(api.immersiveMaterial(palette,'popup')?.options.style,native?'thick':undefined)
      assert.equal(api.immersiveMaterial(palette,'navigation')?.options.style,native?'thin':undefined)
      if (native) {
        assert.equal(api.immersiveMaterial(palette,'popup').options.applyShadow,false)
        assert.equal(api.immersiveMaterial(palette,'navigation').options.applyShadow,false)
      }
      calls.length=0
      new api.TitleGlass(palette,'tint',{width:1},{radius:4}).applyNormalAttribute(component)
      assert.deepEqual(calls.slice(0,3),[['backgroundColor','tint'],
        ['backgroundBlurStyle',lite?'none':'blur',{colorMode:'dark'}],['border',{width:1}]])
      calls.length=0
      new api.TitleGlass(palette,'tint',{width:1},{radius:4},false,true).applyNormalAttribute(component)
      if(native) {
        assert.deepEqual(calls.map(c=>c[0]),['systemMaterial','border','shadow'])
        const darkTint=api.immersiveMaterial(palette,'navigation').options.materialColor
        const lightTint=api.immersiveMaterial({...palette,isDark:false},'navigation').options.materialColor
        assert.notEqual(darkTint,lightTint)
        assert.equal(calls[0][1].options.materialColor,darkTint)
        assert.equal(calls[0][1].options.style,'regular')
        assert.equal(calls[0][1].options.applyShadow,false)
        assert.equal(calls[0][1].options.lightEffect,null)
        assert.equal(calls[0][1].options.interactive,false)
        calls.length=0
        new api.TitleGlass(palette,'tint',{},undefined,false,true).applyNormalAttribute(component)
        assert.deepEqual(calls.map(c=>c[0]),['systemMaterial','border'])
        assert.equal(calls[0][1].options.style,'thin')
        assert.equal(calls[0][1].options.applyShadow,false)
      } else {
        assert.deepEqual(calls.slice(0,3),[['backgroundColor','tint'],
          ['backgroundBlurStyle',lite?'none':'blur',{colorMode:'dark'}],['border',{width:1}]])
        assert.equal(calls.length,lite?3:4)
      }
      calls.length=0
      new api.ControlMaterial(lite).applyNormalAttribute(component)
      assert.equal(calls.length,enabled?1:0)
      if(enabled) assert.equal(calls[0][1]==='off',lite)
      checks++
    }
    assert.equal(probes,version<26?0:1)
  }
  const {applyImmersivePaperPalette}=load('ui/ReaderModeComponents')
  for (const lite of [true,false]) for(const paper of ['light','sepia','dark']) {
    const base=lib.buildLinDoPalette(false,lib.BRAND_THEMES[0].key,lite)
    assert.equal(applyImmersivePaperPalette(base,true,paper).isLightweight,lite)
  }
  const {FloatingBottomNav:Slots}=load('components/FloatingBottomNav')
  const events=[]
  const dock=Object.assign(new Slots(),{navOrder:['MESSAGES','PUBLISH','HOME','PROFILE','DISCOVER'],activeTab:'home',
    onTapPublish:()=>events.push('publish'),onRetapActiveTab:tab=>events.push('retap '+tab),
    onSelectTab:tab=>{dock.activeTab=tab;events.push(tab)}})
  assert.equal(dock.activeSlotIndex(),2)
  for(const index of [2,1,0,4,3,2]) {
    dock.handleSlotTap(dock.navOrder[index])
    assert.equal(dock.activeSlotIndex(),index===1?2:index)
  }
  assert.deepEqual(events,['retap home','home','publish','messages','discover','profile','home'])
  Report('immersive_glass',{checks,readerPalettes:6,dockEvents:events})
}

function verifyFoldedReaderActions() {
  const {Index:ReaderDock}=load('pages/Index')
  const cases=[
    {width:390,height:844,narrow:true},
    {width:807,height:738,stacked:true},
    {width:927,height:850,shared:true},
    {width:1280,height:804,shared:true,foldedList:true},
    {width:807,height:738,stacked:true,lite:true},
    {width:807,height:738,stacked:true,ime:true}
  ]
  for(const scene of cases) {
    const shell=Object.assign(new ReaderDock(),{windowWidthVp:scene.width,windowHeightVp:scene.height,
      leftAvoidVp:0,rightAvoidVp:0,bottomAvoidVp:16,wideSplitEnabled:true,activeTab:'home',
      readerCollapsed:false,feedCollapsed:!!scene.foldedList,activeTopicDetail:{id:1},activeTopicId:1,
      mobileShowingDetail:true,keyboardHeightVp:scene.ime?260:0,communityDirectoryMode:'none',
      palette:{isLightweight:!!scene.lite},readerActionsWidthVp:266})
    assert.equal(shell.stacksReaderAboveDock(),!!scene.stacked)
    assert.equal(shell.shouldShowFloatingBottomNav(),!scene.ime&&!scene.narrow)
    const trailing=shell.effectiveDockTrailingWidthVp()
    assert.equal(trailing,scene.shared?266+(scene.foldedList?210:0):0)
    const dock=shell.shouldShowFloatingBottomNav()?shell.rootDockClearanceVp():0
    assert.equal(dock,scene.ime||scene.narrow?0:scene.lite?75:89)
    assert.equal(shell.splitFeedDockClearanceVp(),scene.foldedList?0:dock)
    const controls=state.readerControlsBottomVp(shell.bottomAvoidVp,scene.stacked?shell.rootDockClearanceVp():0)
    assert.equal(controls,scene.stacked?(scene.lite?83:97):26)
    assert.equal(state.readerViewportBottomVp(controls,102,dock,!!scene.ime),scene.ime?0:Math.max(controls+102,dock)+6)
  }
  const {TopicDetailView:ReaderJump}=load('pages/TopicDetailView')
  const queued=[]
  const scrolled=[]
  const jump=Object.assign(new ReaderJump(),{detail:{id:1,posts:[{postNumber:1},{postNumber:2},{postNumber:3}]},
    disposed:false,scrollSettleSeq:0,firstVisibleIdx:0,earlierUnloadedIds:()=>[],armSuppressAutoLoadEarlier:noop,
    listScroller:{scrollToIndex:(...args)=>scrolled.push(args)},scheduleSafeTimeout:fn=>queued.push(fn)})
  const {ScrollAlign,LengthMetrics}=lib
  try {
    lib.ScrollAlign={START:'start',END:'end'}
    lib.LengthMetrics={vp:value=>value}
    assert.equal(jump.scrollToLoadedFloor(2,false,false),true)
    queued.splice(0).forEach(fn=>fn())
    assert.deepEqual(scrolled.splice(0),[[2,false,'start'],[2,false,'start']])
    assert.equal(jump.scrollToLoadedFloor(3,true,false,true),true)
    queued.splice(0).forEach(fn=>fn())
    assert.deepEqual(scrolled,Array(4).fill([3,false,'end',{extraOffset:12}]))
  } finally {Object.assign(lib,{ScrollAlign,LengthMetrics})}
  Report('folded_reader_actions',{layouts:cases.length,ordinaryJump:true,replyFooterJump:true})
}

function verifyLoginRoutes() {
  load('auth/QrAndOAuthFlowCoordinator')
  const {Index:Login}=load('pages/Index')
  const results=[]
  const original=lib.SessionStore
  try {
    for(const [signedIn,mode,cached,expected] of [
      [false,undefined,false,'scan'],[true,undefined,false,'generate'],
      [true,undefined,true,'generate'],[true,'scan',false,'scan'],[true,'scan',true,'scan']
    ]) {
      let generated=0,cleared=0
      lib.SessionStore={clearPendingBrowserOAuth:()=>cleared++}
      const login=Object.assign(new Login(),{currentUser:signedIn?{}:null,
        qrGeneratedUri:cached?'cached':'',generateCrossDeviceQr:()=>generated++})
      login.openQrLoginModal(mode)
      assert.equal(login.showQrSheet,true)
      assert.equal(login.qrOverlayMode,expected)
      assert.equal(generated,expected==='generate'&&!cached?1:0)
      assert.equal(cleared,expected==='scan'?1:0)
      results.push(expected)
    }
  } finally {lib.SessionStore=original}
  Report('login_routes',results)
}

async function verifyDesktopIconChanges() {
  const {LinDoAppIconPage:IconControls}=load('ui/LinDoAppIcon')
  const manifest=JSON.parse(fs.readFileSync(path.join(root,'../../../../AppScope/app.json5'),'utf8')).app
  const names=manifest.alternateIcons.map(icon=>icon.name)
  assert.equal(new Set(names).size,23)
  assert.deepEqual(names.slice(0,4),['lin_amber','lin_ceramic','lin_sunset','lin_champagne'])
  assert.ok(names.includes('happy_system'))
  for (const icon of manifest.alternateIcons) {
    const dir=path.join(root,'../../../../AppScope/resources/base/media')
    const layer=JSON.parse(fs.readFileSync(path.join(dir,icon.icon.replace('$media:','')+'.json'),'utf8'))['layered-image']
    for (const resource of [layer.background,layer.foreground]) {
      assert.ok(fs.existsSync(path.join(dir,resource.replace('$media:','')+'.png')))
    }
  }
  const calls=[]
  const applied=[]
  let active=''
  let supported=true
  let fail=false
  lib.deviceInfo={apiAvailable:()=>supported}
  lib.bundleManager={
    getAlternateIcons:async()=>names.map(iconName=>({iconName,enabled:iconName===active})),
    setAlternateIcon:async name=>{
      calls.push(name)
      if(fail) throw {code:17700310}
      if(name==='' && active==='') throw {code:17700309}
      act(name)
    }
  }
  function act(name) {
    assert.ok(name==='' || names.includes(name))
    active=name
  }
  const page=Object.assign(new IconControls(),{supportsDesktopIcons:true,currentArtwork:'lin_auto',currentBg:'system',
    draftArtwork:'lin_ceramic',draftBg:'system',onToast:noop,onApplyIcon:(art,bg)=>{
      applied.push(art+'_'+bg)
      page.currentArtwork=art
      page.currentBg=bg
    }})
  await page.loadDesktopIcon()
  await Promise.all([page.handleApply(),page.handleApply()])
  assert.deepEqual(calls,['lin_ceramic'])
  assert.equal(page.desktopIconName,'lin_ceramic')
  assert.deepEqual(applied,['lin_ceramic_system'])
  page.draftArtwork='wink';page.draftBg='black'
  await page.handleApply()
  assert.equal(page.desktopIconName,'wink_black')
  fail=true
  page.draftArtwork='classic';page.draftBg='amber'
  await page.handleApply()
  assert.equal(page.desktopIconName,'wink_black')
  assert.equal(applied.length,2)
  fail=false
  page.draftArtwork='lin_auto';page.draftBg='system'
  await page.handleApply()
  assert.equal(page.desktopIconName,'')
  assert.equal(applied.at(-1),'lin_auto_system')
  supported=false
  page.supportsDesktopIcons=false
  page.draftArtwork='classic';page.draftBg='amber'
  await page.handleApply()
  assert.equal(applied.at(-1),'classic_amber')
  assert.deepEqual(calls,['lin_ceramic','wink_black','classic_amber',''])
  Report('desktop_icons',{alternates:names.length,selection:true,restore:true,inFlight:true,failure:true,legacy:true})
}

async function verifyPreviewUpdates() {
  const {HarmonyPreview:P}=load('core/update/HarmonyPreview')
  const published=fs.readFileSync(path.join(__dirname,'../website/public/harmony-version.json'),'utf8')
  const metadata=JSON.parse(published)
  assert.deepEqual(Object.keys(metadata).filter(k=>!['schemaVersion','channel','bundleName','enabled',
    'taskId','versionName','versionCode','releaseNotes','startsAt','endsAt'].includes(k)),[])
  P.parse(published)
  const iso=ms=>new Date(ms).toISOString().slice(0,19)+'Z'
  const now=Date.now()
  const release={schemaVersion:1,channel:'appgallery-preview',bundleName:P.BUNDLE,enabled:true,
    versionCode:1001207,versionName:'1.1.66-beta.4',taskId:'1234567890abcdef'.repeat(2),
    startsAt:iso(now-60000),endsAt:iso(now+86400000),releaseNotes:['改善折叠屏布局']}
  const installed={name:P.BUNDLE,versionCode:1001206,versionName:'1.1.66'}
  lib.bundleManager={BundleFlag:{GET_BUNDLE_INFO_DEFAULT:0},getBundleInfoForSelfSync:()=>installed}
  let calls=[],closed=0,status=200,body=JSON.stringify(release),fail=false,redirectTiming=0
  lib.http={RequestMethod:{GET:'GET'},HttpDataType:{STRING:0},createHttp:()=>({
    async request(url,options){
      calls.push([url,options])
      if(fail)throw Error('offline')
      return {responseCode:status,result:body,performanceTiming:{redirectTiming},header:{'Retry-After':'60'}}
    },destroy(){closed++}
  })}
  const {AppUpdateManager:U}=load('core/update/AppUpdateManager')
  const [first,joined]=await Promise.all([U.checkForUpdates(false),U.checkBetaUpdate()])
  assert.equal(calls.length,1)
  assert.equal(first,joined)
  assert.equal(first.hasHapAsset,false)
  assert.equal(first.releaseUrl,'')
  assert.equal(first.currentVersion,installed.versionName)
  assert.ok(first.hasUpdate && first.shouldAutoPrompt && U.hasAvailableUpdate())
  assert.equal(U.previewCheckDue(U.lastCheckAtMs+1799999),false)
  assert.equal(U.previewCheckDue(U.lastCheckAtMs+1800000),true)
  await U.checkForUpdates()
  assert.equal(calls.length,1)
  assert.equal(U.confirmedPreviewLink(first,joined),'https://appgallery.huawei.com/app/test?taskId='+release.taskId)
  lib.SessionStore.loadLastPromptedRelease=()=>first.tagName
  const skipped=await U.checkForUpdates(true)
  assert.ok(!skipped.shouldAutoPrompt && skipped.hasUpdate)
  assert.equal(calls.length,2)
  body=JSON.stringify({...release,versionCode:1001208})
  const next=await U.checkForUpdates(true)
  assert.ok(next.shouldAutoPrompt && next.hasUpdate)
  assert.equal(U.confirmedPreviewLink(first,next),'')
  body=JSON.stringify({...release,enabled:false})
  const disabled=await U.checkForUpdates(true)
  assert.ok(!disabled.hasUpdate && !disabled.errorMessage && !U.hasAvailableUpdate())
  assert.equal(U.confirmedPreviewLink(first,disabled),'')
  body=JSON.stringify({...release,versionCode:installed.versionCode})
  assert.equal((await U.checkForUpdates(true)).hasUpdate,false)
  body=JSON.stringify(release)
  let opened=[],toasts=[]
  const {Index:PreviewView}=load('pages/Index')
  const ui=Object.assign(new PreviewView(),{updateInfo:first,updateChecking:false,updateOpenSeq:0,showUpdateDialog:true,
    appInForeground:true,lastHiddenAtMs:0,showToast:m=>toasts.push(m),
    getUIContext:()=>({getHostContext:()=>({openLink:(url,options)=>opened.push([url,options])})})})
  const pending=ui.openPreviewTask()
  ui.closeUpdateDialog()
  await pending
  assert.equal(opened.length,0)
  ui.showUpdateDialog=true
  body=JSON.stringify({...release,taskId:'b'.repeat(32)})
  await ui.openPreviewTask()
  assert.equal(opened.length,0)
  assert.ok(ui.showUpdateDialog && toasts.length===1)
  const open=ui.openPreviewTask()
  await ui.openPreviewTask()
  await open
  assert.deepEqual(opened,[['https://appgallery.huawei.com/app/test?taskId='+'b'.repeat(32),{appLinkingOnly:true}]])
  assert.equal(ui.showUpdateDialog,false)
  ui.showUpdateDialog=true
  ui.getUIContext=()=>({getHostContext:()=>({openLink:async()=>{throw Error('not installed')}})})
  await ui.openPreviewTask()
  assert.ok(ui.showUpdateDialog && !ui.updateChecking && toasts.at(-1).includes('应用尝鲜'))
  ui.closeUpdateDialog()
  let notices=0
  ui.triggerUpdateNoticeAutoHide=()=>notices++
  const beforeResume=calls.length
  await ui.triggerUpdateCheck(false)
  assert.equal(calls.length,beforeResume)
  U.lastCheckAtMs=0
  lib.SessionStore.loadLastPromptedRelease=()=>''
  const check=ui.triggerUpdateCheck(false)
  ui.appInForeground=false
  await check
  assert.equal(notices,0)
  ui.appInForeground=true
  await ui.triggerUpdateCheck(false)
  await ui.triggerUpdateCheck(false)
  assert.equal(notices,1)
  assert.equal(calls.length,beforeResume+1)
  U.lastCheckAtMs=0
  const automatic=ui.triggerUpdateCheck(false)
  await ui.triggerUpdateCheck(true)
  await automatic
  assert.equal(calls.length,beforeResume+2)
  assert.ok(ui.showUpdateDialog && ui.hasAppUpdate && !ui.updateChecking)
  assert.equal(notices,1)
  ui.closeUpdateDialog()
  for(const bad of ['offline','404','invalid','redirect','429']){
    fail=bad==='offline'
    status=Number(bad)||200
    body=bad==='invalid'?'<html/>':JSON.stringify(release)
    redirectTiming=bad==='redirect'?1:0
    const error=await U.checkForUpdates(true)
    assert.ok(error.errorMessage && !error.hasUpdate && !U.hasAvailableUpdate() && !error.releaseUrl,bad)
  }
  const count=calls.length
  assert.ok((await U.checkForUpdates(true)).errorMessage)
  assert.equal(calls.length,count,'manual retry must honor Retry-After')
  assert.equal(closed,count)
  for(const [url,options] of calls){
    assert.equal(url,'https://lucaslus.github.io/LinDo/harmony-version.json')
    assert.equal(options.usingCache,false)
    assert.deepEqual(Object.keys(options.header).sort(),['Accept','Cache-Control'])
    assert.equal(options.maxLimit,P.MAX_BYTES)
  }
  lib.bundleManager.getBundleInfoForSelfSync=()=>{throw Error('identity unavailable')}
  const {AppUpdateManager:Unknown}=load('core/update/AppUpdateManager')
  assert.ok((await Unknown.checkForUpdates(true)).errorMessage)
  assert.equal(calls.length,count)
  lib.bundleManager.getBundleInfoForSelfSync=()=>({...installed,name:'do.linux.lindo'})
  const {AppUpdateManager:SelfSigned}=load('core/update/AppUpdateManager')
  assert.equal(SelfSigned.usesPreviewChannel(),false)
  console.log('PASS AppGallery preview channel, single flight, cooldown, cancel, task recheck, routing')
}

async function verifyAndroidParity() {
  const {Index:Bootstrap}=load('pages/Index')
  const saved={...lib}
  try {
    for(const [available,deferred,guest,expected] of [
      [false,false,false,'welcome'],[false,false,true,'feed'],[false,true,true,'deferred'],[true,false,false,'session']
    ]) {
      const events=[]
      const boot=Object.assign(new Bootstrap(),{accountSessionSeq:1, showWelcome:false,pendingDeepLink:'',topics:[],
        hydrateCachedStateSync:()=>({lastUsername:'previous-account',guestEntered:guest}),
        getUIContext:()=>({getHostContext:()=>({})}),syncPinnedTopicsOwner:noop,refreshEchStatusState:noop,
        loadFeed:async()=>events.push('feed'),refreshSessionAndInitialData:async()=>events.push('session')})
      lib.SessionStore={init:async()=>{},whenReady:async()=>{},loadLastViewedFloors:()=>'',loadChatReadLedger:()=>'',
        loadNotificationReadLedger:()=>'',loadTrustedExternalHosts:()=>[],
        loadLastUsername:()=>'',loadSavedAccounts:async()=>[],loadPendingAddAccountBackupCookies:async()=>'',isSessionRestoreIncomplete:()=>deferred}
      lib.TopicLastViewedFloorStore={restore:noop}
      lib.EchGatewayBridge={initializeAndApply:async()=>{}}
      lib.EchImageCache={initIfNeeded:noop}
      lib.ArkWebApiBridge={shared:()=>({prepareStartupBrowser:async()=>{},hasAuthCookie:()=>available,
        getSessionGen:()=>1,restoreAuthCookiesFromStore:async()=>available})}
      lib.HarmonyLindoWebViewHost={shared:()=>({syncHostSessionAuth:noop})}
      await boot.bootstrapApp(1)
      assert.equal(boot.sessionRestoreDeferred,expected==='deferred')
      assert.equal(boot.showWelcome,expected==='welcome'||expected==='deferred')
      assert.deepEqual(events,expected==='feed'||expected==='session'?[expected]:[])
    }
  } finally {Object.assign(lib,saved)}

  const execute=C.executeReadHttp
  const calls=[]
  try {
    C.executeReadHttp=async(url,headers,background)=>{
      calls.push([new URL(url),headers,background])
      return {status:200,body:'{"topic_list":{"topics":[]}}',isCloudflareChallenge:()=>false,loggedOutHeader:''}
    }
    for(const [sort,category,slug,tag,path] of [
      ['hot',0,'','','/hot.json'],['hot',0,'','test-tag','/tag/test-tag/l/hot.json'],
      ['hot',987654,'scope','','/c/scope/987654/l/hot.json'],['top',0,'','','/top.json']
    ]) {
      const res=await C.fetchTopicFeed(sort,'weekly',category,slug,0,tag,'',true)
      const [url,headers,background]=calls.at(-1)
      assert.equal(res.ok,true)
      assert.equal(url.pathname,path)
      assert.equal(url.searchParams.get('period'),sort==='top'?'weekly':null)
      assert.equal(headers.get('Discourse-Background'),'true')
      assert.equal(background,true)
    }
  } finally {C.executeReadHttp=execute}

  const bridge=B.shared()
  const generationGetter=bridge.getSessionGen
  let generation=987654
  try {
    bridge.getSessionGen=()=>generation
    let historyReqs=0
    C.executeReadHttp=async()=>{
      historyReqs++
      await tick()
      return {status:200,body:'{"topic_list":{"topics":[]}}',isCloudflareChallenge:()=>false,loggedOutHeader:''}
    }
    const first=await Promise.all([C.fetchReadTopics(),C.fetchReadTopics()])
    assert.ok(first.every(result=>result.ok))
    assert.equal(historyReqs,1)
    await C.fetchReadTopics()
    assert.equal(historyReqs,1)
    const stale=C.fetchReadTopics(0,true)
    generation++
    assert.equal((await stale).ok,false)
    assert.equal((await C.fetchReadTopics()).ok,true)
    assert.equal(historyReqs,3)
  } finally {
    bridge.getSessionGen=generationGetter
    C.executeReadHttp=execute
  }

  const {ProfileTabView:History}=load('pages/ProfileTabView')
  const history=Object.assign(new History(),{currentUser:{username:'test-account'},historyReqSeq:0,
    historyLoadingMore:false,historyHasMore:true,historyPage:1,historyLoadError:'',readHistory:[1],
    mergeReadTopics:(base,remote)=>base.concat(remote)})
  const fetchHistory=C.fetchReadTopics
  const cooldown=C.getServerRateLimitUntilMs
  const sessionStore=lib.SessionStore
  const pages=[]
  try {
    C.getServerRateLimitUntilMs=()=>0
    C.fetchReadTopics=async page=>{
      pages.push(page)
      return pages.length===1?{ok:false,status:503,errorMessage:'稍后重试'}:
        {ok:true,data:{topics:[2],nextPage:2,hasMore:false}}
    }
    await history.loadMoreRemoteHistory()
    assert.equal(history.historyHasMore,true)
    assert.equal(history.historyPage,1)
    assert.equal(history.historyLoadError,'稍后重试')
    await history.loadMoreRemoteHistory()
    assert.deepEqual(pages,[1,1])
    assert.deepEqual(history.readHistory,[1,2])
    assert.equal(history.historyHasMore,false)
    assert.equal(history.historyLoadError,'')
    C.getServerRateLimitUntilMs=()=>Date.now()+10000
    await history.loadMoreRemoteHistory(true)
    assert.equal(pages.length,2)
    assert.match(history.historyLoadError,/频繁/)

    lib.SessionStore={...sessionStore,loadReadHistory:owner=>{
      assert.equal(owner,'second-account')
      return [20]
    }}
    C.getServerRateLimitUntilMs=()=>0
    const accountRequests=[]
    let resolveOld
    C.fetchReadTopics=page=>{
      accountRequests.push([history.currentUser.username,page])
      if(page===0) return Promise.resolve({ok:true,data:{topics:[21],nextPage:1,hasMore:true}})
      return new Promise(resolve=>{resolveOld=resolve})
    }
    Object.assign(history,{activeSheet:'history',lastUserKey:'test-account',historyPage:4,
      historyHasMore:true,historyQuery:'old account filter',historyNeedsVerification:true})
    const oldRequest=history.loadMoreRemoteHistory()
    history.currentUser={username:'second-account'}
    history.onCurrentUserChanged()
    await tick()
    resolveOld({ok:true,data:{topics:[99],nextPage:5,hasMore:false}})
    await oldRequest
    assert.deepEqual(accountRequests,[['test-account',4],['second-account',0]])
    assert.deepEqual(history.readHistory,[20,21])
    assert.equal(history.historyPage,1)
    assert.equal(history.historyQuery,'')
    assert.equal(history.historyNeedsVerification,false)
  } finally {C.fetchReadTopics=fetchHistory;C.getServerRateLimitUntilMs=cooldown;lib.SessionStore=sessionStore}

  const {buildLinDoPalette,normalizeColorSchemePreset}=load('core/theme/LinDoPalette')
  assert.equal(normalizeColorSchemePreset('unknown'),'lindo_default')
  assert.equal(buildLinDoPalette(false,'WARM_ORANGE',false,'linuxdo_web').canvas.toUpperCase(),'#FFFFFF')
  assert.equal(buildLinDoPalette(true,'WARM_ORANGE',true,'linuxdo_web').cardSurface.toUpperCase(),'#222222')
  assert.equal(buildLinDoPalette(true,'WARM_ORANGE',false,'soft_charcoal').canvas.toUpperCase(),'#1C2128')
  assert.equal(buildLinDoPalette(true,'WARM_ORANGE',true,'soft_charcoal').isLightweight,true)
  Report('android_parity',{startupCases:4,feedRoutes:calls.length,historyCaching:true,historyRetryPages:pages,
    historyAccountSwitch:true,palettes:4})
}

async function repro(){
  await verifyAndroidParity()
  await verifyDesktopIconChanges()
  verifyLoginRoutes()
  verifyMobileUi()
  verifyImmersiveGlass()
  verifyFoldedReaderActions()
  const b=B.shared()
  let order=[], finish
  const wait=new Promise(resolve=>finish=resolve)
  const a=b.runUnderAccountSwitchGate(async()=>{order.push('start A');await wait;order.push('end A')})
  await tick()
  const other=b.runUnderAccountSwitchGate(async()=>{order.push('start B');order.push('end B')})
  await tick()
  finish()
  await Promise.all([a,other])
  Report('switch_order',order)
  await b.acquireAccountReadGate()
  const handoff=[]
  const firstWriter=b.runUnderAccountSwitchGate(async()=>{
    handoff.push('first')
    await tick()
    handoff.push('released')
  })
  b.releaseAccountReadGate()
  const laterWriter=b.runUnderAccountSwitchGate(async()=>handoff.push('later'))
  await Promise.all([firstWriter,laterWriter])
  assert.deepEqual(handoff,['first','released','later'])
  Report('reader_writer_handoff',handoff)
  await b.acquireAccountReadGate()
  const schedule=global.setTimeout
  global.setTimeout=(fn,ms,...args)=>schedule(fn,ms===30000?10:ms,...args)
  try {
    await assert.rejects(b.runUnderAccountSwitchGate(async()=>assert.fail('switched while reading')), /account_drain_timeout/)
    assert.equal(b.accountGateWriterActive,false)
  } finally {
    global.setTimeout=schedule
    b.releaseAccountReadGate()
  }
  b.isAppInForeground=()=>true
  b.originReady=true
  b.readCookies=()=>b.csrfOwnerTag==='A'?'_t=simulatedA':'_t=simulatedB'
  b.hasAuthCookie=()=>true
  b.csrfOwnerTag='A'
  const simulated=[]
  const host=lib.HarmonyLindoWebViewHost.shared()
  host.isAsyncBridgeReady=()=>true
  let releasePostGate
  host.awaitAsyncBridgeReady=()=>new Promise(r=>{releasePostGate=r})
  lib.LindoDiscourseClient.invokeCoreAsync=async (_cmd,args)=>{
    simulated.push({owner:b.csrfOwnerTag,gen:b.getSessionGen(),path:new URL(String(args.url)).pathname})
    return {
      ok:true,
      data:{
        status:429,
        body:'{"errors":["wait"]}',
        isChallenge:false,
        isUnauthenticated:false,
        rateLimitedMs:16000,
        diag:{retryAfter:'16',responseSource:'target',targetDispatched:true}
      },
      errorCode:'',errorMessageZh:'',status:429,retryable:false,isChallenge:false,isUnauthenticated:false
    }
  }
  const post=b.executeHttp('https://linux.do/posts.json','POST',undefined,'raw=simulated')
  await tick()
  await b.runUnderAccountSwitchGate(async()=>{ b.csrfOwnerTag='B';b.sessionGen++ })
  releasePostGate(true)
  host.awaitAsyncBridgeReady=async ()=>true
  await post
  Report('post_queued_by_A',simulated.splice(0))
  N.resetForTest()
  const request=()=>C.executeReadHttp('https://linux.do/latest.json')
  await Promise.all([request(),request()])
  Report('two_callers_one_429',{dispatched:simulated.length,observed:N.tokenBucket.total429s(),rate:N.tokenBucket.currentRate()})
  simulated.length=0
  N.resetForTest()
  await request()
  Report('single_429',{dispatched:simulated.length,observed:N.tokenBucket.total429s(),rate:N.tokenBucket.currentRate()})
  N.resetForTest()
  for(const sync of [true,false]){
    const failed = {runJavaScript:()=>{
      if(sync)throw new Error('stage gone')
      return Promise.reject(new Error('renderer gone'))
    }}
    const binary = new Promise(resolve=>b.pendingBinaryCalls.set('binary',{resolve,timerId:setTimeout(noop,1000)}))
    b.runBridgeScript(failed,'binary','binary')
    b.runBridgeScript(failed,'cancel')
    await tick()
    assert.equal(b.pendingBinaryCalls.size,0)
    assert.equal(await binary,'ERR:run_js_failed')
  }
  {
    const bridge=new B()
    let reloads=0, inForeground=false
    const ctrl={}
    bridge.controller=ctrl
    bridge.originReady=true
    bridge.isAppInForeground=()=>inForeground
    bridge.reloadOriginDocument=()=>{reloads++}
    bridge.onRendererExit({})
    assert.equal(bridge.originReady,true)
    bridge.onRendererExit(ctrl)
    assert.equal(reloads,0)
    assert.equal(bridge.originReady,false)
    inForeground=true
    bridge.ensureOriginLoaded()
    assert.equal(reloads,1)
  }
  Report('arkweb_teardown',{syncAndAsync:true,pending:0,deferredReload:true})
  const readDirectory=C.readDirectChatDirectory
  let directoryCalls=0
  C.readDirectChatDirectory=async()=>{directoryCalls++;await tick();return {ok:true, data:{unread:false}}}
  const directory=C.fetchDirectChatSnapshot(42,'b',false)
  const directoryPanel=C.fetchDirectChatSnapshot(42,'B',true)
  const otherAccount=C.fetchDirectChatSnapshot(43,'c',false)
  await Promise.all([directory,directoryPanel,otherAccount])
  assert.equal(directoryCalls,2)
  assert.equal(C.chatDirectoryInFlight.size,0)
  C.readDirectChatDirectory=readDirectory
  Report('chat_directory_coalescing',{requests:3,owners:2,dispatched:directoryCalls})
  N.resetForTest()
  await request()
  let sent=0
  C.markNotificationRead=async()=>{sent++;return {ok:true}}
  const overlay=()=>C.overlayNotificationReadStates([{id:42,topicId:99,postNumber:3,count:1,notificationType:1,read:false}],new Map([[99,4]]))
  overlay()
  N.resetForTest()
  const row=overlay()[0]
  await tick()
  Report('notification_after_recovery',{readLocally:row.read,queued:C.pendingMarkReadQueue.slice(),sent})
  b.isAppInForeground=()=>false
  C.enqueueAutoMarkNotificationRead(43)
  assert.equal(sent,1)
  assert.deepEqual(C.pendingMarkReadQueue,[43])
  b.isAppInForeground=()=>true
  C.resumeNotificationReads()
  await tick()
  assert.equal(sent,2)
  assert.deepEqual(C.pendingMarkReadQueue,[])
  simulated.length=0
  N.resetForTest()
  b.armPostVerifyBackgroundQuietWindow(Date.now()-1800)
  const unread=await C.fetchDirectChatUnread(42,'B')
  const status=await C.executeReadHttp('https://linux.do/notifications.json?limit=60&silent=true',undefined,true)
  Report('verify_plus_1800ms',{dispatched:simulated.length,unreadResult:unread,notificationStatus:status.status,accounted429:N.tokenBucket.total429s(),backgroundWait:N.getBackgroundReadWaitRemainingMs()})
  b.postVerifyBgQuietUntilMs=0
  N.resetForTest()
  const avatar='https://linux.do/user_avatar/site/avatar.png'
  const attachment='https://linux.do/uploads/media/1.png'
  const accountBKey=b.mediaCacheKey(attachment)
  b.csrfOwnerTag='A'
  assert.notEqual(b.mediaCacheKey(attachment),accountBKey)
  assert.equal(b.mediaCacheKey(avatar),avatar)
  b.csrfOwnerTag='B'
  const observedModes=[]
  const location={origin:'https://linux.do'}
  b.lastForegroundFinishedAtMs=0
  b.controller={runJavaScript:async script=>{
    const window={location,LinDoJsBridge:{onBinaryResult:(id,ok,msg)=>{
      const row=b.pendingBinaryCalls.get(id)
      clearTimeout(row.timerId)
      b.pendingBinaryCalls.delete(id)
      row.resolve('ERR:'+msg)
    }}}
    const fetch=async (url,options)=>{
      observedModes.push(options.credentials)
      return {ok:false,status:404}
    }
    new Function('window','location','fetch',script)(window,location,fetch)
  }}
  for(const url of [avatar,attachment,'https://cdn.linux.do/uploads/media/1.png','https://linux.do/uploads/../user_avatar/x.png']) {
    await b.fetchBinaryBase64Detailed(url)
  }
  assert.deepEqual(observedModes,['omit','same-origin','omit','omit'])
  Report('binary_fetch',{modes:observedModes,accountIsolated:true})
  for (const mode of ['cooldown','verify','cancel','retry-after','normal']) {
    N.resetForTest()
    let sent=0, cancelled=false
    b.controller={runJavaScript:async script=>{
      const window={location,LinDoJsBridge:{onBinaryResult:(id,ok,msg)=>b.completeBinaryRequest(id,ok,msg)}}
      const fetch=async()=>{
        sent++
        if(sent===1)setTimeout(()=>{
          if(mode==='cooldown')N.noteMediaRateLimit(false,'30')
          if(mode==='verify')b.verifyingActive=true
          if(mode==='cancel')cancelled=true
        },40)
        return {ok:false,status:502,headers:new Headers(mode==='retry-after'?{'Retry-After':'30'}:{})}
      }
      await new Function('window','location','fetch','return '+script)(window,location,fetch)
    }}
    await b.fetchBinaryBase64Detailed(avatar,()=>cancelled)
    assert.equal(sent,mode==='normal'?2:1,mode)
    b.verifyingActive=false
  }
  N.resetForTest()
  const {MarkdownUploadController}=load('core/compose/ComposerUploadGuard')
  const upload=new MarkdownUploadController()
  const origInvokeCoreAsync=lib.LindoDiscourseClient.invokeCoreAsync
  const uploadCmds=[]
  let cancelFnCalled=false
  lib.LindoDiscourseClient.invokeCoreAsync=async (cmd,args,_t,_bg,_sa,onRegisterCancel)=>{
    uploadCmds.push({cmd,args})
    if(cmd==='site_upload'){
      return await new Promise(resolve=>{
        if(onRegisterCancel){
          onRegisterCancel(()=>{
            cancelFnCalled=true
            resolve({ok:false,data:null,errorCode:'cancelled',errorMessageZh:'cancelled',status:0,retryable:false,isChallenge:false,isUnauthenticated:false})
          })
        }
      })
    }
    return {ok:true,data:{},errorCode:'',errorMessageZh:'',status:200,retryable:false,isChallenge:false,isUnauthenticated:false}
  }
  try {
    const activeUpload=b.uploadMultipartBase64('photo.jpg','image/jpeg','YQ==','composer',upload)
    await tick()
    upload.abortAll()
    const uploadRes=await activeUpload
    assert.equal(uploadRes.status,0)
    assert.ok(uploadRes.body.includes('[BRIDGE_DIAG:upload_cancelled]'))
    assert.equal(b.accountGateReaders,0)
    assert.equal(cancelFnCalled,true)
    assert.equal(uploadCmds[0].cmd,'site_upload')
    assert.equal(uploadCmds[0].args.filename,'photo.jpg')
    assert.equal(uploadCmds[0].args.dataBase64,'YQ==')
    assert.equal(uploadCmds[0].args.uploadType,'composer')
    assert.ok(uploadCmds.some(c=>c.cmd==='cancel_site_upload'&&c.args.uploadId===uploadCmds[0].args.uploadId))
  } finally {
    lib.LindoDiscourseClient.invokeCoreAsync=origInvokeCoreAsync
  }
  let expired=false
  b.onSessionExpired=()=>{expired=true}
  const R=lib.BridgeHttpResponse
  const target=(status,body)=>new R(status,body,'','','','','','','target',true)
  const originalHttp=b.executeHttp
  try {
    let release, writes=0
    const held=new Promise(resolve=>{release=resolve})
    b.executeHttp=async(url,method)=>{
      assert.equal(method,'PUT')
      writes++
      if(writes===1) return held
      return target(200,'{"current_user_reaction":{"id":"heart"}}')
    }
    const pending=C.toggleReaction(30,'heart',false)
    assert.equal(await C.toggleReaction(30,'heart',false),null)
    assert.equal(await C.toggleReaction(30,'rocket',false),null)
    assert.equal((await C.toggleReaction(31,'heart',false)).data,true)
    assert.equal(writes,2)
    b.sessionGen++
    assert.equal((await C.toggleReaction(30,'heart',false)).data,true)
    release(new R(404,'{}'))
    assert.equal(await pending,null)
    assert.equal(writes,3)
    b.executeHttp=async()=>{throw new Error('connection closed')}
    assert.equal((await C.toggleReaction(31,'heart',true)).ok,false)
    b.executeHttp=async()=>target(200,'{"current_user_reaction":null}')
    assert.equal((await C.toggleReaction(31,'heart',true)).data,false)
    for (const res of [target(200,'<html>login</html>'),new R(200,'{"current_user_reaction":null}'),
      new R(404,'{}','','','','','','','csrf',false),target(200,'{"errors":["bad"],"current_user_reaction":null}'),
      target(200,'{"id":32,"current_user_reaction":{"id":"heart"}}'),
      Object.assign(target(200,'{"current_user_reaction":null}'),{loggedOutHeader:'true'})]) {
      b.executeHttp=async(_,method)=>{assert.equal(method,'PUT');return res}
      assert.equal((await C.toggleReaction(31,'heart',true)).ok,false)
    }
    const methods=[]
    b.executeHttp=async(url,method,headers,body,bg)=>{
      methods.push(method)
      if (method==='PUT') return target(200,'')
      assert.equal(bg,true)
      assert.ok(url.endsWith('/posts/31.json'))
      return target(200,'{"id":31,"current_user_reaction":{"id":"heart"}}')
    }
    assert.equal((await C.toggleReaction(31,'heart',false)).data,true)
    assert.deepEqual(methods,['PUT','GET'])
    assert.equal(C.pendingReactions.size,0)
    Report('reaction_toggle',{samePostSuppressed:2,independentPost:true,newAccount:true,staleFallback:false,unlockAfterFailure:true})
  } finally {
    b.executeHttp=originalHttp
  }
  const responses=[new R(401,'{}'),new R(401,'{}'),new R(503,'busy')]
  b.executeHttp=async()=>responses.shift()
  const expiredVerdict=await b.verifySessionExpiryInBackground(false,b.sessionGen,'B','simulatedB')
  Report('401_401_503',{expiredVerdict,expiredCallback:expired,requests:3-responses.length})
  b.executeHttp=async()=>new R(503,'')
  assert.ok((await b.ensureWriteSessionReady(false)).body.includes('session_uncertain'))
  b.executeHttp=async()=>new R(200,'{"current_user":{"id":1,"username":"B"}}')
  assert.equal(await b.ensureWriteSessionReady(false),null)
  assert.equal(b.isCurrentSessionProbeDenied(new R(200,'{"current_user":{"id":3,"username":"other"}}')),'inconclusive')
  assert.equal(b.isStrictHtmlGuestPage('<html><meta name="csrf-token"><div data-preloaded="&quot;site&quot;"></div></html>'),false)
  assert.equal(b.isStrictHtmlGuestPage('<html class="anon"><div id="current-user"></div></html>'),false)
  assert.equal(b.isStrictHtmlGuestPage('<html class="anon"><body></body></html>'),true)
  for (const body of ['{"pending_post":{}}','{"action":"enqueued","errors":["rejected"]}','{"topic_id":12,"success":false}','not-json']) {
    b.executeHttp=async()=>new R(200,body)
    assert.equal((await C.createReply(1,'example')).ok,false)
    assert.equal((await C.createTopic('example','text',1,[])).ok,false)
    assert.equal((await C.createPrivateMessage('example','text',['recipient'])).ok,false)
  }
  b.executeHttp=async()=>new R(200,'{"action":"enqueued"}')
  assert.equal((await C.createReply(1,'example')).ok,true)
  b.executeHttp=async()=>new R(200,'{"topic_id":88}')
  assert.equal((await C.createTopic('example','text',1,[])).data,88)
  b.executeHttp=async()=>new R(200,'')
  const reply=await C.createReply(1,'example')
  const topic=await C.createTopic('example','text',1,[])
  const pm=await C.createPrivateMessage('example','text',['recipient'])
  Report('empty_http_200',{reply:[reply.ok,reply.data],topic:[topic.ok,topic.data],pm:[pm.ok,pm.data]})
  for(const verify of [new R(200,'{"draft_sequence":8,"draft":{"reply":"new text"}}'),new R(503,'')]){
    const calls=[]
    b.executeHttp=async(url,method)=>{calls.push(method+' '+new URL(url).search);return method==='GET'?verify:new R(200,'{}')}
    const deletion=await C.deleteCloudDraft('topic_1',7)
    assert.equal(deletion.ok,false)
    assert.equal(calls.length,2)
    Report('draft_delete',{verifyStatus:verify.status,calls,success:deletion.ok})
  }
  b.executeHttp=async()=>new R(200,'{"draft_sequence":8,"draft":null}')
  assert.equal((await C.deleteCloudDraft('topic_1',7)).ok,true)
  const requests=[]
  b.executeHttp=async (url,method,headers,body)=>{
    requests.push([url,method,body])
    return new R(200,'{"success":"OK"}')
  }
  assert.ok((await C.changePmMember(12,'@abc',false)).ok)
  assert.ok((await C.changePmMember(12,'abc',true)).ok)
  assert.deepEqual(requests,[
    ['https://linux.do/t/12/invite.json','POST','user=abc'],
    ['https://linux.do/t/12/remove-allowed-user.json','PUT','username=abc']])
  const oldRead=C.executeReadHttp
  const urls=[]
  C.executeReadHttp=async(url,headers,bg)=>{
    assert.ok(bg && headers.get('Discourse-Background')==='true')
    urls.push(url)
    return new R(200,'{"required_tag_group":{"name":"组"},"max_tags_per_topic":3,"results":[{"name":"locked","disabled":true,"title":"禁止"},{"name":"Foo","count":42},{"name":"foo"}]}')
  }
  const browse=await C.searchTags(' #Foo ',0,[],true)
  await C.searchTags('foo',0,[],true)
  assert.deepEqual(browse.tags,['locked','Foo'])
  assert.deepEqual(browse.browseOptions.map(t=>[t.name,t.count]),[['locked',0],['Foo',42]])
  assert.deepEqual(browse.disabled,[])
  assert.equal(urls.length,1)
  assert.ok(!urls[0].includes('filterForInput') && !urls[0].includes('limit='))
  const edit=await C.searchTags('foo',42,['bar'])
  assert.ok(urls[1].includes('categoryId=42') && urls[1].includes('selected_tags%5B%5D=bar'))
  assert.deepEqual(edit.disabled,['locked'])
  assert.ok(edit.ruleHint().includes('组'))
  assert.equal(edit.maxTags,3)
  b.sessionGen++
  await C.searchTags('foo',0,[],true)
  assert.equal(urls.length,3)
  C.executeReadHttp=async()=>new R(429,'{}')
  assert.equal(await C.searchTags('other',0,[],true),null)
  let siteQueries=0
  C.executeReadHttp=async(url,headers,bg)=>{
    assert.ok(url.endsWith('/site.json') && bg && headers.get('Discourse-Background')==='true')
    return ++siteQueries===1 ? new R(200,'{"can_create_tag":true}') : new R(429,'')
  }
  assert.equal(await C.canCreateTag(),true)
  assert.equal(await C.canCreateTag(),true)
  b.sessionGen++
  assert.equal(await C.canCreateTag(),false)
  assert.equal(siteQueries,2)
  C.executeReadHttp=oldRead
  const userSearchCalls=[]
  C.executeReadHttp=async(url,headers,bg)=>{
    userSearchCalls.push([url,headers?.get('Discourse-Background'),bg])
    return new R(200,JSON.stringify({users:[{username:'foo_bar'},{username:' Foo ',trust_level:3,avatar_template:'/z.png'},
      {username:'  '},{username:'FOO'},...Array.from({length:24},(_,i)=>({username:'dir'+i}))]}))
  }
  assert.equal((await C.searchDirectoryUsers(' ＠ ')).data.users.length,0)
  const users=await C.searchDirectoryUsers(' ＠Foo ')
  assert.equal(users.data?.users.length,20)
  assert.equal(users.data.users[0].trustLevel,3)
  assert.deepEqual(users.data.users.slice(0,3).map(u=>u.username),['Foo','foo_bar','dir0'])
  assert.equal(C.getCachedUserAvatar('foo'),'/z.png')
  await C.searchDirectoryUsers('@Foo')
  assert.deepEqual(userSearchCalls,[['https://linux.do/u/search/users.json?term=Foo&include_groups=false&limit=20','true',true]])
  assert.equal((await C.searchDirectoryUsersSilent('Foo',6)).length,6)
  b.sessionGen++
  await C.searchDirectoryUsers('Foo')
  assert.equal(userSearchCalls.length,3)
  for (const resp of [new R(429,'{}'),new R(403,'<html>','challenge'),new R(200,'<html>')]) {
    C.executeReadHttp=async()=>resp
    const failed=await C.searchDirectoryUsers('unknown')
    assert.equal(failed.ok,false)
    assert.equal(failed.challengeRequired,false)
    assert.deepEqual(await C.searchDirectoryUsersSilent('unknown',6),[])
  }
  // User-submitted global search keeps Discourse-Background: true (never auto-pops verify) while surfacing clickable challenge button
  const fgSearchCalls=[]
  C.executeReadHttp=async(url,headers,bg)=>{
    fgSearchCalls.push([url,headers?.get('Discourse-Background'),bg])
    return new R(403,'<html><title>Just a moment...</title></html>','challenge')
  }
  const fgFullFail=await C.searchFullSite('lindo',1)
  assert.equal(fgFullFail.ok,false)
  assert.equal(fgFullFail.challengeRequired,true)
  const fgUserFail=await C.searchDirectoryUsers('jedilus',20,true)
  assert.equal(fgUserFail.ok,false)
  assert.equal(fgUserFail.challengeRequired,true)
  assert.equal(fgSearchCalls.some(([url,h,bg])=>url.includes('/search.json')&&h==='true'&&bg===true),true)
  assert.equal(fgSearchCalls.some(([url,h,bg])=>url.includes('/u/search/users.json')&&h==='true'&&bg===true),true)
  C.executeReadHttp=async()=>{b.sessionGen++;return new R(200,'{"users":[{"username":"previous"}]}')}
  assert.equal((await C.searchDirectoryUsers('changed')).ok,false)
  C.executeReadHttp=oldRead

  const {GlobalSearchOverlay:SearchState}=load('components/GlobalSearchOverlay')
  const prevSearch=C.searchFullSite, prevDir=C.searchDirectoryUsers, prevLinks=lib.LinuxDoSiteRules
  const prevRecord=lib.SessionStore.recordSearchQuery
  try {
    lib.LinuxDoSiteRules={pastedTopicLink:()=>null}
    lib.SessionStore.recordSearchQuery=()=>[]
    const queries=[]
    let stale
    C.searchDirectoryUsers=async q=>{queries.push(q);return users}
    C.searchFullSite=async q=>{
      queries.push(q)
      if(queries.length===1) return new Promise(resolve=>{stale=resolve})
      return new lib.ApiResult(true,new lib.GlobalSearchBundle(),200)
    }
    const model=Object.assign(new SearchState(),{queryText:'＠Foo',searchReqSeq:0,linkRequest:0,selectedCategorySlug:'dev',
      tagFilterText:'',authorFilterText:'',timeWindow:'',userScope:false,sortKey:'likes',dismissKeyboard:noop})
    const old=model.executeSearch(true)
    model.switchScope(true)
    await tick()
    stale(new lib.ApiResult(true,new lib.GlobalSearchBundle(),200))
    await old
    assert.equal(model.users.length,20)
    assert.equal(model.hasMorePosts,false)
    assert.equal(model.directRoute,null)
    model.searchPostsByAuthor('Foo')
    await tick()
    assert.equal(model.showMoreFilters,true)
    assert.equal(model.userScope,false)
    assert.deepEqual(queries,['＠Foo #dev order:likes','Foo','#dev @Foo order:likes'])
    Report('search_scope',{userLimit:20,combinedLimit:6,staleIgnored:true,failures:3,authorFilter:true})
  } finally {
    C.searchFullSite=prevSearch
    C.searchDirectoryUsers=prevDir
    lib.LinuxDoSiteRules=prevLinks
    lib.SessionStore.recordSearchQuery=prevRecord
  }
  Report('pm_and_tags',{memberActions:2,browseCache:true,accountIsolated:true,categoryRules:true})
  const {LocalDraftStore:RealLocalDraftStore}=load('core/storage/LocalDraftStore')
  lib.SessionStore.markCloudDraftDiscarded=(...args)=>RealLocalDraftStore.markCloudDraftDiscarded(...args)
  lib.SessionStore.clearCloudDraftDiscarded=(...args)=>RealLocalDraftStore.clearCloudDraftDiscarded(...args)
  lib.SessionStore.clearAllCloudDraftTombstones=()=>RealLocalDraftStore.clearAllCloudDraftTombstones()
  lib.SessionStore.isCloudDraftSuppressedByDiscard=(...args)=>RealLocalDraftStore.isCloudDraftSuppressedByDiscard(...args)
  const {ComposerOverlay:Editor}=load('components/ComposerOverlay')
  const editor=Object.assign(new Editor(),{disposed:false,mode:'reply',draftOwner:'B',editorGeneration:b.sessionGen,
    cloudConflict:null,activeDraftKey:'topic_5',topicId:5,replyToPostNumber:3,rawText:'draft',cloudRevision:2,
    cloudSequence:-1,cloudDirty:true,draftTimerId:-1,cloudTimer:-1})
  const saves=[]
  editor.scheduleCloudSync=()=>{}
  editor.writeDraftNow=()=>{}
  C.isDirectChatSnapshotLocallyDeferred=()=>false
  C.fetchCloudDraft=async()=>({ok:true,data:{sequence:9,item:{replyToPostNumber:3,raw:'remote'}}})
  C.saveCloudDraft=async(key,seq)=>{saves.push([key,seq]);return {ok:true,data:seq+1}}
  await editor.syncCloudDraft()
  assert.deepEqual(saves,[])
  assert.equal(editor.cloudConflict.raw,'remote')
  // Non-blocking conflict bar: canSubmit() stays true even while light conflict banner is visible!
  assert.equal(editor.canSubmit(),true)
  editor.resolveCloudConflict(false)
  await editor.syncCloudDraft()
  assert.deepEqual(saves,[['topic_5',9]])
  assert.equal(editor.cloudSequence,10)
  editor.cloudDirty=true
  b.sessionGen++
  await editor.syncCloudDraft()
  assert.equal(saves.length,1)
  // Strict local continuation auto-merges silently with zero conflict banner
  const contEditor=Object.assign(new Editor(),{disposed:false,mode:'reply',draftOwner:'B',editorGeneration:b.sessionGen,
    cloudConflict:null,activeDraftKey:'topic_6',topicId:6,replyToPostNumber:2,rawText:'prefix text continued',
    cloudRevision:2,cloudSequence:-1,cloudDirty:true,draftTimerId:-1,cloudTimer:-1})
  contEditor.scheduleCloudSync=()=>{}
  contEditor.writeDraftNow=()=>{}
  C.fetchCloudDraft=async()=>({ok:true,data:{sequence:4,item:{replyToPostNumber:2,raw:'prefix text'}}})
  await contEditor.syncCloudDraft()
  assert.equal(contEditor.cloudConflict,null)
  assert.equal(contEditor.cloudSequence,5)
  // Discard tombstone suppresses resurrection on reopen and lifts on newer revision
  lib.SessionStore.clearAllCloudDraftTombstones()
  lib.SessionStore.markCloudDraftDiscarded('B','topic_7',8,2)
  assert.equal(lib.SessionStore.isCloudDraftSuppressedByDiscard('B','topic_7',8,2),true)
  assert.equal(lib.SessionStore.isCloudDraftSuppressedByDiscard('B','topic_7',9,2),false)
  Report('cloud_draft',{conflictHeld:true,chosenSequence:9,afterSwitch:0,continuationAutoMerged:true,tombstoneGuarded:true})
  const {Index:Startup}=load('pages/Index')
  {
    const prevFeedTimeout=lib.FEED_REQUEST_TIMEOUT_MS
    lib.FEED_REQUEST_TIMEOUT_MS=12
    const saved={fetchCurrentUser:C.fetchCurrentUser,prepareForManualRecovery:C.prepareForManualRecovery,
      getServerRateLimitUntilMs:C.getServerRateLimitUntilMs, executeReadHttp:C.executeReadHttp,
      fetchTopicFeed:C.fetchTopicFeed,fetchCustomRangeTopTopics:C.fetchCustomRangeTopTopics}
    const events=[]
    C.fetchCurrentUser=async()=>{ events.push('user');return {ok:false,authRequired:true,challengeRequired:false} }
    C.prepareForManualRecovery=noop
    C.getServerRateLimitUntilMs=()=>0
    const ok={ok:true,data:{topics:[],hasMore:false,nextPage:1}}
    const init=()=>Object.assign(new Startup(),{accountSessionSeq:1,feedRequestSeq:0,showWelcome:false,
      topics:[],feedError:'',selectedCategory:null,feedSort:'latest',currentUser:null,refreshUpToDateTimerId:-1,
      pendingDirectChatRecipientAfterLogin:'',
      clearWarmupTimers:noop,applyLocalReadFloorsToList:t=>t,buildBaselinePendingSnapshot:()=>({}),
      schedulePostHomeWarmup:noop,tryAutoOpenFirstTopicIfEligible:noop,warmupTimerIds:[],
      fetchTopicFeedWithTimeout:async()=>{events.push('feed');return ok}})
    const rejected=init()
    rejected.fetchTopicFeedWithTimeout=Startup.prototype.fetchTopicFeedWithTimeout
    rejected.topics=[{id:24}]
    C.fetchTopicFeed=async()=>{throw Error('request failed')}
    await rejected.loadFeed(true)
    assert.deepEqual([rejected.feedLoading,rejected.feedRefreshing,rejected.topics.length],[false,false,1])
    assert.match(rejected.feedError,/加载失败/)
    C.fetchTopicFeed=async()=>ok
    await rejected.loadFeed(true)
    assert.deepEqual([rejected.feedLoading,rejected.feedRefreshing,rejected.feedError],[false,false,''])
    const expired=Object.assign(init(),{feedSort:'top',topPeriod:'custom',customTopRangeConfig:{}})
    C.fetchCustomRangeTopTopics=()=>new Promise(()=>{})
    await expired.loadFeed(true)
    assert.equal(expired.feedLoading,false)
    assert.match(expired.feedError,/加载超时/)
    Report('feed_refresh_completion',{rejected:true,retry:true,customRangeTimeout:true})
    const home=init()
    home.fetchTopicFeedWithTimeout=async()=>{events.push('429');return {ok:false,errorMessage:'verify',challengeRequired:true}}
    await home.refreshSessionAndInitialData()
    assert.deepEqual(events,['429'])
    home.fetchTopicFeedWithTimeout=init().fetchTopicFeedWithTimeout
    await home.loadFeed(true,true)
    await home.loadFeed(true)
    assert.deepEqual(events,['429','feed','user','feed'])
    events.length=0
    await init().refreshSessionAndInitialData(true)
    assert.deepEqual(events,['user','feed'])
    events.length=0
    const stale=init(), loading=stale.refreshSessionAndInitialData()
    stale.accountSessionSeq++
    await loading
    assert.deepEqual(events,['feed'])
    events.length=0
    const recover=init()
    let tries=0
    recover.fetchTopicFeedWithTimeout=async()=>++tries===1
      ? {ok:false,status:0,errorMessage:'offline'} : {...ok,status:200}
    N.resetForTest()
    await recover.refreshSessionAndInitialData()
    assert.equal(tries,2)
    assert.equal(recover.feedError,'')
    assert.deepEqual(events,['user'])
    const interrupted=init()
    let abortedTries=0
    interrupted.fetchTopicFeedWithTimeout=async()=>{abortedTries++;return {ok:false,status:0,errorMessage:'offline'}}
    const pending=interrupted.refreshSessionAndInitialData()
    await tick()
    interrupted.accountSessionSeq++
    await pending
    assert.equal(abortedTries,1)
    for (const status of [401,403,429]) {
      const blocked=init()
      let calls=0
      blocked.fetchTopicFeedWithTimeout=async()=>{calls++;return {ok:false,status,errorMessage:'wait'}}
      await blocked.refreshSessionAndInitialData()
      assert.equal(calls,1)
    }
    const hasAuthCookie=b.hasAuthCookie
    const awaitingIdentity=init()
    let sessionReads=0
    b.hasAuthCookie=()=>true
    try {
      C.fetchCurrentUser=async()=>{
        ++sessionReads
        if(sessionReads===1) return {ok:false,status:503,authRequired:false,challengeRequired:false}
        return {ok:true,data:{username:'test-account'}}
      }
      awaitingIdentity.pendingWebLoginFloorSync=false
      awaitingIdentity.syncLocalMetrics=noop
      awaitingIdentity.persistCurrentUserAccount=async()=>{}
      lib.SessionStore.saveLastUsername=noop
      lib.SessionStore.setActiveReadHistoryOwner=noop
      await awaitingIdentity.refreshSessionAndInitialData()
      assert.equal(awaitingIdentity.pendingHomeSessionSeq,1)
      assert.equal(awaitingIdentity.currentUser,null)
      await awaitingIdentity.loadFeed(true,true)
      assert.equal(sessionReads,2)
      assert.equal(awaitingIdentity.pendingHomeSessionSeq,-1)
      assert.equal(awaitingIdentity.currentUser.username,'test-account')
    } finally {
      b.hasAuthCookie=hasAuthCookie
    }
    Report('cold_start',{withChallenge:1,sessionOnRetry:1,oldAccountFollowup:0,recoveryAttempts:tries,
      identityReadsAfterTransientFailure:sessionReads})
    const invalidSession={status:200,body:'<html>sign in</html>',loggedOutHeader:'',isCloudflareChallenge:()=>false}
    assert.equal(C.parseCurrentUser(invalidSession).authRequired,false)
    assert.equal(C.parseCurrentUser({...invalidSession,body:'{"current_user":null}'}).authRequired,true)
    let queries=0
    C.executeReadHttp=async(url,headers,background)=>{
      queries++
      assert.equal(headers.get('Discourse-Background'),'true')
      assert.equal(background,true)
      return {status:429,isCloudflareChallenge:()=>true}
    }
    const result=await C.fetchPostById(304,true)
    assert.equal(result.ok,false)
    assert.equal(result.challengeRequired,false)
    assert.equal(queries,1)
    Object.assign(C,saved)
    lib.FEED_REQUEST_TIMEOUT_MS=prevFeedTimeout
    Report('search_post_429',{queries,visibleChallenge:false})
  }
  {
    const {Index:ReturnToMessages}=load('pages/Index')
    const reloads=[]
    const view=Object.assign(new ReturnToMessages(),{currentUser:{effectiveUnreadCount:0,unreadPrivateMessages:0},
      pmInitialized:true,pmBox:'inbox',notificationsInitialized:true,notificationsAwayFromTop:true,pendingNotifications:false,
      messagesSubTab:'notifications',leftNotificationsAtMs:1000,leftPmAtMs:1000,notificationsTopSignal:0,pmTopSignal:0,
      countUnreadPmTopicsInInbox:()=>0,countVisibleUnreadNotifications:()=>0,
      loadNotifications:()=>reloads.push('notifications'),loadPrivateMessages:()=>reloads.push('pm')})
    // Quick peek (<30s) with 0 unread preserves scroll position without reloading
    view.resumeMessages(30999)
    assert.deepEqual(reloads,[])
    assert.equal(view.notificationsTopSignal,0)
    // Returning with new unread messages snaps straight to top & refreshes even within 30s
    view.currentUser={effectiveUnreadCount:3,unreadPrivateMessages:0}
    view.countVisibleUnreadNotifications=()=>1
    view.leftNotificationsAtMs=30999
    view.resumeMessages(31500)
    assert.deepEqual(reloads,['notifications'])
    assert.equal(view.notificationsTopSignal,1)
    assert.equal(view.notificationsAwayFromTop,false)
    // Returning to PM with stale window snaps to top & refreshes
    view.messagesSubTab='pm'
    view.resumeMessages(32000)
    assert.deepEqual(reloads,['notifications','pm'])
    assert.equal(view.pmTopSignal,1)
    // Returning to PM within 30s when unread PM arrives also snaps to top & refreshes
    view.currentUser={effectiveUnreadCount:0,unreadPrivateMessages:2}
    view.leftPmAtMs=32000
    view.resumeMessages(33000)
    assert.deepEqual(reloads,['notifications','pm','pm'])
    assert.equal(view.pmTopSignal,2)
    // Returning to notifications with 0 unread after >=30s stale refreshes & snaps to top
    view.currentUser={effectiveUnreadCount:0,unreadPrivateMessages:0}
    view.countVisibleUnreadNotifications=()=>0
    view.messagesSubTab='notifications'
    view.leftNotificationsAtMs=33000
    view.resumeMessages(63000)
    assert.deepEqual(reloads,['notifications','pm','pm','notifications'])
    assert.equal(view.notificationsTopSignal,2)
    Report('message_resume',{quickPeekZeroUnread:0,unreadJumpToTop:1,staleRefreshPerTab:1})
    const {Index:Inbox}=load('pages/Index')
    const initial=Array.from({length:100},(_,i)=>({id:120-i}))
    const inbox=Object.assign(new Inbox(),{notificationsAwayFromTop:true,notifications:initial,notificationsNextUrl:'page3'})
    inbox.mergeQuietNotificationsPageZero([{id:121}],'page2')
    assert.equal(inbox.pendingNotifications,true)
    assert.equal(inbox.notifications,initial)
    assert.equal(inbox.notificationsNextUrl,'page3')
    inbox.notificationsAwayFromTop=false
    inbox.mergeQuietNotificationsPageZero([{id:121},{id:120}],'page2')
    assert.equal(inbox.pendingNotifications,false)
    assert.equal(inbox.notifications.length,101)
    assert.equal(inbox.notifications[0].id,121)
    assert.equal(inbox.notifications.at(-1).id,21)
    Report('notifications_preserve_position',{initial:100,afterMerge:101})
  }
  {
    const {ChatPanelOverlay:Picker}=load('components/ChatPanelOverlay')
    let attached=0
    lib.picker={DocumentSelectOptions:class{},DocumentViewPicker:class{async select(){await tick();return ['file:///sample']}}}
    const room=Object.assign(new Picker(),{activeChannelId:10,roomEpoch:1,pendingAttachment:null,
      getUIContext:()=>({getHostContext:noop}),readAndUploadUri:async()=>{attached++}})
    await room.pickAndAttachDocument()
    assert.equal(attached,1)
    const swapped=room.pickAndAttachDocument()
    room.roomEpoch++
    room.activeChannelId=11
    await swapped
    const signedOut=room.pickAndAttachDocument()
    b.sessionGen++
    await signedOut
    assert.equal(attached,1)
    Report('chat_picker',{normal:1,afterRoomOrSessionChange:0})
  }
  {
    const {ChatPanelOverlay:Receipt}=load('components/ChatPanelOverlay')
    const orig={store:lib.ChatRuntimeStore,send:C.markChatChannelRead,limit:C.getServerRateLimitUntilMs,
      cooldown:b.getBackgroundChallengeCooldownUntilMs,set:global.setTimeout,clear:global.clearTimeout,now:Date.now}
    let now=10000, pending, limit=0, sent=0, status=503, rect={height:50,y:100}
    const delays=[],confirmed=[]
    const store={pendingReads:new Map(),readThrough:new Map(),getOwner:()=> 'user',remaining:row=>row.unread,
      confirmRead:(row,id,m)=>{store.readThrough.set(id,m);confirmed.push(m)}}
    const row={id:2,lastId:20,memberRead:10,unread:1,threadUnread:0}
    const room=Object.assign(new Receipt(),{roomMessages:[{id:20}],roomEpoch:1,currentRoomChannel:()=>row,
      roomListHeight:150,roomListScroller:{getItemRect:()=>rect,isAtEnd:()=>rect.y+rect.height<=150},totalRoomListItems:()=>1,
      toolMode:'none',activeMessageMenu:null,activePersonMenuUser:'',activeChannelId:2,roomReady:true,
      roomTask:'OPEN',roomLastFailure:'NONE',atLatestMessage:true,appInForeground:true,hasIncomingBanner:()=>false,
      syncChannelsFromStore:noop,autoReadTimerId:-1,autoReadKey:''})
    const fire=async()=>{
      assert.ok(pending,'expected receipt timer')
      const task=pending
      pending=undefined
      now+=task.ms
      await task.fn()
    }
    try {
      lib.ChatRuntimeStore=store
      C.getServerRateLimitUntilMs=()=>limit
      b.getBackgroundChallengeCooldownUntilMs=()=>0
      C.markChatChannelRead=async()=>{
        sent++
        if(status===429) limit=Date.now()+6000
        return new lib.ApiResult(status===200,status===200,status,'',status===403)
      }
      global.setTimeout=(fn,ms)=>{pending={fn,ms};delays.push(ms);return 1}
      global.clearTimeout=()=>{pending=undefined}
      Date.now=()=>now
      room.scheduleAutoMarkReadIfEligible()
      assert.equal(pending,undefined)
      room.roomTask='NONE'
      rect.y=120
      room.scheduleAutoMarkReadIfEligible()
      assert.equal(pending,undefined)
      now+=440
      rect.y=100
      room.updateRoomBottom()
      assert.equal(pending.ms,450)
      now+=449
      assert.equal(sent,0)
      for(const key of ['covered','roomScrolling','showRoomMoreMenu','activeMessageMenu']){
        room[key]=true
        room.onRoomVisibilityChanged()
        assert.equal(pending,undefined)
        room[key]=key==='activeMessageMenu'?null:false
        room.onRoomVisibilityChanged()
        assert.equal(pending.ms,450)
      }
      room.scheduleAutoMarkReadIfEligible()
      rect.y=120
      await fire()
      rect.y=100
      room.scheduleAutoMarkReadIfEligible()
      room.appInForeground=false
      await fire()
      room.appInForeground=true
      room.scheduleAutoMarkReadIfEligible()
      b.sessionGen++
      await fire()
      room.scheduleAutoMarkReadIfEligible()
      room.atLatestMessage=false
      await fire()
      assert.equal(sent,0)
      room.atLatestMessage=true
      room.scheduleAutoMarkReadIfEligible()
      await fire()
      status=429
      await fire()
      status=200
      await fire()
      assert.deepEqual(delays.slice(-3),[450,2500,6350])
      assert.deepEqual(confirmed,[20])
      assert.equal(pending,undefined)
      row.lastId=room.roomMessages[0].id=21
      status=503
      room.scheduleAutoMarkReadIfEligible()
      await fire();await fire();await fire()
      assert.deepEqual(delays.slice(-3),[450,2500,5000])
      assert.equal(sent,6)
      assert.equal(pending,undefined)
      row.lastId=room.roomMessages[0].id=22
      status=403
      room.scheduleAutoMarkReadIfEligible()
      await fire()
      assert.equal(pending,undefined)
      assert.equal(store.pendingReads.size,0)
      row.lastId=room.roomMessages[0].id=23
      C.markChatChannelRead=async()=>{b.sessionGen++;return new lib.ApiResult(true,true,200)}
      room.scheduleAutoMarkReadIfEligible()
      await fire()
      assert.deepEqual(confirmed,[20])
      assert.equal(store.pendingReads.size,0)
      const fetchHistory=C.fetchChatHistory
      try {
        let scrolls=0, yOffset=120
        room.roomListScroller.currentOffset=()=>({yOffset})
        room.roomListScroller.scrollToIndex=()=>scrolls++
        room.scrollToLatestMessage(true,true)
        yOffset--
        await fire()
        assert.equal(scrolls,0)
        room.roomScrolling=true
        room.onKeyboardHeightChanged()
        assert.equal(pending,undefined)
        room.roomScrolling=false
        store.noteRoomLatest=noop
        room.scrollToLatestMessage=()=>scrolls++
        room.roomMessages=[{id:20}]
        room.unseenRemoteId=0
        room.liveRetryAtMs=0
        b.backgroundChallengeUntilMs=0
        limit=0
        for(const offset of [1,20,300]){
          room.atLatestMessage=true
          rect.y=100
          C.fetchChatHistory=async()=>{rect.y=100+offset;return {ok:true,data:[{id:20},{id:21}]}}
          await room.syncLatestRoomSilently()
          assert.equal(scrolls,0)
          assert.equal(room.unseenRemoteId,21)
          assert.equal(room.roomMessages.at(-1).id,20)
        }
        rect={y:-150,height:300}
        room.updateRoomBottom()
        await room.syncLatestRoomSilently()
        assert.equal(scrolls,0)
        C.fetchChatHistory=async()=>({ok:true,data:[{id:20},{id:21}]})
        rect={y:-150,height:300}
        room.updateRoomBottom()
        await room.syncLatestRoomSilently()
        assert.equal(scrolls,1)
      } finally {
        C.fetchChatHistory=fetchHistory
      }
      Report('visible_read',{dwellMs:450,scrolledAwayJumps:0,limitedMs:6350,maxAttempts:3,challengeRetried:false,staleConfirmed:false})
    } finally {
      lib.ChatRuntimeStore=orig.store
      C.markChatChannelRead=orig.send
      C.getServerRateLimitUntilMs=orig.limit
      b.getBackgroundChallengeCooldownUntilMs=orig.cooldown
      global.setTimeout=orig.set
      global.clearTimeout=orig.clear
      Date.now=orig.now
    }
  }
  // Run the generated ArkWeb JavaScript through the real bridge callback and
  // response parser. Only the browser I/O and server are test doubles.
  {
    const shared=B.shared
    const store=lib.SessionStore
    lib.SessionStore={...store,saveLastUsername:noop,setActiveReadHistoryOwner:noop}
    const profile={body:'{"current_user":{"id":101,"username":"reader"}}'}
    const feed={body:'{"users":[],"topic_list":{"topics":[{"id":99,"title":"hello"}]}}'}
    for (const sessionFirst of [true,false]){
      const {wait}=makeBrowser()
      const home=C.fetchTopicFeed('latest','daily',0,'',0)
      const session=C.fetchCurrentUser()
      const latest=await wait('/latest.json'), current=await wait('/session/current.json')
      if(sessionFirst){current.reply(profile);await session;latest.reply(feed)}
      else{latest.reply(feed);await home;current.reply(profile)}
      const response=await home
      assert.equal((await session).ok,true)
      assert.equal(response.status,200)
    }
    for (const order of ['session','detail','switch']) {
      const {bridge,wait,calls}=makeBrowser()
      const current=C.fetchCurrentUser(), topic=C.fetchTopicDetail(99)
      const user=await wait('/session/current.json'), visit=await wait('/t/99.json')
      const reply=()=>visit.reply({body:'{"id":99,"post_stream":{"posts":[],"stream":[]}}'})
      if(order==='detail'){reply();await topic}
      user.reply(profile)
      assert.ok((await current).ok)
      if(order==='switch')bridge.setCsrfOwner('someone-else')
      if(order!=='detail')reply()
      assert.equal((await topic).ok,order!=='switch')
      assert.equal(calls.filter(c=>c.path==='/t/99.json').length,1)
    }
    const makeHome=()=>Object.assign(new Startup(),{accountSessionSeq:1,feedRequestSeq:0,showWelcome:false,
      topics:[],feedError:'',selectedCategory:null,feedSort:'latest',currentUser:null,refreshUpToDateTimerId:-1,
      pendingDirectChatRecipientAfterLogin:'',syncLocalMetrics:noop,persistCurrentUserAccount:async()=>{},
      clearWarmupTimers:noop,applyLocalReadFloorsToList:t=>t,buildBaselinePendingSnapshot:()=>({}),
      schedulePostHomeWarmup:noop,tryAutoOpenFirstTopicIfEligible:noop,warmupTimerIds:[]})
    const counts={}
    for(const code of [0,401,403,429,'challenge','background','switch']) {
      const {bridge,wait,calls}=makeBrowser()
      const started=makeHome().refreshSessionAndInitialData()
      const reply={status:typeof code==='number'?code:503,body:'{"errors":["unavailable"]}',
        headers:code===429?{'retry-after':'1'}:code==='challenge'?{'cf-mitigated':'challenge'}:{}}
      ;(await wait('/latest.json')).reply(reply)
      if(code==='background') bridge.isAppInForeground=()=>false
      if(code==='switch') bridge.setCsrfOwner('someone-else')
      const expected=code===0?2:1
      if(expected===2) (await wait('/latest.json')).reply(reply)
      await started
      counts[code]=calls.length
      assert.equal(calls.length,expected,String(code))
    }
    Report('physical_home_gets',counts)
    const {wait,calls,bridge}=makeBrowser()
    const home=makeHome()
    const boot=home.refreshSessionAndInitialData()
    const latest=await wait('/latest.json')
    assert.equal(calls.length,1)
    assert.equal(latest.options.headers['Discourse-Background'],undefined)
    latest.reply(feed)
    const current=await wait('/session/current.json')
    assert.equal(home.topics[0].id,99)
    current.reply(profile)
    await boot
    assert.equal(home.currentUser.username,'reader')
    assert.equal(home.feedError,'')
    assert.deepEqual(calls.map(c=>c.path),['/latest.json','/session/current.json'])
    Report('arkweb_cold_owner',{concurrentSessionFirst:200,concurrentFeedFirst:200,serializedFeed:200})
    bridge.markUserActivity()
    bridge.setBridgePaused(true)
    bridge.setBridgePaused(false)
    assert.equal(bridge.lastActivityMs,0)
    bridge.markUserActivity()
    const topic=C.fetchTopicDetail(99)
    const visit=await wait('/t/99.json')
    assert.equal(new URL(visit.url).searchParams.get('track_visit'),'true')
    assert.equal(visit.options.headers['Discourse-Track-View'],'1')
    assert.equal(visit.options.headers['Discourse-Track-View-Topic-Id'],'99')
    visit.reply({body:'{"id":99,"post_stream":{"posts":[],"stream":[]}}'})
    await topic
    const timing=C.sendTopicTimingsWithResult(99,2500,new Map([[2,2100],[3,400]]))
    const post=await wait('/topics/timings')
    assert.equal(post.options.method,'POST')
    assert.equal(post.options.referrer,'https://linux.do/t/99')
    for(const name of ['Discourse-Background','X-SILENCE-LOGGER']){
      assert.equal(post.options.headers[name],'true',name)
    }
    assert.deepEqual(Object.fromEntries(new URLSearchParams(post.options.body)),
      {topic_id:'99',topic_time:'2500','timings[2]':'2100','timings[3]':'400'})
    post.reply({status:204})
    assert.equal((await timing).ok,true)
    const negative=C.sendTopicTimingsWithResult(99,1000,new Map([[4,1000]]))
    ;(await wait('/topics/timings')).reply({body:'<html>login</html>'})
    assert.equal((await negative).ok,false)
    bridge.lastForegroundFinishedAtMs=Date.now()-60000
    N.resetForTest()
    const passive=C.fetchTopicDetail(100,0,'',false,true,true)
    const passiveRequest=await wait('/t/100.json')
    assert.equal(new URL(passiveRequest.url).searchParams.get('track_visit'),'false')
    assert.equal(passiveRequest.options.headers['Discourse-Track-View'],undefined)
    assert.equal(passiveRequest.options.headers['Discourse-Background'],'true')
    passiveRequest.reply({body:'{"id":100,"post_stream":{"posts":[],"stream":[]}}'})
    await passive
    Report('arkweb_presence_and_timing',{foreground:true,trackedVisit:true,passiveView:false,
      timing:204,htmlConfirmed:false})
    B.shared=shared
    lib.SessionStore=store
    N.resetForTest()
  }
  {
    load('core/network/DirectChatUnread')
    const {parseChatDisplaySpans:spans}=load('ui/ChatComposerToolsSheet')
    const display=(s,rich)=>spans(s,rich).map(p=>p.text).join('')
    for(const rich of [true,false]){
      assert.equal(display('好 :smiling_face_with_three_hearts::+1: :saluting_face:',rich),'好 🥰👍 🫡')
      assert.equal(display('`:+1:`',rich),rich?':+1:':'`:+1:`')
      assert.equal(display('https://linux.do/:heart:',rich),'https://linux.do/:heart:')
      assert.equal(display(':not_a_real_name:',rich),':not_a_real_name:')
    }
    assert.equal(spans('**:+1:**')[0].bold,true)
    assert.equal(spans('**:+1:**')[0].text,'👍')
    lib.LinuxDoEmojiCatalog.dynamicCustomUrls.set('tieba_test','https://linux.do/test.png')
    const custom=spans('A:tieba_test:B')
    assert.equal(custom[1].emojiUrl,'https://linux.do/test.png')
    assert.equal(custom[2].text,'B')
    Report('chat_emoji',{rich:true,plain:true,custom:true,codeAndUrlPreserved:true})
  }
  const {FloorUnreadDot:Floor}=load('components/PostFloorCard')
  const floor=Object.assign(new Floor(),{dwellTick:0,isLoggedIn:true,topicId:9991,postNumber:1,postRead:false,lastReadPostNumber:0})
  assert.equal(floor.isUnreadNow(),true)
  floor.lastReadPostNumber=1
  assert.equal(floor.isUnreadNow(),false)
  floor.lastReadPostNumber=0
  floor.postRead=true
  assert.equal(floor.isUnreadNow(),false)
  floor.isLoggedIn=false
  floor.postRead=false
  assert.equal(floor.isUnreadNow(),false)
  floor.isLoggedIn=true
  assert.equal(floor.isUnreadNow(),true)
  lib.ReaderDwellReadTracker.markFloorRead(9991,1)
  assert.equal(floor.isUnreadNow(),false)
  Report('first_visit_floor',{checks:6})
  const {Index:Ui}=load('pages/Index')
  const ui=Object.assign(new Ui(),{activeTab:'home',mobileShowingDetail:true,wideSplitEnabled:true,prevWideSplitState:true,windowWidthVp:800,windowHeightVp:720,activeTopicId:1,readerCollapsed:false})
  ui.handleBottomNavTabSelect('profile')
  ui.windowWidthVp=390;ui.onWindowGeometryChanged()
  Report('fold_after_tab_switch',{selected:ui.activeTab,reader:ui.isReaderPaneVisible(),tabContent:ui.isPrimaryTabPaneVisible()})
  let checks=0, mismatches=0
  for (const w of [320,360,390,430,599,600,639,640,641,670,699,700,720,768,820,839,840,841,960,1024,1280,1440]){
    for(const h of [400,479,480,481,600,800,1024]){
      checks++
      if(state.shouldUseWideSplitLayout(w,h)!==(w>=h&&w>=700&&h>=480))mismatches++
      for(const f of [0,.28,.35,.5,.62,1]){
        const left=Math.min(w<700?248:280,(w-1)*.45)
        const right=Math.max(left,w-1-(w<700?284:320))
        const expected=Math.max(left,Math.min(right,(w-1)*Math.max(.28,Math.min(.62,f))))
        checks++
        if(Math.abs(state.computeSplitPaneLeftWidthVp(w,f)-expected)>.001)mismatches++
      }
    }
  }
  Report('geometry_vs_android_formulas',{checks,mismatches})
  let drawerChecks=0
  for(const width of [320, 640, 641, 700, 820, 840, 1024, 1280, 1440]){
    for(const insets of [0, 26, 55]){
      for(const f of [.28,.35,.5,.62]){
        const available=width-insets
        const pane=state.computeSplitPaneLeftWidthVp(available,f)
        assert.equal(state.pinnedDrawerWidthVp(available,pane,false),pane)
        assert.equal(state.pinnedDrawerWidthVp(available,pane,true),Math.min(820,available))
        drawerChecks+=2
      }
    }
  }
  assert.equal(state.pinnedDrawerWidthVp(640,248,false),248)
  Report('pinned_drawer_width',{checks:drawerChecks+1})
  const script=fs.readFileSync(path.resolve(root,'../resources/rawfile/login-frame-layout.js'),'utf8')
  let resize
  const style={removeProperty(name){delete this[name]}}
  const rect={left:10,right:300,width:290,height:320,top:-25,bottom:295}
  const frame={src:'https://static.hcaptcha.com/example#frame=challenge',getBoundingClientRect:()=>rect,style}
  const viewport={height:480,scale:1,addEventListener:(type,cb)=>{resize=cb}}
  const context={window:{addEventListener:noop,visualViewport:viewport},location:{origin:'https://linux.do'},
    document:{body:{},querySelectorAll:()=>[frame]},CSS:{supports:()=>true},innerHeight:640,innerWidth:360,
    MutationObserver:class{observe(){}disconnect(){}}, URL, URLSearchParams,
    getComputedStyle:()=>({translate:'none'}),requestAnimationFrame:cb=>cb()}
  require('node:vm').runInNewContext(script,context)
  assert.equal(style.translate,'0px 33px')
  viewport.height=280
  resize()
  assert.equal(style.translate,undefined)
  viewport.height=480
  frame.src='https://example.org/example#frame=challenge'
  resize()
  assert.equal(style.translate,undefined)
  Report('login_frame_layout',{checks:3})
  let dragChecks=0, dragMismatch=0
  for(const w of [640,641,660,690,699,700,720,768,820,839,840,841,960,1024,1280,1440]){
    for(const f of [.28,.35,.5,.62]){
      for(const dx of [-960,-120,-1,0,1,120,960]){
        const usable=w-1, minLeft=Math.min(w<700?248:280,usable*.45)
        const maxLeft=Math.max(minLeft,usable-(w<700?284:320))
        const left=Math.max(minLeft,Math.min(maxLeft,usable*f))
        const expected=Math.max(.28,Math.min(.62,Math.max(minLeft,Math.min(maxLeft,left+dx))/usable))
        dragChecks++
        if(Math.abs(state.computeUpdatedSplitFractionAfterDrag(w,left,dx)-expected)>.001)dragMismatch++
      }
    }
  }
  Report('drag_vs_android_formulas',{checks:dragChecks,mismatches:dragMismatch})
  const {TopicDetailView:PostIndex}=load('pages/TopicDetailView')
  {
    const posts=Array.from({length:1000},(_,i)=>({id:2*i+1,postNumber:i+1,replyToPostNumber:i?1:0}))
    const model=Object.assign(new PostIndex(),{filterMode:'all',detail:{posts,streamIds:Array.from({length:2000},(_,i)=>i+1)}})
    assert.deepEqual(model.laterUnloadedIds(),[2000])
    for (let i=0;i<999;i++) {
      assert.deepEqual(model.middleGapIdsAfterPost(posts[i].id),[posts[i].id+1])
      assert.equal(model.findLoadedPostByNumber(i+1),posts[i])
      assert.equal(model.resolveLivePostById(posts[i].id,null),posts[i])
    }
    assert.equal(model.findLocalChildReplies(1).length,999)
    model.detail={posts:[posts[0],{id:2,postNumber:2,replyToPostNumber:1}],streamIds:[1,2]}
    assert.deepEqual(model.middleGapIdsAfterPost(1),[])
    assert.equal(model.findLoadedPostByNumber(1000),null)
    assert.equal(model.findLocalChildReplies(1).length,1)
    assert.equal(model.resolveLivePostById(3,null),null)
    Report('reader_lookup',{posts:1000,gaps:999,staleMatches:0})
  }
  {
    const {TopicTimingsQueue:queue}=load('pages/topic/TopicTimingsQueue')
    const {TopicDetailView:Clock}=load('pages/TopicDetailView')
    const realNow=Date.now
    const drain=queue.drain
    const originalSend=C.sendTopicTimingsWithResult
    let now=100000
    try{
      Date.now=()=>now
      queue.drain=noop
      b.setCsrfOwner('alice')
      queue.syncOwner(true,'alice')
      const clock=Object.assign(new Clock(),{paneActive:true,appInForeground:true,isLoggedIn:true,currentUsername:'alice',
        timingFloorDwell:new Map(),timingFloorTotals:new Map(),detail:{id:9,lastReadPostNumber:0},
        lastScrolledAtMs:now,visibleFloors:[2,3],dwellReadFloors:[],alreadyReadPosts:new Set(),
        stopTimingLoop:noop,startTimingLoop:noop})
      clock.resetReadingClock(9,now)
      clock.accrueVisibleReading(now+=1000)
      assert.equal(clock.timingUnreadRushPending,true)
      assert.deepEqual(clock.dwellReadFloors,[2,3])
      assert.equal(lib.ReaderDwellReadTracker.isFloorRead(9,2),true)
      assert.equal(lib.ReaderDwellReadTracker.isFloorRead(9,3),true)
      clock.appInForeground=false
      clock.onAppForegroundChanged()
      assert.equal(queue.queue.get(9).topicTimeMs,1000)
      now+=600000
      clock.appInForeground=true
      clock.onAppForegroundChanged()
      assert.deepEqual(clock.visibleFloors,[2,3])
      clock.accrueVisibleReading(now+=1100)
      clock.accrueVisibleReading(now+=181000)
      clock.flushTimingsNow(true)
      const batch=queue.queue.get(9)
      assert.equal(batch.topicTimeMs,2100)
      assert.deepEqual([...batch.timings],[[2,2100],[3,2100]])
      clock.visibleFloors=[]
      clock.lastScrolledAtMs=now
      clock.accrueVisibleReading(now+=1500)
      assert.equal(clock.timingAccumulatedSinceFlushMs,0)
      clock.visibleFloors=[3]
      clock.timingFloorTotals.set(3,359500)
      clock.accrueVisibleReading(now+=7500)
      assert.equal(clock.timingAccumulatedSinceFlushMs,3000)
      assert.equal(clock.timingFloorDwell.get(3),500)
      clock.flushTimingsNow(true)
      clock.accrueVisibleReading(now+=1000)
      assert.equal(clock.timingFloorDwell.size,0)
      b.setCsrfOwner('bob')
      assert.equal(queue.syncOwner(true,'bob'),true)
      assert.equal(queue.queue.size,0)
      clock.timingFloorDwell.set(3,1200)
      clock.flushTimingsNow(true)
      assert.equal(queue.queue.size,0)
      assert.equal(queue.ownerKey,'bob')
      b.setCsrfOwner('alice')
      clock.flushTimingsNow(true)
      assert.equal(queue.queue.size,0)
      b.setCsrfOwner('bob')
      queue.syncOwner(true,'bob')
      queue.drain=drain
      N.resetForTest()
      b.lastForegroundFinishedAtMs=0
      b.backgroundChallengeUntilMs=0
      b.postVerifyBackgroundQuietUntilMs=0
      let attempts=0
      C.sendTopicTimingsWithResult=async()=>++attempts===1
        ? {ok:false,rateLimited:true,retryAfterMs:60000} : {ok:true}
      queue.consolidateBatch(9,1000,new Map([[3,1000]]))
      await queue.drain()
      assert.equal(attempts,1)
      assert.equal(queue.hasPending(),true)
      now+=59000
      await queue.drain()
      assert.equal(attempts,1)
      now+=1100
      await queue.drain()
      assert.equal(attempts,2)
      assert.equal(queue.hasPending(),false)
      Report('reading_clock',{activeMs:2100,backgroundMsExcluded:600000,idleExcluded:true,
        twoFloorsOneClock:true,perFloorLimitMs:360000,rateLimitRespected:true})
    }finally{
      Date.now=realNow
      queue.drain=drain
      queue.clearPendingTimings()
      C.sendTopicTimingsWithResult=originalSend
      N.resetForTest()
    }
  }
  const {TopicDetailView:Reader}=load('pages/TopicDetailView')
  const reader=Object.assign(new Reader(),{stopTimingLoop:noop,paneActive:false,appInForeground:true,filterMode:'all',
    isLoggedIn:true,disposed:false,detail:{id:1},scheduleNextLivePoll:()=>assert.fail('scheduled hidden reader'),
    computeLiveTailFloor:()=>assert.fail('inactive polling')})
  reader.startTimingLoop()
  assert.equal(reader.timingTickTimer,-1)
  await reader.pollTailUpdates()
  const {DiagnosticLogger:Scrub}=load('core/diagnostics/DiagnosticLogger')
  const cleaned=Scrub.sanitize('Cookie: _t=fakeSession; _rt=fakeRotation; authentication_data=fakeAuth; _forum_session=fakeForum')
  Report('diagnostic_redaction',{session:cleaned.includes('fakeSession'),rotation:cleaned.includes('fakeRotation'),auth:cleaned.includes('fakeAuth'),forum:cleaned.includes('fakeForum')})
  lib.SessionStore={loadLastPromptedRelease:()=>''}
  const {AppUpdateManager:U}=load('core/update/AppUpdateManager')
  const assets=['Lindo-1.2.0-arm64-unsigned.hap','Lindo-1.2.0-arm64-signed.hap'].map(name=>({name,browser_download_url:'https://github.com/lucaslus/LinDo/releases/download/v1.2.0/'+name}))
  const update=U.parseReleaseObject({tag_name:'v1.2.0',draft:false,prerelease:false,assets},false)
  Report('simulated_release_assets',{selected:update.releaseUrl.split('/').pop(),prompt:update.shouldAutoPrompt})
  assert.deepEqual(outcomes.switch_order,['start A','end A','start B','end B'])
  assert.deepEqual(outcomes.post_queued_by_A,[])
  for (const name of ['single_429','two_callers_one_429']) {
    assert.deepEqual(outcomes[name],{dispatched:1,observed:1,rate:1.1})
  }
  assert.deepEqual(outcomes.notification_after_recovery,{readLocally:true,queued:[],sent:1})
  assert.deepEqual(outcomes.verify_plus_1800ms,{dispatched:0,unreadResult:null,notificationStatus:429,accounted429:0,backgroundWait:0})
  assert.deepEqual(outcomes['401_401_503'],{expiredVerdict:'unknown',expiredCallback:false,requests:3})
  for (const result of Object.values(outcomes.empty_http_200)) assert.equal(result[0],false)
  assert.deepEqual(outcomes.fold_after_tab_switch,{selected:'profile',reader:false,tabContent:true})
  assert.deepEqual(outcomes.geometry_vs_android_formulas,{checks:1078,mismatches:0})
  assert.deepEqual(outcomes.drag_vs_android_formulas,{checks:448,mismatches:0})
  assert.ok(Object.values(outcomes.diagnostic_redaction).every(flag=>!flag))
  assert.equal(update.releaseUrl,assets[1].browser_download_url)
  assert.ok(update.shouldAutoPrompt)
  await verifyPreviewUpdates()
  await verifyProtectedStorage()
  await verifySessionStabilityAndCoreGovernance()
  assert.equal(B.isActiveSessionInvalidationProbe('auth-denial'), true)
  assert.equal(B.isActiveSessionInvalidationProbe('confirm'), true)
  assert.equal(B.isActiveSessionInvalidationProbe('fallback'), true)
  assert.equal(B.isActiveSessionInvalidationProbe(undefined), false)
  b.noteChallengedClearance('bad_tok', false)
  b.clearManualRecoveryCooldowns(true)
  assert.equal(b.isClearanceChallenged('bad_tok'), true)
  b.resetNetworkMemoryState()
  assert.equal(b.isClearanceChallenged('bad_tok'), false)
  // LD-118: registered custom emoji shortcode in rich HTML body while protecting code & URLs
  load('core/site/LinuxDoSiteRules')
  load('core/theme/LinDoPalette')
  lib.LinuxDoEmojiCatalog.registerSingleEmojiUrl('lark_008', 'https://linux.do/images/emoji/lark_008.png')
  const { parseDiscourseCooked } = load('core/render/DiscourseRichParser')
  const emojiBlocks = parseDiscourseCooked(
    '<p>Hi :smiling_face_with_three_hearts: :lark_008: :unknown_emoji:</p>' +
    '<p><code>:lark_008:</code> <a href="https://example.com/:lark_008:">https://example.com:8080/:lark_008:</a></p>'
  )
  assert.equal(emojiBlocks[0].spans.some(s => s.kind === 'emoji' && s.text === ':lark_008:' && s.url === 'https://linux.do/images/emoji/lark_008.png'), true)
  assert.equal(emojiBlocks[1].spans.some(s => s.kind === 'emoji'), false)
  // LD-101: portrait + compact/short-wide landscape single-pane guard & large landscape dual-pane
  for (const [pw, ph] of [
    [326, 326], [440, 704], [640, 900], [609, 861], [700, 850], [720, 1040], [738, 807], [840, 1300],
    [590, 404], [675, 422], [844, 390], [915, 412]
  ]) {
    assert.equal(state.shouldUseWideSplitLayout(pw, ph), false, `viewport ${pw}x${ph} must stay single-pane`)
  }
  assert.equal(state.shouldUseWideSplitLayout(807, 738), true)
  assert.equal(state.shouldUseWideSplitLayout(861, 609), true)
  assert.equal(state.shouldUseWideSplitLayout(880, 760), true)
  // LD-114: cold-start hidden ArkWeb attach marks navigation in flight cleanly
  const coldBridge = new B()
  coldBridge.attachController({ getUserAgent: () => 'UA' })
  assert.equal(coldBridge.isOriginReloadInFlight(), true)
  coldBridge.markOriginCommitted('https://linux.do/__lindo_bridge__')
  assert.equal(coldBridge.isOriginReloadInFlight(), false)
  assert.equal(coldBridge.originReady, true)
  // .xz short-url video/mp4 inline playback parsing, reader cache count, and short upload key normalization
  const xzVideoBlocks = parseDiscourseCooked('<p><video preload="metadata"><source src="https://linux.do/uploads/short-url/testVideoToken.xz" type="video/mp4"></video></p>')
  assert.equal(xzVideoBlocks[0].kind, 'media')
  assert.equal(xzVideoBlocks[0].mediaKind, 'video')
  assert.equal(xzVideoBlocks[0].mediaMimeType, 'video/mp4')
  assert.equal(state.HARMONY_READER_CACHED_COUNT, 2)
  assert.equal(C.normalizeShortUploadKey('https://linux.do/uploads/short-url/abc123.xz'), 'upload://abc123.xz')
  assert.equal(C.normalizeShortUploadKey('upload://xyz987'), 'upload://xyz987')
  console.log('PASS Harmony offline regression checks')
}

async function verifySessionStabilityAndCoreGovernance() {
  const values = new Map(), assets = new Map()
  const prefs = {
    getAllSync: () => Object.fromEntries(values),
    getSync: (k, d) => values.get(k) ?? d,
    putSync: (k, v) => values.set(k, v),
    deleteSync: k => values.delete(k),
    flushSync: noop,
    flush: async () => {}
  }
  const alias = attrs => Buffer.from(attrs.get('alias')).toString()
  lib.asset = {
    Tag: { ALIAS: 'alias', SECRET: 'secret' }, Accessibility: {}, ConflictResolution: {}, ReturnType: {},
    query: async attrs => (assets.has(alias(attrs)) ? [assets.get(alias(attrs))] : []),
    add: async attrs => { assets.set(alias(attrs), attrs) },
    remove: async attrs => assets.delete(alias(attrs))
  }
  load('core/storage/PreferenceBackend')
  load('core/storage/PreferencesStore')
  load('core/storage/ReadingHistoryStore')
  load('core/storage/LocalDraftStore')
  load('core/storage/AccountVault')
  const { SessionStore: S, SavedAccountEntry } = load('core/storage/SessionStore')
  S.pref = prefs
  await S.initializeVault(prefs)

  // 1. v71 one-time migration to 'ech_force_direct' + sticky user override
  values.set('ech_routing_mode', 'smart_auto')
  assert.equal(S.loadEchRoutingMode(), 'ech_force_direct')
  assert.equal(values.get('ech_routing_mode_v3'), 'ech_force_direct')
  S.saveEchRoutingMode('smart_auto')
  assert.equal(S.loadEchRoutingMode(), 'smart_auto')
  S.saveEchRoutingMode('system_default')
  assert.equal(S.loadEchRoutingMode(), 'system_default')

  const sharedOrig = B.shared
  try {
    const setupLiveBridge = initialJarEntries => {
      const env = makeBrowser()
      const bridge = env.bridge
      const jar = new Map(initialJarEntries)
      const readJar = () => [...jar.entries()].map(([k, v]) => `${k}=${v}`).join('; ')
      let saveCookieCalls = 0
      lib.webview = {
        WebCookieManager: {
          clearAllCookiesSync: () => jar.clear(),
          fetchCookieSync: readJar,
          saveCookieAsync: async () => { saveCookieCalls += 1 },
          configCookieSync: (_, spec) => {
            const [name, value] = spec.split(';')[0].split('=')
            value ? jar.set(name, value) : jar.delete(name)
          }
        }
      }
      for (const method of ['persistAuthCookiesToStore', 'readCookies', 'hasAuthCookie']) delete bridge[method]
      bridge.clearSubdomainCookies = async () => {}
      bridge.reloadOriginDocument = noop
      return { ...env, jar, getSaveCookieCalls: () => saveCookieCalls }
    }

    // 2. Cold-start _t rotation while csrfOwnerTag === 'guest' persists immediately to SessionStore & SavedAccounts
    {
      const bootCookies = '_t=tok_boot; _forum_session=fs_boot'
      await S.saveSessionCookies(bootCookies)
      S.saveLastUsername('lucas')
      await S.upsertSavedAccount(Object.assign(new SavedAccountEntry(), {
        username: 'lucas',
        cookies: bootCookies,
        needsLogin: false
      }))
      const { bridge, wait, jar, getSaveCookieCalls } = setupLiveBridge([
        ['_t', 'tok_boot'],
        ['_forum_session', 'fs_boot']
      ])
      assert.equal(bridge.csrfOwnerTag, 'guest')
      await bridge.restoreAuthCookiesFromStore()
      const feedPromise = C.executeReadHttp('https://linux.do/latest.json')
      const latestReq = await wait('/latest.json')
      // Server rotates _t on cold-start /latest.json while csrfOwnerTag is still 'guest'
      jar.set('_t', 'tok_rotated_cold')
      jar.set('_forum_session', 'fs_cold_2')
      latestReq.reply({ status: 200, body: '{"topic_list":{"topics":[]},"users":[]}' })
      const feedRes = await feedPromise
      assert.equal(feedRes.status, 200)
      assert.equal(await S.loadSessionCookies(), '_t=tok_rotated_cold; _forum_session=fs_cold_2')
      const savedLucas = (await S.loadSavedAccounts()).find(a => a.username === 'lucas')
      assert.equal(savedLucas.cookies, '_t=tok_rotated_cold; _forum_session=fs_cold_2')
      assert.equal(bridge.peekSameSessionRotatedFromToken(bridge.getSessionGen(), 'tok_rotated_cold'), 'tok_boot')
      await bridge.flushCookiesOnLifecyclePause()
      assert.ok(getSaveCookieCalls() >= 2)
    }

    // 3. Cold-start stale ArkWeb SQLite _t 404 automatically rescues from SessionStore backup without dropping login
    {
      const freshStoreCookies = '_t=tok_fresh_store; _forum_session=fs_fresh'
      await S.saveSessionCookies(freshStoreCookies)
      S.saveLastUsername('lucas')
      await S.upsertSavedAccount(Object.assign(new SavedAccountEntry(), {
        username: 'lucas',
        cookies: freshStoreCookies,
        needsLogin: false
      }))
      const { bridge, wait, jar } = setupLiveBridge([
        ['cf_clearance', 'cf_keep_alive'],
        ['_t', 'tok_stale_sqlite'],
        ['_forum_session', 'fs_stale_sqlite']
      ])
      await bridge.restoreAuthCookiesFromStore()
      // restoreAuthCookiesFromStore keeps WebCookieManager untouched initially, storing freshStoreCookies as fallback
      assert.equal(jar.get('_t'), 'tok_stale_sqlite')
      const userPromise = C.fetchCurrentUser()
      const firstAttempt = await wait('/session/current.json')
      firstAttempt.reply({ status: 404, body: '{"errors":["not found"]}' })
      const rescuedAttempt = await wait('/session/current.json')
      assert.equal(jar.get('_t'), 'tok_fresh_store')
      assert.equal(jar.get('cf_clearance'), 'cf_keep_alive')
      rescuedAttempt.reply({
        status: 200,
        body: '{"current_user":{"id":7,"username":"lucas","trust_level":2}}'
      })
      const userRes = await userPromise
      assert.equal(userRes.ok, true)
      assert.equal(userRes.data.username, 'lucas')

      // 4. In-flight same-session _t rotation on /session/current.json does NOT bump sessionGen
      bridge.setCsrfOwner('lucas')
      const genBefore = bridge.getSessionGen()
      const secondUserPromise = C.fetchCurrentUser()
      const secondAttempt = await wait('/session/current.json')
      jar.set('_t', 'tok_rotated_live')
      jar.set('_forum_session', 'fs_rotated_live')
      secondAttempt.reply({
        status: 200,
        body: '{"current_user":{"id":7,"username":"lucas","trust_level":2}}'
      })
      const secondRes = await secondUserPromise
      assert.equal(secondRes.ok, true)
      assert.equal(bridge.getSessionGen(), genBefore)
      assert.equal(await S.loadSessionCookies(), '_t=tok_rotated_live; _forum_session=fs_rotated_live')

      // 5. Background /topics/timings challenge & 429 do NOT poison cf_clearance or global foreground rate-limit gate,
      // and executeHttpViaRustBridgeEngine does NOT double-increment shared Rust screentrack / cf_authority / cf_429_classifier
      const t1Promise = C.sendTopicTimingsWithResult(123, 2000, new Map([[1, 2000]]))
      const t1Req = await wait('/topics/timings')
      t1Req.reply({
        status: 403,
        headers: { 'cf-mitigated': 'challenge' },
        body: '<html>Just a moment...</html>'
      })
      const t1Res = await t1Promise
      assert.equal(t1Res.challengeRequired, true)
      assert.equal(bridge.isClearanceChallenged('cf_keep_alive'), false)
      assert.equal(bridge.isBackgroundChallengeCooldownActive(), false)
      assert.equal(N.getCfBlockUntilMs(), 0)
      assert.ok(N.getReadingTimingBackoffRemainingMs(bridge.getSessionGen()) >= 100000)
      assert.equal(N.isReadingSyncVerifyNeeded(), false)
      N.noteTimingsHardChallenge('cf_keep_alive')
      N.noteTimingsHardChallenge('cf_keep_alive')
      assert.equal(N.isReadingSyncVerifyNeeded(), false)
      N.noteTimingsHardChallenge('cf_keep_alive')
      assert.equal(N.isReadingSyncVerifyNeeded(), true)
      N.resetReadingSyncChallengeState()
      assert.equal(N.isReadingSyncVerifyNeeded(), false)

      const t2Promise = C.sendTopicTimingsWithResult(124, 2000, new Map([[1, 2000]]))
      const t2Req = await wait('/topics/timings')
      t2Req.reply({
        status: 429,
        headers: { 'retry-after': '45' },
        body: '{"error_type":"rate_limit"}'
      })
      const t2Res = await t2Promise
      assert.equal(t2Res.rateLimited, true)
      assert.equal(N.getServerRateLimitRemainingMs(), 0)

      // 6. LD-154 continuous cross-paragraph text selection & plain-text extraction
      const RP = load('core/render/DiscourseRichParser')
      const blocks = RP.parseDiscourseCooked('<p>第一段内容</p><p>第二段内容</p><ul><li>条目A</li><li>条目B</li></ul>')
      const runs = RP.groupBlocksForContinuousSelection(blocks, false)
      assert.equal(runs.length, 1)
      assert.equal(runs[0].isMergedText, true)
      const dSpans = runs[0].mergedSpans.map(s => new RP.DisplayRichSpan(s.kind, s.text, s.url, s.bold))
      const fullSelected = RP.extractSelectedPlainTextFromDisplaySpans(dSpans, 0, 999)
      assert.equal(fullSelected, '第一段内容\n\n第二段内容\n\n• 条目A\n• 条目B')
    }

    Report('session_and_routing_stability', {
      defaultForceDirectMigration: true,
      coldStartGuestRotationPersisted: true,
      staleSqliteFallbackRescued: true,
      sameSessionRotationZeroGenBump: true,
      timingsChallengeAnd429Isolated: true,
      continuousSelectionMerged: true
    })

    // Single-track live Rust lindo-core behavioral contracts across all Harmony adapters
    const { LindoCoreSyncDispatcher: CoreSync } = load('core/network/LindoCoreSyncDispatcher')
    const { HarmonyDeepLinkPolicy: DeepPolicy } = load('core/links/DeepLinkPolicy')
    const { QrLoginCodec: QrCodec } = load('core/auth/QrLoginCodec')
    const {
      classifySystemDnsAddresses,
      FakeIpProbeHistory,
      ForumProxyMatcher,
      NetworkHistory,
    } = load('core/network/NetworkHistory')
    const { PinnedTopicsStore } = load('core/site/PinnedTopicsStore')
    const { TopicLastViewedFloorStore } = load('core/site/TopicLastViewedFloorStore')
    const {
      normalizeEchRoutingMode,
      parseChromiumMajorVersion,
      decideHarmonyEchRoute,
    } = load('core/network/EchGatewayBridge')
    const {
      WebBridgeContract: WBC,
      isVerificationChallengeLooping,
      canOfferForceDirectRecovery,
      canOfferSmartAutoRecovery,
    } = load('core/network/WebBridgeContract')

    assert.equal(CoreSync.hasInvoker(), true, 'Harmony sync dispatcher must be backed by live Rust lindo-core')
    const callsBeforeCoreSuite = liveRustSyncCalls

    // 1. ECH routing mode normalization, Chromium UA parsing, and route decision matrix
    assert.equal(normalizeEchRoutingMode(''), 'ech_force_direct')
    assert.equal(normalizeEchRoutingMode('force_direct'), 'ech_force_direct')
    assert.equal(normalizeEchRoutingMode('smart_auto'), 'smart_auto')
    assert.equal(normalizeEchRoutingMode('ech_priority'), 'smart_auto')
    assert.equal(normalizeEchRoutingMode('system_default'), 'system_default')
    assert.equal(parseChromiumMajorVersion('Mozilla/5.0 OpenHarmony 5.0 Chrome/114.0.0.0 ArkWeb/4.1.6.1'), 114)
    assert.equal(parseChromiumMajorVersion('Mozilla/5.0 OpenHarmony 6.0 Chrome/132.0.0.0 ArkWeb/5.0.0.0'), 132)
    assert.equal(parseChromiumMajorVersion('Mozilla/5.0 Safari/605.1.15'), 0)

    const forceDirectVpn = decideHarmonyEchRoute('ech_force_direct', true, false, false, false, true, true)
    assert.equal(forceDirectVpn.wantEchDirect, true)
    assert.equal(forceDirectVpn.bypassVpn, true)
    assert.equal(forceDirectVpn.yielded, false)
    const forceDirectYielded = decideHarmonyEchRoute('ech_force_direct', true, false, false, false, true, false)
    assert.equal(forceDirectYielded.wantEchDirect, false)
    assert.equal(forceDirectYielded.wantTlsBridge, true)
    assert.equal(forceDirectYielded.yielded, true)
    const smartAutoVpn = decideHarmonyEchRoute('smart_auto', true, false, false, false, true, true)
    assert.equal(smartAutoVpn.wantEchDirect, false)
    assert.equal(smartAutoVpn.wantTlsBridge, true)
    assert.equal(smartAutoVpn.yielded, false)
    const smartAutoClean = decideHarmonyEchRoute('smart_auto', false, false, false, false, true, true)
    assert.equal(smartAutoClean.wantEchDirect, true)
    assert.equal(smartAutoClean.wantTlsBridge, false)
    assert.equal(smartAutoClean.yielded, false)
    const systemDefaultClean = decideHarmonyEchRoute('system_default', false, false, false, false, true, true)
    assert.equal(systemDefaultClean.wantEchDirect, false)
    assert.equal(systemDefaultClean.wantTlsBridge, false)
    assert.equal(systemDefaultClean.yielded, false)

    let routeMatrixCases = 0
    for (const m of ['ech_force_direct', 'smart_auto', 'system_default']) {
      for (const vpn of [false, true]) {
        for (const sp of [false, true]) {
          for (const sps of [false, true]) {
            for (const fi of [false, true]) {
              for (const v4 of [false, true]) {
                for (const cbp of [false, true]) {
                  const d = decideHarmonyEchRoute(m, vpn, sp, sps, fi, v4, cbp)
                  assert.equal(typeof d.wantEchDirect, 'boolean')
                  assert.equal(typeof d.yielded, 'boolean')
                  routeMatrixCases += 1
                }
              }
            }
          }
        }
      }
    }

    // 2. WebBridgeContract verification loop, recovery offers, URL guard, and local 502 detection
    assert.deepEqual(
      [[2, 99999], [3, 7999], [3, 8000], [4, 0], [4, 1000]].map(([r, e]) => isVerificationChallengeLooping(r, e)),
      [false, false, true, true, true]
    )
    assert.equal(canOfferForceDirectRecovery('smart_auto', true, false, false, true, ''), true)
    assert.equal(canOfferForceDirectRecovery('ech_force_direct', true, false, false, true, ''), false)
    assert.equal(canOfferForceDirectRecovery('smart_auto', true, false, false, true, 'native library missing'), false)
    assert.equal(canOfferSmartAutoRecovery('system_default', true, false, false, true, ''), true)
    assert.equal(canOfferSmartAutoRecovery('smart_auto', true, false, false, true, ''), false)
    assert.deepEqual(
      ['https://linux.do', 'https://linux.do/t/topic/123', 'http://linux.do/t/topic/123', 'https://evil.example/https://linux.do']
        .map(u => WBC.isValidLinuxDoDocumentUrl(u)),
      [true, true, false, false]
    )
    assert.equal(WBC.isLocalGatewayTransportFailure502(502, 'pooled h2 send timeout'), true)
    assert.equal(WBC.requiresExternalStickyRotateForLocal502(502, 'pooled h2 send timeout'), true)
    assert.equal(WBC.requiresExternalStickyRotateForLocal502(502, 'upstream boringssl connect timed out'), false)
    assert.equal(WBC.isLocalGatewayTransportFailure502(502, '<html>Cloudflare 502</html>'), false)

    // 3. NetworkHistory DNS classification, FakeIP hysteresis, proxy matcher, and history roundtrip
    assert.equal(classifySystemDnsAddresses(['198.18.0.15']), 'FAKE_IP')
    assert.equal(classifySystemDnsAddresses(['104.26.10.233']), 'PUBLIC')
    assert.equal(classifySystemDnsAddresses(['192.168.1.1']), 'UNKNOWN')
    assert.equal(classifySystemDnsAddresses([]), 'UNKNOWN')
    load('core/copy/LinDoCopy')
    const fp = new FakeIpProbeHistory(true)
    assert.equal(fp.detected, true)
    assert.equal(fp.confirmed, false)
    fp.observe('FAKE_IP')
    assert.equal(fp.detected, true)
    assert.equal(fp.confirmed, true)
    fp.observe('PUBLIC')
    assert.equal(fp.detected, true)
    assert.equal(fp.awaitingSecondPublic, true)
    fp.observe('PUBLIC')
    assert.equal(fp.detected, false)
    assert.equal(fp.awaitingSecondPublic, false)
    assert.equal(ForumProxyMatcher.applies('linux.do', true, false, false, ['*.linux.do']), false)
    assert.equal(ForumProxyMatcher.applies('linux.do', true, false, false, ['localhost']), true)
    let nhPersisted = ''
    const nhNow = 1_700_000_000_000
    const nh = new NetworkHistory(null, nhNow, raw => { nhPersisted = raw })
    const netId = NetworkHistory.buildIdentity(101, 'wlan0', ['192.168.1.1'], ['198.18.0.1'], '')
    assert.ok(typeof netId === 'string' && netId.length > 0)
    const netKey = nh.key(netId)
    assert.ok(netKey.length > 0)
    nh.record(netKey, true, nhNow)
    assert.equal(nh.hint(netKey, nhNow + 1000), true)
    nh.success(netKey, true, nhNow + 2000)
    assert.equal(nh.lastSuccess(netKey), true)
    assert.ok(nhPersisted.length > 2)
    const nhRestored = new NetworkHistory(nhPersisted, nhNow + 3000, noop)
    assert.equal(nhRestored.hint(netKey, nhNow + 3000), true)
    assert.equal(nhRestored.lastSuccess(netKey), true)

    // 4. PinnedTopicsStore & TopicLastViewedFloorStore live Rust contracts
    let pinnedEncoded = ''
    PinnedTopicsStore.onPersist = encoded => { pinnedEncoded = encoded }
    PinnedTopicsStore.clear()
    assert.equal(PinnedTopicsStore.pin(101, 'Topic 101', 'dev', 1000), true)
    assert.equal(PinnedTopicsStore.isPinned(101), true)
    assert.equal(PinnedTopicsStore.toggle(101, 'Topic 101'), false)
    assert.equal(PinnedTopicsStore.isPinned(101), false)
    for (let i = 1; i <= 25; i += 1) {
      PinnedTopicsStore.pin(i, `Topic ${i}`, 'cat', 2000 + i)
    }
    assert.equal(PinnedTopicsStore.getEntries().length, 20)
    assert.ok(pinnedEncoded.length > 0)
    const savedPinnedEncoded = pinnedEncoded
    PinnedTopicsStore.clear(false)
    assert.equal(PinnedTopicsStore.getEntries().length, 0)
    PinnedTopicsStore.restore(savedPinnedEncoded)
    assert.equal(PinnedTopicsStore.getEntries().length, 20)
    assert.equal(PinnedTopicsStore.isPinned(25), true)
    PinnedTopicsStore.clear(false)
    PinnedTopicsStore.onPersist = null

    TopicLastViewedFloorStore.clear(false)
    TopicLastViewedFloorStore.record(501, 24)
    assert.equal(TopicLastViewedFloorStore.get(501), 24)
    const floorEncoded = TopicLastViewedFloorStore.exportEncoded()
    TopicLastViewedFloorStore.clear(false)
    assert.equal(TopicLastViewedFloorStore.get(501), 0)
    TopicLastViewedFloorStore.restore(floorEncoded)
    assert.equal(TopicLastViewedFloorStore.get(501), 24)
    assert.equal(TopicLastViewedFloorStore.resolveTopicOpenFloor(5, false, false, 0, true, 24, 10, 40).targetFloor, 5)
    const resumedLocal = TopicLastViewedFloorStore.resolveTopicOpenFloor(0, false, false, 0, true, 24, 10, 40)
    assert.equal(resumedLocal.targetFloor, 24)
    assert.equal(resumedLocal.resumedFromHistory, true)
    assert.equal(TopicLastViewedFloorStore.resolveTopicOpenFloor(0, false, false, 0, true, 0, 10, 40).targetFloor, 10)
    TopicLastViewedFloorStore.clear(false)

    // 5. DeepLinkPolicy & QrLoginCodec live Rust contracts
    assert.deepEqual(
      ['lindo://go/apps', 'https://linux.do/t/topic/99', 'https://linux.do/login', 'https://example.com/foo']
        .map(u => DeepPolicy.extractInAppRouteUrl(u)),
      ['lindo://go/apps', 'https://linux.do/t/topic/99', null, null]
    )
    const qrUri = QrCodec.encodePayload('k_rust', 'o_rust', 'alice', 0)
    assert.equal(QrCodec.isQrLoginUri(qrUri), true)
    const qrParsed = QrCodec.parsePayload(qrUri, 1000)
    assert.equal(qrParsed.valid, true)
    assert.equal(qrParsed.payload.username, 'alice')
    assert.equal(qrParsed.payload.apiKey, 'k_rust')

    // 6. NetworkPolicyEngine timings backoff & 3-hit challenge snooze + ArkWebApiBridge soft-429 rehabilitation
    N.resetReadingSyncChallengeState()
    assert.equal(N.deferReadingTimings(7, 10_000), 120_000)
    assert.equal(N.deferReadingTimings(7, 12_000), 118_000)
    assert.equal(N.getReadingTimingBackoffRemainingMs(8, 35_000), 0)
    assert.equal(N.noteTimingsHardChallenge('cf_a', 40_000, 'wifi_home'), false)
    assert.equal(N.noteTimingsHardChallenge('cf_a', 40_000, 'wifi_home'), false)
    assert.equal(N.noteTimingsHardChallenge('cf_a', 40_000, 'wifi_home'), true)
    N.dismissReadingSyncVerifyNotice('cf_a', 41_000, 'wifi_home')
    assert.equal(N.isReadingSyncVerifyNeeded(), false)
    assert.equal(N.noteTimingsHardChallenge('cf_a', 42_000, 'wifi_home'), false)
    assert.equal(N.noteTimingsHardChallenge('cf_b', 43_000, 'wifi_home'), false)
    assert.equal(N.noteTimingsHardChallenge('cf_b', 43_000, 'wifi_home'), false)
    assert.equal(N.noteTimingsHardChallenge('cf_b', 43_000, 'wifi_home'), true)
    N.noteTimingsHealthy()
    assert.equal(N.isReadingSyncVerifyNeeded(), false)
    N.resetReadingSyncChallengeState()

    {
      const { bridge: br } = makeBrowser()
      br.readCookies = () => 'cf_clearance=soft_tok'
      br.resetNetworkMemoryState()
      N.setVerifyAttentionNeeded(true)
      br.noteChallengedClearance('soft_tok', true)
      assert.equal(br.isClearanceChallenged('soft_tok'), true)
      assert.equal(br.isClearanceHardChallenged('soft_tok'), false)
      assert.equal(br.rehabilitateSoft429IfConfirmed(), true)
      assert.equal(N.isVerifyAttentionNeeded(), false)

      br.readCookies = () => 'cf_clearance=hard_tok'
      N.setVerifyAttentionNeeded(true)
      br.noteChallengedClearance('hard_tok', false)
      assert.equal(br.isClearanceHardChallenged('hard_tok'), true)
      assert.equal(br.rehabilitateSoft429IfConfirmed(), false)
      assert.equal(N.isVerifyAttentionNeeded(), true)

      br.resetNetworkMemoryState()
      N.setVerifyAttentionNeeded(false)
    }

    // 7. ReleaseCheckBackoff with live Rust Retry-After / X-RateLimit-Reset parsing
    {
      const { ReleaseCheckBackoff } = load('core/update/AppUpdateManager')
      const checks = new ReleaseCheckBackoff()
      const latest = 'https://api.github.com/repos/lucaslus/LinDo/releases/latest'
      const beta = 'https://api.github.com/repos/lucaslus/LinDo/releases?per_page=20'
      const now = 1_770_000_000_000
      const err1 = checks.reject(beta, 403, '0', '0', '1770000008', now)
      assert.equal(err1.waitMs, 8_000)
      assert.equal(err1.waitSource, 'quota-reset')
      checks.check('https://linux.do/latest.json', now)
      assert.throws(() => checks.check(latest, now + 7_999))
      checks.check(latest, now + 8_000)
      const plainErr = checks.reject(beta, 403, '', '42', '1770003600', now + 10_000)
      assert.equal(plainErr.waitMs, 60_000)
      checks.check(latest, now + 11_000)
    }

    // 8. DiscourseClient testForumConnection routes through Rust fetch_community_about
    {
      const { wait } = makeBrowser()
      const connPromise = C.testForumConnection()
      const aboutReq = await wait('/about.json')
      aboutReq.reply({ status: 200, body: '{"about":{"title":"LINUX DO","stats":{}}}' })
      const connRes = await connPromise
      assert.equal(connRes.ok, true)
      assert.equal(connRes.status, 200)
      assert.ok(String(connRes.data).includes('HTTP 200'))
    }

    assert.ok(liveRustSyncCalls > callsBeforeCoreSuite + 100, `Expected >100 core suite Rust calls, got ${liveRustSyncCalls - callsBeforeCoreSuite}`)
    assert.ok(liveRustSyncCalls > 150, `Expected >150 live Rust lindo-core sync calls, got ${liveRustSyncCalls}`)

    // 8. DiscourseClient isPreSendLocalAbort behavioral contract
    const { BridgeHttpResponse: BHR } = load('core/network/WebBridgeContract')
    const { DiscourseClient: DC } = load('core/network/DiscourseClient')
    assert.equal(DC.isPreSendLocalAbort(new BHR(0, '[BRIDGE_DIAG:bridge_engine_err] timeout', '', '', '', '', '', '', 'bridge_err', true)), false)
    assert.equal(DC.isPreSendLocalAbort(new BHR(0, '[BRIDGE_DIAG:account_changed] switched', '', '', '', '', '', '', 'session_changed', true)), false)
    assert.equal(DC.isPreSendLocalAbort(new BHR(403, 'forbidden', '', '', '', '', '', '', 'local', false)), false)
    assert.equal(DC.isPreSendLocalAbort(new BHR(429, 'rate limited', '', '', '', '', '', '', 'local', false)), false)
    assert.equal(DC.isPreSendLocalAbort(new BHR(0, '[BRIDGE_DIAG:pre_send_abort] not sent', '', '', '', '', '', '', 'local', false)), true)
    assert.equal(DC.isPreSendLocalAbort(new BHR(0, '[BRIDGE_DIAG:origin_not_ready] wait', '', '', '', '', '', '', 'local', false)), true)
    assert.equal(DC.isPreSendLocalAbort(new BHR(503, 'csrf down', '', '', '', '', '', '', 'csrf', false)), true)

    // 9. M4: ChatRuntimeStore delegates read ledger / ack / confirm / reconcile / export / restore to Rust chat_read_*
    {
      const { ChatRuntimeStore, ChatChannel, DirectChatSnapshot } = load('core/network/DirectChatUnread')
      let persistedChatLedger = ''
      ChatRuntimeStore.onPersist = encoded => { persistedChatLedger = encoded }
      ChatRuntimeStore.clear(false)
      ChatRuntimeStore.ensureOwner('alice')
      assert.equal(ChatRuntimeStore.acknowledgeLocalRead(11, 500), true)
      assert.equal(ChatRuntimeStore.readThrough.get(11), 500)
      assert.equal(ChatRuntimeStore.snapshotPendingReadIds('alice').get(11), 500)
      assert.ok(persistedChatLedger.startsWith('v1|alice|'))
      const snap = new DirectChatSnapshot(false, new Map(), [
        new ChatChannel(11, 'DM 11', true, 2, 'hi', '2026-12-24T00:00:00Z', false, 500, 'bob', '', 0, 1, 0),
        new ChatChannel(12, 'DM 12', true, 3, 'yo', '2026-12-24T00:00:00Z', false, 800, 'carol', '', 0, 2, 700),
      ])
      ChatRuntimeStore.applySnapshot('alice', snap)
      assert.equal(ChatRuntimeStore.remaining(snap.channels[0]), 0)
      assert.equal(ChatRuntimeStore.remaining(snap.channels[1]), 3)
      assert.equal(ChatRuntimeStore.directUnreadCount(), 3)
      ChatRuntimeStore.confirmRead(snap.channels[1], 12, 800)
      assert.equal(ChatRuntimeStore.remaining(snap.channels[1]), 0)
      assert.equal(ChatRuntimeStore.snapshotServerConfirmedThrough('alice').get(12), 800)
      const exported = ChatRuntimeStore.exportReadLedger()
      assert.ok(exported.startsWith('v1|alice|'))
      // Owner switch clears prior account ledger
      ChatRuntimeStore.ensureOwner('bob')
      assert.equal(ChatRuntimeStore.readThrough.size, 0)
      assert.equal(ChatRuntimeStore.snapshotLocalReadThrough('bob').size, 0)
      // Restore brings alice ledger back verbatim
      ChatRuntimeStore.restoreReadLedger(exported)
      assert.equal(ChatRuntimeStore.getOwner(), 'alice')
      assert.equal(ChatRuntimeStore.readThrough.get(11), 500)
      assert.equal(ChatRuntimeStore.readThrough.get(12), 800)
      ChatRuntimeStore.discardPendingRead(11)
      assert.equal(ChatRuntimeStore.snapshotPendingReadIds('alice').has(11), false)
      ChatRuntimeStore.clear(false)
      ChatRuntimeStore.onPersist = null
    }

    // 10. M4: NotificationReadQueue delegates local-read / overlay / pending / unread resolution to Rust notif_read_*
    {
      const { NotificationReadQueue } = load('core/network/discourse/NotificationReadQueue')
      let persistedNotifLedger = ''
      NotificationReadQueue.onPersist = encoded => { persistedNotifLedger = encoded }
      NotificationReadQueue.clear(false)
      NotificationReadQueue.ensureOwner('alice')
      assert.equal(NotificationReadQueue.acknowledgeLocal(901, true), true)
      assert.equal(NotificationReadQueue.isLocallyRead(901), true)
      assert.deepEqual(NotificationReadQueue.pendingMarkReadQueue, [901])
      assert.equal(NotificationReadQueue.adjustExternalServerUnreadCount(5), 4)
      assert.ok(persistedNotifLedger.startsWith('v1|alice|'))
      const items = [
        Object.assign(new lib.NotificationItem(), { id: 901, notificationType: 1, read: false, topicId: 10, postNumber: 1, count: 1 }),
        Object.assign(new lib.NotificationItem(), { id: 902, notificationType: 2, read: false, topicId: 20, postNumber: 5, count: 1 }),
        Object.assign(new lib.NotificationItem(), { id: 903, notificationType: 1, read: false, topicId: 30, postNumber: 9, count: 1 }),
      ]
      const overlaid = NotificationReadQueue.overlayReadStates(
        items,
        new Map([[20, 6]]),
        async () => ({ ok: false, status: 429, challengeRequired: false }),
        true,
        true,
        60
      )
      assert.deepEqual(overlaid.map(i => i.read), [true, true, false])
      assert.equal(NotificationReadQueue.resolveAuthoritativeUnreadCount(overlaid, 10, 60), 1)
      const exportedNotif = NotificationReadQueue.exportLedger()
      assert.ok(exportedNotif.startsWith('v1|alice|'))
      NotificationReadQueue.acknowledgeAll([901, 902, 903])
      assert.deepEqual(NotificationReadQueue.pendingMarkReadQueue, [])
      assert.equal(NotificationReadQueue.isLocallyRead(903), true)
      NotificationReadQueue.clear(false)
      NotificationReadQueue.restoreLedger(exportedNotif)
      assert.equal(NotificationReadQueue.isLocallyRead(901), true)
      assert.equal(NotificationReadQueue.isLocallyRead(902), true)
      NotificationReadQueue.clear(false)
      NotificationReadQueue.onPersist = null
    }

    // 11. M4: TopicTimingsQueue delegates verification-block streak delay & screentrack backoff/snooze to Rust
    {
      const { TopicTimingsQueue } = load('pages/topic/TopicTimingsQueue')
      assert.deepEqual(
        [1, 2, 3, 4, 5, 6, 10].map(s => TopicTimingsQueue.verificationBlockDelayMsForStreak(s)),
        [90_000, 90_000, 90_000, 180_000, 360_000, 600_000, 600_000]
      )
      TopicTimingsQueue.clearPendingTimings()
      assert.equal(TopicTimingsQueue.noteHardChallenge('cf_t1', 50_000, 'wifi_1'), false)
      assert.equal(TopicTimingsQueue.noteHardChallenge('cf_t1', 50_000, 'wifi_1'), false)
      assert.equal(TopicTimingsQueue.noteHardChallenge('cf_t1', 50_000, 'wifi_1'), true)
      assert.equal(TopicTimingsQueue.isReadingSyncVerifyNeeded(), true)
      TopicTimingsQueue.armReadingSyncForceVerify()
      assert.equal(TopicTimingsQueue.isReadingSyncVerifyNeeded(), false)
      assert.equal(TopicTimingsQueue.consumeReadingSyncForceVerify(), true)
      assert.equal(TopicTimingsQueue.consumeReadingSyncForceVerify(), false)
      TopicTimingsQueue.onVerificationFinishedWithoutPass(51_000, 'wifi_1')
      assert.equal(TopicTimingsQueue.noteHardChallenge('cf_t2', 52_000, 'wifi_1'), false)
      TopicTimingsQueue.clearPendingTimings()
    }

    // 12. M4: ArkWebApiBridge.executeHttpViaRustBridgeEngine avoids double CF/429 accounting while preserving cold callback
    {
      const { bridge: br, wait: waitReq } = makeBrowser()
      N.resetForTest()
      br.resetNetworkMemoryState()
      br.readCookies = () => '_t=tok_live'
      let coldPaused = 0
      br.setColdChallengePauseTimingsHandler(() => { coldPaused += 1 })
      const p1 = br.executeHttp('https://linux.do/t/123.json', 'GET')
      const r1 = await waitReq('/t/123.json')
      r1.reply({ status: 429, headers: { 'cf-mitigated': 'challenge' }, body: '<html>Just a moment</html>' })
      const res1 = await p1
      assert.equal(res1.status, 429)
      // Shared Rust engines are NOT double-incremented by ArkWebApiBridge (owned by Rust BridgeEngine::site_request)
      assert.equal(N.getCf429SessionHits(), 0)
      assert.equal(N.challengeLoopDetector.recentChallenge429Count(), 0)
      assert.equal(coldPaused, 1)
      assert.equal(N.isVerifyAttentionNeeded(), true)
      // Server Retry-After on challenge-429 still records server rate limit without tripping cold pause
      N.resetForTest()
      const p2 = br.executeHttp('https://linux.do/t/123.json', 'GET')
      const r2 = await waitReq('/t/123.json')
      r2.reply({ status: 429, headers: { 'cf-mitigated': 'challenge', 'retry-after': '12' }, body: '<html>Just a moment</html>' })
      await p2
      assert.ok(N.getServerRateLimitRemainingMs() > 0)
      assert.equal(coldPaused, 1)
      N.resetForTest()
    }

    // 13. M4: DiscourseClient.fetchDirectChatSnapshot & fetchChatHistory consume typed Rust DTOs without rawRoot
    {
      const origCall = C.callDiscourse
      try {
        C.callDiscourse = async (op) => {
          if (op === 'fetch_chat_channels') {
            return {
              ok: true,
              status: 200,
              isChallenge: false,
              isUnauthenticated: false,
              errorCode: '',
              errorMessageZh: '',
              retryable: false,
              data: {
                hasDirectMessageChannels: true,
                hasChannelTracking: true,
                directMessageChannels: [
                  {
                    id: 77,
                    direct: true,
                    title: '',
                    members: [
                      { id: 7, username: 'lucas', avatarTemplate: '/user_avatar/linux.do/lucas/{size}/1.png' },
                      { id: 8, username: 'peer_dev', avatarTemplate: '/user_avatar/linux.do/peer_dev/{size}/2.png' },
                    ],
                    muted: false,
                    memberRead: 100,
                    cursor: 55,
                    lastMessage: { id: 105, preview: 'hello from rust dto', createdAt: '2026-12-24T10:00:00Z' },
                  },
                ],
                publicChannels: [
                  {
                    id: 88,
                    direct: false,
                    title: 'General',
                    members: [],
                    muted: false,
                    memberRead: 20,
                    cursor: 12,
                    lastMessage: { id: 25, preview: 'public msg', createdAt: '2026-12-24T10:05:00Z' },
                  },
                ],
                channelTracking: {
                  '77': { unreadCount: 3, watchedThreadsUnreadCount: 1 },
                  '88': { unreadCount: 0, watchedThreadsUnreadCount: 0 },
                },
                messageBusLastIds: {
                  newChannel: 9,
                  userTrackingState: 10,
                  bulkUserTrackingState: 11,
                  userChannelMute: 12,
                },
                // Deliberately omit rawRoot to prove zero fallback reliance
              },
            }
          }
          if (op === 'fetch_chat_history') {
            return {
              ok: true,
              status: 200,
              isChallenge: false,
              isUnauthenticated: false,
              errorCode: '',
              errorMessageZh: '',
              retryable: false,
              data: {
                messages: [
                  {
                    id: 104,
                    author: 'peer_dev',
                    avatar: '/user_avatar/linux.do/peer_dev/{size}/2.png',
                    date: '2026-12-24T09:59:00Z',
                    text: 'first msg',
                  },
                  {
                    id: 105,
                    author: 'lucas',
                    avatar: '/user_avatar/linux.do/lucas/{size}/1.png',
                    date: '2026-12-24T10:00:00Z',
                    text: 'reply msg',
                    quote: { id: 104, author: 'peer_dev', text: 'first msg' },
                    attachments: [
                      {
                        id: 501,
                        name: 'snap.png',
                        url: 'https://linux.do/uploads/default/original/1X/snap.png',
                        thumbnailUrl: 'https://linux.do/uploads/default/optimized/1X/snap.png',
                        isImage: true,
                      },
                    ],
                  },
                ],
                // Deliberately omit rawRoot
              },
            }
          }
          return { ok: false, data: null, status: 404, isChallenge: false, isUnauthenticated: false, errorCode: '', errorMessageZh: '', retryable: false }
        }
        const snapRes = await C.fetchDirectChatSnapshot(7, 'lucas', true)
        assert.equal(snapRes.ok, true)
        assert.equal(snapRes.data.unread, true)
        assert.equal(snapRes.data.channels.length, 2)
        assert.equal(snapRes.data.channels[0].id, 77)
        assert.equal(snapRes.data.channels[0].title, 'peer_dev')
        assert.equal(snapRes.data.channels[0].unread, 4)
        assert.equal(snapRes.data.channels[0].preview, 'hello from rust dto')
        assert.equal(snapRes.data.cursors.get('/chat/new-channel'), 9)
        assert.equal(snapRes.data.cursors.get('/chat/77/new-messages'), 55)

        const histRes = await C.fetchChatHistory(77, 0, false)
        assert.equal(histRes.ok, true)
        assert.equal(histRes.data.length, 2)
        assert.equal(histRes.data[1].id, 105)
        assert.equal(histRes.data[1].quote.id, 104)
        assert.equal(histRes.data[1].attachments.length, 1)
        assert.equal(histRes.data[1].attachments[0].isImage(), true)
      } finally {
        C.callDiscourse = origCall
      }
    }

    // 14. M4: PostLoginSettlePolicy & WebModalOverlay delegate settle timing to Rust ug_post_login_settle_evaluate
    {
      const { PostLoginSettlePolicy } = load('core/network/PostLoginSettlePolicy')
      assert.equal(PostLoginSettlePolicy.evaluateSettleTick(1000, 1000, false, false).decision, 'abort_session_changed')
      assert.equal(PostLoginSettlePolicy.evaluateSettleTick(1000, 1000, false, true).decision, 'continue')
      const rotDone = PostLoginSettlePolicy.evaluateSettleTick(3500, 3000, true, true)
      assert.equal(rotDone.decision, 'complete')
      assert.equal(rotDone.reason, 'rt_rotated_and_settled')
      const unrotDone = PostLoginSettlePolicy.evaluateSettleTick(6500, 6500, false, true)
      assert.equal(unrotDone.decision, 'complete')
      assert.equal(unrotDone.reason, 'post_finish_settled')
      const hardCap = PostLoginSettlePolicy.evaluateSettleTick(18000, null, false, true)
      assert.equal(hardCap.decision, 'complete')
      assert.equal(hardCap.reason, 'hard_cap_reached')

      const { WebModalOverlay } = load('components/WebModalOverlay')
      const { bridge: br } = makeBrowser()
      const origNow = Date.now
      let t = 500_000
      let loginDoneCalls = 0
      let cookieStr = '_t=login_tok_1; _rt=rt_v1'
      try {
        Date.now = () => t
        br.readCookies = () => cookieStr
        br.persistAuthCookiesToStore = async () => {}
        br.ensureOriginLoaded = noop
        const modal = Object.assign(new WebModalOverlay(), {
          mode: 'login',
          disposed: false,
          pageFinished: true,
          pageFinishedAtMs: t,
          onLoginSucceeded: () => { loginDoneCalls += 1 },
          syncPreloadedReactionsFromPage: noop,
          dismissLoginKeyboard: noop,
          stopProbeLoop: noop,
          stopLoginSlowTimer: noop,
          releaseAllBridgeGates: noop,
        })
        modal.handleLoginProbeResult('{"state":"ready"}')
        assert.equal(modal.completed, false)
        assert.equal(loginDoneCalls, 0)
        // Rotate _rt and advance 3000ms -> canonical Rust ug_post_login_settle_evaluate completes cleanly
        cookieStr = '_t=login_tok_1; _rt=rt_v2'
        t += 3000
        modal.evaluatePostLoginSettleStep()
        await tick()
        assert.equal(modal.completed, true)
        assert.equal(loginDoneCalls, 1)
        modal.resetPostLoginSettleState()
      } finally {
        Date.now = origNow
      }
    }

    // 15. B-2: Post-login settle rejects account-switch _t mismatch, resets statusHint, and enables recovery + hard cap
    {
      const { PostLoginSettlePolicy } = load('core/network/PostLoginSettlePolicy')
      const { WebModalOverlay } = load('components/WebModalOverlay')
      const { bridge: br } = makeBrowser()
      const origNow = Date.now
      let t = 600_000
      let loginDoneCalls = 0
      let probeRestartCalls = 0
      let cookieStr = '_t=acct_a_tok; _rt=rt_1'
      try {
        Date.now = () => t
        br.readCookies = () => cookieStr
        br.persistAuthCookiesToStore = async () => {}
        br.ensureOriginLoaded = noop
        const modal = Object.assign(new WebModalOverlay(), {
          mode: 'login',
          disposed: false,
          pageFinished: true,
          pageFinishedAtMs: t,
          onLoginSucceeded: () => { loginDoneCalls += 1 },
          syncPreloadedReactionsFromPage: noop,
          dismissLoginKeyboard: noop,
          stopProbeLoop: noop,
          startProbeLoop: () => { probeRestartCalls += 1 },
          stopLoginSlowTimer: noop,
          releaseAllBridgeGates: noop,
        })
        modal.handleLoginProbeResult('{"state":"ready"}')
        assert.equal(modal.statusHint, '正在同步登录状态…')
        assert.equal(modal.settleBaselineT, 'acct_a_tok')
        // Switch account to a DIFFERENT non-empty _t token -> must abort settle, NOT masquerade as original session
        cookieStr = '_t=acct_b_tok; _rt=rt_2'
        t += 1000
        modal.evaluatePostLoginSettleStep()
        await tick()
        assert.equal(modal.completed, false)
        assert.equal(loginDoneCalls, 0)
        assert.equal(modal.settleStartedAtMs, 0)
        assert.equal(modal.statusHint, '')
        assert.equal(modal.loginRetryConfirmVisible, true)
        assert.equal(probeRestartCalls, 1)

        // Defensive HARD_MAX_PARK_MS fallback if FFI returns unknown/empty verdict
        const origInvoker = hostRustInvoker
        HostCoreSync.registerInvoker((cmd, argsJson) => {
          if (cmd === 'ug_post_login_settle_evaluate') {
            return JSON.stringify({ ok: true, value: { decision: 'unknown_future_state', reason: '' } })
          }
          return origInvoker(cmd, argsJson)
        })
        try {
          const capped = PostLoginSettlePolicy.evaluateSettleTick(PostLoginSettlePolicy.HARD_MAX_PARK_MS, null, false, true)
          assert.equal(capped.decision, 'complete')
          assert.equal(capped.reason, 'hard_cap_fallback')
          const mismatched = PostLoginSettlePolicy.evaluateSettleTick(1000, null, false, false)
          assert.equal(mismatched.decision, 'abort_session_changed')
        } finally {
          HostCoreSync.registerInvoker(hostRustInvoker)
        }
      } finally {
        Date.now = origNow
      }
    }

    // 16. B-6: persistAuthCookiesToStore rejection recovers WebModalOverlay & releases bridge gates cleanly
    {
      const { WebModalOverlay } = load('components/WebModalOverlay')
      const { bridge: br } = makeBrowser()
      let loginDoneCalls = 0
      let shouldFailPersist = true
      br.readCookies = () => '_t=login_b6; _rt=rt_b6'
      br.persistAuthCookiesToStore = async () => {
        if (shouldFailPersist) {
          throw new Error('simulated_vault_write_failure')
        }
      }
      br.ensureOriginLoaded = noop
      const modal = Object.assign(new WebModalOverlay(), {
        mode: 'login',
        disposed: false,
        statusHint: '正在同步登录状态…',
        loginGateOwned: false,
        onLoginSucceeded: () => { loginDoneCalls += 1 },
      })
      modal.syncBridgeGatesForMode('login')
      assert.equal(br.isSigningIn(), true)
      modal.completePostLoginSettle('rt_rotated_and_settled')
      await tick()
      await tick()
      assert.equal(modal.completed, false)
      assert.equal(modal.statusHint, '')
      assert.equal(modal.loginRetryConfirmVisible, true)
      assert.equal(loginDoneCalls, 0)
      assert.equal(br.isSigningIn(), false)
      // Subsequent retry succeeds cleanly without staying wedged
      shouldFailPersist = false
      modal.syncBridgeGatesForMode('login')
      modal.completePostLoginSettle('retry_ok')
      await tick()
      await tick()
      assert.equal(modal.completed, true)
      assert.equal(loginDoneCalls, 1)
      assert.equal(br.isSigningIn(), false)
    }

    // 17. B-7: Independent sha256Hex preserves SessionStore browserAgentChanged upgrade compatibility & auth check keys
    {
      const { sha256Hex } = load('core/network/NetworkHistory')
      const sampleUa = 'Mozilla/5.0 (Phone; OpenHarmony 5.0) AppleWebKit/537.36 Chrome/132.0.0.0 Mobile'
      const expectedUaHash = crypto.createHash('sha256').update(sampleUa).digest('hex')
      assert.equal(sha256Hex('abc'), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad')
      assert.equal(sha256Hex(sampleUa), expectedUaHash)

      const { bridge: br } = makeBrowser()
      const origAgentChanged = lib.SessionStore.browserAgentChanged
      const seenHashes = []
      let clearedClearance = 0
      try {
        lib.SessionStore.browserAgentChanged = (hash) => {
          seenHashes.push(hash)
          return hash !== expectedUaHash
        }
        br.noteChallengedClearance = () => { clearedClearance += 1 }
        await br.checkBrowserAgent(sampleUa)
        assert.deepEqual(seenHashes, [expectedUaHash])
        assert.equal(clearedClearance, 0)
      } finally {
        lib.SessionStore.browserAgentChanged = origAgentChanged
      }

      // buildAuthCheckKey uses independent sha256Hex even when FFI invoker is unavailable
      HostCoreSync.registerInvoker(null)
      try {
        const k1 = br.buildAuthCheckKey(3, 'alice', 'tok_alpha_123')
        const k2 = br.buildAuthCheckKey(3, 'alice', 'tok_beta_456')
        assert.equal(k1, '3|alice|' + crypto.createHash('sha256').update('tok_alpha_123').digest('hex').slice(0, 16))
        assert.notEqual(k1, k2)
      } finally {
        HostCoreSync.registerInvoker(hostRustInvoker)
      }
    }

    // 18. P1: TopicTimingsQueue avoids double deferReadingTimings increment & ArkWebApiBridge 2xx GET clears cfBlock + upload 429 defers timings
    {
      const { TopicTimingsQueue } = load('pages/topic/TopicTimingsQueue')
      const { bridge: br, wait: waitReq } = makeBrowser()
      const activeDiscourseClient = lib.DiscourseClient
      const origSend = activeDiscourseClient.sendTopicTimingsWithResult
      const origNow = Date.now
      let t = 900_000
      try {
        Date.now = () => t
        N.resetForTest()
        br.setCsrfOwner('alice')
        const gen = br.getSessionGen()
        TopicTimingsQueue.clearPendingTimings()
        TopicTimingsQueue.syncOwner(true, 'alice')
        TopicTimingsQueue.consolidateBatch(101, 5000, new Map([[1, 5000]]))
        // Case A: Bridge already deferred timings on challenge -> TopicTimingsQueue must NOT double-escalate 120s -> 240s
        activeDiscourseClient.sendTopicTimingsWithResult = async () => {
          N.deferReadingTimings(gen, t)
          t += 5_000 // > 4s dedupe window so a duplicate call would escalate to 240_000ms!
          return { ok: false, rateLimited: false, challengeRequired: true, retryAfterMs: 0, transientError: false }
        }
        await TopicTimingsQueue.drain()
        assert.equal(TopicTimingsQueue.getTimingBackoffRemainingMs(t), 115_000)

        // Case B: Non-bridge path (no prior defer) -> TopicTimingsQueue defers ONCE to 120_000ms
        N.resetForTest()
        TopicTimingsQueue.clearPendingTimings()
        TopicTimingsQueue.syncOwner(true, 'alice')
        TopicTimingsQueue.consolidateBatch(102, 5000, new Map([[2, 5000]]))
        activeDiscourseClient.sendTopicTimingsWithResult = async () => ({
          ok: false, rateLimited: false, challengeRequired: true, retryAfterMs: 0, transientError: false
        })
        await TopicTimingsQueue.drain()
        assert.equal(TopicTimingsQueue.getTimingBackoffRemainingMs(t), 120_000)

        // Case C: Bridge already deferred timings on rate-limit without Retry-After -> must NOT double-escalate
        N.resetForTest()
        TopicTimingsQueue.clearPendingTimings()
        TopicTimingsQueue.syncOwner(true, 'alice')
        TopicTimingsQueue.consolidateBatch(103, 5000, new Map([[3, 5000]]))
        activeDiscourseClient.sendTopicTimingsWithResult = async () => {
          N.deferReadingTimings(gen, t)
          t += 5_000
          return { ok: false, rateLimited: true, challengeRequired: false, retryAfterMs: 0, transientError: false }
        }
        await TopicTimingsQueue.drain()
        assert.equal(TopicTimingsQueue.getTimingBackoffRemainingMs(t), 115_000)
        TopicTimingsQueue.clearPendingTimings()
      } finally {
        Date.now = origNow
        activeDiscourseClient.sendTopicTimingsWithResult = origSend
        TopicTimingsQueue.clearPendingTimings()
      }

      // Foreground healthy 2xx JSON GET clears cfBlock
      N.resetForTest()
      N.noteCfChallenge(Date.now())
      assert.ok(N.getCfBlockUntilMs(Date.now()) > Date.now())
      const getP = br.executeHttp('https://linux.do/latest.json', 'GET')
      const getReq = await waitReq('/latest.json')
      getReq.reply({ status: 200, body: '{"topic_list":{"topics":[]}}' })
      await getP
      assert.equal(N.getCfBlockUntilMs(Date.now()), 0)

      // uploadMultipartBase64 challenge-429 without Retry-After / rateLimitedMs defers reading timings cleanly
      N.resetForTest()
      const origInvoke = lib.LindoDiscourseClient.invokeCoreAsync
      try {
        lib.LindoDiscourseClient.invokeCoreAsync = async (cmd) => {
          if (cmd === 'site_upload') {
            return {
              ok: true,
              data: {
                status: 429,
                body: '<html><title>Just a moment...</title></html>',
                isChallenge: true,
                isUnauthenticated: false,
                rateLimitedMs: 0,
                diag: { retryAfter: '', cfRay: 'ray_up', responseSource: 'target', targetDispatched: true },
              },
              errorCode: '',
              errorMessageZh: '',
              status: 429,
              retryable: false,
              isChallenge: true,
              isUnauthenticated: false,
            }
          }
          return origInvoke(cmd)
        }
        const upRes = await br.uploadMultipartBase64('test.png', 'image/png', 'AAAA', 'composer')
        assert.equal(upRes.status, 429)
        assert.ok(N.getReadingTimingBackoffRemainingMs(br.getSessionGen()) > 0)
      } finally {
        lib.LindoDiscourseClient.invokeCoreAsync = origInvoke
        N.resetForTest()
      }
    }

    // 19. P2: DirectChatUnread restore/persist guards + DiscourseClient status-0 preservation & channelTracking DTO consistency
    {
      const { ChatRuntimeStore } = load('core/network/DirectChatUnread')
      ChatRuntimeStore.clear(false)
      ChatRuntimeStore.ensureOwner('alice')
      let persistedEvents = []
      ChatRuntimeStore.onPersist = encoded => { persistedEvents.push(encoded) }
      // Missing/null exported field must never overwrite persisted ledger with ''
      ChatRuntimeStore.persistIfChanged({ changed: true })
      ChatRuntimeStore.persistIfChanged({ changed: true, exported: null })
      ChatRuntimeStore.persistIfChanged({ changed: true, exported: '' })
      assert.deepEqual(persistedEvents, [])
      // Failed chat_read_restore must return false and leave activeOwner unchanged
      HostCoreSync.registerInvoker(null)
      try {
        assert.equal(ChatRuntimeStore.restoreReadLedger('v1|intruder|1:2||'), false)
        assert.equal(ChatRuntimeStore.getOwner(), 'alice')
      } finally {
        HostCoreSync.registerInvoker(hostRustInvoker)
      }
      ChatRuntimeStore.clear(false)
      ChatRuntimeStore.onPersist = null

      const origCall = C.callDiscourse
      try {
        // testForumConnection must NOT fabricate 403 when challenge response lacks HTTP status
        C.callDiscourse = async (op) => {
          if (op === 'fetch_community_about') {
            return {
              ok: false,
              data: null,
              status: 0,
              isChallenge: true,
              isUnauthenticated: false,
              errorCode: 'challenge',
              errorMessageZh: '',
              retryable: false,
            }
          }
          if (op === 'fetch_chat_channels') {
            return {
              ok: true,
              status: 200,
              isChallenge: false,
              isUnauthenticated: false,
              errorCode: '',
              errorMessageZh: '',
              retryable: false,
              data: {
                channelTracking: {},
                // Missing directMessageChannels -> must fail format validation consistently without falling back to rawRoot
                rawRoot: { direct_message_channels: [], public_channels: [], tracking: { channel_tracking: {} } },
              },
            }
          }
          return origCall(op)
        }
        const connRes = await C.testForumConnection()
        assert.equal(connRes.ok, true)
        assert.equal(connRes.status, 0)
        assert.equal(connRes.challengeRequired, true)
        assert.ok(!String(connRes.data).includes('HTTP 403'))

        const badChat = await C.fetchDirectChatSnapshot(7, 'lucas', true)
        assert.equal(badChat.ok, false)
        assert.equal(badChat.errorMessage, '聊天会话数据格式异常')
      } finally {
        C.callDiscourse = origCall
      }

      // Harmony onHealthy2xx(allowClearChallengeGates=false) must preserve verifyAttentionNeeded & cfBlock
      N.resetForTest()
      const tBg = 1_800_000_500_000
      N.noteCfChallenge(tBg, 90_000)
      N.setVerifyAttentionNeeded(true)
      assert.equal(N.onHealthy2xx(null, false, -1, tBg + 1_000, false), false)
      assert.equal(N.isVerifyAttentionNeeded(), true)
      assert.ok(N.getCfBlockUntilMs(tBg + 1_000) > tBg + 1_000)
      assert.equal(N.onHealthy2xx(null, false, -1, tBg + 2_000, true), true)
      assert.equal(N.isVerifyAttentionNeeded(), false)
      assert.equal(N.getCfBlockUntilMs(tBg + 2_000), 0)

      // 20. H1 + H2 + H5: Offline DoH 502 never rotates sticky IP, Surge/sing-box FakeIPs recognized,
      // and cold-start fetchCurrentUser rescues via coldStartFallbackCookiePair even when initial
      // GET /latest.json already wiped ArkWeb's stale `_t` (leaving initialToken === "").
      assert.equal(
        WBC.requiresExternalStickyRotateForLocal502(
          502,
          'DoH unavailable and OS DNS failed for linux.do: Name does not resolve'
        ),
        false
      )
      assert.equal(WBC.requiresExternalStickyRotateForLocal502(502, 'h2 send: connection reset'), true)
      assert.equal(classifySystemDnsAddresses(['198.51.100.2']), 'FAKE_IP')
      assert.equal(classifySystemDnsAddresses(['fdfe:dcba:9876::2']), 'FAKE_IP')

      // H5 cold-start rescue: stale `_t` cleared by `/latest.json` before `fetchCurrentUser()`
      let rescueAttemptedWith = null
      let currentUserCall = 0
      const fakeBridge = {
        getSessionGen: () => 3,
        readCookies: () => currentUserCall === 0 ? '' : '_t=fresh_session_store_tok',
        isSigningIn: () => false,
        accountOwner: () => 'guest',
        hasFallbackRecoveryCandidate: (u) => u === 'jedilus',
        peekLastPersistedRuntimeT: () => 'stale_sqlite_tok',
        tryRecoverSessionWithFallbackCookie: async (gen, failedT, owner) => {
          rescueAttemptedWith = { gen, failedT, owner }
          currentUserCall = 1
          return true
        },
        executeHttp: async () => {
          if (currentUserCall === 0) {
            return new lib.BridgeHttpResponse(404, '{"error_type":"not_found"}')
          }
          return new lib.BridgeHttpResponse(
            200,
            JSON.stringify({ current_user: { id: 160733, username: 'jedilus', name: 'Jedilus', trust_level: 3 } })
          )
        },
        peekSameSessionRotatedFromToken: () => '',
        setCsrfOwner: () => {},
        persistAuthCookiesToStore: async () => {},
      }
      const prevShared = B.shared
      const prevLoadLast = lib.SessionStore.loadLastUsername
      try {
        B.shared = () => fakeBridge
        lib.SessionStore.loadLastUsername = () => 'jedilus'
        const rescuedUser = await C.fetchCurrentUser()
        assert.equal(rescuedUser.ok, true, 'H5: fetchCurrentUser must rescue even when initialToken was wiped empty')
        assert.equal(rescuedUser.data.username, 'jedilus')
        assert.deepEqual(rescueAttemptedWith, { gen: 3, failedT: 'stale_sqlite_tok', owner: 'jedilus' })
      } finally {
        B.shared = prevShared
        lib.SessionStore.loadLastUsername = prevLoadLast
      }

      // Single-track Core telemetry URL + background challenge decision via Harmony BackgroundChallengeTracker
      const { BackgroundChallengeTracker: HarmonyBgTracker } = load('core/network/NetworkPolicyEngine')
      const tracker = new HarmonyBgTracker(false)
      const tTel = 1_800_000_900_000
      const telDecision = tracker.onBackgroundChallenge(true, true, tTel, false, 'https://linux.do/message-bus/xyz/poll')
      assert.equal(telDecision.isTelemetryPoll, true)
      assert.equal(telDecision.rotateEchStickyIp, false)
      assert.equal(telDecision.cooldownMs, 0)
      const qDecision = tracker.onBackgroundChallenge(false, true, tTel + 1000, false, 'https://linux.do/search.json?q=/message-bus/')
      assert.equal(qDecision.isTelemetryPoll, false)
      assert.equal(qDecision.cooldownMs, 30_000)

      // LD-186 + LD-187 + LD-201 HarmonyOS acceptance regressions via single-track Rust Core
      const wbc = load('core/network/WebBridgeContract')
      // 1. LD-186: background & daily quota (>120s) suppressed; foreground burst 429 & VPN conflict shown
      const bgSw = wbc.decideInPlaceNetworkSwitch(true, false, 502, 0, false, '连接失败', true, 'ech_force_direct', true, false)
      assert.equal(bgSw.show, false)
      assert.equal(bgSw.suppressReason, 'background')
      const quotaSw = wbc.decideInPlaceNetworkSwitch(false, false, 429, 60998, false, '请 16 小时后再试', true, 'ech_force_direct', false, false)
      assert.equal(quotaSw.show, false)
      assert.equal(quotaSw.suppressReason, 'daily_quota_limit')
      const vpnSw = wbc.decideInPlaceNetworkSwitch(false, false, 0, 0, false, '站点连接超时', true, 'ech_force_direct', true, false)
      assert.equal(vpnSw.show, true)
      assert.equal(vpnSw.recommendedMode, 'smart_auto')
      assert.equal(vpnSw.title.includes('429'), false)
      const burstSw = wbc.decideInPlaceNetworkSwitch(false, false, 429, 12, false, '请求较频繁', true, 'smart_auto', true, false)
      assert.equal(burstSw.show, true)
      assert.equal(burstSw.recommendedMode, 'ech_force_direct')

      // 2. LD-187: dual-egress expiry attribution
      const attr = wbc.classifySessionExpiryAttribution('ech_force_direct', true, false, 0, 0, 0)
      assert.equal(attr.attribution, 'dual_egress_force_direct_under_vpn')
      assert.equal(attr.recommendedMode, 'smart_auto')

      // 3. LD-201 Acceptance Scenario A: fresh login immunity protects against transient guest/404 bursts
      const ld201Scope = 'test_harmony_ld201_acceptance'
      const loginAt = 1_800_100_000_000
      wbc.noteSessionLoginCommitted(loginAt, ld201Scope)
      assert.equal(wbc.evaluateSessionExpiryWithCore(true, false, true, 200, false, true, loginAt + 600, ld201Scope), false)
      assert.equal(wbc.evaluateSessionExpiryWithCore(true, false, true, 200, false, true, loginAt + 2500, ld201Scope), false)
      wbc.noteSessionAuthenticatedEvidence(ld201Scope)
      assert.equal(wbc.evaluateSessionExpiryWithCore(true, false, true, 200, false, true, loginAt + 20_000, ld201Scope), true)

      // 4. LD-201 Acceptance Scenario B: long_resume_recycle (>= 300s) arms recycle without losing saved cookies
      const { HarmonyRustSync } = load('core/network/LindoCoreSyncDispatcher')
      const shouldArmLongResume = HarmonyRustSync.callBool(
        'ug_recycle_should_arm_long_resume',
        JSON.stringify({ pausedAtMs: loginAt, pausedMs: 360_000, lastRebuildAtMs: loginAt - 60_000, nowMs: loginAt + 360_000 })
      )
      assert.equal(shouldArmLongResume, true, 'LD-201: >=300s background resume must arm WebView recycle cleanly')

      // 5. LD-201 Acceptance Scenario C: cross-day cold start transient 404 recovers alive on 2nd confirmation
      const coldBridge = new B()
      coldBridge.setCsrfOwner('jedilus', true)
      const coldGen = coldBridge.getSessionGen()
      let coldConfirmCalls = 0
      coldBridge.executeHttp = async (url) => {
        coldConfirmCalls += 1
        if (url.endsWith('/session/current.json')) {
          return new lib.BridgeHttpResponse(
            200,
            JSON.stringify({ current_user: { id: 160733, username: 'jedilus', name: 'Jedilus', trust_level: 3 } })
          )
        }
        return new lib.BridgeHttpResponse(200, '<html><body>logged in</body></html>')
      }
      coldBridge.persistAuthCookiesToStore = async () => {}
      const origSetTimeout = global.setTimeout
      try {
        global.setTimeout = (fn) => { fn(); return 1 }
        const coldVerdict = await coldBridge.confirmColdStartExpiryOrRecover(coldGen, 'jedilus')
        assert.equal(coldVerdict, 'alive', 'LD-201: transient cold-start 404 must recover alive on confirmation')
        assert.equal(coldConfirmCalls, 1)
      } finally {
        global.setTimeout = origSetTimeout
      }

      // 6. HarmonyLindoWebViewHost verify modal dark sync, bidirectional rescue, doc challenge dedupe & clearance purge
      {
        const storageMap = new Map()
        const cookieWrites = []
        let cookieJar = '_t=keep_harmony_t; cf_clearance=stale_cf_1'
        const completedCmds = []
        const mockWebview = {
          WebCookieManager: {
            configCookieSync: (origin, spec) => {
              cookieWrites.push({ origin, spec })
              if (spec.startsWith('cf_clearance=;') && spec.includes('Expires=Thu, 01 Jan 1970')) {
                cookieJar = '_t=keep_harmony_t'
              }
            },
            fetchCookieSync: () => cookieJar,
            saveCookieAsync: async () => {},
          },
        }
        const hostMod = loadArkTsModule({
          rootDir: root,
          relPath: 'core/network/HarmonyLindoWebViewHost',
          lib: {
            ...lib,
            webview: mockWebview,
            LindoCoreBridge: {
              completeCoreWebViewCommand: (reqId, ok, payload) => {
                completedCmds.push({ reqId, ok, payload })
              },
            },
          },
          appStorage: {
            get: (k) => storageMap.get(k),
            setOrCreate: (k, v) => storageMap.set(k, v),
            set: (k, v) => storageMap.set(k, v),
          },
        })
        const H = hostMod.HarmonyLindoWebViewHost
        const h = new H()
        h.registered = true
        h.controller = { getUrl: () => 'https://linux.do/challenge', loadUrl: () => {} }

        // show(dark=false) must sync APP_STORAGE_BRIDGE_MASK_DARK -> false
        await h.dispatchCommandAsync(101, 'show', JSON.stringify({ login: false, dark: false }), 5000, h.lifecycleEpoch)
        assert.equal(storageMap.get(hostMod.APP_STORAGE_BRIDGE_MASK_DARK), false)
        assert.equal(storageMap.get(hostMod.APP_STORAGE_BRIDGE_MODAL_VISIBLE), true)

        // Bidirectional rescue: smart_auto -> then vpnYielded text-only guidance preserved across setRescueButton(false) -> dismissRescueBanner clears all
        h.handleCorePushEvent('lindo://site-window-rescue', JSON.stringify({
          visible: true, reason: 'challenge_loop', recommendedMode: 'smart_auto', canForceDirect: false, vpnYielded: false,
        }))
        assert.equal(storageMap.get(hostMod.APP_STORAGE_BRIDGE_RESCUE_VISIBLE), true)
        assert.equal(storageMap.get(hostMod.APP_STORAGE_BRIDGE_RESCUE_MODE), 'smart_auto')
        assert.equal(storageMap.get(hostMod.APP_STORAGE_BRIDGE_RESCUE_LABEL), '切代理优先')

        h.handleCorePushEvent('lindo://site-window-rescue', JSON.stringify({
          visible: true, reason: 'challenge_loop', recommendedMode: '', canForceDirect: false, vpnYielded: true,
        }))
        assert.equal(storageMap.get(hostMod.APP_STORAGE_BRIDGE_RESCUE_VISIBLE), true)
        assert.equal(storageMap.get(hostMod.APP_STORAGE_BRIDGE_RESCUE_MODE), '')
        assert.equal(storageMap.get(hostMod.APP_STORAGE_BRIDGE_RESCUE_VPN_YIELDED), true)

        await h.dispatchCommandAsync(102, 'setRescueButton', JSON.stringify({ visible: false }), 2000, h.lifecycleEpoch)
        assert.equal(storageMap.get(hostMod.APP_STORAGE_BRIDGE_RESCUE_VISIBLE), true, 'setRescueButton(false) must not clobber VPN-yielded text guidance')

        h.dismissRescueBanner()
        assert.equal(storageMap.get(hostMod.APP_STORAGE_BRIDGE_RESCUE_VISIBLE), false)
        assert.equal(storageMap.get(hostMod.APP_STORAGE_BRIDGE_RESCUE_VPN_YIELDED), false)
        assert.equal(storageMap.get(hostMod.APP_STORAGE_BRIDGE_RESCUE_MODE), '')

        // Per-document challenge dedupe: HTTP 403 challenge + DOM Turnstile on same document counts ONCE
        h.notePageBegin('https://linux.do/challenge')
        h.noteMainFrameNavigation('https://linux.do/challenge', 403, true)
        h.noteModalChallengeDetected(true)
        assert.equal(h.mainFrameChallengeCount, 1)
        h.notePageBegin('https://linux.do/challenge')
        h.noteMainFrameNavigation('https://linux.do/challenge', 403, true)
        assert.equal(h.mainFrameChallengeCount, 2)

        // clearForumClearance writes Expires=Thu, 01 Jan 1970 + Partitioned variants without touching _t
        await h.dispatchCommandAsync(103, 'clearForumClearance', '{}', 5000, h.lifecycleEpoch)
        assert.ok(cookieWrites.some((w) => w.spec.includes('Expires=Thu, 01 Jan 1970 00:00:00 GMT') && w.spec.includes('Partitioned')))
        assert.equal(cookieWrites.some((w) => w.spec.startsWith('_t=')), false)
        assert.ok(cookieJar.includes('_t=keep_harmony_t'))
        assert.equal(cookieJar.includes('cf_clearance='), false)
      }

      // Brand v4 one-time PreferencesStore app icon migration (3 paths: legacy default, post-migration revert, custom icon)
      {
        const { PreferenceBackend } = load('core/storage/PreferenceBackend')
        const { PreferencesStore } = load('core/storage/PreferencesStore')
        const prevPref = PreferenceBackend.pref
        const makeMockPref = (initial) => {
          const kv = new Map(Object.entries(initial))
          return {
            kv,
            getSync: (k, def) => (kv.has(k) ? kv.get(k) : def),
            putSync: (k, v) => { kv.set(k, v) },
            flushSync: () => {},
          }
        }
        try {
          // Path 1: Untouched legacy default ('happy' + 'system', unmigrated) -> migrates to 'lin_auto'
          const pref1 = makeMockPref({ app_icon_artwork_v1: 'happy', app_icon_bg_v1: 'system' })
          PreferenceBackend.pref = pref1
          const snap1 = PreferencesStore.loadPreferences()
          assert.equal(snap1.appIconArtwork, 'lin_auto')
          assert.equal(snap1.appIconBg, 'system')
          assert.equal(pref1.kv.get('app_icon_v4_migrated_v1'), true)

          // Path 2: After migration, user explicitly picks back 'happy' + 'system' -> must NOT bounce back
          pref1.kv.set('app_icon_artwork_v1', 'happy')
          pref1.kv.set('app_icon_bg_v1', 'system')
          const snap2 = PreferencesStore.loadPreferences()
          assert.equal(snap2.appIconArtwork, 'happy')
          assert.equal(snap2.appIconBg, 'system')

          // Path 3: User with custom icon ('wink' + 'amber', unmigrated) -> preserved untouched
          const pref3 = makeMockPref({ app_icon_artwork_v1: 'wink', app_icon_bg_v1: 'amber' })
          PreferenceBackend.pref = pref3
          const snap3 = PreferencesStore.loadPreferences()
          assert.equal(snap3.appIconArtwork, 'wink')
          assert.equal(snap3.appIconBg, 'amber')
          assert.equal(pref3.kv.get('app_icon_v4_migrated_v1'), true)
        } finally {
          PreferenceBackend.pref = prevPref
        }
      }

      // ProfileTabView 2-row badge strip budget respects earnedCount > 1 and floor scale >= 1.0
      {
        const { ProfileTabView } = load('pages/ProfileTabView')
        const badges = Array.from({ length: 12 }, (_, idx) => ({
          id: idx + 1,
          name: idx % 2 === 0 ? ('社区长期活跃勋章' + String(idx + 1)) : ('Badge ' + String(idx + 1)),
          earnedCount: idx === 0 ? 15 : 1,
        }))
        const pv = Object.assign(new ProfileTabView(), {
          windowWidthVp: 320,
          fontScale: 0.85,
          userBadges: badges,
        })
        const picked = pv.badgePreviewStrip()
        assert.ok(picked.length >= 1 && picked.length < badges.length, `expected 2-row truncation, got ${picked.length}`)
        assert.ok(
          pv.estimateBadgeChipWidthVp('测试', 15) > pv.estimateBadgeChipWidthVp('测试', 1),
          'earnedCount > 1 must add width budget'
        )
      }

      // MessagesTabView inline chat state reset & PM notification routes directly to inline PM tab
      {
        const { MessagesTabView } = load('pages/MessagesTabView')
        const switchedTabs = []
        const mv = Object.assign(new MessagesTabView(), {
          isLoggedIn: true,
          subTab: 'chat',
          pmInitialized: true,
          chatDirectoryLoading: true,
          chatDirectoryFailed: true,
          onSelectSubTab: (t) => switchedTabs.push(t),
          onMarkNotificationRead: () => {},
        })
        mv.switchToSubTab('notifications')
        assert.equal(mv.chatDirectoryLoading, false)
        assert.equal(mv.chatDirectoryFailed, false)
        mv.handleNotificationTap({ id: 9, read: true, notificationType: 16, topicId: 0, badgeId: 0, chatChannelId: 0, actorUsername: '' })
        assert.equal(mv.subTab, 'pm')
        assert.deepEqual(switchedTabs, ['notifications', 'pm'])
      }
    }

    Report('rust_core_behavioral_contracts', {
      liveRustSyncCalls,
      routeMatrixCases,
      singleTrackCoreVerified: true,
    })
  } finally {
    B.shared = sharedOrig
    N.resetForTest()
  }
}
let completed=false
process.once('beforeExit',()=>{
  if(!completed && !process.exitCode){
    console.error('Regression checks exited with an unresolved promise')
    process.exitCode=1
  }
})
repro().then(()=>{completed=true}).catch(e=>{console.error(e);process.exitCode=1})
