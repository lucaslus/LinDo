// @contract
// Owned state:    categoryCatalog, topicDetailMemoryCache, shortFeedCache, userAvatarMemoryCache, knownBadgesCache, followFeedCursors, local history/connect caches
// Inputs/Events:  fetchSiteCategories, getCachedTopicDetail, putCachedTopicDetail, clearTopicDetailCache, getApiMemoryCacheStats
// Forbidden:      importing React UI or mutating session generation
// Log tag:        [desktop.cache]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/memoryOptimization.test.ts

import {
registerDiagMemoryCollector
} from "../diagnostics";
import { LindoDiscourseClient } from "../LindoDiscourseClient";
import {
  registerManualRetryListener,
  registerSessionResetListener,
  registerVerifySuccessListener,
} from "../session/desktopSessionContext";
import { clearTopicPositions } from "../topicResume";
import type {
CategoryMeta,
GrantedBadge,
LocalHistoryItem,
TopicDetailModel,
TopicSummary
} from "../types";

export const TOPIC_DETAIL_CACHE_TTL_MS = 90_000;
export const TOPIC_DETAIL_CACHE_MAX = 16;

const cacheInvalidators = new Set<() => void>();
const localCacheCleaners = new Set<() => void>();

export function registerCacheInvalidator(listener: () => void): () => void {
  cacheInvalidators.add(listener);
  return () => { cacheInvalidators.delete(listener); };
}

export function registerLocalCacheCleaner(listener: () => void): () => void {
  localCacheCleaners.add(listener);
  return () => { localCacheCleaners.delete(listener); };
}

export function runLocalCacheCleaners(): void {
  for (const cleaner of localCacheCleaners) {
    try {
      cleaner();
    } catch {
      // isolate cache cleaner errors so remaining cleaners always run
    }
  }
}

const CANONICAL_TOP_CATEGORIES: CategoryMeta[] = [
  { id: 4, name: "开发调优", displayName: "开发调优", slug: "develop", colorHex: "32C3C3", description: "软件开发与开源实践", readRestricted: false, icon: "code", canCreateTopic: true },
  { id: 14, name: "资源荟萃", displayName: "资源荟萃", slug: "resource", colorHex: "12A89D", description: "软件工具与数字资源", readRestricted: false, icon: "square-share-nodes", canCreateTopic: true },
  { id: 42, name: "文档共建", displayName: "文档共建", slug: "wiki", colorHex: "9CB6C4", description: "技术沉淀与教程指南", readRestricted: false, icon: "book", canCreateTopic: true },
  { id: 11, name: "搞七捻三", displayName: "搞七捻三", slug: "gossip", colorHex: "3AB54A", description: "日常交流与职场故事", readRestricted: false, icon: "droplet", canCreateTopic: true },
  { id: 36, name: "福利羊毛", displayName: "福利羊毛", slug: "welfare", colorHex: "E45735", description: "社区福利与公益接口", readRestricted: false, icon: "piggy-bank", canCreateTopic: true },
  { id: 34, name: "前沿快讯", displayName: "前沿快讯", slug: "news", colorHex: "BB8FCE", description: "AI 动态与前沿科技", readRestricted: false, icon: "newspaper", canCreateTopic: true },
  { id: 27, name: "非我莫属", displayName: "非我莫属", slug: "job", colorHex: "A8C6FE", description: "人才对接与远程协作", readRestricted: false, icon: "briefcase", canCreateTopic: true },
  { id: 10, name: "跳蚤市场", displayName: "跳蚤市场", slug: "market", colorHex: "ED207B", description: "闲置数码与算力流转", readRestricted: true, icon: "store", canCreateTopic: false },
  { id: 32, name: "读书成诗", displayName: "读书成诗", slug: "reading", colorHex: "E0D900", description: "书评笔记与阅读推荐", readRestricted: false, icon: "book-open-reader", canCreateTopic: true },
  { id: 46, name: "扬帆起航", displayName: "扬帆起航", slug: "startup", colorHex: "F7941D", description: "独立开发与产品出海", readRestricted: true, icon: "rocket", canCreateTopic: false },
  { id: 2, name: "运营反馈", displayName: "运营反馈", slug: "feedback", colorHex: "808281", description: "社区站务与功能建议", readRestricted: false, icon: "comments", canCreateTopic: true },
  { id: 98, name: "国产替代", displayName: "国产替代", slug: "domestic", colorHex: "D12C25", description: "软硬件国产化与信创", readRestricted: false, icon: "seedling", canCreateTopic: true },
  { id: 95, name: "积分乐园", displayName: "积分乐园", slug: "playground", colorHex: "E0D900", description: "社区活动与积分互动", readRestricted: true, icon: "coins", canCreateTopic: false },
  { id: 92, name: "网络记忆", displayName: "网络记忆", slug: "feeds", colorHex: "F7941D", description: "互联网记忆与归档", readRestricted: false, icon: "rss", canCreateTopic: true },
  { id: 102, name: "社区孵化", displayName: "社区孵化", slug: "incubation", colorHex: "F7941D", description: "社区共创与项目孵化", readRestricted: true, icon: "lightbulb", canCreateTopic: false },
  { id: 110, name: "虫洞广场", displayName: "虫洞广场", slug: "square", colorHex: "FF00F7", description: "跨界视野与奇思妙想", readRestricted: false, icon: "hurricane", canCreateTopic: true },
  { id: 108, name: "深海幽域", displayName: "深海幽域", slug: "abyss", colorHex: "12A89D", description: "深度讨论与高阶专区", readRestricted: true, icon: "water", canCreateTopic: false },
];

