import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { connection, http } from '@kit.NetworkKit';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { normalizeAbsoluteLinuxDoUrl } from '../theme/LinDoPalette';
import { ArkWebApiBridge } from './ArkWebApiBridge';
import { EchGatewayBridge } from './EchGatewayBridge';

class NetStackImageAttempt {
  status: number;
  bytes: Uint8Array | null;

  constructor(status: number, bytes: Uint8Array | null) {
    this.status = status;
    this.bytes = bytes;
  }
}

/**
 * ECH 感知的图片磁盘 + 内存缓存（解决 ArkUI `Image(httpsUrl)` 不走 ArkWeb `ProxyController` 导致无 VPN 超时的问题）：
 * - 对 ECH MITM 域名通过 `usingProxy: 127.0.0.1:<port>` + `caPath: <ech_ca/ca_cert.pem>` 下载并落盘到沙箱缓存；
 * - 第一方 `https://linux.do/` 资源严格走同源 `ArkWebApiBridge.fetchBinaryBase64`，绝不降级到无 Cookie NetStack；
 * - 对 CDN（如 `cdn.ldstatic.com`）NetStack 请求附加与 ArkWeb Chromium 主版本一致的低熵 Client Hints，遇本地 ECH 502 自动轮换 Sticky IP 重试一次；
 * - 内存索引采用真 LRU 淘汰（超 600 条淘汰最旧条目至 500 条），避免全量清零抖动。
 */
export class EchImageCache {
  private static cacheDir: string = '';
  private static memoryUriMap: Map<string, string> = new Map<string, string>();
  private static pathMap: Map<string, string> = new Map<string, string>();
  private static inFlight: Map<string, Promise<string>> = new Map<string, Promise<string>>();
  private static activeCount: number = 0;
  private static waitQueue: Array<() => void> = [];
  private static readonly MAX_CONCURRENT: number = 6;
  private static readonly MAX_MEMORY_ENTRIES: number = 600;
  private static readonly TARGET_MEMORY_ENTRIES: number = 500;
  private static readonly MAX_DISK_FILES: number = 1000;
  private static readonly MAX_DISK_BYTES: number = 180 * 1024 * 1024;
  private static readonly MAX_IMAGE_DOWNLOAD_BYTES: number = 25 * 1024 * 1024;
  private static readonly CHROME_MAJOR_REGEX: RegExp = /(?:Chrome|CriOS)\/(\d+)\./;
  private static readonly GREASE_CHARS: string[] = [' ', '(', ':', '-', '.', '/', ')', ';', '=', '?', '_'];
  private static readonly GREASE_VERSIONS: string[] = ['8', '99', '24'];
  private static readonly BRAND_ORDERS: number[][] = [
    [0, 1, 2],
    [0, 2, 1],
    [1, 0, 2],
    [1, 2, 0],
    [2, 0, 1],
    [2, 1, 0]
  ];
  private static writesSincePrune: number = 0;
  private static cacheEpoch: number = 0;
  private static base64Helper: util.Base64Helper = new util.Base64Helper();

  static getCacheEpoch(): number {
    return EchImageCache.cacheEpoch;
  }

  static init(context: common.Context): void {
    const dir: string = context.cacheDir + '/ech_images';
    EchImageCache.cacheDir = dir;
    try {
      if (!fileIo.accessSync(dir)) {
        fileIo.mkdirSync(dir);
      }
    } catch (_err) {
      try {
        fileIo.mkdirSync(dir);
      } catch (_mkErr) {
        // ignore if already exists
      }
    }
    EchImageCache.sweepOrphanTempFiles();
  }

  private static sweepOrphanTempFiles(): void {
    if (EchImageCache.cacheDir.length === 0) {
      return;
    }
    try {
      const files: string[] = fileIo.listFileSync(EchImageCache.cacheDir);
      for (let i = 0; i < files.length; i++) {
        if (files[i].includes('.tmp_')) {
          try {
            fileIo.unlinkSync(EchImageCache.cacheDir + '/' + files[i]);
          } catch (_err) {
            // ignore
          }
        }
      }
    } catch (_err) {
      // ignore
    }
  }

