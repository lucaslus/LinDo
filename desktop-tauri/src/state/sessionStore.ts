// @contract
// Owned state:    per-mount desktop session/auth/account/verify-hint UI state
// Inputs/Events:  consumed by App.tsx root assembly & useTauriEventBridge
// Forbidden:      module-level mutable singletons (keeps Vitest renders isolated)
// Log tag:        [desktop.session_store]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/loginUnification.test.ts

import { useState } from "react";
import type { SavedAccountEntry, UserProfile } from "../lib/types";

export function useSessionStore() {
  const [bootstrapped, setBootstrapped] = useState(false);
  const [platform, setPlatform] = useState<"macos" | "windows" | "linux">("macos");
  const [isAuthorized, setIsAuthorized] = useState(false);
  const [isGuestMode, setIsGuestMode] = useState(false);
  const [currentUser, setCurrentUser] = useState<UserProfile | null>(null);
  const [expiredUsername, setExpiredUsername] = useState<string | null>(null);
  const [loginHint, setLoginHint] = useState<"none" | "visible" | "dismissed">("none");
  const [savedAccounts, setSavedAccounts] = useState<SavedAccountEntry[]>([]);
  const [showAuthModal, setShowAuthModal] = useState(false);
  const [authModalStartAdding, setAuthModalStartAdding] = useState(false);
  const [showQrLoginModal, setShowQrLoginModal] = useState(false);
  const [authCompleting, setAuthCompleting] = useState(false);
  const [switchingBusy, setSwitchingBusy] = useState(false);
  const [showLogoutConfirm, setShowLogoutConfirm] = useState(false);
  const [cfAttentionDismissed, setCfAttentionDismissed] = useState(false);
  const [readingSyncVerifyNeeded, setReadingSyncVerifyNeeded] = useState(false);
  const [readingSyncDismissed, setReadingSyncDismissed] = useState(false);

  return {
    bootstrapped,
    setBootstrapped,
    platform,
    setPlatform,
    isAuthorized,
    setIsAuthorized,
    isGuestMode,
    setIsGuestMode,
    currentUser,
    setCurrentUser,
    expiredUsername,
    setExpiredUsername,
    loginHint,
    setLoginHint,
    savedAccounts,
    setSavedAccounts,
    showAuthModal,
    setShowAuthModal,
    authModalStartAdding,
    setAuthModalStartAdding,
    showQrLoginModal,
    setShowQrLoginModal,
    authCompleting,
    setAuthCompleting,
    switchingBusy,
    setSwitchingBusy,
    showLogoutConfirm,
    setShowLogoutConfirm,
    cfAttentionDismissed,
    setCfAttentionDismissed,
    readingSyncVerifyNeeded,
    setReadingSyncVerifyNeeded,
    readingSyncDismissed,
    setReadingSyncDismissed,
  };
}
