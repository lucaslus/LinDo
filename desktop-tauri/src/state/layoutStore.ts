// @contract
// Owned state:    per-mount split-pane layout, sidebar/header collapse flags, reader collapse flags, modal flags
// Inputs/Events:  consumed by App.tsx root assembly
// Forbidden:      module-level mutable singletons (keeps Vitest renders isolated)
// Log tag:        [desktop.layout_store]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/linuxWebkitRenderingFix.test.ts

import { useState } from "react";

export function useLayoutStore() {
  const [windowWidth, setWindowWidth] = useState(() =>
    typeof window !== "undefined" ? window.innerWidth : 1280
  );
  const [narrowShowingReader, setNarrowShowingReader] = useState(false);
  const [sidebarCollapsed, setSidebarCollapsed] = useState(false);
  const [homeTopHeaderCollapsed, setHomeTopHeaderCollapsed] = useState(false);
  const [feedCollapsedState, setFeedCollapsed] = useState(false);
  const [chatOpen, setChatOpen] = useState(false);
  const [chatCollapsed, setChatCollapsed] = useState(false);
  const [homeReaderCollapsed, setHomeReaderCollapsed] = useState(true);
  const [msgReaderCollapsed, setMsgReaderCollapsed] = useState(true);
  const [profileReaderCollapsed, setProfileReaderCollapsed] = useState(true);
  const [isDraggingSplit, setIsDraggingSplit] = useState(false);
  const [showCloseAllTabsConfirm, setShowCloseAllTabsConfirm] = useState(false);
  const [showSiteBadgesModal, setShowSiteBadgesModal] = useState(false);

  return {
    windowWidth,
    setWindowWidth,
    narrowShowingReader,
    setNarrowShowingReader,
    sidebarCollapsed,
    setSidebarCollapsed,
    homeTopHeaderCollapsed,
    setHomeTopHeaderCollapsed,
    feedCollapsedState,
    setFeedCollapsed,
    chatOpen,
    setChatOpen,
    chatCollapsed,
    setChatCollapsed,
    homeReaderCollapsed,
    setHomeReaderCollapsed,
    msgReaderCollapsed,
    setMsgReaderCollapsed,
    profileReaderCollapsed,
    setProfileReaderCollapsed,
    isDraggingSplit,
    setIsDraggingSplit,
    showCloseAllTabsConfirm,
    setShowCloseAllTabsConfirm,
    showSiteBadgesModal,
    setShowSiteBadgesModal,
  };
}