  static evictCachedUrl(rawUrl: string): void {
    const norm: string = EchImageCache.normalizeImageUrl(rawUrl);
    if (norm.length === 0) {
      return;
    }
    EchImageCache.memoryUriMap.delete(norm);
    const cachedPath: string | undefined = EchImageCache.pathMap.get(norm);
    EchImageCache.pathMap.delete(norm);
    const targetPath: string = cachedPath !== undefined && cachedPath.length > 0
      ? cachedPath
      : (EchImageCache.cacheDir.length > 0 ? EchImageCache.buildDiskPath(norm) : '');
    if (targetPath.length > 0) {
      try {
        if (fileIo.accessSync(targetPath)) {
          fileIo.unlinkSync(targetPath);
        }
      } catch (_err) {
        // ignore
      }
    }
  }

  static getCachedFilePath(rawUrl: string): string {
    const norm: string = EchImageCache.normalizeImageUrl(rawUrl);
    if (norm.length === 0) {
      return '';
    }
    const mem: string | undefined = EchImageCache.pathMap.get(norm);
    if (mem !== undefined) {
      try {
        if (fileIo.accessSync(mem)) {
          EchImageCache.touchMemoryLru(norm);
          return mem;
        }
      } catch (_err) {
        // fall through
      }
    }
    if (EchImageCache.cacheDir.length === 0) {
      return '';
    }
    const candidate: string = EchImageCache.buildDiskPath(norm);
    try {
      if (fileIo.accessSync(candidate)) {
        const st: fileIo.Stat = fileIo.statSync(candidate);
        if (st.size > 32) {
          EchImageCache.putPathOnlyLru(norm, candidate);
          return candidate;
        }
      }
    } catch (_err) {
      // ignore
    }
    return '';
  }

  static resolveLocalUri(rawUrl: string): Promise<string> {
    const norm: string = EchImageCache.normalizeImageUrl(rawUrl);
    if (norm.length === 0) {
      return Promise.resolve('');
    }
    if (norm.startsWith('file://') || norm.startsWith('data:')) {
      return Promise.resolve(norm);
    }
    const existingMem: string | undefined = EchImageCache.memoryUriMap.get(norm);
    if (existingMem !== undefined) {
      const memPath: string | undefined = EchImageCache.pathMap.get(norm);
      if (memPath === undefined || memPath.length === 0) {
        EchImageCache.memoryUriMap.delete(norm);
      } else {
        try {
          if (fileIo.accessSync(memPath)) {
            EchImageCache.touchMemoryLru(norm);
            return Promise.resolve(existingMem);
          }
        } catch (_err) {
          // stale path -> evict below
        }
        EchImageCache.memoryUriMap.delete(norm);
        EchImageCache.pathMap.delete(norm);
      }
    }
    if (EchImageCache.cacheDir.length > 0) {
      const diskPath: string = EchImageCache.buildDiskPath(norm);
      try {
        if (fileIo.accessSync(diskPath)) {
          const st: fileIo.Stat = fileIo.statSync(diskPath);
          if (st.size > 32) {
            const uri: string = fileUri.getUriFromPath(diskPath);
            EchImageCache.putMemoryUri(norm, uri, diskPath);
            return Promise.resolve(uri);
          }
        }
      } catch (_err) {
        // download below
      }
    }
    const existingFlight: Promise<string> | undefined = EchImageCache.inFlight.get(norm);
    if (existingFlight !== undefined) {
      return existingFlight;
    }
    const promise: Promise<string> = EchImageCache.downloadAndCache(norm).finally(() => {
      EchImageCache.inFlight.delete(norm);
    });
    EchImageCache.inFlight.set(norm, promise);
    return promise;
  }

  static clearDiskCache(): number {
    EchImageCache.cacheEpoch += 1;
    EchImageCache.memoryUriMap.clear();
    EchImageCache.pathMap.clear();
    if (EchImageCache.cacheDir.length === 0) {
      return 0;
    }
    let deleted: number = 0;
    try {
      const files: string[] = fileIo.listFileSync(EchImageCache.cacheDir);
      for (let i = 0; i < files.length; i++) {
        const p: string = EchImageCache.cacheDir + '/' + files[i];
        try {
          fileIo.unlinkSync(p);
          deleted += 1;
        } catch (_err) {
          // ignore
        }
      }
    } catch (_err) {
      // ignore
    }
    return deleted;
  }

  private static normalizeImageUrl(rawUrl: string): string {
    const t: string = rawUrl.trim();
    if (t.length === 0 || t.startsWith('uploading://')) {
      return '';
    }
    if (t.startsWith('file://') || t.startsWith('data:')) {
      return t;
    }
    return normalizeAbsoluteLinuxDoUrl(t);
  }

