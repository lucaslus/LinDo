// @contract
// Owned state:    none (presentational badge detail modal)
// Inputs/Events:  BadgeDetailModal props
// Forbidden:      permanent transform/contain on modal root
// Log tag:        [desktop.screens.badge]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/richFeatures.test.ts

import { openUrl } from "@tauri-apps/plugin-opener";
import React,{ useEffect, useState } from "react";
import {
LinDoIcons
} from "../components/LinDoIcons";
import { fetchBadgeDetailById, refreshCurrentUserSession, updateUserProfileInfo } from "../lib/topics/api";
import {
badgeTierMeta,
formatCompactCount
} from "../lib/palette";
import type {
GrantedBadge,
UserProfile
} from "../lib/types";

import { OfficialBadgeIcon, SafeForumExcerptHtml } from "./sharedUi";

export const BadgeDetailModal: React.FC<{
  badge: GrantedBadge;
  isAuthorized?: boolean;
  currentUser?: UserProfile | null;
  onProfileUpdated?: () => void;
  onClose: () => void;
}> = ({ badge, isAuthorized = false, currentUser = null, onProfileUpdated, onClose }) => {
  const [detailBadge, setDetailBadge] = useState<GrantedBadge>(badge);
  const [equipping, setEquipping] = useState(false);
  const [equipFeedback, setEquipFeedback] = useState<string | null>(null);
  const [localEquippedTitle, setLocalEquippedTitle] = useState<string | null | undefined>(
    currentUser?.userTitle
  );

  useEffect(() => {
    setDetailBadge(badge);
    setEquipFeedback(null);
    setLocalEquippedTitle(currentUser?.userTitle);
  }, [badge, currentUser?.userTitle]);

  useEffect(() => {
    if (!badge.id || badge.id <= 0) return;
    let alive = true;
    fetchBadgeDetailById(badge.id)
      .then((fetched) => {
        if (!alive || !fetched) return;
        setDetailBadge((prev) => ({
          ...prev,
          ...fetched,
          longDescription: fetched.longDescription || prev.longDescription,
          description: fetched.description || prev.description,
          grantCount: fetched.grantCount || prev.grantCount,
          allowTitle: fetched.allowTitle ?? prev.allowTitle,
          imageUrl: fetched.imageUrl || prev.imageUrl,
          icon: fetched.icon || prev.icon,
          count: prev.count ?? fetched.count,
          grantedAt: prev.grantedAt || fetched.grantedAt,
          isFirstTimeGrant: prev.isFirstTimeGrant,
          isEarned: prev.isEarned,
        }));
      })
      .catch(() => {});
    return () => {
      alive = false;
    };
  }, [badge.id]);

  const tier = badgeTierMeta(detailBadge.badgeTypeId);
  const descHtml =
    detailBadge.longDescription ||
    detailBadge.description ||
    "由 LINUX DO 社区颁发的荣誉徽章。";
  const canToggleTitle = Boolean(
    isAuthorized && currentUser && detailBadge.allowTitle && detailBadge.isEarned
  );
  const isEquipped =
    Boolean(localEquippedTitle) &&
    localEquippedTitle!.trim() === detailBadge.name.trim();

  const handleToggleTitle = async () => {
    if (!currentUser || equipping) return;
    setEquipping(true);
    setEquipFeedback(null);
    const nextTitle = isEquipped ? "" : detailBadge.name;
    try {
      await updateUserProfileInfo(currentUser.username, { title: nextTitle });
      await refreshCurrentUserSession().catch(() => {});
      setLocalEquippedTitle(nextTitle || null);
      onProfileUpdated?.();
      setEquipFeedback(nextTitle ? `已设为个人头衔「${detailBadge.name}」` : "已取消个人头衔");
    } catch (err: any) {
      setEquipFeedback(err?.message || "设置头衔失败，请稍后重试");
    } finally {
      setEquipping(false);
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/62 p-4"
      onClick={onClose}
    >
      <div
        className="w-[380px] max-w-full rounded-2xl p-5 shadow-2xl"
        style={{
          backgroundColor: "var(--card-surface)",
          border: "0.5px solid var(--hairline)",
        }}
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-start justify-between">
          <span
            className="inline-flex items-center gap-1.5 rounded-full px-2.5 py-0.5 text-[11.5px] font-semibold"
            style={{
              backgroundColor: `${tier.color}1C`,
              color: tier.color,
            }}
          >
            <span className="h-2 w-2 rounded-full" style={{ backgroundColor: tier.color }} />
            <span>{tier.label}</span>
          </span>
          <button
            type="button"
            onClick={onClose}
            className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-full"
            style={{ color: "var(--ink-secondary)" }}
          >
            <LinDoIcons.Close size={15} />
          </button>
        </div>

        <div className="mt-4 flex flex-col items-center text-center">
          <div
            className="flex h-16 w-16 items-center justify-center rounded-2xl"
            style={{
              backgroundColor: `${tier.color}16`,
              border: `0.5px solid ${tier.color}40`,
            }}
          >
            <OfficialBadgeIcon badge={detailBadge} size={34} />
          </div>

          <h3 className="mt-3 text-[17px] font-bold" style={{ color: "var(--ink-primary)" }}>
            {detailBadge.name}
          </h3>

          <SafeForumExcerptHtml
            html={descHtml}
            className="lindo-cooked lindo-excerpt-html mt-2 text-[13px] leading-relaxed"
            style={{ color: "var(--ink-secondary)" }}
            onLinkClick={(href) => openUrl(href)}
          />

          <div
            className="mt-4 flex flex-wrap items-center justify-center gap-2 text-[11.5px]"
            style={{ color: "var(--ink-tertiary)" }}
          >
            {Boolean(detailBadge.grantCount && detailBadge.grantCount > 0) && (
              <span
                className="rounded-full px-2.5 py-0.5 tabular-nums"
                style={{ backgroundColor: "var(--subtle-surface)" }}
              >
                共 {formatCompactCount(detailBadge.grantCount)} 人获得
              </span>
            )}
            {detailBadge.isFirstTimeGrant && (
              <span
                className="rounded-full px-2.5 py-0.5 font-medium"
                style={{
                  backgroundColor: "var(--active-chip-bg)",
                  color: "var(--brand-gold)",
                }}
              >
                首次于此楼解锁
              </span>
            )}
            {detailBadge.count && detailBadge.count > 1 && (
              <span
                className="rounded-full px-2.5 py-0.5 font-semibold tabular-nums"
                style={{ backgroundColor: "var(--subtle-surface)", color: tier.color }}
              >
                已获 ×{detailBadge.count}
              </span>
            )}
          </div>

          {canToggleTitle && (
            <div className="mt-4 w-full">
              <button
                type="button"
                disabled={equipping}
                onClick={() => void handleToggleTitle()}
                className="w-full rounded-xl py-2 text-[13px] font-semibold cursor-pointer disabled:opacity-55"
                style={
                  isEquipped
                    ? {
                        backgroundColor: "var(--subtle-surface)",
                        border: "0.5px solid var(--hairline)",
                        color: "var(--ink-secondary)",
                      }
                    : {
                        backgroundColor: "var(--publish-btn-bg)",
                        color: "var(--publish-btn-fg)",
                      }
                }
              >
                {equipping ? "保存中..." : isEquipped ? "取消头衔" : "设为个人头衔"}
              </button>
              {equipFeedback && (
                <p className="mt-1.5 text-[11.8px]" style={{ color: "var(--ink-secondary)" }}>
                  {equipFeedback}
                </p>
              )}
            </div>
          )}
        </div>
      </div>
    </div>
  );
};

/* ==================== 0. 欢迎首屏 (LinDoWelcomeScreen 1:1 对齐) ==================== */
