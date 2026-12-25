import React, { createContext, useContext } from "react";

export type PlaygroundViewport = "desktop" | "mobile";
export type PlaygroundViewMode = "focused" | "all";

export interface PlaygroundGalleryContextValue {
  filterQuery: string;
  viewport: PlaygroundViewport;
  viewMode: PlaygroundViewMode;
  onSectionMounted?: () => void;
}

export const PlaygroundGalleryContext = createContext<PlaygroundGalleryContextValue>({
  filterQuery: "",
  viewport: "desktop",
  viewMode: "focused",
});

export function usePlaygroundGallery(): PlaygroundGalleryContextValue {
  return useContext(PlaygroundGalleryContext);
}

/**
 * Multi-token case-insensitive substring matcher for Playground specimen filtering.
 * Every whitespace-separated token must appear somewhere across the provided fields.
 */
export function matchesGalleryFilter(
  query: string,
  fields: readonly (string | undefined)[]
): boolean {
  const normalized = query.trim().toLowerCase();
  if (!normalized) return true;
  const tokens = normalized.split(/\s+/).filter(Boolean);
  if (tokens.length === 0) return true;
  const haystack = fields.filter(Boolean).join(" ").toLowerCase();
  return tokens.every((token) => haystack.includes(token));
}