  private static touchMemoryLru(url: string): void {
    const existingUri: string | undefined = EchImageCache.memoryUriMap.get(url);
    if (existingUri !== undefined) {
      EchImageCache.memoryUriMap.delete(url);
      EchImageCache.memoryUriMap.set(url, existingUri);
    }
    const existingPath: string | undefined = EchImageCache.pathMap.get(url);
    if (existingPath !== undefined) {
      EchImageCache.pathMap.delete(url);
      EchImageCache.pathMap.set(url, existingPath);
    }
  }

  private static evictMemoryLruIfNeeded(): void {
    if (EchImageCache.memoryUriMap.size > EchImageCache.MAX_MEMORY_ENTRIES) {
      const toRemove: string[] = [];
      let excess: number = EchImageCache.memoryUriMap.size - EchImageCache.TARGET_MEMORY_ENTRIES;
      EchImageCache.memoryUriMap.forEach((_val: string, key: string) => {
        if (excess > 0) {
          toRemove.push(key);
          excess -= 1;
        }
      });
      for (let i = 0; i < toRemove.length; i++) {
        EchImageCache.memoryUriMap.delete(toRemove[i]);
        EchImageCache.pathMap.delete(toRemove[i]);
      }
    }
    if (EchImageCache.pathMap.size > EchImageCache.MAX_MEMORY_ENTRIES) {
      const toRemovePath: string[] = [];
      let excessPath: number = EchImageCache.pathMap.size - EchImageCache.TARGET_MEMORY_ENTRIES;
      EchImageCache.pathMap.forEach((_val: string, key: string) => {
        if (excessPath > 0) {
          toRemovePath.push(key);
          excessPath -= 1;
        }
      });
      for (let i = 0; i < toRemovePath.length; i++) {
        EchImageCache.pathMap.delete(toRemovePath[i]);
        EchImageCache.memoryUriMap.delete(toRemovePath[i]);
      }
    }
  }

  private static putPathOnlyLru(url: string, path: string): void {
    if (path.length === 0) {
      return;
    }
    EchImageCache.pathMap.delete(url);
    EchImageCache.pathMap.set(url, path);
    EchImageCache.evictMemoryLruIfNeeded();
  }

  private static putMemoryUri(url: string, uri: string, path: string): void {
    EchImageCache.memoryUriMap.delete(url);
    EchImageCache.memoryUriMap.set(url, uri);
    if (path.length > 0) {
      EchImageCache.pathMap.delete(url);
      EchImageCache.pathMap.set(url, path);
    }
    EchImageCache.evictMemoryLruIfNeeded();
  }

  private static buildDiskPath(url: string): string {
    const hash: string = EchImageCache.hashUrl(url);
    const ext: string = EchImageCache.inferExtension(url);
    return EchImageCache.cacheDir + '/' + hash + '.' + ext;
  }

  static inferExtension(url: string): string {
    const clean: string = url.split('?')[0].split('#')[0].toLowerCase();
    if (clean.endsWith('.png')) {
      return 'png';
    }
    if (clean.endsWith('.webp')) {
      return 'webp';
    }
    if (clean.endsWith('.gif')) {
      return 'gif';
    }
    if (clean.endsWith('.jpeg')) {
      return 'jpeg';
    }
    if (clean.endsWith('.jpg')) {
      return 'jpg';
    }
    if (clean.endsWith('.svg')) {
      return 'svg';
    }
    return 'img';
  }

  private static hashUrl(input: string): string {
    let h1: number = 0x811c9dc5;
    let h2: number = 0x9e3779b9;
    for (let i = 0; i < input.length; i++) {
      const c: number = input.charCodeAt(i);
      h1 = Math.imul(h1 ^ c, 0x01000193) >>> 0;
      h2 = Math.imul(h2 ^ (c + i), 0x85ebca6b) >>> 0;
    }
    return h1.toString(16).padStart(8, '0') + h2.toString(16).padStart(8, '0');
  }

