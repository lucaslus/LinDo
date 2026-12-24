import { findCategoryMeta } from "./cache/topicDetailCache";
import type { PastedLinuxDoLinkTarget } from "./cooked";
import { LindoDiscourseClient } from "./LindoDiscourseClient";
import type { CommunitySearchHit } from "./search/api";

const LAST_FLOOR_SENTINEL = 999_999;
const MAX_CACHE_ENTRIES = 48;

const previewCache = new Map<string, CommunitySearchHit>();

export function searchDirectLinkPreviewKey(
  target: PastedLinuxDoLinkTarget,
  ownerScope = "default"
): string {
  const scope = ownerScope.trim() || "default";
  return target.kind === "topic"
    ? `${scope}|t:${target.topicId}:${target.postNumber ?? 1}`
    : `${scope}|p:${target.postId}`;
}

export function getCachedSearchDirectLinkPreview(
  target: PastedLinuxDoLinkTarget,
  ownerScope = "default"
): CommunitySearchHit | null {
  return previewCache.get(searchDirectLinkPreviewKey(target, ownerScope)) ?? null;
}

/** 预览未就绪 / 加载失败时，与普通搜索结果同版式的占位标题。 */
export function formatSearchDirectLinkFallbackTitle(target: PastedLinuxDoLinkTarget): string {
  if (target.kind === "post") return `楼层链接 #${target.postId}`;
  const floorSuffix =
    target.postNumber === LAST_FLOOR_SENTINEL
      ? " · 末楼"
      : target.postNumber && target.postNumber > 1
        ? ` · 第 ${target.postNumber} 楼`
        : "";
  return `帖子 #${target.topicId}${floorSuffix}`;
}

function rememberPreview(key: string, hit: CommunitySearchHit) {
  previewCache.delete(key);
  previewCache.set(key, hit);
  while (previewCache.size > MAX_CACHE_ENTRIES) {
    const eldest = previewCache.keys().next().value;
    if (eldest === undefined) break;
    previewCache.delete(eldest);
  }
}

/**
 * 粘贴帖子链接的后台静默预览：通过 Rust `fetch_direct_link_preview`（`Discourse-Background: true`）
 * 读取 `/t/{id}.json`（不计浏览），遇到验证 / 限流 / 失败一律静默返回 null，绝不弹验证；同一链接只请求一次。
 */
export async function fetchSearchDirectLinkPreview(
  target: PastedLinuxDoLinkTarget,
  ownerScope = "default"
): Promise<CommunitySearchHit | null> {
  if (target.kind !== "topic" || !(target.topicId > 0)) return null;
  const key = searchDirectLinkPreviewKey(target, ownerScope);
  const cached = previewCache.get(key);
  if (cached) return cached;
  const floor =
    target.postNumber && target.postNumber > 1 && target.postNumber !== LAST_FLOOR_SENTINEL
      ? target.postNumber
      : undefined;
  try {
    const res = await LindoDiscourseClient.fetchDirectLinkPreview({
      topicId: target.topicId,
      postNumber: floor,
    });
    const p = res?.preview;
    if (!p || !p.title) return null;
    const catId = p.categoryId != null && p.categoryId > 0 ? Number(p.categoryId) : undefined;
    const catMeta = findCategoryMeta(catId);
    const hit: CommunitySearchHit = {
      id: `direct_${target.topicId}_${p.postNumber || 1}`,
      topicId: target.topicId,
      postNumber: Number(p.postNumber || 1),
      visited: Boolean(p.visited),
      title: String(p.title),
      blurb: String(p.blurb || ""),
      username: String(p.username || ""),
      avatarTemplate: String(p.avatarTemplate || ""),
      createdAt: String(p.createdAt || ""),
      categoryId: catId,
      categoryName: p.categoryName || catMeta?.displayName,
      categoryColorHex: p.categoryColorHex || catMeta?.colorHex,
      likeCount: Number(p.likeCount || 0),
      postsCount: Number(p.postsCount || 1),
    };
    rememberPreview(key, hit);
    return hit;
  } catch {
    return null;
  }
}

export function clearSearchDirectLinkPreviewCacheForTest() {
  previewCache.clear();
}