const CANONICAL_DEFAULT_SUBS: CategoryMeta[] = [
  {
    id: 94,
    name: "网盘资源",
    displayName: "资源荟萃 · 网盘资源",
    slug: "cloud-asset",
    colorHex: "16B176",
    description: "网盘资源分享专区",
    readRestricted: false,
    parentId: 14,
    parentSlug: "resource",
    hasServerParent: true,
    subLabel: "网盘",
    trustLevel: null,
    icon: "hard-drive",
    canCreateTopic: true,
  },
];

// Official read-only announcement/admin categories where regular topics cannot be created unless server explicitly grants permission === 1
const READ_ONLY_ADMIN_CATEGORY_IDS = new Set([49, 30, 124]);

export const CANONICAL_NAME_BY_ID = new Map<number, string>([
  ...CANONICAL_TOP_CATEGORIES.map((c) => [c.id, c.name] as const),
  [94, "网盘资源"],
  [49, "公告"],
  [123, "悬赏"],
  [30, "活动"],
  [124, "模板"],
]);

let categoryCatalog: CategoryMeta[] = [...CANONICAL_TOP_CATEGORIES, ...CANONICAL_DEFAULT_SUBS];
export let siteCanCreateTag = false;
export const MAX_USER_AVATAR_MEMORY_CACHE = 600;
export const MAX_FOLLOW_FEED_CURSORS = 24;
export const MAX_KNOWN_BADGES_CACHE = 400;
export const MAX_SHORT_FEED_CACHE = 20;
export const userAvatarMemoryCache = new Map<string, string>();
export const followFeedCursors = new Map<string, string>();

export function setBoundedMapEntry<K, V>(map: Map<K, V>, key: K, value: V, maxSize: number): void {
  if (map.has(key)) {
    map.delete(key);
  }
  map.set(key, value);
  while (map.size > maxSize) {
    const oldest = map.keys().next().value;
    if (oldest === undefined) break;
    map.delete(oldest);
  }
}

export function getApiMemoryCacheStats(): {
  topicDetails: number;
  shortFeeds: number;
  avatars: number;
  badges: number;
  followCursors: number;
} {
  return {
    topicDetails: topicDetailMemoryCache.size,
    shortFeeds: shortFeedCache.size,
    avatars: userAvatarMemoryCache.size,
    badges: knownBadgesCache.size,
    followCursors: followFeedCursors.size,
  };
}

registerDiagMemoryCollector("apiCache", () => getApiMemoryCacheStats());

export function getCachedCategories(): CategoryMeta[] {
  return categoryCatalog;
}

export function findCategoryMeta(id?: number | null): CategoryMeta | undefined {
  if (!id) return undefined;
  return categoryCatalog.find((c) => c.id === id);
}

function hasNonAscii(s: string): boolean {
  for (let i = 0; i < s.length; i++) {
    if (s.charCodeAt(i) > 127) return true;
  }
  return false;
}