  private static acquireSlot(): Promise<void> {
    if (EchImageCache.activeCount < EchImageCache.MAX_CONCURRENT) {
      EchImageCache.activeCount += 1;
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      EchImageCache.waitQueue.push(resolve);
    });
  }

  private static releaseSlot(): void {
    const next: (() => void) | undefined = EchImageCache.waitQueue.shift();
    if (next !== undefined) {
      next();
    } else {
      EchImageCache.activeCount = Math.max(0, EchImageCache.activeCount - 1);
    }
  }

  private static isValidImagePayload(bytes: Uint8Array): boolean {
    if (bytes.length <= 32) {
      return false;
    }
    // Reject HTML challenge/error pages accidentally saved as images (including leading whitespace/BOM)
    let firstIdx: number = 0;
    while (
      firstIdx < bytes.length &&
      firstIdx < 32 &&
      (bytes[firstIdx] === 0x20 || bytes[firstIdx] === 0x09 || bytes[firstIdx] === 0x0a || bytes[firstIdx] === 0x0d)
    ) {
      firstIdx += 1;
    }
    if (firstIdx < bytes.length && bytes[firstIdx] === 0x3c) { // '<'
      const end: number = Math.min(bytes.length, firstIdx + 64);
      let head: string = '';
      for (let i = firstIdx; i < end; i++) {
        head += String.fromCharCode(bytes[i]);
      }
      const lower: string = head.trim().toLowerCase();
      if (lower.startsWith('<!doctype') || lower.startsWith('<html') || lower.startsWith('<head')) {
        return false;
      }
    }
    return true;
  }

  private static pruneDiskCacheIfNeeded(): void {
    if (EchImageCache.cacheDir.length === 0) {
      return;
    }
    try {
      const files: string[] = fileIo.listFileSync(EchImageCache.cacheDir);
      if (files.length <= EchImageCache.MAX_DISK_FILES) {
        let quickBytes: number = 0;
        for (let i = 0; i < files.length; i++) {
          try {
            quickBytes += fileIo.statSync(EchImageCache.cacheDir + '/' + files[i]).size;
          } catch (_err) {
            // ignore
          }
        }
        if (quickBytes <= EchImageCache.MAX_DISK_BYTES) {
          return;
        }
      }
      const entries: Array<Array<Object>> = [];
      let totalBytes: number = 0;
      for (let i = 0; i < files.length; i++) {
        const fullPath: string = EchImageCache.cacheDir + '/' + files[i];
        try {
          const st: fileIo.Stat = fileIo.statSync(fullPath);
          totalBytes += st.size;
          entries.push([fullPath, st.mtime, st.size]);
        } catch (_err) {
          // ignore
        }
      }
      entries.sort((a: Array<Object>, b: Array<Object>) => (a[1] as number) - (b[1] as number));
      const targetFiles: number = Math.floor(EchImageCache.MAX_DISK_FILES * 0.8);
      const targetBytes: number = Math.floor(EchImageCache.MAX_DISK_BYTES * 0.8);
      let remainingFiles: number = entries.length;
      for (let i = 0; i < entries.length && (remainingFiles > targetFiles || totalBytes > targetBytes); i++) {
        const p: string = entries[i][0] as string;
        const sz: number = entries[i][2] as number;
        try {
          fileIo.unlinkSync(p);
          remainingFiles -= 1;
          totalBytes = Math.max(0, totalBytes - sz);
        } catch (_err) {
          // ignore
        }
      }
    } catch (_err) {
      // ignore prune error
    }
  }

  private static async downloadAndCache(url: string): Promise<string> {
    await EchImageCache.acquireSlot();
    const epochAtStart: number = EchImageCache.cacheEpoch;
    try {
      const bytes: Uint8Array | null = await EchImageCache.fetchImageBytes(url);
      if (bytes === null || !EchImageCache.isValidImagePayload(bytes)) {
        return '';
      }
      if (EchImageCache.cacheDir.length === 0) {
        return '';
      }
      const finalPath: string = EchImageCache.buildDiskPath(url);
      const tmpPath: string = finalPath + '.tmp_' + Date.now().toString() + '_' + Math.floor(Math.random() * 10000).toString();
      let f: fileIo.File | null = null;
      let renamed: boolean = false;
      try {
        f = fileIo.openSync(
          tmpPath,
          fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY
        );
        fileIo.writeSync(f.fd, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
        fileIo.closeSync(f);
        f = null;
        fileIo.renameSync(tmpPath, finalPath);
        renamed = true;
      } finally {
        if (f !== null) {
          try {
            fileIo.closeSync(f);
          } catch (_closeErr) {
            // ignore
          }
        }
        if (!renamed) {
          try {
            fileIo.unlinkSync(tmpPath);
          } catch (_unlinkErr) {
            // ignore
          }
        }
      }
      const uri: string = fileUri.getUriFromPath(finalPath);
      if (epochAtStart === EchImageCache.cacheEpoch) {
        EchImageCache.putMemoryUri(url, uri, finalPath);
      }
      EchImageCache.writesSincePrune += 1;
      if (EchImageCache.writesSincePrune >= 40) {
        EchImageCache.writesSincePrune = 0;
        EchImageCache.pruneDiskCacheIfNeeded();
      }
      return uri;
    } catch (err) {
      DiagnosticLogger.warn('NETWORK', 'EchImageCache', 'Save failed url=' + url + ' err=' + JSON.stringify(err));
      return '';
    } finally {
      EchImageCache.releaseSlot();
    }
  }

  private static isFirstPartyOriginHost(host: string): boolean {
    return host === 'linux.do' || host.endsWith('.linux.do');
  }

  private static isLinuxDoAssetHost(host: string): boolean {
    return host === 'linux.do' || host.endsWith('.linux.do') || host === 'ldstatic.com' || host.endsWith('.ldstatic.com');
  }

  private static isExactLinuxDoOriginUrl(url: string): boolean {
    const lower: string = url.trim().toLowerCase();
    return lower.startsWith('https://linux.do/') || lower.startsWith('https://linux.do:443/');
  }

  /**
   * 对齐 Android `ClientHints.kt:21-67` 的 Chromium 低熵 Client Hints GREASE 置换算法，
   * 确保对 CDN（如 `cdn.ldstatic.com`）发起 NetStack 请求时 UA 与 `sec-ch-ua*` 严格一致。
   */
  private static applyChromiumClientHints(hdr: Record<string, string>, userAgent: string): void {
    if (userAgent.length === 0) {
      return;
    }
    if (!userAgent.includes('Chrome/') && !userAgent.includes('CriOS/')) {
      return;
    }
    const match: RegExpMatchArray | null = userAgent.match(EchImageCache.CHROME_MAJOR_REGEX);
    if (match === null) {
      return;
    }
    const majorStr: string = (match[1] ?? '').trim();
    const seed: number = parseInt(majorStr, 10);
    if (isNaN(seed) || seed < 89) {
      return;
    }
    const chars: string[] = EchImageCache.GREASE_CHARS;
    const versions: string[] = EchImageCache.GREASE_VERSIONS;
    const c1: string = chars[seed % chars.length];
    const c2: string = chars[(seed + 1) % chars.length];
    const greaseBrand: string = 'Not' + c1 + 'A' + c2 + 'Brand';
    const greaseVer: string = versions[seed % versions.length];

    let productBrand: string = 'Google Chrome';
    if (userAgent.includes('Edg/') || userAgent.includes('EdgA/')) {
      productBrand = 'Microsoft Edge';
    } else if (userAgent.includes('; wv)') || userAgent.includes(' wv)')) {
      productBrand = 'Android WebView';
    }

    const brandNames: string[] = [greaseBrand, 'Chromium', productBrand];
    const brandVers: string[] = [greaseVer, majorStr, majorStr];
    const order: number[] = EchImageCache.BRAND_ORDERS[seed % EchImageCache.BRAND_ORDERS.length];
    const parts: string[] = [];
    for (let i = 0; i < order.length; i++) {
      const idx: number = order[i];
      parts.push('"' + brandNames[idx] + '";v="' + brandVers[idx] + '"');
    }

    const lowerUa: string = userAgent.toLowerCase();
    const isMobile: boolean = lowerUa.includes('mobile');
    let platform: string = 'Linux';
    if (lowerUa.includes('openharmony') || lowerUa.includes('harmonyos')) {
      platform = 'OpenHarmony';
    } else if (lowerUa.includes('android')) {
      platform = 'Android';
    } else if (lowerUa.includes('windows')) {
      platform = 'Windows';
    } else if (lowerUa.includes('macintosh') || lowerUa.includes('mac os x')) {
      platform = 'macOS';
    } else if (lowerUa.includes('iphone') || lowerUa.includes('ipad')) {
      platform = 'iOS';
    }

    hdr['sec-ch-ua'] = parts.join(', ');
    hdr['sec-ch-ua-mobile'] = isMobile ? '?1' : '?0';
    hdr['sec-ch-ua-platform'] = '"' + platform + '"';
  }

  private static async requestImageViaNetStack(
    url: string,
    host: string,
    hdr: Record<string, string>,
    useEch: boolean
  ): Promise<NetStackImageAttempt> {
    const req: http.HttpRequest = http.createHttp();
    let httpStatus: number = 0;
    try {
      const opts: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: hdr,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        maxLimit: EchImageCache.MAX_IMAGE_DOWNLOAD_BYTES,
        connectTimeout: 8000,
        readTimeout: 15000
      };
      if (useEch) {
        const proxySpec: connection.HttpProxy = {
          host: '127.0.0.1',
          port: EchGatewayBridge.getListenPort(),
          exclusionList: []
        };
        opts.usingProxy = proxySpec;
        const caPath: string = EchGatewayBridge.getCaCertPath();
        if (caPath.length > 0) {
          opts.caPath = caPath;
        }
      }
      const res: http.HttpResponse = await req.request(url, opts);
      httpStatus = res.responseCode;
      if (httpStatus >= 200 && httpStatus < 300 && res.result instanceof ArrayBuffer) {
        const bytes: Uint8Array = new Uint8Array(res.result);
        if (EchImageCache.isValidImagePayload(bytes)) {
          return new NetStackImageAttempt(httpStatus, bytes);
        }
      }
    } catch (err) {
      DiagnosticLogger.warn('NETWORK', 'EchImageCache', 'NetStack fetch failed host=' + host + ' err=' + JSON.stringify(err));
    } finally {
      try {
        req.destroy();
      } catch (_err) {
        // ignore
      }
    }
    return new NetStackImageAttempt(httpStatus, null);
  }

  private static async fetchImageBytes(url: string): Promise<Uint8Array | null> {
    const host: string = EchGatewayBridge.extractHostFromUrl(url);
    // 严格单栈隔离（对齐 Android `AndroidRichMediaBridge.kt:349-364`）：
    // 第一方 `https://linux.do/` 资源只允许走同源 ArkWeb `fetch(credentials: 'include')`，
    // 失败时直接返回 null，严禁降级到无 Cookie NetStack 以免触发匿名 Cloudflare/403 风控。
    if (EchImageCache.isExactLinuxDoOriginUrl(url)) {
      const b64: string = await ArkWebApiBridge.shared().fetchBinaryBase64(url);
      if (b64.length > 0) {
        try {
          const decoded: Uint8Array = EchImageCache.base64Helper.decodeSync(b64);
          if (EchImageCache.isValidImagePayload(decoded)) {
            return decoded;
          }
        } catch (_decErr) {
          return null;
        }
      }
      return null;
    }

    const hdr: Record<string, string> = {
      'Accept': 'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8'
    };
    const ua: string = ArkWebApiBridge.shared().getUserAgent();
    if (ua.length > 0) {
      hdr['User-Agent'] = ua;
    }
    if (EchImageCache.isLinuxDoAssetHost(host)) {
      hdr['Referer'] = 'https://linux.do/';
      hdr['Sec-Fetch-Dest'] = 'image';
      hdr['Sec-Fetch-Mode'] = 'no-cors';
      hdr['Sec-Fetch-Site'] = EchImageCache.isFirstPartyOriginHost(host) ? 'same-origin' : 'cross-site';
      EchImageCache.applyChromiumClientHints(hdr, ua);
    }

    const useEch: boolean = EchGatewayBridge.isGatewayActive() && EchGatewayBridge.shouldMitmHost(host);
    const firstAttempt: NetStackImageAttempt = await EchImageCache.requestImageViaNetStack(url, host, hdr, useEch);
    if (firstAttempt.bytes !== null) {
      return firstAttempt.bytes;
    }

    // 本地 ECH 代理返回 502（如边缘节点连接重置）时，轮换 Sticky IP 并仅重试一次
    if (useEch && firstAttempt.status === 502) {
      DiagnosticLogger.warn('NETWORK', 'EchImageCache', 'Local ECH 502 (image_local_502) host=' + host + ', rotating sticky IP and retrying once');
      EchGatewayBridge.rotateStickyIp('image_local_502');
      const retryUseEch: boolean = EchGatewayBridge.isGatewayActive() && EchGatewayBridge.shouldMitmHost(host);
      const retryAttempt: NetStackImageAttempt = await EchImageCache.requestImageViaNetStack(url, host, hdr, retryUseEch);
      if (retryAttempt.bytes !== null) {
        return retryAttempt.bytes;
      }
    }

    // Fallback via Hidden ArkWeb fetch for other first-party *.linux.do subdomains
    if (EchImageCache.isFirstPartyOriginHost(host)) {
      const b64: string = await ArkWebApiBridge.shared().fetchBinaryBase64(url);
      if (b64.length > 0) {
        try {
          const decoded: Uint8Array = EchImageCache.base64Helper.decodeSync(b64);
          if (EchImageCache.isValidImagePayload(decoded)) {
            return decoded;
          }
        } catch (_decErr) {
          return null;
        }
      }
    }
    return null;
  }
}
