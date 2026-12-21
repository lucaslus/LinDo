import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { connection, http } from '@kit.NetworkKit';
import { image } from '@kit.ImageKit';
import { ImageDownloadQueue, ImageSlot } from './ImageDownloadQueue';
import { AvatarMemoryCache } from './AvatarMemoryCache';
import { AvatarTiming, DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { normalizeAbsoluteLinuxDoUrl } from '../theme/LinDoPalette';
import { ArkWebApiBridge, BinaryFetchResult, SvgWebRasterOutcome } from './ArkWebApiBridge';
import { DiscourseClient } from './DiscourseClient';
import { EchGatewayBridge } from './EchGatewayBridge';
import { NetworkPolicyEngine } from './NetworkPolicyEngine';
import {
  buildSvgRasterPlanFromBytes,
  isSvgPayloadBytes,
  MAX_RAW_SVG_FALLBACK_BYTES,
  NormalizedSvgRasterPlan
} from '../render/SvgRasterNormalizer';

// A file can outlive the job that served it. All views bound to that version
// join its one replacement, including decode callbacks arriving after completion.
class ImageFileVersion {
  replacement?: ImageJob;
}

export class ImageLoadOutcome {
  version?: ImageFileVersion;
  fromCache: boolean = false;
  uri: string;
  pixels: image.PixelMap | undefined = undefined;
  transientFailure: boolean;
  status: number;
  cfChallenge: boolean;

  constructor(
    uri: string,
    transientFailure: boolean = false,
    status: number = 0,
    cfChallenge: boolean = false
  ) {
    this.uri = uri;
    this.transientFailure = transientFailure;
    this.status = status;
    this.cfChallenge = cfChallenge;
  }
}

// Each view owns a subscription. Cancellation never invalidates another view's download.
export class ImageRequest {
  result: Promise<ImageLoadOutcome>;
  timing: AvatarTiming;
  private unsubscribe: (() => void) | undefined;

  constructor(result: Promise<ImageLoadOutcome>, timing: AvatarTiming, cancel?: () => void) {
    this.result = result;
    this.timing = timing;
    this.unsubscribe = cancel;
  }

  cancel(): void {
    if (this.unsubscribe) {
      this.unsubscribe();
      this.unsubscribe = undefined;
    }
  }
}

class ImageJob {
  slot: ImageSlot;
  timing: AvatarTiming = new AvatarTiming();
  consumers: number = 0;
  avatarConsumers: number = 0;
  measuredAvatar: boolean = false;
  result: Promise<ImageLoadOutcome> = Promise.resolve(new ImageLoadOutcome(''));

  constructor(url: string, avatar: boolean) {
    this.slot = new ImageSlot(EchGatewayBridge.extractHostFromUrl(url), avatar);
  }
}

class NetStackImageAttempt {
  status: number;
  bytes: Uint8Array | null;
  transientFailure: boolean;
  cfChallenge: boolean;

  constructor(
    status: number,
    bytes: Uint8Array | null,
    transientFailure: boolean = false,
    cfChallenge: boolean = false
  ) {
    this.status = status;
    this.bytes = bytes;
    this.transientFailure = transientFailure;
    this.cfChallenge = cfChallenge;
  }
}

class SvgDiskRasterResult {
  readonly rasterPath: string;
  readonly transientFailure: boolean;

  constructor(rasterPath: string, transientFailure: boolean = false) {
    this.rasterPath = rasterPath;
    this.transientFailure = transientFailure;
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
  private static previewerInlineDataUri: string = '';

  static setPreviewerInlineDataUri(uri: string): void {
    EchImageCache.previewerInlineDataUri = uri;
  }
  private static memoryUriMap: Map<string, string> = new Map<string, string>();
  private static pathMap: Map<string, string> = new Map<string, string>();
  private static versions: Map<string, ImageFileVersion> = new Map<string, ImageFileVersion>();
  private static inFlight: Map<string, ImageJob> = new Map<string, ImageJob>();
  private static readonly queue: ImageDownloadQueue = new ImageDownloadQueue();
  private static readonly MAX_MEMORY_ENTRIES: number = 600;
  private static readonly TARGET_MEMORY_ENTRIES: number = 500;
  private static readonly MAX_DISK_FILES: number = 1000;
  private static readonly MAX_DISK_BYTES: number = 180 * 1024 * 1024;
  private static readonly MAX_IMAGE_DOWNLOAD_BYTES: number = 25 * 1024 * 1024;
  private static readonly MAX_ANIMATED_POSTERS: number = 32;
  private static readonly MAX_SINGLE_FRAME_MEMO: number = 600;
  private static uriToPathMap: Map<string, string> = new Map<string, string>();
  private static animatedPosterMap: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private static singleFramePathSet: Set<string> = new Set<string>();
  private static nonSvgImgPathSet: Set<string> = new Set<string>();
  private static svgRasterBusy: boolean = false;
  private static svgRasterWaiters: Array<() => void> = [];
  private static inFlightPosterMap: Map<string, Promise<image.PixelMap | null>> = new Map<string, Promise<image.PixelMap | null>>();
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
  private static pruning: boolean = false;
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

  static initIfNeeded(context: common.Context): void {
    if (EchImageCache.cacheDir.length === 0) {
      EchImageCache.init(context);
    }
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

  static evictCachedUrl(rawUrl: string, failed?: ImageLoadOutcome): void {
    const norm: string = EchImageCache.normalizeImageUrl(rawUrl);
    const cacheKey = ArkWebApiBridge.shared().mediaCacheKey(norm);
    if (norm.length === 0 || (failed && (!failed.version || EchImageCache.versions.get(cacheKey) !== failed.version))) {
      return;
    }
    EchImageCache.versions.delete(cacheKey);
    AvatarMemoryCache.remove(cacheKey);
    const oldUri: string | undefined = EchImageCache.memoryUriMap.get(cacheKey);
    EchImageCache.memoryUriMap.delete(cacheKey);
    const cachedPath: string | undefined = EchImageCache.pathMap.get(cacheKey);
    EchImageCache.pathMap.delete(cacheKey);
    const targetPath: string = cachedPath !== undefined && cachedPath.length > 0
      ? cachedPath
      : (EchImageCache.cacheDir.length > 0 ? EchImageCache.buildDiskPath(cacheKey) : '');
    if (oldUri !== undefined) {
      EchImageCache.uriToPathMap.delete(oldUri);
    }
    if (targetPath.length > 0) {
      const rasterPath: string = EchImageCache.buildSvgRasterPath(targetPath);
      EchImageCache.animatedPosterMap.delete(targetPath);
      EchImageCache.animatedPosterMap.delete(rasterPath);
      EchImageCache.singleFramePathSet.delete(targetPath);
      EchImageCache.singleFramePathSet.delete(rasterPath);
      EchImageCache.nonSvgImgPathSet.delete(targetPath);
      EchImageCache.uriToPathMap.delete(fileUri.getUriFromPath(targetPath));
      EchImageCache.uriToPathMap.delete(fileUri.getUriFromPath(rasterPath));
      try {
        if (fileIo.accessSync(targetPath)) {
          fileIo.unlinkSync(targetPath);
        }
      } catch (_err) {
        // ignore
      }
      try {
        if (fileIo.accessSync(rasterPath)) {
          fileIo.unlinkSync(rasterPath);
        }
      } catch (_err) {
        // ignore
      }
    }
  }

  static getCachedDisplayFilePath(rawUrl: string): string {
    const norm: string = EchImageCache.normalizeImageUrl(rawUrl);
    if (norm.length === 0) {
      return '';
    }
    const cacheKey: string = ArkWebApiBridge.shared().mediaCacheKey(norm);
    const rawPath: string = EchImageCache.getCachedFilePath(rawUrl);
    const basePath: string = rawPath.length > 0
      ? rawPath
      : (EchImageCache.cacheDir.length > 0 ? EchImageCache.buildDiskPath(cacheKey) : '');
    if (basePath.endsWith('.svg') || basePath.endsWith('.img')) {
      const rasterPath: string = EchImageCache.buildSvgRasterPath(basePath);
      try {
        if (fileIo.accessSync(rasterPath)) {
          const st: fileIo.Stat = fileIo.statSync(rasterPath);
          if (st.size > 64) {
            return rasterPath;
          }
        }
      } catch (_err) {
        // fall back to raw cached path
      }
    }
    return rawPath;
  }

  static getCachedFilePath(rawUrl: string): string {
    const norm: string = EchImageCache.normalizeImageUrl(rawUrl);
    const cacheKey = ArkWebApiBridge.shared().mediaCacheKey(norm);
    if (norm.length === 0) {
      return '';
    }
    const mem: string | undefined = EchImageCache.pathMap.get(cacheKey);
    if (mem !== undefined) {
      try {
        if (fileIo.accessSync(mem)) {
          EchImageCache.touchMemoryLru(cacheKey);
          return mem;
        }
      } catch (_err) {
        // fall through
      }
    }
    if (EchImageCache.cacheDir.length === 0) {
      return '';
    }
    const candidate: string = EchImageCache.buildDiskPath(cacheKey);
    try {
      if (fileIo.accessSync(candidate)) {
        const st: fileIo.Stat = fileIo.statSync(candidate);
        if (st.size > 32) {
          EchImageCache.putPathOnlyLru(cacheKey, candidate);
          return candidate;
        }
      }
    } catch (_err) {
      // ignore
    }
    return '';
  }

  static resolveLocalUri(rawUrl: string): Promise<string> {
    return EchImageCache.resolveLocalUriDetailed(rawUrl).then((outcome: ImageLoadOutcome) => outcome.uri);
  }

  static resolveLocalUriDetailed(rawUrl: string): Promise<ImageLoadOutcome> {
    return EchImageCache.request(rawUrl).result;
  }

  // The UI may use only fully decoded, public thumbnails synchronously.
  static peekAvatar(rawUrl: string): ImageLoadOutcome | undefined {
    const key = EchImageCache.normalizeImageUrl(rawUrl);
    const pixels = AvatarMemoryCache.get(key);
    if (!pixels) {
      return undefined;
    }
    EchImageCache.touchMemoryLru(key);
    const diskPath: string = EchImageCache.pathMap.get(key) ?? EchImageCache.buildDiskPath(key);
    const uri = EchImageCache.memoryUriMap.get(key) ?? fileUri.getUriFromPath(diskPath);
    if (diskPath.length > 0) {
      EchImageCache.uriToPathMap.set(uri, diskPath);
    }
    const result = new ImageLoadOutcome(uri, false, 200);
    result.pixels = pixels;
    result.fromCache = true;
    result.version = EchImageCache.versions.get(key);
    return result;
  }

  static request(rawUrl: string, staticAvatar: boolean = false, failed?: ImageLoadOutcome): ImageRequest {
    const url: string = EchImageCache.normalizeImageUrl(rawUrl);
    const timing = new AvatarTiming();
    if (!url || url.startsWith('file://') || url.startsWith('data:')) {
      timing.source = 'local';
      return new ImageRequest(Promise.resolve(new ImageLoadOutcome(url, false, url ? 200 : 0)), timing);
    }
    const key = ArkWebApiBridge.shared().mediaCacheKey(url);
    const version = failed?.version;
    if (version && !version.replacement) {
      EchImageCache.evictCachedUrl(url, failed);
    }
    const prior = version?.replacement;
    const current = prior && !prior.slot.cancelled ? prior : EchImageCache.inFlight.get(key);
    const job = current ?? new ImageJob(url, staticAvatar);
    if (version) {
      version.replacement = job;
    }
    job.consumers++;
    if (staticAvatar) {
      job.avatarConsumers++;
      job.measuredAvatar = true;
      EchImageCache.queue.setAvatarPriority(job.slot, true);
    }
    if (current) {
      timing.source = 'shared';
    } else {
      EchImageCache.inFlight.set(key, job);
      job.result = EchImageCache.load(url, key, job).finally(() => {
        if (job.measuredAvatar && !job.slot.cancelled) {
          DiagnosticLogger.recordAvatarWork(job.timing);
        }
        if (EchImageCache.inFlight.get(key) === job) {
          EchImageCache.inFlight.delete(key);
        }
      });
    }
    return new ImageRequest(job.result, current ? timing : job.timing, () => {
      job.consumers--;
      if (staticAvatar && --job.avatarConsumers === 0 && job.consumers > 0) {
        EchImageCache.queue.setAvatarPriority(job.slot, false);
      }
      if (job.consumers === 0 && !job.slot.running && EchImageCache.inFlight.get(key) === job) {
        EchImageCache.inFlight.delete(key);
        EchImageCache.queue.cancel(job.slot);
      }
    });
  }

  private static isPublicThumbnail(url: string): boolean {
    return /^https:\/\/(?:cdn\.ldstatic\.com\/(?:user_avatar\/linux\.do|letter_avatar)|avatars\.discourse-cdn\.com\/v[0-9]+\/letter)\//i.test(url)
      && !/\.gif(?:[?#]|$)/i.test(url);
  }

  static clearDiskCache(): number {
    EchImageCache.cacheEpoch += 1;
    EchImageCache.inFlight.forEach((job: ImageJob) => EchImageCache.queue.cancel(job.slot));
    EchImageCache.inFlight.clear();
    EchImageCache.versions.clear();
    AvatarMemoryCache.clear();
    EchImageCache.memoryUriMap.clear();
    EchImageCache.pathMap.clear();
    EchImageCache.uriToPathMap.clear();
    EchImageCache.animatedPosterMap.clear();
    EchImageCache.singleFramePathSet.clear();
    EchImageCache.nonSvgImgPathSet.clear();
    EchImageCache.inFlightPosterMap.clear();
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
    // Only Discourse's built-in public emoji namespace is shared with the CDN.
    // Do not redirect custom uploads, private attachments, or arbitrary signed URLs.
    const url = normalizeAbsoluteLinuxDoUrl(t);
    if (/^https?:\/\/linux\.do\/images\/emoji\/(?:[a-z0-9_+-]+\/)+[a-z0-9_+.-]+\.(?:png|gif|webp|svg|jpg)(?:\?v=[a-z0-9._-]+)?$/i.test(url)) {
      return url.replace(/^https?:\/\/linux\.do\//i, 'https://cdn.ldstatic.com/');
    }
    return url;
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
        EchImageCache.versions.delete(toRemove[i]);
        const evUri: string | undefined = EchImageCache.memoryUriMap.get(toRemove[i]);
        if (evUri !== undefined) {
          const evDisplayPath: string | undefined = EchImageCache.uriToPathMap.get(evUri);
          if (evDisplayPath !== undefined) {
            EchImageCache.animatedPosterMap.delete(evDisplayPath);
          }
          EchImageCache.uriToPathMap.delete(evUri);
        }
        EchImageCache.memoryUriMap.delete(toRemove[i]);
        const evPath: string | undefined = EchImageCache.pathMap.get(toRemove[i]);
        if (evPath !== undefined) {
          EchImageCache.animatedPosterMap.delete(evPath);
        }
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
        const evPath: string | undefined = EchImageCache.pathMap.get(toRemovePath[i]);
        if (evPath !== undefined) {
          EchImageCache.animatedPosterMap.delete(evPath);
        }
        const evUri: string | undefined = EchImageCache.memoryUriMap.get(toRemovePath[i]);
        if (evUri !== undefined) {
          const evDisplayPath: string | undefined = EchImageCache.uriToPathMap.get(evUri);
          if (evDisplayPath !== undefined) {
            EchImageCache.animatedPosterMap.delete(evDisplayPath);
          }
          EchImageCache.uriToPathMap.delete(evUri);
        }
        EchImageCache.pathMap.delete(toRemovePath[i]);
        EchImageCache.versions.delete(toRemovePath[i]);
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

  private static putMemoryUri(url: string, uri: string, rawPath: string, displayPath: string = rawPath): void {
    EchImageCache.memoryUriMap.delete(url);
    EchImageCache.memoryUriMap.set(url, uri);
    const effectiveDisplayPath: string = displayPath.length > 0 ? displayPath : rawPath;
    if (effectiveDisplayPath.length > 0) {
      EchImageCache.uriToPathMap.delete(uri);
      EchImageCache.uriToPathMap.set(uri, effectiveDisplayPath);
    }
    if (rawPath.length > 0) {
      EchImageCache.pathMap.delete(url);
      EchImageCache.pathMap.set(url, rawPath);
    }
    EchImageCache.evictMemoryLruIfNeeded();
  }

  private static resolveDiskPathFromUri(localUriOrPath: string): string {
    const clean: string = localUriOrPath.trim();
    if (clean.length === 0 || clean.startsWith('data:')) {
      return '';
    }
    if (clean.startsWith('/')) {
      return clean;
    }
    const mapped: string | undefined = EchImageCache.uriToPathMap.get(clean);
    if (mapped !== undefined && mapped.length > 0) {
      return mapped;
    }
    if (clean.startsWith('file://')) {
      try {
        const directPath: string = decodeURIComponent(clean.slice(7));
        if (directPath.startsWith('/') && fileIo.accessSync(directPath)) {
          return directPath;
        }
      } catch (_err) {
        // ignore invalid URI path fallback
      }
    }
    return '';
  }

  private static putAnimatedPosterLru(path: string, pixels: image.PixelMap): void {
    EchImageCache.animatedPosterMap.delete(path);
    EchImageCache.animatedPosterMap.set(path, pixels);
    while (EchImageCache.animatedPosterMap.size > EchImageCache.MAX_ANIMATED_POSTERS) {
      const oldest = EchImageCache.animatedPosterMap.keys().next();
      if (oldest.done) {
        break;
      }
      // Do not manually release evicted PixelMaps: a mounted Image may still hold the reference.
      EchImageCache.animatedPosterMap.delete(oldest.value);
    }
  }

  private static markSingleFramePath(path: string): void {
    EchImageCache.singleFramePathSet.delete(path);
    EchImageCache.singleFramePathSet.add(path);
    while (EchImageCache.singleFramePathSet.size > EchImageCache.MAX_SINGLE_FRAME_MEMO) {
      const oldest = EchImageCache.singleFramePathSet.values().next();
      if (oldest.done) {
        break;
      }
      EchImageCache.singleFramePathSet.delete(oldest.value);
    }
  }

  /**
   * 仅为多帧动图（GIF / Animated WebP 等）按视口上限预解码第 0 帧静态海报，
   * 供列表滚动时冻结帧显示，避免静态 1MB PNG 重复创建双份 PixelMap。
   */
  static resolveAnimatedPosterIfMultiFrame(localUriOrPath: string, maxSidePx: number = 720): Promise<image.PixelMap | null> {
    const path: string = EchImageCache.resolveDiskPathFromUri(localUriOrPath);
    if (path.length === 0) {
      return Promise.resolve(null);
    }
    const hit: image.PixelMap | undefined = EchImageCache.animatedPosterMap.get(path);
    if (hit !== undefined) {
      EchImageCache.animatedPosterMap.delete(path);
      EchImageCache.animatedPosterMap.set(path, hit);
      return Promise.resolve(hit);
    }
    if (EchImageCache.singleFramePathSet.has(path)) {
      return Promise.resolve(null);
    }
    const existingFlight: Promise<image.PixelMap | null> | undefined = EchImageCache.inFlightPosterMap.get(path);
    if (existingFlight !== undefined) {
      return existingFlight;
    }
    const flight: Promise<image.PixelMap | null> = (async (): Promise<image.PixelMap | null> => {
      let src: image.ImageSource | undefined = undefined;
      try {
        src = image.createImageSource(path);
        const frameCount: number = await src.getFrameCount();
        if (frameCount <= 1) {
          EchImageCache.markSingleFramePath(path);
          return null;
        }
        const info: image.ImageInfo = await src.getImageInfo(0);
        const srcW: number = info.size.width;
        const srcH: number = info.size.height;
        if (srcW <= 0 || srcH <= 0) {
          return null;
        }
        const limit: number = Math.max(128, maxSidePx);
        const longest: number = Math.max(srcW, srcH);
        const scale: number = longest > limit ? (limit / longest) : 1.0;
        const targetW: number = Math.max(1, Math.round(srcW * scale));
        const targetH: number = Math.max(1, Math.round(srcH * scale));
        const poster: image.PixelMap = await src.createPixelMap({
          index: 0,
          desiredSize: { width: targetW, height: targetH }
        });
        EchImageCache.putAnimatedPosterLru(path, poster);
        return poster;
      } catch (_err) {
        return null;
      } finally {
        if (src !== undefined) {
          try {
            await src.release();
          } catch (_relErr) {
            // ignore release failure
          }
        }
      }
    })().finally(() => {
      if (EchImageCache.inFlightPosterMap.get(path) === flight) {
        EchImageCache.inFlightPosterMap.delete(path);
      }
    });
    EchImageCache.inFlightPosterMap.set(path, flight);
    return flight;
  }

  private static buildDiskPath(url: string): string {
    const hash: string = EchImageCache.hashUrl(url);
    const ext: string = EchImageCache.inferExtension(url);
    return EchImageCache.cacheDir + '/' + hash + '.' + ext;
  }

  private static buildSvgRasterPath(rawPath: string): string {
    return rawPath + '.raster.png';
  }

  private static markNonSvgImgPath(path: string): void {
    EchImageCache.nonSvgImgPathSet.delete(path);
    EchImageCache.nonSvgImgPathSet.add(path);
    while (EchImageCache.nonSvgImgPathSet.size > EchImageCache.MAX_SINGLE_FRAME_MEMO) {
      const oldest = EchImageCache.nonSvgImgPathSet.values().next();
      if (oldest.done) {
        break;
      }
      EchImageCache.nonSvgImgPathSet.delete(oldest.value);
    }
  }

  private static acquireSvgRasterLane(): Promise<void> {
    if (!EchImageCache.svgRasterBusy) {
      EchImageCache.svgRasterBusy = true;
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      EchImageCache.svgRasterWaiters.push(resolve);
    });
  }

  private static releaseSvgRasterLane(): void {
    const next: (() => void) | undefined = EchImageCache.svgRasterWaiters.shift();
    if (next !== undefined) {
      next();
    } else {
      EchImageCache.svgRasterBusy = false;
    }
  }

  private static sliceExactArrayBuffer(bytes: Uint8Array): ArrayBuffer {
    return bytes.buffer instanceof ArrayBuffer &&
      bytes.byteOffset === 0 && bytes.byteLength === bytes.buffer.byteLength
      ? bytes.buffer : new Uint8Array(bytes).buffer as ArrayBuffer;
  }

  private static isPngBytes(bytes: Uint8Array): boolean {
    return bytes.length > 64 &&
      bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47;
  }

  private static async readDiskBytes(path: string, maxBytes: number): Promise<Uint8Array | null> {
    const limit: number = Math.max(0, Math.min(maxBytes, EchImageCache.MAX_IMAGE_DOWNLOAD_BYTES));
    if (limit === 0) {
      return null;
    }
    let file: fileIo.File | null = null;
    try {
      file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY);
      const buf: ArrayBuffer = new ArrayBuffer(limit);
      const firstRead: number = await fileIo.read(file.fd, buf, { offset: 0, length: limit });
      if (firstRead <= 0) {
        return null;
      }
      if (firstRead >= limit) {
        return new Uint8Array(buf);
      }
      const out: Uint8Array = new Uint8Array(buf);
      let total: number = firstRead;
      while (total < limit) {
        const remain: number = limit - total;
        const chunkBuf: ArrayBuffer = new ArrayBuffer(remain);
        const n: number = await fileIo.read(file.fd, chunkBuf, { offset: total, length: remain });
        if (n <= 0) {
          break;
        }
        out.set(new Uint8Array(chunkBuf, 0, n), total);
        total += n;
      }
      return total === limit ? out : out.subarray(0, total);
    } catch (_err) {
      return null;
    } finally {
      if (file !== null) {
        try {
          await fileIo.close(file);
        } catch (_closeErr) {
          // ignore
        }
      }
    }
  }

  private static async rasterizeSvgViaImageKit(
    normBuf: ArrayBuffer,
    targetW: number,
    targetH: number,
    rasterPath: string,
    stale: () => boolean
  ): Promise<boolean> {
    let src: image.ImageSource | undefined = undefined;
    let pixelMap: image.PixelMap | undefined = undefined;
    let packer: image.ImagePacker | undefined = undefined;
    let tmpFile: fileIo.File | null = null;
    const tmpPath: string = rasterPath + '.tmp_' + Date.now().toString() + '_' + Math.floor(Math.random() * 1000000).toString();
    let published: boolean = false;
    try {
      src = image.createImageSource(normBuf);
      if (src === undefined || src === null) {
        return false;
      }
      const decodeOpts: image.DecodingOptions = {
        desiredSize: { width: targetW, height: targetH }
      };
      pixelMap = await src.createPixelMap(decodeOpts);
      if (stale()) {
        return false;
      }
      packer = image.createImagePacker();
      tmpFile = await fileIo.open(tmpPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
      const packOpts: image.PackingOption = { format: 'image/png', quality: 100 };
      await packer.packToFile(pixelMap, tmpFile.fd, packOpts);
      await fileIo.close(tmpFile);
      tmpFile = null;
      const st: fileIo.Stat = await fileIo.stat(tmpPath);
      if (st.size <= 64 || stale()) {
        return false;
      }
      await fileIo.rename(tmpPath, rasterPath);
      published = true;
      return true;
    } catch (_err) {
      return false;
    } finally {
      if (tmpFile !== null) {
        try {
          await fileIo.close(tmpFile);
        } catch (_closeErr) {
          // ignore
        }
      }
      if (!published) {
        try {
          await fileIo.unlink(tmpPath);
        } catch (_unlinkErr) {
          // ignore
        }
      }
      if (packer !== undefined) {
        try {
          await packer.release();
        } catch (_relErr) {
          // ignore
        }
      }
      if (pixelMap !== undefined) {
        try {
          await pixelMap.release();
        } catch (_relErr) {
          // ignore
        }
      }
      if (src !== undefined) {
        try {
          await src.release();
        } catch (_relErr) {
          // ignore
        }
      }
    }
  }

  private static async rasterizeSvgBytesToDisk(
    rawBytes: Uint8Array,
    rasterPath: string,
    stale: () => boolean
  ): Promise<SvgDiskRasterResult> {
    const plan: NormalizedSvgRasterPlan | null = buildSvgRasterPlanFromBytes(rawBytes);
    if (plan === null) {
      return new SvgDiskRasterResult('', false);
    }
    await EchImageCache.acquireSvgRasterLane();
    try {
      if (stale()) {
        return new SvgDiskRasterResult('', true);
      }
      try {
        const existing: fileIo.Stat = await fileIo.stat(rasterPath);
        if (existing.size > 64) {
          return new SvgDiskRasterResult(rasterPath, false);
        }
      } catch (_missErr) {
        // sibling PNG not yet materialized
      }

      const normBuf: ArrayBuffer = EchImageCache.sliceExactArrayBuffer(plan.normalizedSvgBytes);

      if (!plan.prefersBrowserEngine) {
        const stageAOk: boolean = await EchImageCache.rasterizeSvgViaImageKit(
          normBuf,
          plan.targetWidthPx,
          plan.targetHeightPx,
          rasterPath,
          stale
        );
        if (stageAOk) {
          return new SvgDiskRasterResult(rasterPath, false);
        }
        if (stale()) {
          return new SvgDiskRasterResult('', true);
        }
      }

      const webRes: SvgWebRasterOutcome = await ArkWebApiBridge.shared().rasterizeSvgToPngBase64(
        normBuf,
        plan.targetWidthPx,
        plan.targetHeightPx,
        stale
      );
      if (stale()) {
        return new SvgDiskRasterResult('', true);
      }
      if (webRes.ok && webRes.base64.length > 0) {
        try {
          const pngBytes: Uint8Array = EchImageCache.base64Helper.decodeSync(webRes.base64);
          if (EchImageCache.isPngBytes(pngBytes)) {
            const pngBuf: ArrayBuffer = EchImageCache.sliceExactArrayBuffer(pngBytes);
            await EchImageCache.writeFile(rasterPath, pngBuf, stale);
            if (!stale()) {
              return new SvgDiskRasterResult(rasterPath, false);
            }
            return new SvgDiskRasterResult('', true);
          }
        } catch (_decErr) {
          DiagnosticLogger.warn('RENDER', 'EchImageCache', 'SVG Stage B PNG decode/persist failed');
        }
      }
      return new SvgDiskRasterResult('', webRes.transientFailure);
    } finally {
      EchImageCache.releaseSvgRasterLane();
    }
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

  private static async pruneDiskCacheIfNeeded(): Promise<void> {
    if (EchImageCache.cacheDir.length === 0 || EchImageCache.pruning) {
      return;
    }
    EchImageCache.pruning = true;
    const epoch: number = EchImageCache.cacheEpoch;
    const directory: string = EchImageCache.cacheDir;
    try {
      const files: string[] = await fileIo.listFile(directory);
      const entries: Array<Array<Object>> = [];
      let totalBytes: number = 0;
      for (let i = 0; i < files.length; i++) {
        if (epoch !== EchImageCache.cacheEpoch) {
          return;
        }
        if (files[i].includes('.tmp_')) {
          continue;
        }
        const path: string = directory + '/' + files[i];
        try {
          const st: fileIo.Stat = await fileIo.stat(path);
          totalBytes += st.size;
          entries.push([path, st.mtime, st.size]);
        } catch (_err) {
          // Evicted while scanning.
        }
      }
      if (entries.length <= EchImageCache.MAX_DISK_FILES && totalBytes <= EchImageCache.MAX_DISK_BYTES) {
        return;
      }
      entries.sort((a: Array<Object>, b: Array<Object>) => (a[1] as number) - (b[1] as number));
      const targetFiles: number = Math.floor(EchImageCache.MAX_DISK_FILES * 0.8);
      const targetBytes: number = Math.floor(EchImageCache.MAX_DISK_BYTES * 0.8);
      let remainingFiles: number = entries.length;
      for (let i = 0; i < entries.length && (remainingFiles > targetFiles || totalBytes > targetBytes); i++) {
        if (epoch !== EchImageCache.cacheEpoch) {
          return;
        }
        const path: string = entries[i][0] as string;
        try {
          const live: fileIo.Stat = await fileIo.stat(path);
          if (epoch !== EchImageCache.cacheEpoch || live.mtime !== entries[i][1] || live.size !== entries[i][2]) {
            continue;
          }
          await fileIo.unlink(path);
          remainingFiles -= 1;
          totalBytes -= live.size;
        } catch (_err) {
          // Eviction is best effort.
        }
      }
    } catch (_err) {
      // Cache maintenance must never interrupt an image load.
    } finally {
      EchImageCache.pruning = false;
    }
  }

  private static async load(url: string, key: string, job: ImageJob): Promise<ImageLoadOutcome> {
    const epoch = EchImageCache.cacheEpoch;
    const session = ArkWebApiBridge.shared().getSessionGen();
    const stale = (): boolean => job.slot.cancelled || epoch !== EchImageCache.cacheEpoch ||
      (key !== url && session !== ArkWebApiBridge.shared().getSessionGen());
    if (EchImageCache.previewerInlineDataUri.length > 0) {
      return new ImageLoadOutcome(EchImageCache.previewerInlineDataUri);
    }
    if (!EchImageCache.cacheDir) {
      return new ImageLoadOutcome('');
    }
    const path = EchImageCache.pathMap.get(key) ?? EchImageCache.buildDiskPath(key);
    const isSvgExt: boolean = path.endsWith('.svg');
    const isImgExt: boolean = path.endsWith('.img');
    const rasterPath: string = (isSvgExt || isImgExt) ? EchImageCache.buildSvgRasterPath(path) : '';
    const timing = job.timing;
    const lookupStart: number = Date.now();
    const thumbnail: boolean = EchImageCache.isPublicThumbnail(url);

    if (isSvgExt) {
      let rasterSize: number = 0;
      try {
        rasterSize = (await fileIo.stat(rasterPath)).size;
      } catch (_) {
        // Sibling raster PNG not yet generated.
      }
      timing.diskMs = Math.max(0, Date.now() - lookupStart);
      if (stale()) {
        return new ImageLoadOutcome('');
      }
      if (rasterSize > 64) {
        timing.source = 'disk';
        return EchImageCache.ready(key, path, rasterPath, job, thumbnail && rasterSize <= 1024 * 1024, stale);
      }
      let rawSize: number = 0;
      try {
        rawSize = (await fileIo.stat(path)).size;
      } catch (_) {
        // Cold miss.
      }
      if (stale()) {
        return new ImageLoadOutcome('');
      }
      if (rawSize > 32) {
        const rawBytes: Uint8Array | null = await EchImageCache.readDiskBytes(path, rawSize);
        if (stale()) {
          return new ImageLoadOutcome('');
        }
        if (rawBytes !== null && rawBytes.length > 32) {
          if (isSvgPayloadBytes(rawBytes)) {
            const rasterized: SvgDiskRasterResult = await EchImageCache.rasterizeSvgBytesToDisk(rawBytes, rasterPath, stale);
            if (stale()) {
              return new ImageLoadOutcome('');
            }
            if (rasterized.rasterPath.length > 0) {
              timing.source = 'disk';
              return EchImageCache.ready(key, path, rasterized.rasterPath, job, false, stale);
            }
            if (rawBytes.length <= MAX_RAW_SVG_FALLBACK_BYTES) {
              timing.source = 'disk';
              return EchImageCache.ready(key, path, path, job, false, stale);
            }
            DiagnosticLogger.warn(
              'RENDER',
              'EchImageCache',
              'Blocked oversized raw SVG (>48KB) after warm migration raster failure bytes=' + rawBytes.length.toString()
            );
            return new ImageLoadOutcome('', rasterized.transientFailure, 0, false);
          }
          timing.source = 'disk';
          return EchImageCache.ready(key, path, path, job, thumbnail && rawSize <= 1024 * 1024, stale);
        }
      }
    } else {
      let size: number = 0;
      try {
        size = (await fileIo.stat(path)).size;
      } catch (_) {
        // A cold cache or an OS-evicted file is a miss.
      }
      timing.diskMs = Math.max(0, Date.now() - lookupStart);
      if (stale()) {
        return new ImageLoadOutcome('');
      }
      if (size > 32) {
        if (isImgExt && !EchImageCache.nonSvgImgPathSet.has(path)) {
          let imgRasterSize: number = 0;
          try {
            imgRasterSize = (await fileIo.stat(rasterPath)).size;
          } catch (_) {
            // Check payload header below.
          }
          if (stale()) {
            return new ImageLoadOutcome('');
          }
          if (imgRasterSize > 64) {
            timing.source = 'disk';
            return EchImageCache.ready(key, path, rasterPath, job, false, stale);
          }
          const sniffLen: number = Math.min(size, 8192);
          const headBytes: Uint8Array | null = await EchImageCache.readDiskBytes(path, sniffLen);
          if (stale()) {
            return new ImageLoadOutcome('');
          }
          if (headBytes !== null && isSvgPayloadBytes(headBytes)) {
            const fullBytes: Uint8Array | null = sniffLen >= size
              ? headBytes
              : await EchImageCache.readDiskBytes(path, size);
            if (stale()) {
              return new ImageLoadOutcome('');
            }
            if (fullBytes !== null && fullBytes.length > 32) {
              const rasterized: SvgDiskRasterResult = await EchImageCache.rasterizeSvgBytesToDisk(fullBytes, rasterPath, stale);
              if (stale()) {
                return new ImageLoadOutcome('');
              }
              if (rasterized.rasterPath.length > 0) {
                timing.source = 'disk';
                return EchImageCache.ready(key, path, rasterized.rasterPath, job, false, stale);
              }
              if (fullBytes.length <= MAX_RAW_SVG_FALLBACK_BYTES) {
                timing.source = 'disk';
                return EchImageCache.ready(key, path, path, job, false, stale);
              }
              DiagnosticLogger.warn(
                'RENDER',
                'EchImageCache',
                'Blocked oversized raw SVG (.img >48KB) after warm migration raster failure bytes=' + fullBytes.length.toString()
              );
              return new ImageLoadOutcome('', rasterized.transientFailure, 0, false);
            }
          } else if (headBytes !== null) {
            EchImageCache.markNonSvgImgPath(path);
          }
        }
        timing.source = 'disk';
        return EchImageCache.ready(key, path, path, job, thumbnail && size <= 1024 * 1024, stale);
      }
    }
    EchImageCache.pathMap.delete(key);
    EchImageCache.memoryUriMap.delete(key);
    const queuedAt = Date.now();
    if (!await EchImageCache.queue.acquire(job.slot)) {
      return new ImageLoadOutcome('');
    }
    timing.queueMs = Math.max(0, Date.now() - queuedAt);
    let queueHeld: boolean = true;
    try {
      if (stale()) {
        return new ImageLoadOutcome('');
      }
      let fetchUrl: string = url;
      if (/^https?:\/\/(?:www\.)?linux\.do\/uploads\/short-url\//i.test(url) &&
        typeof DiscourseClient.resolveUploadShortUrl === 'function') {
        const resolvedCdn: string = await DiscourseClient.resolveUploadShortUrl(url);
        if (stale()) {
          return new ImageLoadOutcome('');
        }
        if (resolvedCdn.length > 0) {
          fetchUrl = resolvedCdn;
        }
      }
      const attempt = await EchImageCache.fetchImageBytesDetailed(fetchUrl, timing, () => {
        if (job.consumers > 0 && !stale()) {
          return false;
        }
        if (EchImageCache.inFlight.get(key) === job) {
          EchImageCache.inFlight.delete(key);
        }
        return true;
      });
      if (timing.networkAttempts === 0) {
        timing.source = 'local';
      }
      if (stale()) {
        return new ImageLoadOutcome('');
      }
      const bytes = attempt.bytes;
      if (bytes === null || !EchImageCache.isValidImagePayload(bytes)) {
        return new ImageLoadOutcome('', attempt.transientFailure, attempt.status, attempt.cfChallenge);
      }
      const buffer: ArrayBuffer = EchImageCache.sliceExactArrayBuffer(bytes);
      const writeStart = Date.now();
      await EchImageCache.writeFile(path, buffer, stale);
      timing.diskMs += Math.max(0, Date.now() - writeStart);
      if (stale()) {
        return new ImageLoadOutcome('');
      }
      EchImageCache.writesSincePrune++;
      if (EchImageCache.writesSincePrune >= 40) {
        EchImageCache.writesSincePrune = 0;
        EchImageCache.pruneDiskCacheIfNeeded();
      }
      EchImageCache.queue.release(job.slot);
      queueHeld = false;

      const isSvgPayload: boolean = isSvgPayloadBytes(bytes);
      if (isSvgExt || isSvgPayload) {
        if (isSvgPayload) {
          const targetRasterPath: string = rasterPath.length > 0 ? rasterPath : EchImageCache.buildSvgRasterPath(path);
          const rasterized: SvgDiskRasterResult = await EchImageCache.rasterizeSvgBytesToDisk(bytes, targetRasterPath, stale);
          if (stale()) {
            return new ImageLoadOutcome('');
          }
          if (rasterized.rasterPath.length > 0) {
            return EchImageCache.ready(key, path, rasterized.rasterPath, job, false, stale, undefined, false);
          }
          if (bytes.length <= MAX_RAW_SVG_FALLBACK_BYTES) {
            return EchImageCache.ready(key, path, path, job, false, stale, undefined, false);
          }
          DiagnosticLogger.warn(
            'RENDER',
            'EchImageCache',
            'Blocked oversized raw SVG (>48KB) after cold download raster failure bytes=' + bytes.length.toString()
          );
          return new ImageLoadOutcome('', rasterized.transientFailure, 0, false);
        }
        return EchImageCache.ready(key, path, path, job, thumbnail && buffer.byteLength <= 1024 * 1024, stale, buffer);
      }
      if (isImgExt) {
        EchImageCache.markNonSvgImgPath(path);
      }
      return EchImageCache.ready(key, path, path, job, thumbnail && buffer.byteLength <= 1024 * 1024, stale, buffer);
    } catch (_) {
      DiagnosticLogger.warn('NETWORK', 'EchImageCache', 'Image load failed host=' + job.slot.host);
      return new ImageLoadOutcome('', true);
    } finally {
      if (queueHeld) {
        EchImageCache.queue.release(job.slot);
      }
    }
  }

  private static async ready(key: string, rawPath: string, displayPath: string, job: ImageJob, decode: boolean,
    stale: () => boolean, bytes?: ArrayBuffer, fromCacheOverride?: boolean): Promise<ImageLoadOutcome> {
    const uri = fileUri.getUriFromPath(displayPath);
    const result = new ImageLoadOutcome(uri, false, 200);
    result.fromCache = fromCacheOverride !== undefined ? fromCacheOverride : (bytes === undefined);
    const version = (result.fromCache ? EchImageCache.versions.get(key) : undefined) ?? new ImageFileVersion();
    if (decode && job.avatarConsumers > 0) {
      job.timing.decoded = true;
      const start = Date.now();
      result.pixels = await AvatarMemoryCache.decode(displayPath, bytes);
      job.timing.decodeMs = Math.max(0, Date.now() - start);
    }
    if (stale()) {
      return new ImageLoadOutcome('');
    }
    result.version = version;
    EchImageCache.versions.set(key, version);
    if (result.pixels && job.avatarConsumers > 0) {
      AvatarMemoryCache.put(key, result.pixels);
    }
    EchImageCache.putMemoryUri(key, uri, rawPath, displayPath);
    return result;
  }

  private static async writeFile(path: string, buffer: ArrayBuffer, stale: () => boolean): Promise<void> {
    const tmp = path + '.tmp_' + Date.now().toString() + '_' + Math.floor(Math.random() * 1000000).toString();
    let published: boolean = false;
    try {
      const file = await fileIo.open(tmp, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
      try {
        const written = await fileIo.write(file.fd, buffer);
        if (written !== buffer.byteLength) {
          throw new Error('Short image write');
        }
      } finally {
        await fileIo.close(file);
      }
      if (!stale()) {
        await fileIo.rename(tmp, path);
        published = true;
      }
    } catch (_) {
      throw new Error('Cannot persist media file');
    } finally {
      if (!published) {
        try {
          await fileIo.unlink(tmp);
        } catch (_) {}
      }
    }
  }

  private static isFirstPartyOriginHost(host: string): boolean {
    return host === 'linux.do' || host.endsWith('.linux.do');
  }

  private static isLinuxDoAssetHost(host: string): boolean {
    return host === 'linux.do' || host.endsWith('.linux.do') || host === 'ldstatic.com' || host.endsWith('.ldstatic.com') ||
      host === 'avatars.discourse-cdn.com';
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

  private static readResponseHeaderCaseInsensitive(headerObj: Object | undefined, targetLower: string): string {
    if (headerObj === undefined || headerObj === null || typeof headerObj !== 'object') {
      return '';
    }
    const rec: Record<string, Object> = headerObj as Record<string, Object>;
    const keys: string[] = Object.keys(rec);
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      if (k.toLowerCase() === targetLower) {
        const val: Object = rec[k];
        if (typeof val === 'string') {
          return val.trim();
        }
        if (Array.isArray(val) && val.length > 0) {
          return String(val[0]).trim();
        }
        return String(val).trim();
      }
    }
    return '';
  }

  private static isTransientMediaFailure(
    status: number,
    cfChallenge: boolean,
    isHtml: boolean,
    hasRetryAfter: boolean
  ): boolean {
    if (cfChallenge || isHtml || hasRetryAfter) {
      return false;
    }
    if (status === 404 || status === 410 || status === 413 || status === 415 ||
      status === 429 || status === 503 || status === 504 || status === 403 || status === 401) {
      return false;
    }
    return status === 0 || status === 500 || status === 502;
  }

  private static async requestImageViaNetStack(
    url: string,
    host: string,
    hdr: Record<string, string>,
    useEch: boolean,
    timing: AvatarTiming,
    abandoned: () => boolean
  ): Promise<NetStackImageAttempt> {
    if (abandoned() || (EchImageCache.isLinuxDoAssetHost(host) && ArkWebApiBridge.shared().shouldPauseBinaryFetch())) {
      return new NetStackImageAttempt(0, null, true);
    }
    const req: http.HttpRequest = http.createHttp();
    let httpStatus: number = 0;
    let cfChallenge: boolean = false;
    let isHtml: boolean = false;
    let hasRetryAfter: boolean = false;
    const mediaStartMs: number = Date.now();
    const mediaRoute: string = useEch
      ? (EchGatewayBridge.isEchDirectActive() ? 'netstack_ech' : 'netstack_tlsbridge')
      : 'netstack_direct';
    try {
      const opts: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: hdr,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        maxLimit: EchImageCache.MAX_IMAGE_DOWNLOAD_BYTES,
        connectTimeout: 8000,
        readTimeout: 12000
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
      timing.networkAttempts++;
      const res: http.HttpResponse = await req.request(url, opts);
      httpStatus = res.responseCode;
      DiagnosticLogger.recordMediaObservation(httpStatus, Date.now() - mediaStartMs, mediaRoute);
      const cfHeader: string = EchImageCache.readResponseHeaderCaseInsensitive(res.header, 'cf-mitigated').toLowerCase();
      const ctHeader: string = EchImageCache.readResponseHeaderCaseInsensitive(res.header, 'content-type').toLowerCase();
      const raHeader: string = EchImageCache.readResponseHeaderCaseInsensitive(res.header, 'retry-after');
      cfChallenge = cfHeader.includes('challenge');
      isHtml = ctHeader.includes('text/html');
      hasRetryAfter = raHeader.length > 0;
      const isHtmlChallenge: boolean = isHtml && (httpStatus === 403 || httpStatus === 429 || httpStatus === 503);
      if (EchImageCache.isLinuxDoAssetHost(host) &&
        (httpStatus === 429 || cfChallenge || isHtmlChallenge || (httpStatus >= 500 && hasRetryAfter))) {
        NetworkPolicyEngine.noteMediaRateLimit(cfChallenge || isHtmlChallenge, raHeader);
      }
      if (httpStatus === 429 && raHeader.length > 0) {
        const waitMs: number = NetworkPolicyEngine.parseRetryAfterMs(raHeader, '', '');
        if (waitMs > 0) {
          NetworkPolicyEngine.recordBackgroundRateLimit(waitMs);
        }
      }
      if (!cfChallenge && !isHtml && httpStatus >= 200 && httpStatus < 300 && res.result instanceof ArrayBuffer) {
        const bytes: Uint8Array = new Uint8Array(res.result);
        if (EchImageCache.isValidImagePayload(bytes)) {
          if (EchImageCache.isLinuxDoAssetHost(host)) {
            NetworkPolicyEngine.onMediaSuccess2xx();
          }
          return new NetStackImageAttempt(httpStatus, bytes, false, false);
        }
        return new NetStackImageAttempt(httpStatus, null, false, false);
      }
    } catch (err) {
      DiagnosticLogger.recordMediaObservation(0, Date.now() - mediaStartMs, mediaRoute);
      DiagnosticLogger.warn('NETWORK', 'EchImageCache', 'NetStack fetch failed host=' + host + ' err=' + JSON.stringify(err));
      return new NetStackImageAttempt(httpStatus, null, true, false);
    } finally {
      timing.networkMs += Math.max(0, Date.now() - mediaStartMs);
      try {
        req.destroy();
      } catch (_err) {
        // ignore
      }
    }
    const transient: boolean = httpStatus === 429 || cfChallenge || (isHtml && (httpStatus === 403 || httpStatus === 503)) ||
      (httpStatus >= 500 && hasRetryAfter) ||
      EchImageCache.isTransientMediaFailure(httpStatus, cfChallenge, isHtml, hasRetryAfter);
    return new NetStackImageAttempt(httpStatus, null, transient, cfChallenge);
  }

  private static async fetchImageBytesDetailed(url: string, timing: AvatarTiming,
    abandoned: () => boolean): Promise<NetStackImageAttempt> {
    const onAttempt = (elapsedMs: number): void => {
      timing.networkAttempts++;
      timing.networkMs += elapsedMs;
    };
    const host: string = EchGatewayBridge.extractHostFromUrl(url);
    // Main-site assets stay on ArkWeb with the bridge's own credentials policy.
    if (EchImageCache.isExactLinuxDoOriginUrl(url)) {
      const bin: BinaryFetchResult = await ArkWebApiBridge.shared().fetchBinaryBase64Detailed(url, abandoned, onAttempt);
      if (bin.ok && bin.base64.length > 0) {
        try {
          const decoded: Uint8Array = EchImageCache.base64Helper.decodeSync(bin.base64);
          if (EchImageCache.isValidImagePayload(decoded)) {
            return new NetStackImageAttempt(200, decoded, false, false);
          }
          return new NetStackImageAttempt(200, null, false, false);
        } catch (_decErr) {
          return new NetStackImageAttempt(200, null, false, false);
        }
      }
      return new NetStackImageAttempt(bin.status, null, bin.transientFailure, bin.cfChallenge);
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
    const firstAttempt: NetStackImageAttempt = await EchImageCache.requestImageViaNetStack(url, host, hdr, useEch, timing, abandoned);
    if (firstAttempt.bytes !== null) {
      return firstAttempt;
    }

    let lastAttempt: NetStackImageAttempt = firstAttempt;
    // 本地 ECH 502 轮换 Sticky IP 重试，以及 NetStack status=0 瞬态链路中断（如 2300999/2300028）单次重连
    const shouldRetryLocal502: boolean = useEch && firstAttempt.status === 502;
    const shouldRetryTransientZero: boolean = firstAttempt.status === 0 && firstAttempt.transientFailure;
    if ((shouldRetryLocal502 || shouldRetryTransientZero) && !firstAttempt.cfChallenge && !abandoned() &&
      !ArkWebApiBridge.shared().shouldPauseBinaryFetch()) {
      if (shouldRetryLocal502) {
        DiagnosticLogger.warn('NETWORK', 'EchImageCache', 'Local ECH 502 (image_local_502) host=' + host + ', rotating sticky IP and retrying once');
        EchGatewayBridge.rotateStickyIp('image_local_502');
      } else {
        DiagnosticLogger.warn('NETWORK', 'EchImageCache', 'NetStack transient status=0 host=' + host + ', retrying once');
      }
      const retryUseEch: boolean = EchGatewayBridge.isGatewayActive() && EchGatewayBridge.shouldMitmHost(host);
      const retryAttempt: NetStackImageAttempt = await EchImageCache.requestImageViaNetStack(url, host, hdr, retryUseEch, timing, abandoned);
      if (retryAttempt.bytes !== null) {
        return retryAttempt;
      }
      lastAttempt = retryAttempt;
    }

    // Direct NetStack fallback for non-first-party static CDN hosts (e.g. cdn.ldstatic.com) when local ECH proxy fails with status=0
    if (useEch && !EchImageCache.isFirstPartyOriginHost(host) && lastAttempt.bytes === null &&
      lastAttempt.status === 0 && !lastAttempt.cfChallenge && !abandoned() &&
      !ArkWebApiBridge.shared().shouldPauseBinaryFetch()) {
      DiagnosticLogger.warn('NETWORK', 'EchImageCache', 'Local ECH proxy status=0 for CDN host=' + host + ', falling back to direct NetStack once');
      const directAttempt: NetStackImageAttempt = await EchImageCache.requestImageViaNetStack(url, host, hdr, false, timing, abandoned);
      if (directAttempt.bytes !== null) {
        return directAttempt;
      }
      lastAttempt = directAttempt;
    }

    // Fallback via Hidden ArkWeb fetch for other first-party *.linux.do subdomains (unless already cfChallenge/429/404)
    if (EchImageCache.isFirstPartyOriginHost(host) && !lastAttempt.cfChallenge &&
      lastAttempt.status !== 429 && lastAttempt.status !== 404 && lastAttempt.status !== 410 && lastAttempt.status !== 413) {
      const bin: BinaryFetchResult = await ArkWebApiBridge.shared().fetchBinaryBase64Detailed(url, abandoned, onAttempt);
      if (bin.ok && bin.base64.length > 0) {
        try {
          const decoded: Uint8Array = EchImageCache.base64Helper.decodeSync(bin.base64);
          if (EchImageCache.isValidImagePayload(decoded)) {
            return new NetStackImageAttempt(200, decoded, false, false);
          }
        } catch (_decErr) {
          return new NetStackImageAttempt(200, null, false, false);
        }
      }
      return new NetStackImageAttempt(bin.status, null, bin.transientFailure, bin.cfChallenge);
    }
    return lastAttempt;
  }
}