function mergeCategoriesFromTypedArray(
  typedCategories: Array<Record<string, unknown>>,
  hasFullSitePermissions: boolean
): CategoryMeta[] {
  if (!Array.isArray(typedCategories) || typedCategories.length === 0) {
    return categoryCatalog;
  }

  const topById = new Map<number, CategoryMeta>();
  for (const def of CANONICAL_TOP_CATEGORIES) {
    topById.set(def.id, { ...def });
  }

  const subById = new Map<number, CategoryMeta>();
  for (const subDef of CANONICAL_DEFAULT_SUBS) {
    subById.set(subDef.id, { ...subDef });
  }

  const rawById = new Map<number, Record<string, unknown>>();
  for (const item of typedCategories) {
    if (!item || typeof item !== "object") continue;
    const id = Number(item.id || 0);
    if (id <= 0) continue;
    rawById.set(id, item);
    if (Array.isArray(item.subcategories)) {
      for (const sub of item.subcategories as Array<Record<string, unknown>>) {
        const sid = Number(sub?.id || 0);
        if (sid > 0 && !rawById.has(sid)) {
          rawById.set(sid, { ...sub, parentCategoryId: sub.parentCategoryId ?? id });
        }
      }
    }
  }

  interface PendingSub {
    id: number;
    cObj: Record<string, unknown>;
    preferredName: string;
    slug: string;
    rawParentId: number | null;
    detectedLv: number | null;
    basePrefix: string;
  }

  const pendingSubs: PendingSub[] = [];

  // Pass 1: Top-level categories (prefer canonical Chinese name over ASCII slugs like "Develop")
  // Note: Rust `map_category_obj` intentionally omits `icon`; Desktop maps category icons by name/slug via `LinDoCategoryBadge`.
  for (const [id, cObj] of rawById.entries()) {
    const rawName = String(cObj.name || "").trim();
    if (!rawName) continue;
    const slug = String(cObj.slug || `cat-${id}`).trim();
    const rawParentId = cObj.parentCategoryId ? Number(cObj.parentCategoryId) : null;
    const existingTop = topById.get(id);
    const canonicalName = CANONICAL_NAME_BY_ID.get(id);

    let preferredName = rawName;
    if (existingTop && hasNonAscii(existingTop.name) && !hasNonAscii(rawName)) {
      preferredName = existingTop.name;
    } else if (canonicalName && hasNonAscii(canonicalName) && !hasNonAscii(rawName)) {
      preferredName = canonicalName;
    }

    const lvMatch = preferredName.match(/Lv\s*([1-4])/i);
    const detectedLv = lvMatch ? Number(lvMatch[1]) : null;
    const basePrefix = preferredName.split(",")[0].trim();

    const isSubCandidate =
      rawParentId !== null ||
      preferredName.startsWith("网盘资源") ||
      (detectedLv !== null && basePrefix !== preferredName);

    if (isSubCandidate) {
      pendingSubs.push({
        id,
        cObj,
        preferredName,
        slug,
        rawParentId,
        detectedLv,
        basePrefix,
      });
      continue;
    }

    const colorHex = String(cObj.colorHex || existingTop?.colorHex || "32C3C3").replace("#", "").trim();
    const readRestricted =
      cObj.readRestricted != null ? Boolean(cObj.readRestricted) : Boolean(existingTop?.readRestricted);
    const desc = String(cObj.description || existingTop?.description || preferredName).trim().slice(0, 42);
    const canCreateTopic =
      cObj.permission != null
        ? Number(cObj.permission) === 1
        : hasFullSitePermissions
          ? false
          : !READ_ONLY_ADMIN_CATEGORY_IDS.has(id);
    const topicTemplate = cObj.topicTemplate ? String(cObj.topicTemplate).trim() : existingTop?.topicTemplate;

    for (const [existingId, existingMeta] of Array.from(topById.entries())) {
      if (existingId !== id && existingMeta.name === preferredName) {
        topById.delete(existingId);
      }
    }

    topById.set(id, {
      id,
      name: preferredName,
      displayName: preferredName,
      slug,
      colorHex,
      description: desc,
      readRestricted,
      parentId: null,
      icon: existingTop?.icon,
      canCreateTopic,
      topicTemplate,
      topicCount: Number(cObj.topicCount || 0),
    });
  }

  // Pass 2: Lv1–Lv3 & nested subcategories collapsed cleanly under root top-level parent
  for (const sub of pendingSubs) {
    const { id, cObj } = sub;
    let rootParentId: number | null =
      sub.rawParentId !== null
        ? sub.rawParentId
        : sub.preferredName.startsWith("网盘资源")
          ? 14
          : sub.detectedLv !== null
            ? Array.from(topById.values()).find((t) => t.name === sub.basePrefix)?.id ?? null
            : null;

    let guard = 0;
    while (rootParentId !== null && !topById.has(rootParentId) && guard++ < 5) {
      const pRaw = rawById.get(rootParentId);
      const upper = pRaw?.parentCategoryId ? Number(pRaw.parentCategoryId) : null;
      if (upper && upper !== rootParentId) {
        rootParentId = upper;
      } else if (sub.preferredName.startsWith("网盘资源")) {
        rootParentId = 14;
        break;
      } else {
        break;
      }
    }

    const canCreateTopic =
      cObj.permission != null
        ? Number(cObj.permission) === 1
        : !READ_ONLY_ADMIN_CATEGORY_IDS.has(id);
    const topicTemplate = cObj.topicTemplate ? String(cObj.topicTemplate).trim() : undefined;

    if (!rootParentId || rootParentId === id) {
      const existingTop = topById.get(id);
      const colorHex = String(cObj.colorHex || existingTop?.colorHex || "32C3C3").replace("#", "").trim();
      topById.set(id, {
        id,
        name: sub.preferredName,
        displayName: sub.preferredName,
        slug: sub.slug,
        colorHex,
        description: String(cObj.description || sub.preferredName).trim().slice(0, 42),
        readRestricted: cObj.readRestricted != null ? Boolean(cObj.readRestricted) : Boolean(sub.detectedLv),
        parentId: null,
        canCreateTopic,
        topicTemplate,
      });
      continue;
    }

    const parentMeta = topById.get(rootParentId);
    const directParentObj = sub.rawParentId ? rawById.get(sub.rawParentId) : null;
    const rawColor = cObj.colorHex ? String(cObj.colorHex).replace("#", "").trim() : "";
    const parentColor = directParentObj?.colorHex
      ? String(directParentObj.colorHex).replace("#", "").trim()
      : parentMeta?.colorHex;
    const colorHex =
      rawColor && !(parentColor && rawColor.toUpperCase() === "0088CC")
        ? rawColor
        : parentColor || "32C3C3";

    const computedSubLabel =
      sub.preferredName.startsWith("网盘资源") && sub.detectedLv !== null
        ? `网盘 Lv${sub.detectedLv}`
        : sub.preferredName.startsWith("网盘资源")
          ? "网盘"
          : sub.detectedLv !== null
            ? `Lv${sub.detectedLv}`
            : sub.preferredName.includes(",")
              ? sub.preferredName.split(",").slice(1).join(",").trim()
              : sub.preferredName;

    const directParentIsTopLevel =
      sub.rawParentId !== null && !rawById.get(sub.rawParentId)?.parentCategoryId;
    const serverParentSlug = directParentIsTopLevel
      ? String(directParentObj?.slug || parentMeta?.slug || "").trim() || null
      : null;

    const displayName = parentMeta
      ? sub.preferredName.startsWith(parentMeta.name)
        ? sub.preferredName.replace(",", " ·")
        : `${parentMeta.name} · ${sub.preferredName}`
      : sub.preferredName;

    subById.set(id, {
      id,
      name: sub.preferredName,
      displayName,
      slug: sub.slug,
      colorHex,
      description: String(cObj.description || sub.preferredName).trim().slice(0, 42),
      readRestricted: cObj.readRestricted != null ? Boolean(cObj.readRestricted) : Boolean(sub.detectedLv),
      parentId: rootParentId,
      parentSlug: serverParentSlug,
      hasServerParent: directParentIsTopLevel,
      subLabel: computedSubLabel,
      trustLevel: sub.detectedLv,
      icon: parentMeta?.icon,
      canCreateTopic,
      topicTemplate: topicTemplate || parentMeta?.topicTemplate,
      topicCount: Number(cObj.topicCount || 0),
    });
  }

  const orderedSubs = Array.from(subById.values()).sort((a, b) => {
    const lvA = a.trustLevel ?? 99;
    const lvB = b.trustLevel ?? 99;
    if (lvA !== lvB) return lvA - lvB;
    return a.name.localeCompare(b.name, "zh-CN");
  });

  return [...Array.from(topById.values()), ...orderedSubs];
}

