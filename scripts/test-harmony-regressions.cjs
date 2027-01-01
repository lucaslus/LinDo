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
  SessionStore:{
    saveSessionCookies:async()=>{},
    refreshSavedAccountCookiesIfPresent:async()=>{},
    loadLastUsername:()=>'',
    loadUserBadgesRaw:()=>'',
    saveUserBadgesRaw:noop,
    clearLegacyPendingTimings:noop
  },
  util:{Base64Helper: class {}}, DiagnosticLogger:defaultMocks, EchGatewayBridge:defaultMocks,
  NotificationItem:class {}, GrantedBadgeItem:class {},
  asRecord:x=>x, asArray:x=>Array.isArray(x)?x:[], readNum:(o,k,d)=>o?.[k]??d, readStr:(o,k,d)=>o?.[k]??d, readBool:(o,k,d)=>Boolean(o?.[k]??d)
}
const singletonModules = new Set([
  'core/network/LindoCoreSyncDispatcher',
  'core/network/HarmonyMessageBusClient',
  'core/notify/HarmonyLocalNotificationBridge',
])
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
load('core/network/HarmonyMessageBusClient')
load('core/notify/HarmonyLocalNotificationBridge')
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
      async decode(s) { return Buffer.from(s, 'base64') }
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
  S.saveUserBadgesRaw('lucas', '[{"id":10,"name":"活跃用户"}]')
  assert.equal(S.loadUserBadgesRaw('@Lucas'), '[{"id":10,"name":"活跃用户"}]')
  S.saveUserBadgesRaw('lucas', '')
  assert.equal(S.loadUserBadgesRaw('lucas'), '')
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
  assert.equal(new Set(names).size,28)
  assert.deepEqual(names.slice(0,9),['emblem_amber','emblem_ceramic','emblem_sunset','emblem_champagne','lin_auto','lin_amber','lin_ceramic','lin_sunset','lin_champagne'])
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
  const page=Object.assign(new IconControls(),{supportsDesktopIcons:true,currentArtwork:'emblem_auto',currentBg:'system',
    draftArtwork:'emblem_ceramic',draftBg:'system',onToast:noop,onApplyIcon:(art,bg)=>{
      applied.push(art+'_'+bg)
      page.currentArtwork=art
      page.currentBg=bg
    }})
  await page.loadDesktopIcon()
  await Promise.all([page.handleApply(),page.handleApply()])
  assert.deepEqual(calls,['emblem_ceramic'])
  assert.equal(page.desktopIconName,'emblem_ceramic')
  assert.deepEqual(applied,['emblem_ceramic_system'])
  page.draftArtwork='lin_auto';page.draftBg='system'
  await page.handleApply()
  assert.equal(page.desktopIconName,'lin_auto')
  page.draftArtwork='wink';page.draftBg='black'
  await page.handleApply()
  assert.equal(page.desktopIconName,'wink_black')
  fail=true
  page.draftArtwork='classic';page.draftBg='amber'
  await page.handleApply()
  assert.equal(page.desktopIconName,'wink_black')
  assert.equal(applied.length,3)
  fail=false
  page.draftArtwork='emblem_auto';page.draftBg='system'
  await page.handleApply()
  assert.equal(page.desktopIconName,'')
  assert.equal(applied.at(-1),'emblem_auto_system')
  supported=false
  page.supportsDesktopIcons=false
  page.draftArtwork='classic';page.draftBg='amber'
  await page.handleApply()
  assert.equal(applied.at(-1),'classic_amber')
  assert.deepEqual(calls,['emblem_ceramic','lin_auto','wink_black','classic_amber',''])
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
  // Verify HarmonyOS searchTags prefers selected_tag_ids[] when IDs are resolved, populates tagIds/tagCounts,
  // and createTopic sends Discourse-official JSON tags array of `{id, name}` objects (never tags[0] hash/scalar).
  C.executeReadHttp=async(url,headers,bg)=>{
    assert.ok(bg && headers.get('Discourse-Background')==='true')
    urls.push(url)
    return new R(200,'{"max_tags_per_topic":5,"results":[{"id":77,"name":"纯水","count":520},{"id":78,"name":"非水","count":110,"disabled":true,"title":"同组互斥"}]}')
  }
  const withIds=await C.searchTags('',11,['纯水'],false,{'纯水':77})
  assert.ok(urls[2].includes('categoryId=11') && urls[2].includes('selected_tag_ids%5B%5D=77') && !urls[2].includes('selected_tags%5B%5D='))
  assert.equal(withIds.tagIds['纯水'],77)
  assert.equal(withIds.tagCounts['纯水'],520)
  const createCapture=[]
  b.executeHttp=async(url,method,headers,body)=>{
    createCapture.push({url,method,ct:headers && headers.get('Content-Type'),body})
    return new R(200,'{"topic_id":9001}')
  }
  const createdWithTags=await C.createTopic('纪念标题','正文内容足够长',11,['纯水','新标签'],{'纯水':77})
  assert.equal(createdWithTags.ok,true)
  assert.equal(createdWithTags.data,9001)
  assert.equal(createCapture.length,1)
  assert.ok(String(createCapture[0].ct||'').startsWith('application/json'))
  const createdJson=JSON.parse(createCapture[0].body)
  assert.deepEqual(createdJson.tags,[{id:77,name:'纯水'},{name:'新标签'}])
  b.sessionGen++
  await C.searchTags('foo',0,[],true)
  assert.equal(urls.length,4)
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
    lib.LinuxDoSiteRules={pastedTopicLink:()=>null,searchDirectTopicTarget:()=>null}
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
  // ComposerOverlay tag state machine: optimistic toggle never blanks tagSuggestions/tagRules,
  // clearSelectedTags empties selection cleanly, and draft restore isolates mismatched category tags.
  {
    const tagEd=Object.assign(new Editor(),{
      disposed:false,mode:'new_topic',draftOwner:'B',editorGeneration:b.sessionGen,
      selectedCategoryId:11,selectedTags:[],tagMax:5,tagSuggestions:['纯水','非水'],
      tagRules:{disabled:['非水'],disabledReasons:['同组互斥'],forbiddenMessage:'',tagIds:{'纯水':77},tagCounts:{},maxTags:5,ruleHint:()=>''},
      tagRulesCategoryId:11,tagRulesSelectedKey:'',tagLoading:false,tagRefreshing:false,
      showTagSheet:true,tagSearchText:'',tagSearchTimerId:-1,draftTimerId:-1,cloudTimer:-1,
      errorBanner:'您为请求提供了无效参数：tags',onToast:()=>{},
    })
    tagEd.scheduleSaveDraft=()=>{}
    tagEd.scheduleTagSearch=()=>{}
    tagEd.toggleTagSelection('纯水')
    assert.deepEqual(tagEd.selectedTags,['纯水'])
    assert.equal(tagEd.errorBanner,'')
    assert.deepEqual(tagEd.tagSuggestions,['纯水','非水'])
    assert.notEqual(tagEd.tagRules,null)
    // Disabled tag is rejected without clearing selection
    let disabledToast=''
    tagEd.onToast=(m)=>{disabledToast=m}
    tagEd.toggleTagSelection('非水')
    assert.deepEqual(tagEd.selectedTags,['纯水'])
    assert.equal(disabledToast,'同组互斥')
    // One-click clear empties all selected tags
    tagEd.clearSelectedTags()
    assert.deepEqual(tagEd.selectedTags,[])
  }
  Report('cloud_draft',{conflictHeld:true,chosenSequence:9,afterSwitch:0,continuationAutoMerged:true,tombstoneGuarded:true,tagStateHardened:true})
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
      messagesSubTab:'notifications',leftNotificationsAtMs:1000,leftPmAtMs:1000,notificationsTopSignal:0,pmTopSignal:0,chatTopSignal:0,
      countUnreadPmTopicsInInbox:()=>0,countVisibleUnreadNotifications:()=>0,
      loadNotifications:()=>reloads.push('notifications'),loadPrivateMessages:()=>reloads.push('pm'),
      refreshDirectChatUnread:()=>reloads.push('chat')})
    // Quick peek (<30s) with 0 unread skips redundant network reload while still snapping straight to latest (top)
    view.resumeMessages(30999)
    assert.deepEqual(reloads,[])
    assert.equal(view.notificationsTopSignal,1)
    assert.equal(view.notificationsAwayFromTop,false)
    // Returning with new unread messages snaps straight to top & refreshes even within 30s
    view.currentUser={effectiveUnreadCount:3,unreadPrivateMessages:0}
    view.countVisibleUnreadNotifications=()=>1
    view.leftNotificationsAtMs=30999
    view.resumeMessages(31500)
    assert.deepEqual(reloads,['notifications'])
    assert.equal(view.notificationsTopSignal,2)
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
    assert.equal(view.notificationsTopSignal,3)
    // Returning to chat subtab also snaps chat directory to top
    view.messagesSubTab='chat'
    view.resumeMessages(64000)
    assert.equal(view.chatTopSignal,1)
    Report('message_resume',{alwaysJumpToTop:true,unreadRefresh:1,staleRefreshPerTab:1,chatTop:1})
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
      toolMode:'none',activeMessageMenu:null,activeChannelId:2,roomReady:true,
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
    assert.equal(post.options.referrer,'https://linux.do/t/topic/99')
    assert.equal(post.options.headers['Accept'],'*/*')
    for(const name of ['Discourse-Background','X-SILENCE-LOGGER','Discourse-Present']){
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
      // HTTP 429 drops cleanly without hoarding/replaying while honoring the 60s rate-limit block
      assert.equal(queue.hasPending(),false)
      queue.consolidateBatch(9,1000,new Map([[4,1000]]))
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
  const assets=['Lindo-9.9.0-arm64-unsigned.hap','Lindo-9.9.0-arm64-signed.hap'].map(name=>({name,browser_download_url:'https://github.com/lucaslus/LinDo/releases/download/v9.9.0/'+name}))
  const update=U.parseReleaseObject({tag_name:'v9.9.0',draft:false,prerelease:false,assets},false)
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
  load('core/network/HarmonyMessageBusClient').HarmonyMessageBusClient.shared().resetForSession()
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

  // 1. v126 one-time override of legacy v2/v3 to 'smart_auto' + sticky user override in v4
  values.set('ech_routing_mode', 'ech_force_direct')
  values.set('ech_routing_mode_v3', 'ech_force_direct')
  assert.equal(S.loadEchRoutingMode(), 'smart_auto')
  assert.equal(values.get('ech_routing_mode_v4'), 'smart_auto')
  S.saveEchRoutingMode('ech_force_direct')
  assert.equal(S.loadEchRoutingMode(), 'ech_force_direct')
  S.saveEchRoutingMode('system_default')
  assert.equal(S.loadEchRoutingMode(), 'system_default')
  S.saveEchRoutingMode('smart_auto')
  assert.equal(S.loadEchRoutingMode(), 'smart_auto')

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
      assert.equal(bridge.isBackgroundChallengeCooldownActive(), false, 'timings 403 must never set backgroundChallengeUntilMs')
      assert.equal(bridge.canResumePostImage(), true, 'timings 403 must never freeze EchImage post images & avatars')
      assert.equal(N.getCfBlockUntilMs(), 0)
      assert.equal(N.getReadingTimingBackoffRemainingMs(bridge.getSessionGen()), 0, 'non-429 timings challenge must not call deferReadingTimings in ArkWebApiBridge JS mock')
      assert.equal(N.isReadingSyncVerifyNeeded(), false)
      N.noteTimingsHardChallenge('cf_keep_alive')
      N.noteTimingsHardChallenge('cf_keep_alive')
      assert.equal(N.isReadingSyncVerifyNeeded(), false)
      N.noteTimingsHardChallenge('cf_keep_alive')
      assert.equal(N.isReadingSyncVerifyNeeded(), true, '3rd confirmed CF 403 must surface restrained manual verify hint')
      N.recordTimingsOutcome('cf403', 403)
      N.recordTimingsOutcome('netErr', 0, 'timeout')
      N.recordTimingsOutcome('backoffSkip')
      const tsDiag = N.getTimingsSyncDiagLine()
      assert.ok(tsDiag.includes('cf403=') && tsDiag.includes('netErr=') && tsDiag.includes('backoffSkip='), 'TimingsSync diag line must report cf403/netErr/backoffSkip: ' + tsDiag)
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
      assert.ok(N.getReadingTimingBackoffRemainingMs(bridge.getSessionGen()) >= 100000, 'timings 429 must defer reading timings backoff')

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
      decideLoginChallengePivot,
    } = load('core/network/WebBridgeContract')

    assert.equal(CoreSync.hasInvoker(), true, 'Harmony sync dispatcher must be backed by live Rust lindo-core')
    const callsBeforeCoreSuite = liveRustSyncCalls

    // 1. ECH routing mode normalization, Chromium UA parsing, and route decision matrix
    assert.equal(normalizeEchRoutingMode(''), 'smart_auto')
    assert.equal(normalizeEchRoutingMode('unknown_future_mode'), 'smart_auto')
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
    assert.equal(smartAutoClean.wantEchDirect, false)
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
    assert.equal(canOfferForceDirectRecovery('smart_auto', true, false, false, true, ''), false)
    assert.equal(canOfferForceDirectRecovery('ech_force_direct', true, false, false, true, ''), false)
    assert.equal(canOfferForceDirectRecovery('smart_auto', true, false, false, true, 'native library missing'), false)
    assert.equal(
      decideLoginChallengePivot('https://linux.do/session/otp/tok', 'https://linux.do/session/otp/tok', true, 403, true, false),
      'pivot_to_tier2_challenge'
    )
    assert.equal(
      decideLoginChallengePivot('https://linux.do/challenge', 'https://linux.do/challenge', true, 404, false, true),
      'return_from_tier2_challenge_to_login'
    )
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
    assert.equal(N.getReadingSyncStatus().streak, 3)
    assert.equal(N.isReadingSyncVerifyNeeded(), true)
    N.dismissReadingSyncVerifyNotice('cf_a', 41_000, 'wifi_home')
    assert.equal(N.isReadingSyncVerifyNeeded(), false)
    assert.equal(N.noteTimingsHardChallenge('cf_a', 42_000, 'wifi_home'), false)
    assert.equal(N.noteTimingsHardChallenge('cf_b', 43_000, 'wifi_home'), false)
    assert.equal(N.noteTimingsHardChallenge('cf_b', 43_000, 'wifi_home'), false)
    assert.equal(N.noteTimingsHardChallenge('cf_b', 43_000, 'wifi_home'), true)
    N.noteTimingsHealthy()
    assert.equal(N.getReadingSyncStatus().streak, 0)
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
      assert.equal(TopicTimingsQueue.getReadingSyncStatus().streak, 3)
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

        // Case D (P1-3): locallyDeferred must NOT consume retry attempts even across > MAX_RETRIES deferrals
        N.resetForTest()
        TopicTimingsQueue.clearPendingTimings()
        TopicTimingsQueue.syncOwner(true, 'alice')
        TopicTimingsQueue.consolidateBatch(104, 5000, new Map([[4, 5000]]))
        let deferredCount = 0
        let sentFinalOk = false
        activeDiscourseClient.sendTopicTimingsWithResult = async () => {
          if (deferredCount < 4) {
            deferredCount += 1
            return { ok: false, rateLimited: false, challengeRequired: false, locallyDeferred: true, retryAfterMs: 5000, transientError: false }
          }
          sentFinalOk = true
          return { ok: true, rateLimited: false, challengeRequired: false, retryAfterMs: 0, transientError: false }
        }
        for (let step = 0; step < 5; step++) {
          t += 20_000
          await TopicTimingsQueue.drain()
        }
        assert.equal(deferredCount, 4, 'locallyDeferred should retry 4 times without dropping batch')
        assert.equal(sentFinalOk, true, 'locallyDeferred batch must survive and flush 200 ok once unblocked')

        // Case E (P2-2): Non-challenge business 403 drops ONLY that topic without setting a 120s global block
        N.resetForTest()
        TopicTimingsQueue.clearPendingTimings()
        TopicTimingsQueue.syncOwner(true, 'alice')
        TopicTimingsQueue.consolidateBatch(105, 5000, new Map([[1, 5000]]))
        let business403NextSent = false
        activeDiscourseClient.sendTopicTimingsWithResult = async (topicId) => {
          if (topicId === 105) {
            return { ok: false, status: 403, rateLimited: false, challengeRequired: false, retryAfterMs: 0, transientError: false }
          }
          business403NextSent = true
          return { ok: true, status: 200, rateLimited: false, challengeRequired: false, retryAfterMs: 0, transientError: false }
        }
        t += 20_000
        await TopicTimingsQueue.drain()
        assert.equal(TopicTimingsQueue.getTimingBackoffRemainingMs(t), 0)
        TopicTimingsQueue.consolidateBatch(106, 5000, new Map([[1, 5000]]))
        t += 20_000
        await TopicTimingsQueue.drain()
        assert.equal(business403NextSent, true, 'Business 403 on topic 105 must not block healthy topic 106 for 120s')

        // Case F (P1-4): executeDiscourseSpecFallback strips lowercase x-lindo-single-attempt regardless of value
        const { BridgeHttpResponse } = lib
        const origExecHttp = br.executeHttp.bind(br)
        const observedFallbackCalls = []
        try {
          br.executeHttp = async (url, method, headers, body, isBg, ref, opts) => {
            observedFallbackCalls.push({ url, method, headers: headers ? Array.from(headers.entries()) : [], ref, opts })
            return new BridgeHttpResponse(200, '{}')
          }
          await activeDiscourseClient.executeDiscourseSpecFallback({
            method: 'POST',
            url: 'https://linux.do/topics/timings',
            headers: {
              'x-lindo-single-attempt': '1',
              'x-lindo-referer': 'https://linux.do/t/topic/88',
              'Accept': '*/*',
              'discourse-background': 'true',
            },
            formEntries: [{ key: 'topic_id', value: '88' }],
            jsonBody: null,
            isBackground: true,
          })
          await activeDiscourseClient.executeDiscourseSpecFallback({
            method: 'POST',
            url: 'https://linux.do/topics/timings',
            headers: {
              'x-lindo-single-attempt': '0',
              'Accept': '*/*',
            },
            formEntries: [{ key: 'topic_id', value: '89' }],
            jsonBody: null,
            isBackground: true,
          })
        } finally {
          br.executeHttp = origExecHttp
        }
        assert.equal(observedFallbackCalls.length, 2)
        for (const call of observedFallbackCalls) {
          assert.equal(
            call.headers.some(([k]) => k.toLowerCase().startsWith('x-lindo-')),
            false,
            'No X-LinDo-* header of any case or value may leak onto wire'
          )
        }
        assert.equal(observedFallbackCalls[0].opts?.singleAttempt, true)
        assert.equal(observedFallbackCalls[0].ref, 'https://linux.do/t/topic/88')
        assert.equal(observedFallbackCalls[1].opts, undefined)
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
      assert.equal(burstSw.recommendedMode, 'system_default')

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
                if (spec.includes('Domain=.linux.do') || spec.includes('Domain=linux.do')) {
                  cookieJar = '_t=keep_harmony_t'
                }
              } else if (spec.startsWith('cf_clearance=')) {
                const val = spec.slice('cf_clearance='.length).split(';')[0]
                if (val) {
                  cookieJar = '_t=keep_harmony_t; cf_clearance=' + val
                }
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

        // setCookies MUST ignore cf_clearance completely (never write synthetic unpartitioned cf_clearance), while writing _t / _forum_session
        cookieWrites.length = 0
        await h.dispatchCommandAsync(
          104,
          'setCookies',
          JSON.stringify({
            cookies: [
              { name: 'cf_clearance', value: 'cf_should_be_ignored', hostOnly: false },
              { name: '_forum_session', value: 'fs_keep_1', hostOnly: true },
            ],
          }),
          5000,
          h.lifecycleEpoch
        )
        assert.equal(cookieWrites.some((w) => w.spec.startsWith('cf_clearance=')), false, 'setCookies must never write cf_clearance')
        assert.equal(cookieJar.includes('cf_clearance=cf_should_be_ignored'), false)
        assert.ok(cookieWrites.some((w) => w.spec.startsWith('_forum_session=fs_keep_1;')))

        // clearForumClearance(keepValue) flushes across multiple rounds with Partitioned expiry & re-seeds Domain=.linux.do + Partitioned
        cookieJar = '_t=keep_harmony_t; cf_clearance=stale_dup_1; cf_clearance=cf_win_domain'
        cookieWrites.length = 0
        let saveFlushes = 0
        mockWebview.WebCookieManager.saveCookieAsync = async () => { saveFlushes += 1 }
        await h.dispatchCommandAsync(
          105,
          'clearForumClearance',
          JSON.stringify({ keepValue: 'cf_win_domain' }),
          5000,
          h.lifecycleEpoch
        )
        assert.ok(saveFlushes >= 2, 'clearForumClearance(keepValue) must await saveCookieAsync before/after reseed')
        assert.ok(
          cookieWrites.some((w) =>
            w.spec.startsWith('cf_clearance=cf_win_domain;') &&
            w.spec.includes('Domain=.linux.do') &&
            w.spec.includes('SameSite=None') &&
            w.spec.includes('Partitioned')
          ),
          'clearForumClearance(keepValue) reseed must include Domain=.linux.do + SameSite=None + Partitioned'
        )
        assert.ok(cookieJar.includes('cf_clearance=cf_win_domain'))
        assert.ok(cookieJar.includes('_t=keep_harmony_t'))

        // isChallengeOrAuthPathUrl matches /challenge only (silent sentinel aliases are retired)
        assert.equal(H.isChallengeOrAuthPathUrl('https://linux.do/challenge'), true)
        assert.equal(H.isChallengeOrAuthPathUrl('https://linux.do/__lindo_silent_challenge__'), false)

        // noteOriginProbeClean unlocks HTTP 200 forum reload after Turnstile while preserving `/challenge` 404
        h.notePageBegin('https://linux.do/t/3438630')
        h.noteModalChallengeDetected(true)
        assert.equal(h.isMainFrameChallenged(), true)
        assert.equal(h.isInteractiveRequired(), true)
        h.notePageBegin('https://linux.do/t/3438630')
        h.noteOriginProbeClean('https://linux.do/t/3438630')
        assert.equal(h.isMainFrameChallenged(), false)
        assert.equal(h.isInteractiveRequired(), false)
        assert.equal(h.mainFrameStatus, 200)

        // 0-RTT `/challenge` 404 (and `/__lindo_silent_challenge__` 404) settle -> hide + parkHiddenFrame restores ArkWebApiBridge.originReady!
        const committedUrls = []
        let exclusiveActive = true
        h.bindExclusiveStateListener((act) => { exclusiveActive = act })
        h.bindBridgeIntegrationHooks((u) => { committedUrls.push(u) }, () => false)
        await h.dispatchCommandAsync(106, 'navigate', JSON.stringify({ url: 'https://linux.do/challenge' }), 5000, h.lifecycleEpoch)
        assert.equal(h.originCommitted, false)
        // If preempted BEFORE origin commits (in-flight / challenge), parkHiddenFrame must NOT report originReady!
        await h.dispatchCommandAsync(107, 'parkHiddenFrame', '{}', 2000, h.lifecycleEpoch)
        assert.equal(committedUrls.length, 0, 'preempted uncommitted load must not restore originReady')

        // Now `/challenge` settles with HTTP 404 (non-challenge Discourse 404 on https://linux.do):
        await h.dispatchCommandAsync(108, 'navigate', JSON.stringify({ url: 'https://linux.do/challenge' }), 5000, h.lifecycleEpoch)
        h.notePageBegin('https://linux.do/challenge')
        h.noteMainFrameNavigation('https://linux.do/challenge', 404, false)
        h.notePageEnd('https://linux.do/challenge', true)
        h.noteOriginProbeClean('https://linux.do/challenge')
        assert.equal(h.mainFrameStatus, 404)
        assert.equal(h.origin404, true)
        assert.equal(h.originCommitted, true, '/challenge 404 non-challenge origin must mark originCommitted=true')
        assert.equal(committedUrls.length, 0, 'must not expose /challenge URL before parkHiddenFrame')

        await h.dispatchCommandAsync(109, 'hide', '{}', 2000, h.lifecycleEpoch)
        await h.dispatchCommandAsync(110, 'parkHiddenFrame', '{}', 2000, h.lifecycleEpoch)
        assert.equal(h.currentUrl, 'https://linux.do/__lindo_bridge__')
        assert.equal(h.origin404, false)
        assert.equal(h.isMainFrameChallenged(), false)
        assert.equal(h.isInteractiveRequired(), false)
        assert.equal(exclusiveActive, false)
        assert.deepEqual(committedUrls, ['https://linux.do/__lindo_bridge__'], 'parkHiddenFrame must restore originReady via originCommittedListener')

        // syncHostSessionAuth hydrates cfClearanceUpdatedAtMs whenever rawCookies has cf_clearance
        const syncPayloads = []
        const hostWithSync = loadArkTsModule({
          rootDir: root,
          relPath: 'core/network/HarmonyLindoWebViewHost',
          lib: {
            ...lib,
            webview: mockWebview,
            LindoCoreSyncDispatcher: { hasInvoker: () => true },
            LindoCoreBridge: {
              callSync: (cmd, payloadStr) => {
                if (cmd === 'ug_sync_host_session_auth') {
                  syncPayloads.push(JSON.parse(payloadStr))
                }
                return '{"ok":true}'
              },
              completeCoreWebViewCommand: () => {},
            },
          },
          appStorage: { get: () => undefined, setOrCreate: noop, set: noop },
        })
        const syncHost = new hostWithSync.HarmonyLindoWebViewHost()
        syncHost.coreStarted = true
        syncHost.syncHostSessionAuth(true, 'jedilus', 42, 3, '_t=tok_1; cf_clearance=cf_hydrated_1')
        assert.equal(syncPayloads.length, 1)
        assert.ok(
          typeof syncPayloads[0].cfClearanceUpdatedAtMs === 'number' && syncPayloads[0].cfClearanceUpdatedAtMs > 0,
          'syncHostSessionAuth must pass cfClearanceUpdatedAtMs > 0 when cf_clearance is present'
        )
      }

      // TopicTimingsQueue drops cleanly on HTTP 403 / 404, no double noteVerifyPassed, silent vs autoReplaying lindo://verified
      {
        const { TopicTimingsQueue } = load('pages/topic/TopicTimingsQueue')
        const { bridge: br } = makeBrowser()
        const activeDiscourseClient = lib.DiscourseClient
        const origSend = activeDiscourseClient.sendTopicTimingsWithResult
        const origNow = Date.now
        let t = 1_500_000
        try {
          Date.now = () => t
          N.resetForTest()
          br.setCsrfOwner('alice')
          TopicTimingsQueue.clearPendingTimings()
          TopicTimingsQueue.syncOwner(true, 'alice')
          TopicTimingsQueue.consolidateBatch(777, 8000, new Map([[1, 4000], [2, 4000]]), 0, 0)
          // HTTP 403 drops cleanly instead of hoarding
          activeDiscourseClient.sendTopicTimingsWithResult = async () => ({
            ok: false,
            rateLimited: false,
            challengeRequired: false,
            retryAfterMs: 0,
            transientError: false,
            status: 403,
            unauthenticated: false,
          })
          await TopicTimingsQueue.drain()
          assert.equal(TopicTimingsQueue.hasPending(), false, 'HTTP 403 must drop timing batch without hoarding')

          // Non-challenge, non-transient business HTTP 403 drops ONLY that topic without blocking healthy topics
          t += 20_000
          TopicTimingsQueue.consolidateBatch(778, 8000, new Map([[1, 4000]]), 0, 0)
          let sentAfterBusiness403 = false
          activeDiscourseClient.sendTopicTimingsWithResult = async () => {
            sentAfterBusiness403 = true
            return {
              ok: false,
              rateLimited: false,
              challengeRequired: false,
              retryAfterMs: 0,
              transientError: false,
              status: 404,
              unauthenticated: false,
            }
          }
          await TopicTimingsQueue.drain()
          assert.equal(sentAfterBusiness403, true, 'Non-challenge business HTTP 403 must not block subsequent healthy topic')
          assert.equal(TopicTimingsQueue.hasPending(), false, 'HTTP 404 must drop deleted topic timing batch')

          // locallyDeferred must requeue briefly without dropping or escalating verification blocks
          t += 20_000
          TopicTimingsQueue.consolidateBatch(779, 5000, new Map([[1, 5000]]), 0, 0)
          activeDiscourseClient.sendTopicTimingsWithResult = async () => ({
            ok: false,
            rateLimited: false,
            challengeRequired: false,
            locallyDeferred: true,
            retryAfterMs: 5000,
            transientError: false,
            status: 0,
            unauthenticated: false,
          })
          await TopicTimingsQueue.drain()
          assert.equal(TopicTimingsQueue.hasPending(), true, 'locallyDeferred must requeue instead of dropping')
          assert.equal(TopicTimingsQueue.getTimingBackoffRemainingMs(t), 0, 'locallyDeferred must not trigger 120s challenge backoff')

          // Core-confirmed transient CSRF 422 retries boundedly instead of permanent drop
          t += 20_000
          activeDiscourseClient.sendTopicTimingsWithResult = async () => ({
            ok: false,
            rateLimited: false,
            challengeRequired: false,
            retryAfterMs: 0,
            transientError: true,
            status: 422,
            unauthenticated: false,
          })
          await TopicTimingsQueue.drain()
          assert.equal(TopicTimingsQueue.hasPending(), true, 'Core-confirmed transient CSRF 422 must retry boundedly')
        } finally {
          Date.now = origNow
          activeDiscourseClient.sendTopicTimingsWithResult = origSend
          TopicTimingsQueue.clearPendingTimings()
        }

        // ArkWebApiBridge.noteVerifyPassed must NOT double-call challengeLoopDetector.noteVerifyPassed or reset cf_authority when Core host is registered
        const activeN = lib.NetworkPolicyEngine
        const host = lib.HarmonyLindoWebViewHost.shared()
        const prevRegistered = host.registered
        const origLoopNote = activeN.challengeLoopDetector.noteVerifyPassed
        let loopNoteCalls = 0
        activeN.challengeLoopDetector.noteVerifyPassed = (nowMs) => {
          loopNoteCalls += 1
          return origLoopNote.call(activeN.challengeLoopDetector, nowMs)
        }
        try {
          activeN.resetForTest()
          activeN.cfClearanceAuthority.noteVerifyRotated('cf_fresh_core_1', Date.now())
          host.registered = true
          await br.noteVerifyPassed(true)
          assert.equal(loopNoteCalls, 0, 'registered HarmonyLindoWebViewHost must not double-record noteVerifyPassed')
          host.registered = false
          await br.noteVerifyPassed(true)
          assert.equal(loopNoteCalls, 1, 'unregistered fallback still records noteVerifyPassed once')
        } finally {
          host.registered = prevRegistered
          activeN.challengeLoopDetector.noteVerifyPassed = origLoopNote
        }

        // Index silent vs autoReplaying lindo://verified + reading-sync-recovered media epoch + Composer forceRefresh + login cfClearanceAuthority hydration
        const { Index: VerifyIndex } = load('pages/Index')
        const toasts = []
        let loadFeedCalls = 0
        const verifyInvocations = []
        const origInvoke = lib.LindoDiscourseClient.invokeCoreAsync
        const origCfRotate = activeN.cfClearanceAuthority.noteVerifyRotated
        const rotatedCfs = []
        activeN.cfClearanceAuthority.noteVerifyRotated = (val) => {
          rotatedCfs.push(val)
          return true
        }
        try {
          lib.LindoDiscourseClient.invokeCoreAsync = async (cmd, args) => {
            if (cmd === 'site_verify') {
              verifyInvocations.push({ cmd, args })
              return { ok: true, data: false }
            }
            return { ok: true, data: {} }
          }
          const idx = Object.assign(new VerifyIndex(), {
            showWelcome: false,
            activeTab: 'home',
            topics: [],
            feedError: '',
            feedChallenge: false,
            feedLoading: false,
            feedRefreshing: false,
            mediaRecoveryEpochCounter: 0,
            lastCoreVerifyHandledAtMs: 0,
            resetAccountScopedState: noop,
            showToast: (m) => toasts.push(m),
            loadFeed: async () => { loadFeedCalls += 1 },
            refreshSessionAndInitialData: async () => {},
          })
          // 1) Silent verify pass: NO toast, NO foreground reload, DOES bump mediaRecoveryEpoch, 800ms auxiliary drain delay
          const origSetTimeout = global.setTimeout
          const auxDelays = []
          try {
            global.setTimeout = (fn, ms) => {
              if (ms === 800) {
                auxDelays.push(ms)
                return 9001
              }
              return origSetTimeout(fn, ms)
            }
            idx.handleCoreSiteVerifyPassed({ refreshBlocked: false, silent: true, autoReplaying: false })
            assert.equal(toasts.length, 0, 'silent verify pass must not show toast')
            assert.equal(loadFeedCalls, 0, 'silent verify pass must not force foreground reload')
            assert.equal(idx.mediaRecoveryEpochCounter, 1)

            // 2) Auto-replaying verify pass on non-error surface (topics=[] while initial fetch auto-replays): NO duplicate loadFeed!
            idx.handleCoreSiteVerifyPassed({ refreshBlocked: true, silent: false, autoReplaying: true })
            assert.deepEqual(toasts, ['安全确认已通过'])
            assert.equal(loadFeedCalls, 0, 'autoReplaying=true must not double-reload non-error surface')
            assert.equal(idx.mediaRecoveryEpochCounter, 2)
            assert.deepEqual(auxDelays, [800, 800], 'post-verify auxiliary drains must delay by 800ms')
          } finally {
            global.setTimeout = origSetTimeout
            if (idx.postVerifyAuxWakeTimerId >= 0) {
              clearTimeout(idx.postVerifyAuxWakeTimerId)
              idx.postVerifyAuxWakeTimerId = -1
            }
          }

          // 3) Composer verify button (`https://linux.do/challenge`, forceRefresh=true) forwards forceRefresh=true to site_verify
          idx.openWebModal('verify', '站点安全验证', 'https://linux.do/challenge', false, true)
          await tick()
          await tick()
          assert.equal(verifyInvocations.length, 1)
          assert.equal(verifyInvocations[0].args.forceRefresh, true)
          assert.equal(verifyInvocations[0].args.url, 'https://linux.do/challenge')

          // 4) finishWebModalLoginSucceeded extracts cf_clearance and hydrates CfClearanceAuthority before syncHostSessionAuth
          const origClearBackup = lib.SessionStore.clearPendingAddAccountBackupCookies
          lib.SessionStore.clearPendingAddAccountBackupCookies = async () => {}
          try {
            br.readCookies = () => '_t=login_tok_1; cf_clearance=cf_from_web_login'
            await idx.finishWebModalLoginSucceeded()
            assert.deepEqual(rotatedCfs, ['cf_from_web_login'])
          } finally {
            lib.SessionStore.clearPendingAddAccountBackupCookies = origClearBackup
          }
        } finally {
          lib.LindoDiscourseClient.invokeCoreAsync = origInvoke
          activeN.cfClearanceAuthority.noteVerifyRotated = origCfRotate
        }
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
          // Path 1: Untouched legacy default ('happy' + 'system', unmigrated) -> full reset to 'emblem_auto'
          const pref1 = makeMockPref({ app_icon_artwork_v1: 'happy', app_icon_bg_v1: 'system' })
          PreferenceBackend.pref = pref1
          const snap1 = PreferencesStore.loadPreferences()
          assert.equal(snap1.appIconArtwork, 'emblem_auto')
          assert.equal(snap1.appIconBg, 'system')
          assert.equal(pref1.kv.get('app_icon_v5_migrated_v1'), true)
          assert.equal(pref1.kv.get('app_icon_v5_full_reset_v1'), true)
          assert.equal(PreferencesStore.hasPendingDesktopIconReset(), true)

          // Path 1b: Earlier v5 beta or Brand v4 user ('lin_auto' + 'system', already v5_migrated) -> full reset once to 'emblem_auto'
          const pref1b = makeMockPref({
            app_icon_artwork_v1: 'lin_auto',
            app_icon_bg_v1: 'system',
            app_icon_v4_migrated_v1: true,
            app_icon_v5_migrated_v1: true,
          })
          PreferenceBackend.pref = pref1b
          const snap1b = PreferencesStore.loadPreferences()
          assert.equal(snap1b.appIconArtwork, 'emblem_auto')
          assert.equal(snap1b.appIconBg, 'system')
          assert.equal(pref1b.kv.get('app_icon_v5_full_reset_v1'), true)
          assert.equal(PreferencesStore.hasPendingDesktopIconReset(), true)

          // Path 1c: Upgrading user with prior custom icon ('wink' + 'amber', pre-full-reset) -> full reset once to 'emblem_auto'
          const pref3 = makeMockPref({ app_icon_artwork_v1: 'wink', app_icon_bg_v1: 'amber', app_icon_v5_migrated_v1: true })
          PreferenceBackend.pref = pref3
          const snap3 = PreferencesStore.loadPreferences()
          assert.equal(snap3.appIconArtwork, 'emblem_auto')
          assert.equal(snap3.appIconBg, 'system')
          assert.equal(pref3.kv.get('app_icon_v5_full_reset_v1'), true)
          assert.equal(PreferencesStore.hasPendingDesktopIconReset(), true)

          // Path 2: After full reset, user explicitly picks 'lin_auto' or 'wink'+'amber' -> persists normally and clears pending reset
          PreferenceBackend.pref = pref1
          PreferencesStore.saveAppIconArtwork('wink')
          PreferencesStore.saveAppIconBg('amber')
          assert.equal(PreferencesStore.hasPendingDesktopIconReset(), false)
          const snap2 = PreferencesStore.loadPreferences()
          assert.equal(snap2.appIconArtwork, 'wink')
          assert.equal(snap2.appIconBg, 'amber')
        } finally {
          PreferenceBackend.pref = prevPref
        }
      }

      // ProfileTabView 2-row badge strip budget respects 0-badge fallback, static non-overflow, earnedCount > 1, ~1-badge peek, and scroll fade states
      {
        const { ProfileTabView } = load('pages/ProfileTabView')
        const emptyPv = Object.assign(new ProfileTabView(), {
          windowWidthVp: 360,
          fontScale: 1.0,
          userBadges: [],
        })
        assert.deepEqual(emptyPv.badgePreviewTwoRows(), [[], [], true, false])
        assert.equal(emptyPv.shouldShowBadgeRightFade(), false)

        const fewBadges = [
          { id: 1, name: '新手', earnedCount: 1 },
          { id: 2, name: '活跃', earnedCount: 1 },
        ]
        const staticPv = Object.assign(new ProfileTabView(), {
          windowWidthVp: 360,
          fontScale: 1.0,
          userBadges: fewBadges,
        })
        const [sRow0, sRow1, sTotalInRow0, sOverflows] = staticPv.badgePreviewTwoRows()
        assert.equal(sOverflows, false, '2 short badges must fit statically without peek overflow')
        assert.equal(sTotalInRow0, true)
        assert.equal(sRow0.length, 2)
        assert.equal(sRow1.length, 0)
        assert.equal(staticPv.shouldShowBadgeRightFade(), false)

        const badges = Array.from({ length: 12 }, (_, idx) => ({
          id: idx + 1,
          name: idx % 2 === 0 ? ('社区长期活跃勋章' + String(idx + 1)) : ('Badge ' + String(idx + 1)),
          earnedCount: idx === 0 ? 15 : 1,
        }))
        let mockOffsetX = 0
        const pv = Object.assign(new ProfileTabView(), {
          windowWidthVp: 320,
          fontScale: 0.85,
          userBadges: badges,
          badgeStripScroller: { currentOffset: () => ({ xOffset: mockOffsetX, yOffset: 0 }) },
        })
        const picked = pv.badgePreviewStrip()
        const [row0, row1, totalInRow0, overflows] = pv.badgePreviewTwoRows()
        assert.equal(picked.length, badges.length, `expected all ${badges.length} badges across 2 scrollable rows, got ${picked.length}`)
        assert.equal(overflows, true, 'badgePreviewTwoRows must signal horizontal scroll overflow when badges exceed 2 static rows')
        assert.equal(totalInRow0, false, 'multi-row badges must keep total chip on row 1')
        assert.ok(row0.length >= 1 && row1.length >= 1)
        assert.ok(
          pv.estimateBadgeChipWidthVp('测试', 15) > pv.estimateBadgeChipWidthVp('测试', 1),
          'earnedCount > 1 must add width budget'
        )
        // Before area measurement, overflowing layout shows right fade; once measured, strictly tracks real scroll bounds
        assert.equal(pv.shouldShowBadgeRightFade(), true)
        pv.badgeStripViewportW = 300
        pv.badgeStripContentW = 420
        mockOffsetX = 0
        pv.syncBadgeStripFades()
        assert.equal(pv.badgeStripCanScrollLeft, false)
        assert.equal(pv.badgeStripCanScrollRight, true)
        assert.equal(pv.shouldShowBadgeRightFade(), true)
        mockOffsetX = 60
        pv.syncBadgeStripFades()
        assert.equal(pv.badgeStripCanScrollLeft, true)
        assert.equal(pv.badgeStripCanScrollRight, true)
        mockOffsetX = 120
        pv.syncBadgeStripFades()
        assert.equal(pv.badgeStripCanScrollLeft, true)
        assert.equal(pv.badgeStripCanScrollRight, false)
        assert.equal(pv.shouldShowBadgeRightFade(), false)
        // If real measured content fits within viewport despite conservative estimate, right fade must not get stuck
        pv.badgeStripContentW = 290
        mockOffsetX = 0
        pv.syncBadgeStripFades()
        assert.equal(pv.shouldShowBadgeRightFade(), false)
      }

      // HarmonyOS Android-parity Waves 1-4 behavioral contracts (prefs, tokens, FAB snap, VPN bypass, scrubber, plain-text export, table cell blocks, cursor ops, inline replies)
      {
        // 1. PreferencesStore Wave 2 full persistence round-trip + invalid normalization + startup sort resolution
        const { PreferenceBackend } = load('core/storage/PreferenceBackend')
        const { PreferencesStore } = load('core/storage/PreferencesStore')
        const { Index: StartupSortIndex } = load('pages/Index')
        const prevPref = PreferenceBackend.pref
        const kv = new Map()
        try {
          PreferenceBackend.pref = {
            getSync: (k, def) => (kv.has(k) ? kv.get(k) : def),
            putSync: (k, v) => { kv.set(k, v) },
            flushSync: () => {},
          }
          PreferencesStore.saveDefaultFeedSort('top')
          PreferencesStore.saveHideMascot(true)
          PreferencesStore.saveShowExactPostTime(true)
          PreferencesStore.saveCompactAdjacentReplyQuote(false)
          PreferencesStore.saveQuickImmersiveReader(true)
          PreferencesStore.saveDefaultImmersiveReader(true)
          PreferencesStore.saveFloatingRefreshButton(true)
          PreferencesStore.saveFloatingRefreshPosition(false, 0.35)
          PreferencesStore.saveVerticalFloorScrubber(false)
          PreferencesStore.saveOpenExternalLinksInAppTab(false)
          PreferencesStore.saveChatRich(false)
          const snap = PreferencesStore.loadPreferences()
          assert.equal(snap.defaultFeedSort, 'top')
          assert.equal(snap.hideMascot, true)
          assert.equal(snap.showExactPostTime, true)
          assert.equal(snap.compactAdjacentReplyQuote, false)
          assert.equal(snap.quickImmersiveReader, true)
          assert.equal(snap.defaultImmersiveReader, true)
          assert.equal(snap.floatingRefreshButton, true)
          assert.equal(snap.floatingRefreshOnRight, false)
          assert.ok(Math.abs(snap.floatingRefreshYRatio - 0.35) < 0.001)
          assert.equal(snap.verticalFloorScrubber, false)
          assert.equal(snap.openExternalLinksInAppTab, false)
          assert.equal(snap.chatRich, false)

          // Invalid defaultFeedSort falls back to 'latest'; out-of-range / NaN yRatio clamps cleanly
          PreferencesStore.saveDefaultFeedSort('invalid_sort')
          PreferencesStore.saveFloatingRefreshPosition(true, Number.NaN)
          const clampedNan = PreferencesStore.loadPreferences()
          assert.equal(clampedNan.defaultFeedSort, 'latest')
          assert.ok(clampedNan.floatingRefreshYRatio >= 0.08 && clampedNan.floatingRefreshYRatio <= 0.92)
          PreferencesStore.saveFloatingRefreshPosition(true, -5)
          assert.equal(PreferencesStore.loadPreferences().floatingRefreshYRatio, 0.08)
          PreferencesStore.saveFloatingRefreshPosition(true, 5)
          assert.equal(PreferencesStore.loadPreferences().floatingRefreshYRatio, 0.92)
        } finally {
          PreferenceBackend.pref = prevPref
        }
        const startupSortView = new StartupSortIndex()
        assert.equal(startupSortView.resolveStartupFeedSort('top', false), 'top')
        assert.equal(startupSortView.resolveStartupFeedSort('top', true), 'top')
        assert.equal(startupSortView.resolveStartupFeedSort('unread', false), 'latest')
        assert.equal(startupSortView.resolveStartupFeedSort('unread', true), 'unread')
        assert.equal(startupSortView.resolveStartupFeedSort('follow', false), 'latest')
        assert.equal(startupSortView.resolveStartupFeedSort('follow', true), 'follow')

        // 2. LinDoPalette dark onAccent sync + ImmersiveReader soft 'theme' paper tint
        const { buildLinDoPalette } = load('core/theme/LinDoPalette')
        const darkNord = buildLinDoPalette(true, 'WARM_ORANGE', false, 'nord')
        assert.equal(darkNord.onAccent, darkNord.canvas, 'dark onAccent must track preset canvas')
        const { applyImmersivePaperPalette } = load('ui/ReaderModeComponents')
        const lightBase = buildLinDoPalette(false, 'WARM_ORANGE', false, 'lindo_default')
        const themeLightImmersive = applyImmersivePaperPalette(lightBase, true, 'theme')
        assert.equal(themeLightImmersive.canvas, '#F3EFE6')
        const darkBase = buildLinDoPalette(true, 'WARM_ORANGE', false, 'lindo_default')
        const themeDarkImmersive = applyImmersivePaperPalette(darkBase, true, 'theme')
        assert.equal(themeDarkImmersive.canvas, '#15171A')

        // 3. FloatingRefreshButton snap & bounds math
        const {
          clampFloatingRefreshYRatio,
          resolveFloatingRefreshPosition,
          snapFloatingRefreshDrag,
        } = load('ui/FloatingRefreshButton')
        assert.equal(clampFloatingRefreshYRatio(-1), 0.08)
        assert.equal(clampFloatingRefreshYRatio(9), 0.92)
        const rightPos = resolveFloatingRefreshPosition(390, 844, 44, true, 0.5, 12, 12, 80, 120)
        assert.equal(rightPos.x, 334)
        const snapLeft = snapFloatingRefreshDrag(40, 200, 390, 844, 44, 12, 12, 80, 120)
        assert.equal(snapLeft.onRight, false)
        assert.ok(snapLeft.yRatio >= 0.08 && snapLeft.yRatio <= 0.92)
        const snapRight = snapFloatingRefreshDrag(300, 600, 390, 844, 44, 12, 12, 80, 120)
        assert.equal(snapRight.onRight, true)

        // 4. VpnBypassAssistantControls single-track Rust Core ug_vpn_bypass_resolve_route_state parity
        const { resolveHarmonyVpnBypassState } = load('ui/VpnBypassAssistantControls')
        assert.equal(
          resolveHarmonyVpnBypassState({ vpnActive: false, vpnLockdownYielded: false, mode: 'ech_force_direct', active: false, supported: true }),
          'NO_VPN'
        )
        assert.equal(
          resolveHarmonyVpnBypassState({ vpnActive: true, vpnLockdownYielded: false, mode: 'smart_auto', active: false, supported: true }),
          'PROXY_MODE'
        )
        assert.equal(
          resolveHarmonyVpnBypassState({ vpnActive: true, vpnLockdownYielded: false, mode: 'ech_force_direct', active: true, supported: true }),
          'BYPASSED'
        )
        assert.equal(
          resolveHarmonyVpnBypassState({ vpnActive: true, vpnLockdownYielded: false, mode: 'ech_force_direct', active: false, supported: true }),
          'BLOCKED'
        )
        // Core prioritizes vpnLockdownYielded -> BLOCKED even if active/mode lag behind; unsupported ECH -> NO_VPN
        assert.equal(
          resolveHarmonyVpnBypassState({ vpnActive: true, vpnLockdownYielded: true, mode: 'ech_force_direct', active: true, supported: true }),
          'BLOCKED'
        )
        assert.equal(
          resolveHarmonyVpnBypassState({ vpnActive: true, vpnLockdownYielded: false, mode: 'ech_force_direct', active: false, supported: false }),
          'NO_VPN'
        )

        // 5. VerticalFloorScrubber fraction/floor monotonicity, extreme boundaries & LD-200 750ms release-hold state machine
        const {
          verticalScrubberFractionForFloor,
          floorForVerticalScrubberFraction,
          EdgeVerticalFloorScrubber,
          TopicVerticalGlassFloorRail,
        } = load('ui/VerticalFloorScrubber')
        assert.equal(verticalScrubberFractionForFloor(1, 100), 0)
        assert.equal(verticalScrubberFractionForFloor(100, 100), 1)
        assert.equal(verticalScrubberFractionForFloor(1, 1), 0)
        assert.equal(verticalScrubberFractionForFloor(5, 0), 0)
        assert.equal(verticalScrubberFractionForFloor(-3, 100), 0)
        assert.equal(verticalScrubberFractionForFloor(999, 100), 1)
        assert.equal(floorForVerticalScrubberFraction(0, 100), 1)
        assert.equal(floorForVerticalScrubberFraction(1, 100), 100)
        assert.equal(floorForVerticalScrubberFraction(0.5, 101), 51)
        assert.equal(floorForVerticalScrubberFraction(0.5, 1), 1)
        assert.equal(floorForVerticalScrubberFraction(0.5, 0), 1)
        assert.equal(floorForVerticalScrubberFraction(-0.5, 100), 1)
        assert.equal(floorForVerticalScrubberFraction(1.5, 100), 100)
        assert.equal(floorForVerticalScrubberFraction(Number.NaN, 100), 1)

        const scrubber = Object.assign(new EdgeVerticalFloorScrubber(), {
          totalFloors: 100,
          currentFloor: 1,
          pendingReleaseFloor: 50,
        })
        assert.equal(scrubber.displayedFloor(), 50, 'LD-200: release hold must pin thumb at target floor while list scrolls')
        scrubber.currentFloor = 10
        scrubber.onCurrentFloorChanged()
        assert.equal(scrubber.pendingReleaseFloor, 50, 'must stay pinned when currentFloor > 2 away')
        scrubber.currentFloor = 49
        scrubber.onCurrentFloorChanged()
        assert.equal(scrubber.pendingReleaseFloor, 0, 'must release hold once currentFloor converges within +-2 floors')
        assert.equal(scrubber.displayedFloor(), 49)

        const rail = Object.assign(new TopicVerticalGlassFloorRail(), { lastFloor: 80 })
        rail.inputText = 'abc'
        assert.equal(rail.parsedTypedFloor(), 0)
        rail.inputText = '0'
        assert.equal(rail.parsedTypedFloor(), 0)
        rail.inputText = '999'
        assert.equal(rail.parsedTypedFloor(), 80)
        rail.inputText = '42'
        assert.equal(rail.parsedTypedFloor(), 42)

        // 6. TopicExportEngine.cookedHtmlToPlainText + DiscourseRichParser nested table cell blocks & gallery extraction
        const { TopicExportEngine } = load('core/export/TopicExportEngine')
        const plainOut = TopicExportEngine.cookedHtmlToPlainText(
          '<h2>标题</h2><p>Hello <strong>world</strong></p><ul><li>一</li><li>二</li></ul>' +
          '<ol start="5"><li>五</li><li>六</li></ol>' +
          '<pre><code class="lang-ts">const x = 1;</code></pre>' +
          '<blockquote><p>引用正文</p></blockquote>' +
          '<div class="poll" data-poll-name="poll"><div class="poll-title">选方案</div><ul><li data-poll-option-id="1">方案A</li></ul></div>'
        )
        assert.ok(plainOut.includes('标题') && plainOut.includes('Hello world') && !plainOut.includes('**'))
        assert.ok(plainOut.includes('- 一') && plainOut.includes('- 二'))
        assert.ok(plainOut.includes('5. 五') && plainOut.includes('6. 六'), 'ordered list must preserve start offset')
        assert.ok(plainOut.includes('const x = 1;'))
        assert.ok(plainOut.includes('引用正文'))
        assert.ok(plainOut.includes('投票') && plainOut.includes('方案A'))
        assert.equal(TopicExportEngine.cookedHtmlToPlainText(''), '')

        const { parseDiscourseCooked, extractAllGalleryImages } = load('core/render/DiscourseRichParser')
        const tblBlocks = parseDiscourseCooked(
          '<table><tr><th><p>列A</p></th><th>纯文本头</th></tr>' +
          '<tr><td><p>第一段</p><ul><li>条目1</li></ul><img src="/uploads/default/tbl.png"></td><td>普通单元格</td></tr></table>'
        )
        assert.equal(tblBlocks.length, 1)
        assert.equal(tblBlocks[0].kind, 'table')
        assert.ok(tblBlocks[0].tableHeaderBlocks.length === 2 && tblBlocks[0].tableHeaderBlocks[0].length >= 1)
        assert.equal(tblBlocks[0].tableHeaderBlocks[1].length, 0)
        assert.ok(tblBlocks[0].tableRowsBlocks.length === 1 && tblBlocks[0].tableRowsBlocks[0][0].length >= 2)
        assert.equal(tblBlocks[0].tableRowsBlocks[0][0][0].kind, 'paragraph')
        assert.equal(tblBlocks[0].tableRowsBlocks[0][0][1].kind, 'list')
        assert.equal(tblBlocks[0].tableRowsBlocks[0][1].length, 0, 'plain text cell must stay empty block array')
        const tableGallery = extractAllGalleryImages(tblBlocks)
        assert.ok(
          tableGallery.some((im) => im.resolvedFullUrl().includes('/uploads/default/tbl.png')),
          'extractAllGalleryImages must include images nested inside table cell blocks'
        )

        // 7. ComposerTextOps cursor-aware wrap, unwrap, line prefix, leading newline, blank lines, surrogate pairs & block insertion
        const {
          wrapSelectionText,
          toggleLinePrefixText,
          insertAtCursorText,
        } = load('core/compose/ComposerTextOps')
        const wrapped = wrapSelectionText('hello world', 6, 11, '**', '**', '加粗')
        assert.equal(wrapped.text, 'hello **world**')
        assert.equal(wrapped.selectionStart, 8)
        assert.equal(wrapped.selectionEnd, 13)
        const unwrapped = wrapSelectionText(wrapped.text, wrapped.selectionStart, wrapped.selectionEnd, '**', '**', '加粗')
        assert.equal(unwrapped.text, 'hello world')
        assert.equal(unwrapped.selectionStart, 6)
        assert.equal(unwrapped.selectionEnd, 11)
        // Reversed selection & empty cursor placeholder selection
        const revWrapped = wrapSelectionText('hello world', 11, 6, '*', '*', '斜体')
        assert.equal(revWrapped.text, 'hello *world*')
        const placeholderWrap = wrapSelectionText('hi ', 3, 3, '**', '**', '粗体')
        assert.equal(placeholderWrap.text, 'hi **粗体**')
        assert.equal(placeholderWrap.selectionStart, 5)
        assert.equal(placeholderWrap.selectionEnd, 7)
        // Uninitialized (-1, -1) and NaN clamp to end
        const uninitWrap = wrapSelectionText('abc', -1, -1, '`', '`', 'code')
        assert.equal(uninitWrap.text, 'abc`code`')
        const nanWrap = wrapSelectionText('abc', Number.NaN, Number.NaN, '`', '`', 'code')
        assert.equal(nanWrap.text, 'abc`code`')
        // UTF-16 surrogate pair emoji safety (split index 1 inside '😀' aligns back to 0)
        const emojiWrap = insertAtCursorText('😀ok', 1, 1, 'X', false)
        assert.equal(emojiWrap.text, 'X😀ok')
        // Leading newline at cursor (0,0) must not corrupt text or duplicate newline
        const leadingNlQuote = toggleLinePrefixText('\nhello', 0, 0, '> ')
        assert.equal(leadingNlQuote.text, '> \nhello')
        // Multi-line quote skips blank lines when checking/toggling
        const quoted = toggleLinePrefixText('line1\n\nline2', 0, 12, '> ')
        assert.equal(quoted.text, '> line1\n\n> line2')
        const unquoted = toggleLinePrefixText(quoted.text, 0, quoted.text.length, '> ')
        assert.equal(unquoted.text, 'line1\n\nline2')
        // Mid-document inline insert, selection replacement & block insert
        const midInsert = insertAtCursorText('AB', 1, 1, 'X', false)
        assert.equal(midInsert.text, 'A XB')
        const selReplace = insertAtCursorText('hello world', 6, 11, 'lindo', false)
        assert.equal(selReplace.text, 'hello lindo')
        const blockMid = insertAtCursorText('first\nsecond', 5, 5, '```ts\n1\n```', true)
        assert.equal(blockMid.text, 'first\n\n```ts\n1\n```\n\nsecond')

        // 8. InlineReplyHelpers exact timestamp & image preview extraction (lazy src=""/data: -> data-src, dedup, limit, avatar filter)
        const { formatExactPostTime, extractInlineReplyImageUrls } = load('ui/InlineReplyHelpers')
        assert.match(formatExactPostTime('2026-12-26T08:05:00.000Z'), /^\d{4}\/\d{2}\/\d{2} \d{2}:\d{2}$/)
        assert.equal(formatExactPostTime(''), '')
        assert.equal(formatExactPostTime('not-a-date'), 'not-a-date')
        const replyImgs = extractInlineReplyImageUrls(
          '<img class="emoji" src="/images/emoji/twemoji/smile.png">' +
          '<img src="/user_avatar/linux.do/u/48/1.png">' +
          '<img src="" data-src="/uploads/default/lazy1.png">' +
          '<img src="data:image/gif;base64,R0lGODlhAQABAAAAACw=" data-src="/uploads/default/lazy2.png">' +
          '<img src="/uploads/default/lazy1.png">' +
          '<img src="https://cdn.example/b.jpg">' +
          '<img src="https://cdn.example/c.jpg">',
          3
        )
        assert.deepEqual(replyImgs, [
          'https://linux.do/uploads/default/lazy1.png',
          'https://linux.do/uploads/default/lazy2.png',
          'https://cdn.example/b.jpg',
        ])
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

      // 9. Local OS notification bridge (live Rust Core), Messages scroll-to-latest across all 3 subtabs, and Chat avatar -> shared user card
      {
        const { HarmonyLocalNotificationBridge } = load('core/notify/HarmonyLocalNotificationBridge')
        const scope = 'harmony_test_local_notify'
        const delivered = []
        const badgeClears = []
        HarmonyLocalNotificationBridge.reset(scope)
        HarmonyLocalNotificationBridge.setCustomDeliverHook((title, body, routeTab) => {
          delivered.push({ title, body, routeTab })
        })
        HarmonyLocalNotificationBridge.setCustomBadgeClearHook((badgeCount, clearAll, clearSlots) => {
          badgeClears.push({ badgeCount, clearAll, clearSlots })
        })
        try {
          // Cold start baseline never spams
          const seed = HarmonyLocalNotificationBridge.evaluateAndDeliver({
            scope,
            owner: 'jedilus',
            notifications: 2,
            privateMessages: 1,
            chatUnread: 1,
            appInForeground: true,
            activeSurface: 'other',
            latestNotificationId: 500,
            latestActor: 'alice',
            latestTitle: '历史通知',
            nowMs: 2_000_000,
          })
          assert.equal(seed.shouldNotify, false)
          assert.equal(seed.reason, 'baseline_seeded')
          assert.equal(seed.badgeCount, 4)
          assert.equal(delivered.length, 0)
          assert.equal(badgeClears[badgeClears.length - 1].badgeCount, 4)

          // New notification while on Home delivers rich copy routed to notifications
          const inc = HarmonyLocalNotificationBridge.evaluateAndDeliver({
            scope,
            owner: 'jedilus',
            notifications: 3,
            privateMessages: 1,
            chatUnread: 1,
            appInForeground: true,
            activeSurface: 'other',
            latestNotificationId: 501,
            latestActor: 'bob',
            latestTitle: '回复了你的话题',
            nowMs: 2_010_000,
          })
          assert.equal(inc.shouldNotify, true)
          assert.equal(inc.routeTab, 'notifications')
          assert.equal(delivered.length, 1)
          assert.ok(delivered[0].body.includes('@bob'))

          // Foreground active surface suppresses notification alerts AND clears notifications slot, while chat arrival still alerts
          const sup = HarmonyLocalNotificationBridge.evaluateAndDeliver({
            scope,
            owner: 'jedilus',
            notifications: 4,
            privateMessages: 1,
            chatUnread: 1,
            appInForeground: true,
            activeSurface: 'messages_notifications',
            latestNotificationId: 502,
            nowMs: 2_020_000,
          })
          assert.equal(sup.shouldNotify, false)
          assert.equal(sup.reason, 'active_surface_suppressed')
          assert.ok(sup.clearDeliveredSlots.includes('notifications'))

          const chatAlert = HarmonyLocalNotificationBridge.evaluateAndDeliver({
            scope,
            owner: 'jedilus',
            notifications: 4,
            privateMessages: 1,
            chatUnread: 2,
            appInForeground: true,
            activeSurface: 'messages_notifications',
            nowMs: 2_030_000,
          })
          assert.equal(chatAlert.shouldNotify, true)
          assert.equal(chatAlert.routeTab, 'chat')
          assert.equal(delivered.length, 2)

          // Reading all messages clears launcher app icon badge to 0 and cancels all delivered notifications
          const cleared = HarmonyLocalNotificationBridge.evaluateAndDeliver({
            scope,
            owner: 'jedilus',
            notifications: 0,
            privateMessages: 0,
            chatUnread: 0,
            appInForeground: true,
            activeSurface: 'messages_notifications',
            latestNotificationId: 0,
            nowMs: 2_040_000,
          })
          assert.equal(cleared.badgeCount, 0)
          assert.equal(cleared.clearAllDelivered, true)
          const lastSync = badgeClears[badgeClears.length - 1]
          assert.equal(lastSync.badgeCount, 0)
          assert.equal(lastSync.clearAll, true)

          // Route signal encoding/parsing round-trips cleanly
          const sig = HarmonyLocalNotificationBridge.encodePendingRouteSignal('PM', 123456)
          assert.equal(HarmonyLocalNotificationBridge.parsePendingRouteSignal(sig), 'pm')
          assert.equal(HarmonyLocalNotificationBridge.parsePendingRouteSignal(''), null)
        } finally {
          HarmonyLocalNotificationBridge.setCustomDeliverHook(null)
          HarmonyLocalNotificationBridge.setCustomBadgeClearHook(null)
          HarmonyLocalNotificationBridge.reset(scope)
        }

        // MessagesTabView subtab switching always snaps notifications / PM / chat back to index 0
        const { MessagesTabView } = load('pages/MessagesTabView')
        let notifScrolled = 0
        let pmScrolled = 0
        const mv = Object.assign(new MessagesTabView(), {
          isLoggedIn: true,
          subTab: 'notifications',
          pmInitialized: true,
          notifFirstVisibleIdx: 12,
          pmFirstVisibleIdx: 8,
          localChatTopSignal: 0,
          notifListScroller: { scrollToIndex: (idx) => { if (idx === 0) notifScrolled += 1 } },
          pmListScroller: { scrollToIndex: (idx) => { if (idx === 0) pmScrolled += 1 } },
          onSelectSubTab: () => {},
          onNotificationPosition: () => {},
        })
        mv.switchToSubTab('notifications')
        assert.equal(notifScrolled, 1)
        assert.equal(mv.notifFirstVisibleIdx, 0)
        mv.switchToSubTab('pm')
        assert.equal(pmScrolled, 1)
        assert.equal(mv.pmFirstVisibleIdx, 0)
        mv.switchToSubTab('chat')
        assert.equal(mv.localChatTopSignal, 1)

        // ChatPanelOverlay avatar tap -> shared user card with hideChatAction=true for DM peer, false in group channels; directoryTopSignal snaps scroller to 0
        const { ChatPanelOverlay } = load('components/ChatPanelOverlay')
        const inspected = []
        let dirScrolled = 0
        const chatOv = Object.assign(new ChatPanelOverlay(), {
          disposed: false,
          activeChannelId: 10,
          channels: [
            { id: 10, title: 'Alice', direct: true, peer: 'alice', avatar: '' },
            { id: 20, title: '大厅频道', direct: false, peer: '', avatar: '' },
          ],
          directoryListScroller: { scrollToIndex: (idx) => { if (idx === 0) dirScrolled += 1 } },
          onInspectUser: (u, hideChat) => inspected.push({ u, hideChat }),
        })
        chatOv.inspectChatUser('alice')
        assert.deepEqual(inspected[inspected.length - 1], { u: 'alice', hideChat: true })
        chatOv.activeChannelId = 20
        chatOv.inspectChatUser('bob')
        assert.deepEqual(inspected[inspected.length - 1], { u: 'bob', hideChat: false })
        chatOv.activeChannelId = 0
        chatOv.onDirectoryTopSignalChanged()
        assert.equal(dirScrolled, 1)

        // Index.onPendingOpenMessagesTabChanged & Index.evaluateLocalMessageNotifications behavioral wiring
        const { Index: NotifIndex } = load('pages/Index')
        const ChatRuntimeStore = lib.ChatRuntimeStore || load('core/network/DirectChatUnread').ChatRuntimeStore
        const prevChatOwner = ChatRuntimeStore.getOwner()
        const prevChatSnapAt = ChatRuntimeStore.lastSnapshotAtMs
        const deliveredFromIndex = []
        let resumedCount = 0
        HarmonyLocalNotificationBridge.reset('harmony')
        HarmonyLocalNotificationBridge.setCustomDeliverHook((title, body, routeTab) => {
          deliveredFromIndex.push({ title, body, routeTab })
        })
        try {
          ChatRuntimeStore.ensureOwner('jedilus')
          ChatRuntimeStore.lastSnapshotAtMs = 0
          const idxView = Object.assign(new NotifIndex(), {
            currentUser: { username: 'jedilus', effectiveUnreadCount: 3, unreadPrivateMessages: 1 },
            homeReadyForSession: true,
            appInForeground: true,
            activeTab: 'home',
            messagesSubTab: 'notifications',
            showNativeChatPanel: true,
            nativeChatChannelId: 10,
            showGlobalSearch: true,
            searchSessionMounted: true,
            showPinnedTopicsSheet: true,
            communityDirectoryMode: 'apps',
            inspectUsername: 'alice',
            inspectUserHideChatAction: true,
            chatUnreadCount: 0,
            notifications: [
              { id: 800, notificationType: 6, read: false, actorUsername: 'pm_user', fancyTitle: 'PM', displayExcerpt: '' },
              { id: 801, notificationType: 2, read: false, actorUsername: 'neo', fancyTitle: '帖子A', displayExcerpt: '' },
            ],
            pendingOpenMessagesTab: HarmonyLocalNotificationBridge.encodePendingRouteSignal('pm', 9999),
            resumeMessages: () => { resumedCount += 1 },
          })
          // 1. Cold seed via evaluateLocalMessageNotifications while chat snapshot not ready yet -> silent seed
          idxView.evaluateLocalMessageNotifications()
          assert.equal(deliveredFromIndex.length, 0)
          // 2. Chat snapshot finishes with 2 historical unreads -> silent chat seed (NO cold-start spam!)
          ChatRuntimeStore.lastSnapshotAtMs = 12345
          idxView.chatUnreadCount = 2
          idxView.evaluateLocalMessageNotifications()
          assert.equal(deliveredFromIndex.length, 0)
          // 3. New chat message arrives (2 -> 3) while not on chat -> triggers local OS notification routed to chat
          idxView.showNativeChatPanel = false
          idxView.chatUnreadCount = 3
          idxView.evaluateLocalMessageNotifications()
          assert.equal(deliveredFromIndex.length, 1)
          assert.equal(deliveredFromIndex[0].routeTab, 'chat')
          // 4. Tapping OS notification dismisses covering overlays & routes straight to messages/pm
          idxView.showNativeChatPanel = true
          idxView.onPendingOpenMessagesTabChanged()
          assert.equal(idxView.pendingOpenMessagesTab, '')
          assert.equal(idxView.showNativeChatPanel, false)
          assert.equal(idxView.showGlobalSearch, false)
          assert.equal(idxView.showPinnedTopicsSheet, false)
          assert.equal(idxView.communityDirectoryMode, 'none')
          assert.equal(idxView.inspectUsername, '')
          assert.equal(idxView.activeTab, 'messages')
          assert.equal(idxView.messagesSubTab, 'pm')
          assert.equal(resumedCount, 1)
          // 5. Opening user card from non-chat clears hideChatAction
          idxView.openInspectUserCard('alice', true)
          assert.equal(idxView.inspectUserHideChatAction, true)
          idxView.openInspectUserCard('bob', false)
          assert.equal(idxView.inspectUserHideChatAction, false)
        } finally {
          HarmonyLocalNotificationBridge.setCustomDeliverHook(null)
          HarmonyLocalNotificationBridge.reset('harmony')
          ChatRuntimeStore.ensureOwner(prevChatOwner)
          ChatRuntimeStore.lastSnapshotAtMs = prevChatSnapAt
        }
      }

      // 10. MessageBus /notification/{uid} lindoSuppressedEcho cursor progression + suppressed callback & Index 8,000ms refreshUnreadNotificationsQuietly throttle
      {
        const { HarmonyMessageBusClient } = load('core/network/HarmonyMessageBusClient')
        HarmonyMessageBusClient.shared().resetForSession()
        const mb = new HarmonyMessageBusClient()
        let notifEvents = 0
        let chatEvents = 0
        const pollPayloads = []
        const dispatchedChannels = []
        const prevInvoke = lib.LindoDiscourseClient.invokeCoreAsync
        const origSetTimeout = global.setTimeout
        const origClearTimeout = global.clearTimeout
        const scheduledTimers = []
        try {
          global.setTimeout = (fn, ms) => {
            const entry = { id: scheduledTimers.length + 7000, fn, ms, cleared: false }
            scheduledTimers.push(entry)
            return entry.id
          }
          global.clearTimeout = (id) => {
            const hit = scheduledTimers.find((t) => t.id === id)
            if (hit) hit.cleared = true
          }
          lib.LindoDiscourseClient.invokeCoreAsync = async (cmd, args) => {
            assert.equal(cmd, 'discourse_call')
            assert.equal(args.op, 'poll_message_bus')
            dispatchedChannels.push({ ...args.params.channels })
            const next = pollPayloads.shift() || { ok: true, data: { liveConfirmed: true, messages: [], nextDelayMs: 3000 } }
            return next
          }

          mb.bindCallbacks({
            onNotificationEvent: () => { notifEvents += 1 },
            onChatEvent: () => { chatEvents += 1 },
            canPollNow: () => true,
          })
          mb.syncAccount(42, true)
          assert.equal(mb.getCursorForChannel('/notification/42'), -1)

          const runNextScheduledPoll = async () => {
            const timer = scheduledTimers.find((t) => !t.cleared && !t.ran)
            assert.ok(timer, 'expected scheduled MessageBus poll timer')
            timer.ran = true
            timer.fn()
            await tick()
            await tick()
          }

          // Poll 1: self-echo /notification/42 tagged lindoSuppressedEcho=true -> cursor advances to 105, callback NOT fired
          pollPayloads.push({
            ok: true,
            data: {
              liveConfirmed: true,
              nextDelayMs: 1500,
              messages: [
                { channel: '/notification/42', message_id: 105, lindoSuppressedEcho: true, data: { unread_notifications: 0 } },
              ],
            },
          })
          await runNextScheduledPoll()
          assert.equal(mb.getCursorForChannel('/notification/42'), 105, 'cursor MUST advance even when lindoSuppressedEcho=true')
          assert.equal(notifEvents, 0, 'lindoSuppressedEcho=true MUST suppress onNotificationEvent callback')

          // Poll 2: outgoing request carries advanced cursor 105; actionable /notification/42 (lindoSuppressedEcho omitted/false) fires callback
          pollPayloads.push({
            ok: true,
            data: {
              liveConfirmed: true,
              nextDelayMs: 1500,
              messages: [
                { channel: '/notification/42', message_id: 106, lindoSuppressedEcho: false, data: { unread_notifications: 1 } },
              ],
            },
          })
          await runNextScheduledPoll()
          assert.equal(dispatchedChannels[1]['/notification/42'], 105, 'next poll must send advanced cursor 105')
          assert.equal(mb.getCursorForChannel('/notification/42'), 106)
          assert.equal(notifEvents, 1, 'actionable /notification/42 push must invoke onNotificationEvent')

          // Poll 3: mixed batch with suppressed notification echo + chat event -> both cursors advance, only chat callback fires
          pollPayloads.push({
            ok: true,
            data: {
              liveConfirmed: true,
              nextDelayMs: 1500,
              messages: [
                { channel: '/notification/42', message_id: 107, lindoSuppressedEcho: true },
                { channel: '/chat/user-tracking-state/42', message_id: 88 },
              ],
            },
          })
          await runNextScheduledPoll()
          assert.equal(mb.getCursorForChannel('/notification/42'), 107)
          assert.equal(mb.getCursorForChannel('/chat/user-tracking-state/42'), 88)
          assert.equal(notifEvents, 1, 'suppressed notification echo in mixed batch must not fire onNotificationEvent')
          assert.equal(chatEvents, 1, 'chat event in mixed batch must still fire onChatEvent')
          mb.resetForSession()
          assert.equal(mb.getCursorForChannel('/notification/42'), -1)
        } finally {
          global.setTimeout = origSetTimeout
          global.clearTimeout = origClearTimeout
          lib.LindoDiscourseClient.invokeCoreAsync = prevInvoke
        }

        // Index.refreshUnreadNotificationsQuietly 8,000ms minimum interval guard + session reset
        const activeDC = lib.DiscourseClient
        const { Index: ThrottleIndex } = load('pages/Index')
        const origDateNow = Date.now
        const origFetchNotifs = activeDC.fetchNotificationsPage
        const origDeferred = activeDC.isDirectChatSnapshotLocallyDeferred
        let fakeNow = 100_000
        let quietNotifFetchCalls = 0
        try {
          Date.now = () => fakeNow
          activeDC.isDirectChatSnapshotLocallyDeferred = () => false
          activeDC.fetchNotificationsPage = async (_url, quiet) => {
            assert.equal(quiet, true)
            quietNotifFetchCalls += 1
            return { ok: true, data: { items: [], nextPageUrl: '' }, errorMessage: '', challengeRequired: false }
          }
          const idx = Object.assign(new ThrottleIndex(), {
            currentUser: { id: 42, username: 'jedilus' },
            accountSessionSeq: 1,
            notifRequestSeq: 0,
            notifPollInFlight: false,
            notificationsLoading: false,
            notificationsLoadingMore: false,
            notifPollNextAllowedMs: 0,
            lastNotifPollMs: 0,
            localReadFloors: new Map(),
            mergeQuietNotificationsPageZero: noop,
            reconcileUnreadFromNotifications: noop,
          })
          // 1st call from cold state (lastNotifPollMs=0) proceeds immediately
          idx.refreshUnreadNotificationsQuietly()
          await tick()
          await tick()
          assert.equal(quietNotifFetchCalls, 1)
          assert.equal(idx.lastNotifPollMs, 100_000)

          // Rapid ping-pong calls at +1.5s, +3s, and +7,999ms are strictly throttled
          for (const delta of [1500, 3000, 7999]) {
            fakeNow = 100_000 + delta
            idx.refreshUnreadNotificationsQuietly()
            await tick()
            assert.equal(quietNotifFetchCalls, 1, `poll at +${delta}ms must be blocked by 8,000ms guard`)
            assert.equal(idx.lastNotifPollMs, 100_000)
          }

          // At +8,000ms guard opens and updates lastNotifPollMs
          fakeNow = 108_000
          idx.refreshUnreadNotificationsQuietly()
          await tick()
          await tick()
          assert.equal(quietNotifFetchCalls, 2)
          assert.equal(idx.lastNotifPollMs, 108_000)

          // Session change resets lastNotifPollMs=0 so new account's initial poll is not throttled by prior session
          idx.resetAccountScopedState(false)
          assert.equal(idx.lastNotifPollMs, 0)
          idx.currentUser = { id: 99, username: 'bob' }
          fakeNow = 109_000
          idx.refreshUnreadNotificationsQuietly()
          await tick()
          await tick()
          assert.equal(quietNotifFetchCalls, 3)
          assert.equal(idx.lastNotifPollMs, 109_000)
        } finally {
          Date.now = origDateNow
          activeDC.fetchNotificationsPage = origFetchNotifs
          activeDC.isDirectChatSnapshotLocallyDeferred = origDeferred
        }
      }

      // 11. Two-Tier Motion Contract (LinDoLoadingIndicator / LinDoMascot / LinDoWaveDots / LinearPulseLoadingFooter) & ProfileTabView 我的帖子 parity
      {
        const { buildLinDoPalette } = load('core/theme/LinDoPalette')
        const {
          LinDoMascot,
          LinDoWaveDots,
          LinDoLoadingIndicator,
          LinearPulseLoadingFooter,
        } = load('ui/LinDoMascot')
        const standardPalette = buildLinDoPalette(false, 'WARM_ORANGE', false, 'lindo_default')
        const lightweightPalette = buildLinDoPalette(false, 'WARM_ORANGE', true, 'lindo_default')
        assert.equal(standardPalette.isLightweight, false)
        assert.equal(lightweightPalette.isLightweight, true)

        // Default user heavy-effects switch is OFF (enableAnimations === false):
        // functional loading indicators MUST still animate whenever !palette.isLightweight!
        const indicatorDefault = Object.assign(new LinDoLoadingIndicator(), {
          palette: standardPalette,
          enableAnimations: false,
        })
        assert.equal(indicatorDefault.shouldAnimateLoading(), true, 'LinDoLoadingIndicator must animate even when enableAnimations=false')
        const indicatorLite = Object.assign(new LinDoLoadingIndicator(), {
          palette: lightweightPalette,
          enableAnimations: true,
        })
        assert.equal(indicatorLite.shouldAnimateLoading(), false, 'LinDoLoadingIndicator must stay static in lightweight theme')

        const origSetTimeout = global.setTimeout
        const origClearTimeout = global.clearTimeout
        const pendingMotionTimers = []
        try {
          global.setTimeout = (fn, ms) => {
            const t = { id: pendingMotionTimers.length + 8100, fn, ms, cleared: false }
            pendingMotionTimers.push(t)
            return t.id
          }
          global.clearTimeout = (id) => {
            const hit = pendingMotionTimers.find((t) => t.id === id)
            if (hit) hit.cleared = true
          }

          let mascotAnimCalls = 0
          const mascotLoading = Object.assign(new LinDoMascot(), {
            lightweight: false,
            isLightweight: false,
            state: 'loading',
            animate: true,
            enableAnimations: false,
            isMounted: true,
            getUIContext: () => ({ animateTo: (_p, fn) => { mascotAnimCalls += 1; fn() } }),
          })
          assert.equal(mascotLoading.shouldAnimate(), true, 'active loading LinDoMascot must animate when enableAnimations=false')
          mascotLoading.scheduleMotionStart()
          pendingMotionTimers.filter((t) => !t.cleared && !t.ran).forEach((t) => { t.ran = true; t.fn() })
          assert.equal(mascotLoading.orbitAngle, 360)
          assert.equal(mascotLoading.pulseHigh, false)
          assert.ok(mascotAnimCalls >= 2)

          // Resting empty mascot never animates
          const mascotEmpty = Object.assign(new LinDoMascot(), {
            lightweight: false,
            isLightweight: false,
            state: 'empty',
            animate: true,
            enableAnimations: true,
          })
          assert.equal(mascotEmpty.shouldAnimate(), false)

          // Lightweight mascot never animates
          const mascotLite = Object.assign(new LinDoMascot(), {
            lightweight: false,
            isLightweight: true,
            state: 'loading',
            animate: true,
            enableAnimations: true,
          })
          assert.equal(mascotLite.shouldAnimate(), false)

          // LinDoWaveDots animates with enableAnimations=false under standard palette, freezes under lightweight
          let waveAnimCalls = 0
          const waveStandard = Object.assign(new LinDoWaveDots(), {
            lightweight: false,
            isLightweight: false,
            enableAnimations: false,
            isMounted: true,
            getUIContext: () => ({ animateTo: (_p, fn) => { waveAnimCalls += 1; fn() } }),
          })
          assert.equal(waveStandard.shouldAnimate(), true, 'LinDoWaveDots must animate when enableAnimations=false')
          waveStandard.applyInitialPhase()
          assert.deepEqual([waveStandard.phase0, waveStandard.phase1, waveStandard.phase2], [0, 0, 0])
          waveStandard.scheduleMotionStart()
          pendingMotionTimers.filter((t) => !t.cleared && !t.ran).forEach((t) => { t.ran = true; t.fn() })
          assert.deepEqual([waveStandard.phase0, waveStandard.phase1, waveStandard.phase2], [1, 1, 1])
          assert.equal(waveAnimCalls, 3)

          const waveLite = Object.assign(new LinDoWaveDots(), {
            lightweight: false,
            isLightweight: true,
            enableAnimations: true,
          })
          assert.equal(waveLite.shouldAnimate(), false)
          waveLite.applyInitialPhase()
          assert.deepEqual([waveLite.phase0, waveLite.phase1, waveLite.phase2], [0.5, 0.5, 0.5])

          // LinearPulseLoadingFooter tail refresh spin animates when enableAnimations=false & !isLightweight
          const footer = Object.assign(new LinearPulseLoadingFooter(), {
            palette: standardPalette,
            enableAnimations: false,
            isRefreshingAtEnd: true,
            isSpinMounted: true,
            getUIContext: () => ({ animateTo: (_p, fn) => fn() }),
          })
          footer.scheduleTailSpin()
          pendingMotionTimers.filter((t) => !t.cleared && !t.ran).forEach((t) => { t.ran = true; t.fn() })
          assert.equal(footer.tailSpinAngle, 360)
        } finally {
          global.setTimeout = origSetTimeout
          global.clearTimeout = origClearTimeout
        }

        // ProfileTabView 我的帖子 vs 我的动态 / 我的收藏 parity: switching into 我的帖子 immediately clears stale 我的动态 rows & sets activityLoading=true
        const activeProfileDC = lib.DiscourseClient
        const { ProfileTabView } = load('pages/ProfileTabView')
        const origFetchActions = activeProfileDC.fetchUserActions
        let resolveActions = null
        try {
          activeProfileDC.fetchUserActions = async (_owner, filter, offset) => {
            return await new Promise((resolve) => {
              resolveActions = (rows) => resolve({ ok: true, data: rows, errorMessage: '', challengeRequired: false, filter, offset })
            })
          }
          const pv = Object.assign(new ProfileTabView(), {
            disposed: false,
            currentUser: { id: 7, username: 'jedilus' },
            myTopicsOnly: false,
            activityFilter: '1,4,5',
            activityRows: [{ topicId: 900, postNumber: 3, title: '旧动态回帖', excerpt: 'stale', createdAtIso: '' }],
            activityLoading: false,
            activityError: 'old_err',
          })
          pv.openMyTopicsSheet()
          assert.equal(pv.activeSheet, 'activity')
          assert.equal(pv.myTopicsOnly, true)
          assert.equal(pv.activityFilter, '4')
          assert.equal(pv.activityRows.length, 0, 'switching from 我的动态 to 我的帖子 must immediately clear stale activity rows')
          assert.equal(pv.activityLoading, true, 'openMyTopicsSheet must immediately enter loading state on frame 0')
          assert.equal(pv.activityError, '')
          assert.ok(typeof resolveActions === 'function')
          resolveActions([{ topicId: 901, postNumber: 1, title: '我的主题', excerpt: 'body', createdAtIso: '' }])
          await tick()
          await tick()
          assert.equal(pv.activityLoading, false)
          assert.equal(pv.activityRows.length, 1)
          assert.equal(pv.activityRows[0].topicId, 901)

          // Manual Refresh in 我的帖子 immediately sets activityLoading=true again
          pv.loadActivity(true)
          assert.equal(pv.activityLoading, true, 'manual Refresh in 我的帖子 must set activityLoading=true immediately')
          resolveActions([])
          await tick()
          await tick()
          assert.equal(pv.activityLoading, false)
          assert.equal(pv.activityRows.length, 0)
        } finally {
          activeProfileDC.fetchUserActions = origFetchActions
        }
      }

      // 12. CommunityCustomization orderOnly ExpandableSettingRow 50.vp horizontal title alignment & reorder state machine
      {
        const {
          CustomizationSetting,
          DEFAULT_NAV_ORDER,
          DEFAULT_DISCOVER_SECTION_ORDER,
        } = load('ui/CommunityCustomization')

        // Behavioral check on live CustomizationSetting reorder & summary methods
        const updatedNav = []
        const updatedDiscover = []
        const cs = Object.assign(new CustomizationSetting(), {
          orderOnly: true,
          navOrder: DEFAULT_NAV_ORDER.slice(),
          discoverSectionOrder: DEFAULT_DISCOVER_SECTION_ORDER.slice(),
          onUpdateNavOrder: (next) => updatedNav.push(next),
          onUpdateDiscoverSectionOrder: (next) => updatedDiscover.push(next),
        })
        assert.equal(cs.isNavOrderDefault(), true)
        assert.equal(cs.isDiscoverOrderDefault(), true)
        assert.ok(cs.navOrderSummary().length > 0)
        assert.ok(cs.discoverOrderSummary().length > 0)
        cs.draggingKey = 'HOME'
        cs.dragStartIndex = 0
        cs.dragOffsetY = 96 // move down 2 slots
        cs.commitDragReorder()
        if (cs.navDropAnimTimerId >= 0) {
          clearTimeout(cs.navDropAnimTimerId)
          cs.navDropAnimTimerId = -1
        }
        assert.equal(updatedNav.length, 1)
        assert.deepEqual(updatedNav[0], ['DISCOVER', 'PUBLISH', 'HOME', 'MESSAGES', 'PROFILE'])

        // AST layout-geometry analyzer across SettingsControls.ets & CommunityCustomization.ets:
        // verifies all rows in Navigation & Interaction page align their titles at exact 50.vp (no 16.vp icon-less rows and no 66.vp double-padding).
        const scanTokens = (srcText) => {
          const sc = ts.createScanner(ts.ScriptTarget.Latest, true, ts.LanguageVariant.Standard, srcText)
          const out = []
          let k = sc.scan()
          while (k !== ts.SyntaxKind.EndOfFileToken) {
            out.push({ kind: k, text: sc.getTokenText(), start: sc.getTokenPos(), end: sc.getTextPos() })
            k = sc.scan()
          }
          return out
        }
        const findClose = (toks, idx, openK, closeK) => {
          let d = 0
          for (let i = idx; i < toks.length; i += 1) {
            if (toks[i].kind === openK) d += 1
            else if (toks[i].kind === closeK) {
              d -= 1
              if (d === 0) return i
            }
          }
          return -1
        }
        const extractBlockSlice = (srcText, structName, methodName) => {
          const toks = scanTokens(srcText)
          for (let i = 0; i < toks.length - 2; i += 1) {
            if (toks[i].text === 'struct' && toks[i + 1].text === structName) {
              const sOpen = toks.findIndex((t, idx) => idx > i + 1 && t.kind === ts.SyntaxKind.OpenBraceToken)
              const sClose = findClose(toks, sOpen, ts.SyntaxKind.OpenBraceToken, ts.SyntaxKind.CloseBraceToken)
              let depth = 1
              for (let j = sOpen + 1; j < sClose; j += 1) {
                if (toks[j].kind === ts.SyntaxKind.OpenBraceToken) depth += 1
                else if (toks[j].kind === ts.SyntaxKind.CloseBraceToken) depth -= 1
                else if (depth === 1 && toks[j].text === methodName && toks[j + 1]?.kind === ts.SyntaxKind.OpenParenToken) {
                  const pClose = findClose(toks, j + 1, ts.SyntaxKind.OpenParenToken, ts.SyntaxKind.CloseParenToken)
                  const bOpen = toks.findIndex((t, idx) => idx > pClose && t.kind === ts.SyntaxKind.OpenBraceToken)
                  const bClose = findClose(toks, bOpen, ts.SyntaxKind.OpenBraceToken, ts.SyntaxKind.CloseBraceToken)
                  return srcText.slice(toks[bOpen].start + 1, toks[bClose].end - 1)
                }
              }
            }
          }
          throw new Error(`Missing ${structName}.${methodName}`)
        }
        const parseSimplePropsObj = (argText) => {
          const sf = ts.createSourceFile('props.ts', `(${argText})`, ts.ScriptTarget.Latest, true, ts.ScriptKind.TS)
          const stmt = sf.statements[0]
          const expr = stmt && ts.isExpressionStatement(stmt) && ts.isParenthesizedExpression(stmt.expression)
            ? stmt.expression.expression
            : null
          const out = {}
          if (expr && ts.isObjectLiteralExpression(expr)) {
            for (const prop of expr.properties) {
              if (ts.isPropertyAssignment(prop)) {
                const key = prop.name.getText(sf)
                const init = prop.initializer
                if (ts.isNumericLiteral(init)) out[key] = Number(init.text)
                else if (ts.isStringLiteral(init)) out[key] = init.text
                else if (init.kind === ts.SyntaxKind.TrueKeyword) out[key] = true
                else if (init.kind === ts.SyntaxKind.FalseKeyword) out[key] = false
                else if (ts.isConditionalExpression(init) && ts.isNumericLiteral(init.whenFalse)) {
                  // When iconName is non-empty, `this.iconName.length === 0 ... ? 0 : 16` evaluates to whenFalse (16)
                  out[key] = Number(init.whenFalse.text)
                } else {
                  out[key] = init.getText(sf)
                }
              }
            }
          }
          return out
        }
        // Parse top-level ArkUI widget nodes `{ tag, callArg, bodyText, modifiers }` inside a block body
        const parseArkUiNodes = (bodySrc) => {
          const toks = scanTokens(bodySrc)
          const nodes = []
          let i = 0
          while (i < toks.length) {
            if (toks[i].kind === ts.SyntaxKind.Identifier && toks[i + 1]?.kind === ts.SyntaxKind.OpenParenToken) {
              const tag = toks[i].text
              const pClose = findClose(toks, i + 1, ts.SyntaxKind.OpenParenToken, ts.SyntaxKind.CloseParenToken)
              const callArg = bodySrc.slice(toks[i + 1].start + 1, toks[pClose].end - 1).trim()
              let cursor = pClose + 1
              let bodyText = ''
              if (toks[cursor]?.kind === ts.SyntaxKind.OpenBraceToken) {
                const bClose = findClose(toks, cursor, ts.SyntaxKind.OpenBraceToken, ts.SyntaxKind.CloseBraceToken)
                bodyText = bodySrc.slice(toks[cursor].start + 1, toks[bClose].end - 1)
                cursor = bClose + 1
              }
              const modifiers = {}
              while (
                toks[cursor]?.kind === ts.SyntaxKind.DotToken &&
                toks[cursor + 1]?.kind === ts.SyntaxKind.Identifier &&
                toks[cursor + 2]?.kind === ts.SyntaxKind.OpenParenToken
              ) {
                const modName = toks[cursor + 1].text
                const mClose = findClose(toks, cursor + 2, ts.SyntaxKind.OpenParenToken, ts.SyntaxKind.CloseParenToken)
                const modArg = bodySrc.slice(toks[cursor + 2].start + 1, toks[mClose].end - 1).trim()
                modifiers[modName] = modArg.startsWith('{') ? parseSimplePropsObj(modArg) : Number(modArg)
                cursor = mClose + 1
              }
              nodes.push({
                tag,
                props: callArg.startsWith('{') ? parseSimplePropsObj(callArg) : callArg,
                bodyText,
                modifiers,
              })
              i = cursor
              continue
            }
            i += 1
          }
          return nodes
        }

        const settingsControlsSrc = read('ui/SettingsControls')
        const communityCustomSrc = read('ui/CommunityCustomization')

        // 1) Measure SettingsToggleRow title X start (with leading icon)
        const toggleBuildNodes = parseArkUiNodes(extractBlockSlice(settingsControlsSrc, 'SettingsToggleRow', 'build'))
        const toggleHeaderRow = parseArkUiNodes(toggleBuildNodes[0].bodyText).find((n) => n.tag === 'Row')
        const toggleRowSpace = Number(toggleHeaderRow.props.space || 0)
        const togglePadLeft = Number(toggleHeaderRow.modifiers.padding?.left || 0)
        const toggleIconNode = parseArkUiNodes(toggleHeaderRow.bodyText).find((n) => n.tag === 'LinDoIcon')
        const toggleTitleLeftVp =
          togglePadLeft +
          Number(toggleIconNode.props.sizeVp) +
          Number(toggleIconNode.modifiers.margin?.right || 0) +
          toggleRowSpace
        assert.equal(toggleTitleLeftVp, 50, 'SettingsToggleRow leading-icon title must start at 50.vp')

        // 2) Measure ExpandableSettingRow title X start, expanded card padding, and divider inset
        const expBuildNodes = parseArkUiNodes(extractBlockSlice(settingsControlsSrc, 'ExpandableSettingRow', 'build'))
        const expInnerNodes = parseArkUiNodes(expBuildNodes[0].bodyText)
        const expHeaderRow = expInnerNodes.find((n) => n.tag === 'Row')
        const expHeaderChildren = parseArkUiNodes(expHeaderRow.bodyText)
        const expRowSpace = Number(expHeaderRow.props.space || 0)
        const expPadLeft = Number(expHeaderRow.modifiers.padding?.left || 0)
        const expIconSize = Number(expHeaderChildren.find((n) => n.tag === 'LinDoIcon').props.sizeVp)
        const expGapWidth = Number(expHeaderChildren.find((n) => n.tag === 'Column').modifiers.width)
        const expandableTitleLeftVp = expPadLeft + expIconSize + expGapWidth + expRowSpace * 2
        assert.equal(expandableTitleLeftVp, 50, 'ExpandableSettingRow title must start at 50.vp')

        // 3) Measure CustomizationSetting in orderOnly mode (`我的 -> 导航与交互`)
        const orderOnlyRootNodes = parseArkUiNodes(extractBlockSlice(communityCustomSrc, 'CustomizationSetting', 'orderOnlyRows'))
        assert.equal(orderOnlyRootNodes.length, 1)
        const orderOnlyColumn = orderOnlyRootNodes[0]
        assert.equal(orderOnlyColumn.tag, 'Column')
        const outerPadLeftVp = Number(orderOnlyColumn.modifiers.padding?.left || 0)
        assert.equal(outerPadLeftVp, 0, 'orderOnly outer Column must NOT apply double 16.vp horizontal padding')
        const orderOnlyChildren = parseArkUiNodes(orderOnlyColumn.bodyText)
        assert.equal(orderOnlyChildren.length, 2, 'orderOnly must render exactly 2 ExpandableSettingRow entries')
        assert.equal(orderOnlyChildren[0].tag, 'ExpandableSettingRow')
        assert.equal(orderOnlyChildren[0].props.iconName, 'Layers')
        assert.equal(orderOnlyChildren[0].props.title, '主导航栏排序')
        assert.equal(orderOnlyChildren[0].props.showDivider, true)
        assert.equal(outerPadLeftVp + expandableTitleLeftVp, toggleTitleLeftVp, '主导航栏排序 title must align at 50.vp')

        assert.equal(orderOnlyChildren[1].tag, 'ExpandableSettingRow')
        assert.equal(orderOnlyChildren[1].props.iconName, 'Compass')
        assert.equal(orderOnlyChildren[1].props.title, '发现页板块排序')
        assert.equal(orderOnlyChildren[1].props.showDivider, 'this.showDivider')
        assert.equal(outerPadLeftVp + expandableTitleLeftVp, toggleTitleLeftVp, '发现页板块排序 title must align at 50.vp')

        // 4) Non-orderOnly customizationBody keeps its 34.vp nested indent intact
        const fullBodyNodes = parseArkUiNodes(extractBlockSlice(communityCustomSrc, 'CustomizationSetting', 'customizationBody'))
        assert.equal(Number(fullBodyNodes[0].modifiers.padding?.left), 34)
      }

      // 13. Active EchDirect VPN transient physical-net gap (physNetId=0 & transient errno) single-track Core keepalive in EchGatewayBridge
      {
        const {
          evaluateActiveEchDirectKeepalive,
          resetActiveEchDirectKeepalive,
        } = load('core/network/WebBridgeContract')
        resetActiveEchDirectKeepalive('harmony_unit')

        // Direct WebBridgeContract wrapper parity with Rust Core ug_evaluate_active_ech_direct_keepalive
        const hit1 = evaluateActiveEchDirectKeepalive('ech_force_direct', true, true, true, 0, false, 0, 'harmony_unit')
        assert.equal(hit1.decision, 'KeepActiveAndRetry')
        assert.equal(hit1.keepActive, true)
        assert.equal(hit1.retryAfterMs, 700)
        assert.equal(hit1.consecutiveTransientHits, 1)
        const hit2 = evaluateActiveEchDirectKeepalive('ech_force_direct', true, true, true, 0, false, 0, 'harmony_unit')
        assert.equal(hit2.keepActive, true)
        assert.equal(hit2.consecutiveTransientHits, 2)
        const ready = evaluateActiveEchDirectKeepalive('ech_force_direct', true, true, true, 202, true, 0, 'harmony_unit')
        assert.equal(ready.decision, 'BindReady')
        assert.equal(ready.keepActive, false)
        assert.equal(ready.consecutiveTransientHits, 0)
        // Permanent lockdown errno EPERM(1) yields immediately without grace retries
        const eperm = evaluateActiveEchDirectKeepalive('ech_force_direct', true, true, true, 202, false, 1, 'harmony_unit')
        assert.equal(eperm.decision, 'YieldToSystem')
        assert.equal(eperm.keepActive, false)
        assert.equal(eperm.shouldYield, true)
        resetActiveEchDirectKeepalive('harmony_unit')

        // Full end-to-end EchGatewayBridge reconcileRoute harness:
        // verifies ProxyController & local BoringSSL gateway stay intact across physNetId=0 / transient ENETUNREACH(101),
        // hot-swap updateNetwork(newPhysId, true) on recovery, and yield cleanly on manual mode switch / EPERM(1) / >2 retries.
        const prevConnection = lib.connection
        const prevFileIo = lib.fileIo
        const prevWebview = lib.webview
        const prevDeviceInfo = lib.deviceInfo
        const prevDefault = lib.default
        const prevSessionSaveMode = lib.SessionStore.saveEchRoutingMode
        const prevEchBridge = lib.EchGatewayBridge
        const origSetTimeout = global.setTimeout
        const origClearTimeout = global.clearTimeout

        const fakeCaPem = '-----BEGIN CERTIFICATE-----\n' + 'M'.repeat(280) + '\n-----END CERTIFICATE-----'
        const fakeKeyPem = '-----BEGIN PRIVATE KEY-----\n' + 'K'.repeat(200) + '\n-----END PRIVATE KEY-----'
        let vpnActiveNow = true
        let activePhysNets = [{ netId: 101, bearer: 1 }] // 1 = WIFI, 4 = VPN
        let canBindMap = new Map([[101, { ok: true, errno: 0 }]])
        let lastErrno = 0
        let nativeRunning = false
        let nativePort = 39893
        let nativeRoute = 'stopped'
        let nativeBoundNet = 0
        let nativeBypass = false
        let startCalls = 0
        let stopCalls = 0
        let applyProxyCalls = 0
        let removeProxyCalls = 0
        const updateNetworkCalls = []
        const keepaliveTimers = []

        try {
          lib.SessionStore.saveEchRoutingMode = noop
          lib.deviceInfo = { sdkApiVersion: 20, apiAvailable: () => true }
          lib.fileIo = {
            OpenMode: { CREATE: 1, WRITE_ONLY: 2, TRUNC: 4 },
            accessSync: (p) => String(p).endsWith('ca_cert.pem') || String(p).endsWith('ca_key.pem'),
            readTextSync: (p) => (String(p).endsWith('ca_cert.pem') ? fakeCaPem : fakeKeyPem),
            mkdirSync: noop,
            openSync: () => ({ fd: 1 }),
            writeSync: noop,
            closeSync: noop,
            renameSync: noop,
            unlinkSync: noop,
          }
          lib.connection = {
            NetBearType: { BEARER_CELLULAR: 0, BEARER_WIFI: 1, BEARER_ETHERNET: 3, BEARER_VPN: 4 },
            NetCap: { NET_CAPABILITY_INTERNET: 12 },
            hasDefaultNetSync: () => true,
            getDefaultNet: async () => ({ netId: vpnActiveNow ? 900 : 101 }),
            getNetCapabilities: async (h) => {
              if (h.netId === 900 && vpnActiveNow) {
                return { bearerTypes: [4], networkCap: [12] }
              }
              const hit = activePhysNets.find((n) => n.netId === h.netId)
              return { bearerTypes: hit ? [hit.bearer] : [1], networkCap: [12] }
            },
            getConnectionProperties: async (h) => ({
              interfaceName: h.netId === 900 ? 'tun0' : ('wlan' + String(h.netId)),
              domains: '',
              dnses: [{ address: '223.5.5.5' }],
              routes: [{ isDefaultRoute: true, destination: { address: { address: '0.0.0.0', family: 1 } }, gateway: { address: '192.168.1.1' } }],
            }),
            getAllNets: async () => {
              const out = activePhysNets.map((n) => ({ netId: n.netId }))
              if (vpnActiveNow) out.unshift({ netId: 900 })
              return out
            },
            getDefaultHttpProxy: async () => ({ host: '', port: 0, exclusionList: [] }),
            createNetConnection: () => ({ on: noop, register: noop, unregister: noop }),
          }
          class MockProxyConfig {
            constructor() { this.rules = [] }
            insertProxyRule(r) { this.rules.push(r) }
            insertDirectRule() { this.rules.push('direct') }
          }
          lib.webview = {
            ...(prevWebview || {}),
            ProxyConfig: MockProxyConfig,
            ProxyController: {
              applyProxyOverride: (_cfg, cb) => {
                applyProxyCalls += 1
                cb()
              },
              removeProxyOverride: (cb) => {
                removeProxyCalls += 1
                cb()
              },
            },
          }
          lib.default = {
            ...hostLindoCoreAddon,
            generateCaJson: () => JSON.stringify({ certPem: fakeCaPem, keyPem: fakeKeyPem }),
            startGatewayWithMode: (_c, _k, routeMode, _ph, _pp, netHandle = 0, bypassVpn = false) => {
              startCalls += 1
              nativeRunning = true
              nativeRoute = routeMode === 0 ? 'ech_direct' : 'system_tls_bridge'
              nativeBoundNet = netHandle
              nativeBypass = Boolean(bypassVpn)
              return nativePort
            },
            setRouteMode: (routeMode) => {
              nativeRoute = routeMode === 0 ? 'ech_direct' : 'system_tls_bridge'
              return true
            },
            updateNetwork: (netHandle, bypassVpn) => {
              nativeBoundNet = netHandle
              nativeBypass = Boolean(bypassVpn)
              updateNetworkCalls.push({ netHandle, bypassVpn: Boolean(bypassVpn) })
            },
            canBindNetwork: (netHandle) => {
              const entry = canBindMap.get(netHandle) || { ok: false, errno: 64 }
              lastErrno = entry.ok ? 0 : entry.errno
              return entry.ok
            },
            notifyNetworkChanged: noop,
            stopGateway: () => {
              stopCalls += 1
              nativeRunning = false
              nativeRoute = 'stopped'
            },
            getStatusJson: () => JSON.stringify({
              active: nativeRunning,
              listenPort: nativeRunning ? nativePort : 0,
              routeMode: nativeRoute,
              stickyIp: '104.26.10.233',
              bypassVpnRequested: nativeBypass,
              bypassVpnBound: nativeBypass && nativeBoundNet > 0,
              lastBindErrno: lastErrno,
              echHandshakeCount: 3,
              lastEchAccepted: true,
              lastError: '',
            }),
          }
          global.setTimeout = (fn, ms) => {
            if (ms === 700) {
              const t = { id: keepaliveTimers.length + 9500, fn, ms, cleared: false }
              keepaliveTimers.push(t)
              return t.id
            }
            return origSetTimeout(fn, ms)
          }
          global.clearTimeout = (id) => {
            const hit = keepaliveTimers.find((t) => t.id === id)
            if (hit) {
              hit.cleared = true
              return
            }
            origClearTimeout(id)
          }

          const { EchGatewayBridge: LiveBridge } = load('core/network/EchGatewayBridge')
          resetActiveEchDirectKeepalive('harmony')
          LiveBridge.appContext = { filesDir: '/tmp/lindo_harmony_ech_test' }
          LiveBridge.snapshot.supported = true
          LiveBridge.snapshot.apiLevel = 20
          LiveBridge.snapshot.mode = 'ech_force_direct'

          // Step 1: Initial reconcile on Wi-Fi 101 under VPN -> starts EchDirect & applies ProxyController once
          await LiveBridge.enqueueReconcile('cold_start', false)
          assert.equal(LiveBridge.isEchDirectActive(), true)
          assert.equal(startCalls, 1)
          assert.equal(applyProxyCalls, 1)
          assert.equal(removeProxyCalls, 0)
          assert.equal(stopCalls, 0)
          assert.equal(nativeBoundNet, 101)

          // Step 2: Doze wake cell->wifi gap: physical NIC list transiently empty (physNetId === 0) on probes 1 & 2
          activePhysNets = []
          await LiveBridge.enqueueReconcile('net_lost', true)
          assert.equal(LiveBridge.isEchDirectActive(), true, 'Probe 1 (physNetId=0) must keep EchDirect active')
          assert.equal(LiveBridge.getSnapshot().vpnLockdownYielded, false)
          assert.equal(stopCalls, 0, 'Probe 1 must NOT stop BoringSSL gateway')
          assert.equal(removeProxyCalls, 0, 'Probe 1 must NOT clear ArkWeb ProxyController')
          assert.equal(keepaliveTimers.filter((t) => !t.cleared).length, 1, 'Probe 1 must schedule +700ms retry')

          await LiveBridge.enqueueReconcile('transient_phys_keepalive_retry', true)
          assert.equal(LiveBridge.isEchDirectActive(), true, 'Probe 2 (physNetId=0) must keep EchDirect active')
          assert.equal(stopCalls, 0)
          assert.equal(removeProxyCalls, 0)

          // Step 3: Physical Wi-Fi 202 comes online before probe 3 -> hot-updates network binding without stopping gateway or ProxyController!
          activePhysNets = [{ netId: 202, bearer: 1 }]
          canBindMap.set(202, { ok: true, errno: 0 })
          await LiveBridge.enqueueReconcile('transient_phys_keepalive_retry', true)
          assert.equal(LiveBridge.isEchDirectActive(), true)
          assert.equal(LiveBridge.getSnapshot().vpnLockdownYielded, false)
          assert.equal(stopCalls, 0, 'recovery must hot-swap NIC without stopping gateway')
          assert.equal(removeProxyCalls, 0, 'recovery must never clear ProxyController')
          assert.deepEqual(updateNetworkCalls[updateNetworkCalls.length - 1], { netHandle: 202, bypassVpn: true })
          assert.equal(keepaliveTimers.filter((t) => !t.cleared).length, 0, 'recovery must clear pending keepalive retry timer')

          // Step 4: Transient bind errno ENETUNREACH(101) keeps active on hit 1, then manual switch to smart_auto yields immediately (never stuck!)
          canBindMap.set(202, { ok: false, errno: 101 })
          await LiveBridge.enqueueReconcile('net_caps_changed', true)
          assert.equal(LiveBridge.isEchDirectActive(), true, 'transient ENETUNREACH(101) hit 1 must keep active')
          assert.equal(removeProxyCalls, 0)
          await LiveBridge.setRoutingMode('smart_auto')
          assert.equal(LiveBridge.isEchDirectActive(), false, 'manual mode switch to smart_auto under VPN must never stay stuck in KeepActiveAndRetry')
          assert.equal(removeProxyCalls, 1, 'smart_auto under VPN must clear ArkWeb ProxyOverride')

          // Step 5: Re-establish EchDirect on force_direct, then verify >2 exhausted physNetId=0 probes AND permanent EPERM(1) both yield cleanly
          const origDateNow = Date.now
          let keepaliveClock = origDateNow()
          Date.now = () => keepaliveClock
          try {
            canBindMap.set(202, { ok: true, errno: 0 })
            await LiveBridge.setRoutingMode('ech_force_direct')
            assert.equal(LiveBridge.isEchDirectActive(), true)
            const removesBeforeExhaust = removeProxyCalls
            activePhysNets = []
            await LiveBridge.enqueueReconcile('net_lost', true) // hit 1 -> keep
            keepaliveClock += 4
            await LiveBridge.enqueueReconcile('net_caps_changed', true) // +4ms burst -> coalesced into hit 1
            assert.equal(LiveBridge.isEchDirectActive(), true)
            keepaliveClock += 750
            await LiveBridge.enqueueReconcile('transient_phys_keepalive_retry', true) // hit 2 -> keep
            assert.equal(LiveBridge.isEchDirectActive(), true)
            assert.equal(removeProxyCalls, removesBeforeExhaust)
            keepaliveClock += 750
            await LiveBridge.enqueueReconcile('transient_phys_keepalive_retry', true) // hit 3 -> budget exhausted -> YieldToSystem!
            assert.equal(LiveBridge.isEchDirectActive(), false, '3rd consecutive physNetId=0 probe must yield to system')
            assert.equal(LiveBridge.getSnapshot().vpnLockdownYielded, true)
            assert.equal(removeProxyCalls, removesBeforeExhaust + 1)

            // Re-establish and test permanent EPERM(1) immediate yield on 1st hit
            activePhysNets = [{ netId: 303, bearer: 1 }]
            canBindMap.set(303, { ok: true, errno: 0 })
            await LiveBridge.enqueueReconcile('net_available', true)
            assert.equal(LiveBridge.isEchDirectActive(), true)
            const removesBeforeEperm = removeProxyCalls
            canBindMap.set(303, { ok: false, errno: 1 }) // EPERM(1) VPN lockdown
            await LiveBridge.enqueueReconcile('net_caps_changed', true)
            assert.equal(LiveBridge.isEchDirectActive(), false, 'permanent EPERM(1) must yield immediately on 1st probe')
            assert.equal(LiveBridge.getSnapshot().vpnLockdownYielded, true)
            assert.equal(removeProxyCalls, removesBeforeEperm + 1)
          } finally {
            Date.now = origDateNow
          }

          LiveBridge.destroy()
        } finally {
          global.setTimeout = origSetTimeout
          global.clearTimeout = origClearTimeout
          lib.connection = prevConnection
          lib.fileIo = prevFileIo
          lib.webview = prevWebview
          lib.deviceInfo = prevDeviceInfo
          lib.default = prevDefault
          lib.SessionStore.saveEchRoutingMode = prevSessionSaveMode
          lib.EchGatewayBridge = prevEchBridge
          resetActiveEchDirectKeepalive('harmony')
        }
      }
    }

    // Unified user ID copy, chat user jump & high-contrast floating toast capsule contracts
    {
      const { PublicUserCardOverlay } = load('components/PublicUserCardOverlay')
      const { ChatPanelOverlay } = load('components/ChatPanelOverlay')
      const { LinDoBottomToastPill, isPositiveLinDoToast } = load('ui/SessionNoticeOverlays')
      const { Index: IndexPage } = load('pages/Index')

      let pastedPayload = null
      const prevPasteboard = lib.pasteboard
      lib.pasteboard = {
        MIMETYPE_TEXT_PLAIN: 'text/plain',
        createData: (_mime, text) => ({ text }),
        getSystemPasteboard: () => ({
          setData: async (d) => { pastedPayload = d.text },
        }),
      }
      try {
        const toasts = []
        const userCard = Object.assign(new PublicUserCardOverlay(), {
          onToast: (msg) => toasts.push(msg),
        })
        userCard.copyHandle('@alice')
        await tick()
        assert.equal(pastedPayload, 'alice', 'copyHandle must copy clean user ID without leading @')
        assert.deepEqual(toasts, ['已复制 @alice'])
      } finally {
        lib.pasteboard = prevPasteboard
      }

      const inspected = []
      const dmChat = Object.assign(new ChatPanelOverlay(), {
        activeChannelId: 77,
        channels: [{ id: 77, direct: true, peer: 'bob', title: 'Bob', avatar: '' }],
        peerHintUsername: '',
        onInspectUser: (u, hideChat) => inspected.push([u, hideChat]),
      })
      dmChat.inspectChatUser('bob')
      const roomChat = Object.assign(new ChatPanelOverlay(), {
        activeChannelId: 88,
        channels: [{ id: 88, direct: false, peer: '', title: 'General', avatar: '' }],
        peerHintUsername: '',
        onInspectUser: (u, hideChat) => inspected.push([u, hideChat]),
      })
      roomChat.inspectChatUser('carol')
      assert.deepEqual(inspected, [['bob', true], ['carol', false]])

      assert.equal(isPositiveLinDoToast('已复制 @alice'), true)
      assert.equal(isPositiveLinDoToast('网络连接超时'), false)
      for (const isDark of [false, true]) {
        for (const isLightweight of [false, true]) {
          const pal = lib.buildLinDoPalette(isDark, lib.BRAND_THEMES[0].key, isLightweight)
          const pill = Object.assign(new LinDoBottomToastPill(), { palette: pal, message: '已复制 @alice' })
          assert.notEqual(pill.resolveToastSurfaceColor(), pal.cardSurface, 'toast pill must never blend into cardSurface')
        }
      }

      const baseShell = {
        windowWidthVp: 390,
        windowHeightVp: 844,
        leftAvoidVp: 0,
        rightAvoidVp: 0,
        bottomAvoidVp: 16,
        keyboardHeightVp: 0,
        activeTab: 'home',
        mobileShowingDetail: false,
        activeTopicId: 0,
        profileSubOverlayActive: false,
        messagesSubOverlayActive: false,
        readerModalOverlayActive: false,
        showPinnedTopicsSheet: false,
        communityDirectoryMode: 'none',
        inspectUsername: '',
        showNativeChatPanel: false,
        chatPausedForTopic: false,
        showGlobalSearch: false,
        searchPausedForTopic: false,
        showComposer: false,
        lightboxImages: [],
        webModalMode: 'none',
        bridgeModalVisible: false,
        showAccountSwitcher: false,
        showQrSheet: false,
        showAppIconPage: false,
        sessionExpiredBannerUser: '',
        currentUser: { username: 'lucas' },
        palette: { isLightweight: false },
      }
      const rootShell = Object.assign(new IndexPage(), baseShell)
      assert.ok(rootShell.toastBottomOffsetVp() >= 80, 'root tab toast must clear floating bottom dock')
      const overlayShell = Object.assign(new IndexPage(), { ...baseShell, inspectUsername: 'alice' })
      assert.equal(overlayShell.toastBottomOffsetVp(), 36, 'full-screen user card toast must drop to natural bottom clearance')

      // Heavy-post parsing & ArkUI node-budget guardrails (prevents main-thread jank on tag/code/table/emoji-heavy posts)
      const { parseDiscourseCooked, parseInlineHtml } = load('core/render/DiscourseRichParser')
      const { CodeSyntaxHighlighter } = load('core/render/CodeSyntaxHighlighter')
      const { PostRichContent } = load('components/PostRichContent')

      const fragmentedHtml = Array.from({ length: 40 }, (_, i) => `<span>片段${i}</span>`).join(' ')
      const coalescedSpans = parseInlineHtml(fragmentedHtml)
      assert.equal(coalescedSpans.length, 1, 'adjacent identical-style text spans must coalesce into 1 ArkUI Span node')

      const largeCode = Array.from({ length: 220 }, (_, i) => `const metricValue_${i} = computeScore(alpha_${i}, beta_${i}) + ${i};`).join('\n')
      const codeSpans = CodeSyntaxHighlighter.tokenize(largeCode, 'ts', true)
      assert.ok(codeSpans.length <= CodeSyntaxHighlighter.MAX_HIGHLIGHT_SPANS, 'code syntax spans must stay within ArkUI Span budget')
      assert.equal(codeSpans.map((s) => s.text).join(''), largeCode, 'bounded syntax highlighting must preserve 100% of code text')

      const bigTableRows = Array.from({ length: 60 }, (_, r) => `<tr><td>行${r}</td><td>数据${r}</td></tr>`).join('')
      const parsedHeavy = parseDiscourseCooked(
        `<table><tr><th>列1</th><th>列2</th></tr>${bigTableRows}</table>` +
        `<details><summary>折叠详情</summary><p><img class="emoji" src="https://linux.do/images/emoji/twemoji/fire.png?v=12" alt=":fire:"></p></details>`
      )
      assert.equal(parsedHeavy.length, 2)
      const richView = Object.assign(new PostRichContent(), {
        expandedTableKeys: [],
        expandedDetailsKeys: [],
        cachedEmojiUris: new Map(),
        loadingEmojiUrls: new Map(),
      })
      assert.equal(richView.visibleTableRowsRich(parsedHeavy[0], 'blk_0').length, 24, 'large tables must cap initial mounted rows to 24')
      richView.toggleTableExpanded('blk_0')
      assert.equal(richView.visibleTableRowsRich(parsedHeavy[0], 'blk_0').length, 60, 'tapping expand table must mount all rows')
      richView.scanBlockListForEmojis(parsedHeavy)
      assert.equal(richView.loadingEmojiUrls.size, 0, 'collapsed <details> blocks must not eagerly prefetch hidden emojis on scroll')

      // Message Center background reception, non-PM + PM unread separation & cold-start permission/MessageBus readiness
      const { HarmonyLocalNotificationBridge } = load('core/notify/HarmonyLocalNotificationBridge')
      const { HarmonyMessageBusClient } = load('core/network/HarmonyMessageBusClient')
      const { CurrentUserProfile, NotificationItem } = load('core/model/LinuxDoModels')
      HarmonyLocalNotificationBridge.reset('harmony')
      const deliveredAlerts = []
      HarmonyLocalNotificationBridge.setCustomDeliverHook((title, body, routeTab) => {
        deliveredAlerts.push({ title, body, routeTab })
      })
      try {
        let permRequested = 0
        const origReqPerm = HarmonyLocalNotificationBridge.requestPermissionIfNeeded
        HarmonyLocalNotificationBridge.requestPermissionIfNeeded = () => { permRequested += 1 }
        try {
          const initialUser = Object.assign(new CurrentUserProfile(), {
            id: 42,
            username: 'lucas',
            unreadNotifications: 0,
            unreadPrivateMessages: 2,
            allUnreadNotificationsCount: 2,
          })
          const msgCenterPage = Object.assign(new IndexPage(), {
            accountSessionSeq: 7,
            messageCenterReadySeq: -1,
            homeReadyForSession: true,
            showWelcome: false,
            appInForeground: true,
            activeTab: 'home',
            messagesSubTab: 'notifications',
            showNativeChatPanel: false,
            currentUser: initialUser,
            notifications: [],
            pmBox: 'inbox',
            pmInitialized: false,
            pmTopics: [],
            chatUnreadCount: 0,
            pendingOpenMessagesTab: '',
          })
          // Cold-start readiness seeds baseline (0 notifications, 2 existing unread PMs) & requests OS permission
          msgCenterPage.ensureMessageCenterReadyForSession()
          assert.equal(permRequested, 1, 'cold-start session confirmation after homeReady must request notification permission')
          assert.equal(HarmonyMessageBusClient.shared().getCursorForChannel('/notification/42'), -1)
          assert.equal(deliveredAlerts.length, 0, 'cold-start baseline seed must not fire historical unread alert')

          // Syncing DirectChatSnapshot cursors subscribes /chat/{channelId}/new-messages, upgrades -1 -> >=0, and prunes stale channels
          HarmonyMessageBusClient.shared().syncChatChannelCursors(new Map([['/chat/88/new-messages', -1], ['/chat/77/new-messages', 4]]))
          assert.equal(HarmonyMessageBusClient.shared().getCursorForChannel('/chat/88/new-messages'), -1)
          assert.equal(HarmonyMessageBusClient.shared().getCursorForChannel('/chat/77/new-messages'), 4)
          HarmonyMessageBusClient.shared().syncChatChannelCursors(new Map([['/chat/88/new-messages', 15]]))
          assert.equal(HarmonyMessageBusClient.shared().getCursorForChannel('/chat/88/new-messages'), 15)
          assert.equal(HarmonyMessageBusClient.shared().getCursorForChannel('/chat/77/new-messages'), -1, 'stale DM channel cursor must be pruned')

          // Reconciling mixed [unread reply (isPrivateMessage=false) + 2 unread PMs (isPrivateMessage=true)]
          // must separate non-PM unread (1) from PM unread (2) via Rust isPrivateMessageFlags and emit notification
          const newReply = Object.assign(new NotificationItem(), {
            id: 9901,
            notificationType: 2,
            isPrivateMessage: false,
            read: false,
            topicId: 3001,
            postNumber: 4,
            actorUsername: 'alice',
            fancyTitle: '消息中心后台接收回归验证',
          })
          const pmRow1 = Object.assign(new NotificationItem(), {
            id: 9900,
            notificationType: 6,
            isPrivateMessage: true,
            read: false,
            topicId: 4001,
            postNumber: 1,
            actorUsername: 'bob',
            fancyTitle: '私信一',
          })
          const pmRow2 = Object.assign(new NotificationItem(), {
            id: 9899,
            notificationType: 6,
            isPrivateMessage: true,
            read: false,
            topicId: 4002,
            postNumber: 1,
            actorUsername: 'carol',
            fancyTitle: '私信二',
          })
          msgCenterPage.notifications = [newReply, pmRow1, pmRow2]
          msgCenterPage.reconcileUnreadFromNotifications([newReply, pmRow1, pmRow2])
          assert.equal(msgCenterPage.currentUser.unreadNotifications, 1, 'non-PM unread count must exclude PM items via isPrivateMessageFlags')
          assert.equal(msgCenterPage.currentUser.unreadPrivateMessages, 2)
          assert.equal(msgCenterPage.currentUser.effectiveUnreadCount, 3, 'effectiveUnreadCount must sum non-PM notifications and PMs')
          assert.equal(deliveredAlerts.length, 1, 'new reply notification on Home tab must trigger local notification even when PMs > 0')
          assert.equal(deliveredAlerts[0].routeTab, 'notifications')
          assert.ok(deliveredAlerts[0].body.includes('@alice'))

          // Reading 1 of the 2 PMs while pmInitialized === false must decrement unreadPrivateMessages from 2 to 1
          const pmRow1Read = Object.assign(new NotificationItem(), { ...pmRow1, read: true })
          msgCenterPage.notifications = [newReply, pmRow1Read, pmRow2]
          msgCenterPage.reconcileUnreadFromNotifications([newReply, pmRow1Read, pmRow2])
          assert.equal(msgCenterPage.currentUser.unreadPrivateMessages, 1, 'reading 1 PM must decrement PM unread badge even before visiting PM inbox')
          assert.equal(msgCenterPage.currentUser.effectiveUnreadCount, 2)
        } finally {
          HarmonyLocalNotificationBridge.requestPermissionIfNeeded = origReqPerm
          HarmonyMessageBusClient.shared().resetForSession()
        }
      } finally {
        HarmonyLocalNotificationBridge.setCustomDeliverHook(null)
        HarmonyLocalNotificationBridge.reset('harmony')
      }
    }

    // TopicTimingsQueue compliance: volatile in-memory only, clears legacy persisted key on syncOwner,
    // and drops cleanly on Cloudflare challenge or HTTP 429 without hoarding/replaying.
    {
      const { TopicTimingsQueue } = load('pages/topic/TopicTimingsQueue')
      const activeDiscourseClient = lib.DiscourseClient
      const activeBridge = lib.ArkWebApiBridge.shared()
      const origSend = activeDiscourseClient.sendTopicTimingsWithResult
      const origClearLegacy = lib.SessionStore.clearLegacyPendingTimings
      const origNow = Date.now
      const clearedOwners = []
      lib.SessionStore.clearLegacyPendingTimings = (owner) => clearedOwners.push(owner)
      let fakeNow = 2_500_000
      try {
        Date.now = () => fakeNow
        N.resetForTest()
        activeBridge.setCsrfOwner('tl3_tester')
        TopicTimingsQueue.clearPendingTimings()
        TopicTimingsQueue.syncOwner(true, 'tl3_tester')
        assert.ok(clearedOwners.includes('tl3_tester'), 'syncOwner must purge any legacy persisted pending timings key')

        // Challenge drops batch immediately without hoarding, and arms local cooldown
        TopicTimingsQueue.consolidateBatch(3390001, 4500, new Map([[1, 2000], [2, 2500]]), 0, 0)
        activeDiscourseClient.sendTopicTimingsWithResult = async () => ({
          ok: false, rateLimited: false, challengeRequired: true, retryAfterMs: 0, transientError: false, status: 403, unauthenticated: false
        })
        await TopicTimingsQueue.drain()
        assert.equal(TopicTimingsQueue.hasPending(), false, 'TopicTimingsQueue must drop batch cleanly on CF challenge')

        // Post-verify / route-change resumeAfterVerify() MUST clear the active challenge cooldown immediately
        fakeNow += 20_000
        TopicTimingsQueue.resumeAfterVerify()
        TopicTimingsQueue.consolidateBatch(3390004, 3000, new Map([[1, 3000]]), 0, 0)
        let resumedPostVerifyTopic = 0
        activeDiscourseClient.sendTopicTimingsWithResult = async (topicId) => {
          resumedPostVerifyTopic = topicId
          return { ok: true, rateLimited: false, challengeRequired: false, retryAfterMs: 0, transientError: false, status: 200, unauthenticated: false }
        }
        await TopicTimingsQueue.drain()
        assert.equal(resumedPostVerifyTopic, 3390004, 'resumeAfterVerify must clear stale CF challenge cooldown immediately')

        // HTTP 429 drops batch immediately without hoarding
        fakeNow += 400_000
        TopicTimingsQueue.consolidateBatch(3390002, 4500, new Map([[1, 2000]]), 0, 0)
        activeDiscourseClient.sendTopicTimingsWithResult = async () => ({
          ok: false, rateLimited: true, challengeRequired: false, retryAfterMs: 30_000, transientError: false, status: 429, unauthenticated: false
        })
        await TopicTimingsQueue.drain()
        assert.equal(TopicTimingsQueue.hasPending(), false, 'TopicTimingsQueue must drop batch cleanly on HTTP 429')

        // Normal HTTP 200 in-session flush succeeds
        fakeNow += 400_000
        TopicTimingsQueue.consolidateBatch(3390003, 4500, new Map([[1, 2000], [2, 2500]]), 0, 0)
        let drainedPayload = null
        activeDiscourseClient.sendTopicTimingsWithResult = async (topicId, topicTimeMs, timings) => {
          drainedPayload = { topicId, topicTimeMs, post1: timings.get(1), post2: timings.get(2) }
          return { ok: true, rateLimited: false, challengeRequired: false, retryAfterMs: 0, transientError: false, status: 200, unauthenticated: false }
        }
        await TopicTimingsQueue.drain()
        assert.deepEqual(drainedPayload, { topicId: 3390003, topicTimeMs: 4500, post1: 2000, post2: 2500 })
        assert.equal(TopicTimingsQueue.hasPending(), false)

        // Route change drops stale pre-switch batches cleanly without arming a send block
        TopicTimingsQueue.consolidateBatch(3390099, 6000, new Map([[1, 6000]]), 0, 0)
        assert.equal(TopicTimingsQueue.hasPending(), true)
        TopicTimingsQueue.dropPendingBatchesForRouteChange()
        assert.equal(TopicTimingsQueue.hasPending(), false, 'dropPendingBatchesForRouteChange must drop stale batches')
        fakeNow += 10_000
        TopicTimingsQueue.consolidateBatch(3390100, 3000, new Map([[1, 3000]]), 0, 0)
        let postRouteTopic = 0
        activeDiscourseClient.sendTopicTimingsWithResult = async (topicId) => {
          postRouteTopic = topicId
          return { ok: true, rateLimited: false, challengeRequired: false, retryAfterMs: 0, transientError: false, status: 200, unauthenticated: false }
        }
        await TopicTimingsQueue.drain()
        assert.equal(postRouteTopic, 3390100, 'dropPendingBatchesForRouteChange must allow new post-switch topics immediately')
      } finally {
        Date.now = origNow
        activeDiscourseClient.sendTopicTimingsWithResult = origSend
        TopicTimingsQueue.clearPendingTimings()
        lib.SessionStore.clearLegacyPendingTimings = origClearLegacy
      }
    }

    // HarmonyLindoWebViewHost pre-start onHttpErrorReceive -> onPageBegin carry-over + PreferencesStore v4 override parity
    {
      const { HarmonyLindoWebViewHost } = load('core/network/HarmonyLindoWebViewHost')
      const host = new HarmonyLindoWebViewHost()
      host.noteMainFrameNavigation('https://linux.do/challenge', 403, true, 1000)
      assert.equal(host.notePageBegin('https://linux.do/challenge', 1105), true)
      assert.equal(host.isMainFrameChallengeActive(), true)
      host.noteModalChallengeDetected(false)
      assert.equal(host.mainFrameChallengeCount, 1, 'Pass #1 pre-start 403 + DOM probe must not double-count')

      host.noteMainFrameNavigation('https://linux.do/challenge', 404, false, 5000)
      assert.equal(host.notePageBegin('https://linux.do/challenge', 5100), true)
      assert.equal(host.origin404, true, 'Trailing onPageBegin must preserve /challenge origin404')
      assert.equal(host.mainFrameStatus, 404)
      assert.equal(host.isMainFrameChallengeActive(), false)

      host.noteModalVerifyPassed()
      assert.equal(host.notePageBegin('https://linux.do/t/123', 10000), false)
      host.noteMainFrameNavigation('https://linux.do/t/123', 403, true, 10200)
      assert.equal(host.notePageBegin('https://linux.do/t/123', 10600), false, 'Normal-order 403 must not bleed into next 200 nav')
      assert.equal(host.mainFrameStatus, 0)

      // PreferencesStore v4 overrides legacy v3 ech_force_direct -> smart_auto once, then preserves manual v4 choice
      const { PreferencesStore } = load('core/storage/PreferencesStore')
      const { PreferenceBackend } = load('core/storage/PreferenceBackend')
      const prevPref = PreferenceBackend.pref
      try {
        const prefMap = new Map([['ech_routing_mode_v3', 'ech_force_direct']])
        PreferenceBackend.pref = {
          getSync: (k, d) => (prefMap.has(k) ? prefMap.get(k) : d),
          putSync: (k, v) => { prefMap.set(k, v) },
          deleteSync: (k) => { prefMap.delete(k) },
          flush: async () => {},
          flushSync: () => {},
        }
        assert.equal(PreferencesStore.loadEchRoutingMode(), 'smart_auto', 'Legacy v3 ech_force_direct must be overridden to smart_auto')
        assert.equal(prefMap.get('ech_routing_mode_v4'), 'smart_auto')
        PreferencesStore.saveEchRoutingMode('ech_force_direct')
        assert.equal(PreferencesStore.loadEchRoutingMode(), 'ech_force_direct', 'Manual v4 choice after override must persist')

        // PreferencesStore 32-item dismissed announcement LRU + AppUpdateManager cache eviction parity
        const { AppUpdateManager } = load('core/update/AppUpdateManager')
        for (let idx = 1; idx <= 36; idx++) {
          PreferencesStore.recordDismissedAnnouncementId('ann-' + idx)
        }
        const savedIds = PreferencesStore.loadDismissedAnnouncementIds()
        assert.equal(savedIds.length, 32, 'Dismissed announcement IDs must cap at 32 LRU items')
        assert.equal(savedIds[0], 'ann-5')
        assert.equal(savedIds[31], 'ann-36')

        AppUpdateManager.resetAnnouncementStateForTest()
        const sampleRaw = JSON.stringify({
          schemaVersion: 1,
          enabled: true,
          id: '2026-12-31-harmony-parity',
          display: 'modal',
          level: 'warning',
          title: '默认代理优先',
          body: '固定节点稳定同步。',
          topicId: 3328943,
          actionText: '查看说明',
        })
        const evalOk = AppUpdateManager.evaluateAnnouncementRaw(sampleRaw, [])
        assert.equal(evalOk.active, true)
        assert.equal(evalOk.display, 'modal')
        AppUpdateManager.activeAnnouncementCache = evalOk
        AppUpdateManager.dismissAnnouncement('2026-12-31-harmony-parity')
        assert.equal(AppUpdateManager.activeAnnouncementCache, null, 'dismissAnnouncement must evict in-memory cache immediately')
        assert.equal(AppUpdateManager.filterUndismissedAnnouncement(evalOk), null, 'Dismissed announcement must never resurrect on resume/offline')

        assert.equal(
          decideLoginChallengePivot('https://linux.do/login', 'https://linux.do/session', false, 403, true, false),
          'pivot_to_tier2_challenge'
        )
        assert.equal(
          decideLoginChallengePivot('https://linux.do/session/otp/tok', 'https://linux.do/optimize-dict/site-v5-123.dict', false, 403, true, false),
          'none'
        )

        // Harmony zero-JS challenge probe guard + browse red-envelope Tier-2 pivot runtime behavior
        const { HarmonyLindoWebViewHost } = load('core/network/HarmonyLindoWebViewHost')
        const { HiddenApiWebHost } = load('components/HiddenApiWebHost')
        const { WebModalOverlay } = load('components/WebModalOverlay')
        const {
          shouldEnableModalLinuxDoChallengeProtection,
          resolveModalPostChallengeReturnUrl,
          shouldNavigateBackInsideModal,
        } = load('core/network/WebBridgeContract')

        assert.equal(HarmonyLindoWebViewHost.shouldRunBridgeDocumentJsProbes('https://linux.do/challenge', false), false)
        assert.equal(HarmonyLindoWebViewHost.shouldRunBridgeDocumentJsProbes('https://linux.do/', true), false)
        assert.equal(HarmonyLindoWebViewHost.shouldRunBridgeDocumentJsProbes('https://linux.do/login', false), false)
        assert.equal(HarmonyLindoWebViewHost.shouldRunBridgeDocumentJsProbes('https://linux.do/session/otp/tok', false), false)
        assert.equal(HarmonyLindoWebViewHost.shouldRunBridgeDocumentJsProbes('https://linux.do/', false), true)
        assert.equal(
          shouldEnableModalLinuxDoChallengeProtection(
            'browse',
            'https://x.linux.do:80@evil.example/phish',
            'https://x.linux.do:80@evil.example/phish'
          ),
          false,
          'RFC 3986 userinfo spoofing must never enable Linux.do challenge protection'
        )
        assert.equal(
          resolveModalPostChallengeReturnUrl(
            'browse',
            'https://linux.do/apps',
            'https://linux.do/apps/019a2a58?next=/login#gift'
          ),
          'https://linux.do/apps/019a2a58?next=/login#gift'
        )
        assert.equal(shouldNavigateBackInsideModal(false, true, 'https://linux.do/challenge?pivot=1'), false)
        assert.equal(shouldNavigateBackInsideModal(false, true, 'https://linux.do/challenge-topic'), true)

        // Runtime Scenario A: HiddenApiWebHost.probeOrigin zero-JS guard on /challenge & 403 challenge,
        // while allowing retryIndex >= 1 on non-/challenge HTTP 200 challenge DOMs.
        {
          const wvHost = HarmonyLindoWebViewHost.shared()
          const prevReg = wvHost.registered
          const prevChl = wvHost.mainFrameChallenge
          const prevInt = wvHost.interactiveRequired
          try {
            let jsCalls = 0
            let leftHostCalls = 0
            const fakeHidden = Object.assign(new HiddenApiWebHost(), {
              pageEpoch: 7,
              bridge: {
                markOriginLeftValidHost: () => { leftHostCalls += 1 },
                markOriginCommitted: () => {},
              },
              controller: {
                runJavaScript: async () => {
                  jsCalls += 1
                  return '"interactive"'
                },
              },
            })
            wvHost.registered = true
            wvHost.mainFrameChallenge = false
            await fakeHidden.probeOrigin('https://linux.do/challenge', 0)
            assert.equal(jsCalls, 0, 'probeOrigin must execute 0 JS calls on /challenge')
            assert.equal(leftHostCalls, 1)

            wvHost.mainFrameChallenge = true
            await fakeHidden.probeOrigin('https://linux.do/', 0)
            assert.equal(jsCalls, 0, 'probeOrigin retryIndex=0 must execute 0 JS calls when HTTP 403 mainFrameChallenge is active')
            assert.equal(leftHostCalls, 2)

            // Non-/challenge HTTP 200 challenge DOM retry (retryIndex=1) must still promote interactiveRequired.
            wvHost.interactiveRequired = false
            await fakeHidden.probeOrigin('https://linux.do/', 1)
            assert.equal(jsCalls, 1, 'probeOrigin retryIndex=1 on non-/challenge root must execute to promote interactiveRequired')
            assert.equal(wvHost.interactiveRequired, true)
          } finally {
            wvHost.registered = prevReg
            wvHost.mainFrameChallenge = prevChl
            wvHost.interactiveRequired = prevInt
          }
        }

        // Runtime Scenario B: WebModalOverlay in 'browse' mode (LDC red envelope & mini-app)
        // marks challenged clearance, purges cookies, blocks Back on /challenge, and restores exact target URL.
        {
          const wvHost = HarmonyLindoWebViewHost.shared()
          const origPurge = wvHost.purgeAllForumClearanceCookies.bind(wvHost)
          const bridgeInst = B.shared()
          const origNoteChl = bridgeInst.noteChallengedClearance.bind(bridgeInst)
          const origNoteRot = bridgeInst.noteVerifyRotatedFromCookieJar.bind(bridgeInst)
          let purgeCalls = 0
          let noteChlCalls = 0
          const loadedUrls = []
          let backwardCalls = 0
          wvHost.purgeAllForumClearanceCookies = async () => { purgeCalls += 1 }
          bridgeInst.noteChallengedClearance = () => { noteChlCalls += 1 }
          bridgeInst.noteVerifyRotatedFromCookieJar = () => 'cf_fresh_tier2'
          try {
            const browseModal = Object.assign(new WebModalOverlay(), {
              mode: 'browse',
              url: 'https://credit.linux.do/redenvelope/888',
              currentUrl: 'https://linux.do/challenge?pivot=1',
              alreadyPivotedToChallenge: true,
              pivotedFromUrl: 'https://linux.do/session/sso_provider?sso=1&sig=2',
              returningFromChallenge: false,
              controllerAttached: true,
              renderExited: false,
              disposed: false,
              completed: false,
              pivotEpoch: 1,
              controller: {
                accessBackward: () => true,
                backward: () => { backwardCalls += 1 },
                stop: () => {},
                refresh: () => {},
                loadUrl: (u) => { loadedUrls.push(u) },
              },
            })
            assert.equal(
              browseModal.handleSystemBack(),
              false,
              'Back press while pivoted on /challenge in browse mode must dismiss rather than step back into 403 loop'
            )
            assert.equal(backwardCalls, 0)

            browseModal.handleToolbarRefresh()
            await new Promise((r) => setTimeout(r, 10))
            assert.equal(noteChlCalls, 1, 'handleToolbarRefresh must mark pre-refresh cf_clearance challenged before purging')
            assert.equal(purgeCalls, 1, 'handleToolbarRefresh must purge challenged clearance cookies')
            assert.equal(loadedUrls[loadedUrls.length - 1], 'https://credit.linux.do/redenvelope/888')

            // Direct mini-app tapped inside /apps restores exact mini-app query+fragment after /challenge completion.
            browseModal.url = 'https://linux.do/apps'
            browseModal.currentUrl = 'https://linux.do/challenge'
            browseModal.alreadyPivotedToChallenge = true
            browseModal.pivotedFromUrl = 'https://linux.do/apps/019a2a58?next=/login#gift'
            browseModal.returningFromChallenge = false
            browseModal.completeTier2ChallengeAndReturnToInitialUrl()
            await new Promise((r) => setTimeout(r, 20))
            assert.equal(loadedUrls[loadedUrls.length - 1], 'https://linux.do/apps/019a2a58?next=/login#gift')

            // Post-challenge healthy sub-page refresh must NOT purge freshly minted cf_clearance or yank back to pre-pivot URL.
            let refreshCalls = 0
            browseModal.controller.refresh = () => { refreshCalls += 1 }
            browseModal.currentUrl = 'https://linux.do/apps/019a2a58/subpage'
            browseModal.alreadyPivotedToChallenge = true
            browseModal.pivotedFromUrl = ''
            browseModal.returningFromChallenge = false
            browseModal.challengeCount = 0
            browseModal.handleToolbarRefresh()
            await new Promise((r) => setTimeout(r, 10))
            assert.equal(noteChlCalls, 1, 'healthy sub-page refresh after solving challenge must not mark fresh cf_clearance challenged')
            assert.equal(purgeCalls, 1, 'healthy sub-page refresh after solving challenge must not purge cookies')
            assert.equal(refreshCalls, 1, 'healthy sub-page refresh must reload current page in place')
          } finally {
            wvHost.purgeAllForumClearanceCookies = origPurge
            bridgeInst.noteChallengedClearance = origNoteChl
            bridgeInst.noteVerifyRotatedFromCookieJar = origNoteRot
          }
        }
      } finally {
        PreferenceBackend.pref = prevPref
      }
    }

    Report('rust_core_behavioral_contracts', {
      liveRustSyncCalls,
      routeMatrixCases,
      singleTrackCoreVerified: true,
    })

    // v1.2.8: Direct Topic ID search, only_me reader filter, suspended profile card & notification toggle contracts
    {
      const SR = load('core/site/LinuxDoSiteRules').LinuxDoSiteRules
      const h1 = SR.searchDirectTopicTarget('#3374964')
      assert.equal(h1?.isExplicit, true)
      assert.equal(h1?.route?.topicId, 3374964)
      const h2 = SR.searchDirectTopicTarget('t/3374964/28')
      assert.equal(h2?.isExplicit, true)
      assert.equal(h2?.route?.postNumber, 28)
      const h3 = SR.searchDirectTopicTarget('p/987654')
      assert.equal(h3?.isExplicit, true)
      assert.equal(h3?.route?.kind, 'post')
      assert.equal(h3?.route?.postId, 987654)
      const h4 = SR.searchDirectTopicTarget('3374964')
      assert.equal(h4?.isExplicit, false)
      assert.equal(h4?.route?.topicId, 3374964)
      const h5 = SR.searchDirectTopicTarget('80/443')
      assert.equal(h5?.isExplicit, false)
      assert.equal(h5?.route?.topicId, 80)
      assert.equal(h5?.route?.postNumber, 443)
      assert.equal(SR.searchDirectTopicTarget('0'), null)
      assert.equal(SR.searchDirectTopicTarget('#3374964/0'), null)
      assert.equal(SR.searchDirectTopicTarget('t/3374964/0'), null)
      assert.equal(SR.searchDirectTopicTarget('#3374964/9999999999'), null)
      assert.equal(SR.searchDirectTopicTarget('9999999999'), null)

      // PublicUserCardModel maps suspended/silenced/profileHidden from Rust Core fetch_public_user_profile
      const activeDC = lib.DiscourseClient || C
      const origCallDisc = activeDC.callDiscourse
      try {
        activeDC.callDiscourse = async (op) => {
          assert.equal(op, 'fetch_public_user_profile')
          return {
            ok: true,
            status: 200,
            data: {
              id: 77,
              username: 'banned_demo',
              rawName: 'Banned User',
              canChatUser: false,
              canFollow: false,
              isSuspended: true,
              isPermanentlySuspended: true,
              suspendedTill: '3025-01-01',
              suspendReason: '违规刷屏广告',
              profileHidden: true,
            },
          }
        }
        const cardRes = await activeDC.fetchPublicUserCard('banned_demo')
        assert.equal(cardRes.ok, true)
        assert.equal(cardRes.data.isSuspended, true)
        assert.equal(cardRes.data.isPermanentlySuspended, true)
        assert.equal(cardRes.data.suspendReason, '违规刷屏广告')
        assert.equal(cardRes.data.canFollow, false)
        assert.equal(cardRes.data.canChatUser, false)
        assert.equal(cardRes.data.profileHidden, true)
      } finally {
        activeDC.callDiscourse = origCallDisc
      }

      // TopicDetailView 'only_me' filter gates unauthenticated guests and filters by currentUsername when logged in
      const { TopicDetailView: TDV } = load('pages/TopicDetailView')
      const origFetchDetail = activeDC.fetchTopicDetail
      try {
        let loginPrompts = 0
        let fetchedFilterUsers = []
        activeDC.fetchTopicDetail = async (_tid, _floor, filterUser, summary) => {
          fetchedFilterUsers.push([filterUser, summary])
          const td = new lib.TopicDetail()
          td.id = 5566
          td.postsCount = 10
          const p1 = new lib.PostItem()
          p1.id = 1
          p1.postNumber = 1
          p1.username = 'op_author'
          const p8 = new lib.PostItem()
          p8.id = 8
          p8.postNumber = 8
          p8.username = 'lucas_me'
          td.posts = [p1, p8]
          return new lib.ApiResult(true, td, 200)
        }
        const baseDetail = new lib.TopicDetail()
        baseDetail.id = 5566
        baseDetail.opUsername = 'op_author'
        baseDetail.postsCount = 10
        const readerView = Object.assign(new TDV(), {
          disposed: false,
          detail: baseDetail,
          lastResetTopicId: 5566,
          filterMode: 'all',
          isLoggedIn: false,
          currentUsername: '',
          onRequireLogin: () => { loginPrompts += 1 },
          onDetailUpdated: (d) => { readerView.detail = d },
          emitOpenTopicStateNow: noop,
        })
        await readerView.switchFilterMode('only_me')
        assert.equal(loginPrompts, 1, 'Guest tapping only_me must prompt login')
        assert.equal(readerView.filterMode, 'all')

        readerView.isLoggedIn = true
        readerView.currentUsername = 'lucas_me'
        await readerView.switchFilterMode('only_me')
        assert.equal(readerView.filterMode, 'only_me')
        assert.deepEqual(fetchedFilterUsers, [['lucas_me', false]])
        const { normalizeOpenTopicFilterMode } = load('ui/CommunityCustomization')
        assert.equal(normalizeOpenTopicFilterMode('only_me'), 'only_me')
      } finally {
        activeDC.fetchTopicDetail = origFetchDetail
      }

      // HarmonyLocalNotificationBridge respects enabled: false by clearing delivered banners via Core
      const { HarmonyLocalNotificationBridge: NotifyBridge } = load('core/notify/HarmonyLocalNotificationBridge')
      let clearedCalls = []
      NotifyBridge.setCustomBadgeClearHook((badge, clearAll, slots) => {
        clearedCalls.push([badge, clearAll, slots])
      })
      try {
        const disabledDec = NotifyBridge.evaluateAndDeliver({
          scope: 'harmony_v128_test',
          owner: 'lucas_me',
          notifications: 3,
          privateMessages: 1,
          chatUnread: 0,
          appInForeground: false,
          activeSurface: 'other',
          enabled: false,
          forumReady: true,
          chatReady: true,
        })
        assert.equal(disabledDec.shouldNotify, false)
        assert.equal(disabledDec.clearAllDelivered, true)
        assert.equal(clearedCalls.length >= 1 && clearedCalls[clearedCalls.length - 1][1], true)
      } finally {
        NotifyBridge.setCustomBadgeClearHook(null)
      }
      Report('v128_seven_features_parity', {
        directSearchId: true,
        suspendedProfile: true,
        onlyMeFilter: true,
        notifyToggleDisableClears: true,
      })
    }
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