let lastCategoriesFetchedAt = 0;
let inflightCategoriesPromise: Promise<CategoryMeta[]> | null = null;
const CATEGORIES_TTL_MS = 5 * 60 * 1000;

export let categoriesOwner = "";
export let categoriesTrustLevel: number | null = null;
export let categoriesGeneration = 0;


export async function fetchSiteCategories(
  force = false,
  owner = categoriesOwner,
  trustLevel: number | null | undefined = categoriesTrustLevel
): Promise<CategoryMeta[]> {
  const normalizedTrustLevel =
    typeof trustLevel === "number" && Number.isFinite(trustLevel) ? Math.floor(trustLevel) : null;
  if (owner !== categoriesOwner || normalizedTrustLevel !== categoriesTrustLevel) {
    categoriesOwner = owner;
    categoriesTrustLevel = normalizedTrustLevel;
    categoriesGeneration++;
    categoryCatalog = [...CANONICAL_TOP_CATEGORIES, ...CANONICAL_DEFAULT_SUBS];
    siteCanCreateTag = false;
    lastCategoriesFetchedAt = 0;
    inflightCategoriesPromise = null;
  }
  const generation = categoriesGeneration;
  if (!force && lastCategoriesFetchedAt > 0 && Date.now() - lastCategoriesFetchedAt < CATEGORIES_TTL_MS) {
    return categoryCatalog;
  }
  if (inflightCategoriesPromise) {
    return inflightCategoriesPromise;
  }

  inflightCategoriesPromise = (async () => {
    try {
      const res = await LindoDiscourseClient.fetchSiteCategories({
        background: !force,
        fallbackCategoriesJson: true,
        owner: owner || undefined,
      });
      if (generation !== categoriesGeneration) return categoryCatalog;
      if (typeof res?.canCreateTag === "boolean") {
        siteCanCreateTag = res.canCreateTag;
      }
      const typedCategories = Array.isArray(res?.categories) ? res.categories : [];
      if (typedCategories.length > 0) {
        categoryCatalog = mergeCategoriesFromTypedArray(typedCategories, res?.source === "site");
        lastCategoriesFetchedAt = Date.now();
      }
    } catch {
      // Retain canonical Chinese catalog on offline/transient/paused failure
    }
    return categoryCatalog;
  })().finally(() => {
    if (generation === categoriesGeneration) inflightCategoriesPromise = null;
  });

  return inflightCategoriesPromise;
}

/* ==================== 2. 当前登录用户会话与未读角标同步 ==================== */

/**
 * 统一解析 Discourse `/session/current.json`（及 MessageBus 通知推送）中的权威未读总数：
 * Discourse 将回复/提及/引用/私信归入 `unread_high_priority_notifications`，将普通点赞/徽章归入 `unread_notifications`，
 * 必须综合两者与 `all_unread_notifications_count` / `unread_private_messages`，避免高优回复未读被漏计。
 */

export const knownBadgesCache = new Map<number, GrantedBadge>();


export const topicDetailMemoryCache = new Map<number, { ts: number; detail: TopicDetailModel }>();
export let lastTopicTrackVisitAtMs = 0;

export const SHORT_LIST_CACHE_TTL_MS = 12000;
export const shortFeedCache = new Map<string, { ts: number; data: { topics: TopicSummary[]; hasMore: boolean } }>();

export function clearTopicDetailCache(): void {
  topicDetailMemoryCache.clear();
  shortFeedCache.clear();
  for (const invalidate of cacheInvalidators) invalidate();
  LindoDiscourseClient.clearInflightReads();
}

registerManualRetryListener(() => {
  shortFeedCache.clear();
});

registerVerifySuccessListener((login) => {
  if (login) {
    topicDetailMemoryCache.clear();
  }
  shortFeedCache.clear();
});

registerSessionResetListener(() => {
  clearTopicDetailCache();
});

export function getCachedTopicDetail(topicId: number): TopicDetailModel | null {
  const hit = topicDetailMemoryCache.get(topicId);
  if (!hit) return null;
  if (Date.now() - hit.ts > TOPIC_DETAIL_CACHE_TTL_MS) {
    topicDetailMemoryCache.delete(topicId);
    return null;
  }
  topicDetailMemoryCache.delete(topicId);
  topicDetailMemoryCache.set(topicId, hit);
  return hit.detail;
}

export function putCachedTopicDetail(detail: TopicDetailModel): void {
  if (!detail || detail.id <= 0 || detail.posts.length === 0) return;
  const nowMs = Date.now();
  for (const [k, v] of topicDetailMemoryCache.entries()) {
    if (nowMs - v.ts > TOPIC_DETAIL_CACHE_TTL_MS) topicDetailMemoryCache.delete(k);
  }
  topicDetailMemoryCache.delete(detail.id);
  topicDetailMemoryCache.set(detail.id, { ts: nowMs, detail });
  while (topicDetailMemoryCache.size > TOPIC_DETAIL_CACHE_MAX) {
    const oldestKey = topicDetailMemoryCache.keys().next().value;
    if (oldestKey === undefined) break;
    topicDetailMemoryCache.delete(oldestKey);
  }
}

/**
 * Releases non-active cached `TopicDetailModel` payloads and short feed snapshots when the
 * desktop window is hidden to tray or minimized, reducing idle JS heap retention.
 */
export function pruneTopicDetailCacheForBackground(keepTopicIds?: Iterable<number>): void {
  const keep = new Set<number>();
  if (keepTopicIds) {
    for (const id of keepTopicIds) {
      if (id > 0) keep.add(id);
    }
  }
  for (const key of Array.from(topicDetailMemoryCache.keys())) {
    if (!keep.has(key)) {
      topicDetailMemoryCache.delete(key);
    }
  }
  shortFeedCache.clear();
}


const LOCAL_HISTORY_STORAGE_KEY = "lindo.reading_history.v1";

export function getLocalTopicHistory(): LocalHistoryItem[] {
  try {
    const raw = localStorage.getItem(LOCAL_HISTORY_STORAGE_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    return parsed.filter(
      (x: any) =>
        x &&
        Number(x.topicId) > 0 &&
        typeof x.title === "string" &&
        x.title.trim() &&
        !/^话题\s*#\d+$/.test(x.title.trim())
    );
  } catch {
    return [];
  }
}

export function recordLocalTopicVisit(item: {
  topicId: number;
  title: string;
  categoryId?: number;
  categoryName?: string;
  categoryColorHex?: string;
  authorUsername?: string;
  authorName?: string;
  authorAvatar?: string;
  replyCount?: number;
  views?: number;
}): void {
  const cleanTitle = (item.title || "").trim();
  if (!item.topicId || !cleanTitle || /^话题\s*#\d+$/.test(cleanTitle)) return;
  try {
    const prev = getLocalTopicHistory();
    const existing = prev.find((x) => x.topicId === item.topicId);
    const entry: LocalHistoryItem = {
      topicId: item.topicId,
      title: cleanTitle,
      categoryId: item.categoryId ?? existing?.categoryId,
      categoryName: item.categoryName || existing?.categoryName,
      categoryColorHex: item.categoryColorHex || existing?.categoryColorHex,
      authorUsername:
        item.authorUsername && item.authorUsername !== "linuxdo"
          ? item.authorUsername
          : existing?.authorUsername || "linuxdo",
      authorName: item.authorName || existing?.authorName,
      authorAvatar: item.authorAvatar || existing?.authorAvatar || "",
      replyCount: item.replyCount ?? existing?.replyCount ?? 0,
      views: item.views ?? existing?.views ?? 0,
      visitedAt: new Date().toISOString(),
    };
    const next = [entry, ...prev.filter((x) => x.topicId !== item.topicId)].slice(0, 120);
    localStorage.setItem(LOCAL_HISTORY_STORAGE_KEY, JSON.stringify(next));
  } catch {
    // ignore storage quota errors
  }
}

export function clearLocalTopicHistory(): void {
  clearTopicPositions();
  try {
    localStorage.removeItem(LOCAL_HISTORY_STORAGE_KEY);
  } catch {
    // ignore
  }
}

export function setLastTopicTrackVisitAtMs(ms: number): void { lastTopicTrackVisitAtMs = ms; }
export function getSiteCanCreateTag(): boolean { return siteCanCreateTag; }

