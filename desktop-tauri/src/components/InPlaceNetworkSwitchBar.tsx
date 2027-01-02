// @contract
// Owned state:    local Core decision snapshot & debounced switch-and-retry guard
// Inputs/Events:  InPlaceNetworkSwitchBar props (errorMessage, retryAfterSecs, isChallenge, currentMode, onSwitchModeAndRetry)
// Forbidden:      duplicating network-mode arbitration policy in TypeScript; always delegates to Rust Core
// Log tag:        [desktop.ui.in_place_network_switch]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/inPlaceNetworkSwitch.test.ts

import React, { useEffect, useRef, useState } from "react";
import { decideInPlaceNetworkSwitch } from "../lib/bootstrap";
import type { EchRoutingModePref, InPlaceNetworkSwitchDecision, UserPreferences } from "../lib/types";
import { ForceDirectConfirmDialog } from "./ForceDirectConfirmDialog";
import { LinDoIcons } from "./LinDoIcons";

const MODE_LABELS: Record<EchRoutingModePref, string> = {
  ech_force_direct: "内置直连",
  smart_auto: "代理优先",
  system_default: "跟随系统",
};

export interface InPlaceNetworkSwitchBarProps {
  errorMessage: string | null | undefined;
  httpStatus?: number;
  retryAfterSecs?: number;
  isChallenge?: boolean;
  isOffline?: boolean;
  currentMode: UserPreferences["echRoutingMode"];
  compact?: boolean;
  onSwitchModeAndRetry: (nextMode: EchRoutingModePref) => Promise<void> | void;
}

export const InPlaceNetworkSwitchBar: React.FC<InPlaceNetworkSwitchBarProps> = ({
  errorMessage,
  httpStatus = 0,
  retryAfterSecs = 0,
  isChallenge = false,
  isOffline = false,
  currentMode,
  compact = false,
  onSwitchModeAndRetry,
}) => {
  const [decision, setDecision] = useState<InPlaceNetworkSwitchDecision | null>(null);
  const [switchingMode, setSwitchingMode] = useState<EchRoutingModePref | null>(null);
  const [confirmForceDirectOpen, setConfirmForceDirectOpen] = useState(false);
  const switchingRef = useRef(false);

  const normalizedMode: EchRoutingModePref =
    currentMode === "ech_force_direct" ? "ech_force_direct" : "smart_auto";

  useEffect(() => {
    const cleanErr = (errorMessage ?? "").trim();
    if (!cleanErr && !isOffline) {
      setDecision(null);
      return;
    }
    let active = true;
    void decideInPlaceNetworkSwitch({
      isBackground: false,
      isOffline: isOffline || (typeof navigator !== "undefined" && navigator.onLine === false),
      httpStatus,
      retryAfterSecs,
      isCfChallenge: isChallenge,
      errorText: cleanErr,
      echMode: normalizedMode,
    })
      .then((res) => {
        if (active) setDecision(res);
      })
      .catch(() => {
        if (active) setDecision(null);
      });
    return () => {
      active = false;
    };
  }, [errorMessage, httpStatus, retryAfterSecs, isChallenge, isOffline, normalizedMode]);

  if (!decision?.show) {
    return null;
  }

  const executeSwitch = async (target: EchRoutingModePref) => {
    if (switchingRef.current) return;
    switchingRef.current = true;
    setSwitchingMode(target);
    try {
      await onSwitchModeAndRetry(target);
    } finally {
      switchingRef.current = false;
      setSwitchingMode(null);
    }
  };

  const triggerSwitch = (target: EchRoutingModePref) => {
    if (switchingRef.current) return;
    if (target === "ech_force_direct" && normalizedMode !== "ech_force_direct") {
      setConfirmForceDirectOpen(true);
      return;
    }
    void executeSwitch(target);
  };

  const rawModes = (decision.availableModes?.length
    ? decision.availableModes
    : (["smart_auto", "ech_force_direct"] as EchRoutingModePref[])) as EchRoutingModePref[];
  const modes = rawModes.filter((m) => m === "smart_auto" || m === "ech_force_direct");
  const rawRec = decision.recommendedMode as EchRoutingModePref;
  const recommended: EchRoutingModePref | "" =
    rawRec === "system_default"
      ? normalizedMode === "ech_force_direct"
        ? "smart_auto"
        : ""
      : rawRec;
  const effectivePrimaryActionLabel =
    rawRec === "system_default" && recommended === "smart_auto"
      ? "切至代理优先并重试"
      : decision.primaryActionLabel;

  return (
    <div
      data-testid="in-place-network-switch-bar"
      role="region"
      aria-label="快捷切换网络模式"
      className={`w-full rounded-[10px] text-left ${compact ? "px-3 py-2" : "px-3.5 py-2.5"}`}
      style={{
        backgroundColor: "color-mix(in srgb, var(--subtle-surface) 90%, #F59E0B 10%)",
        border: "0.5px solid color-mix(in srgb, #F59E0B 36%, var(--hairline))",
      }}
    >
      <div className="flex items-start gap-2">
        <LinDoIcons.WifiSpeed
          size={compact ? 14 : 15}
          className="mt-0.5 shrink-0"
          style={{ color: "#D97706" }}
        />
        <div className="min-w-0 flex-1">
          <div className="text-[12.5px] font-semibold leading-snug" style={{ color: "var(--ink-primary)" }}>
            {decision.title}
          </div>
          {decision.subtitle && (
            <div className="mt-0.5 text-[11.5px] leading-relaxed" style={{ color: "var(--ink-secondary)" }}>
              {decision.subtitle}
            </div>
          )}
        </div>
      </div>

      <div className="mt-2 flex flex-wrap items-center gap-1.5">
        {recommended && recommended !== normalizedMode && (
          <button
            type="button"
            disabled={switchingMode !== null}
            onClick={() => void triggerSwitch(recommended)}
            className="lindo-interactive inline-flex items-center gap-1 rounded-[6px] px-2.5 py-1 text-[12px] font-semibold cursor-pointer disabled:opacity-55"
            style={{
              backgroundColor: "color-mix(in srgb, #F59E0B 18%, var(--subtle-surface))",
              color: "var(--ink-primary)",
              border: "0.5px solid color-mix(in srgb, #F59E0B 40%, var(--hairline))",
            }}
          >
            <LinDoIcons.Refresh size={11.5} className={switchingMode === recommended ? "animate-spin" : ""} />
            <span>{switchingMode === recommended ? "正在切换并重试…" : effectivePrimaryActionLabel}</span>
          </button>
        )}

        <div
          className="inline-flex items-center rounded-[6px] p-0.5"
          style={{
            backgroundColor: "var(--subtle-surface)",
            border: "0.5px solid var(--hairline)",
          }}
        >
          {modes.map((m) => {
            const active = m === normalizedMode;
            const busy = switchingMode === m;
            return (
              <button
                key={m}
                type="button"
                disabled={switchingMode !== null}
                onClick={() => void triggerSwitch(m)}
                className="rounded-[5px] px-2 py-0.5 text-[11.5px] font-medium transition-colors cursor-pointer disabled:opacity-55"
                style={{
                  backgroundColor: active ? "var(--card-surface)" : "transparent",
                  color: active ? "var(--ink-primary)" : "var(--ink-secondary)",
                  boxShadow: active ? "0 1px 2px rgba(0,0,0,0.06)" : "none",
                }}
              >
                {busy ? "切换中…" : MODE_LABELS[m]}
              </button>
            );
          })}
        </div>
      </div>
      <ForceDirectConfirmDialog
        open={confirmForceDirectOpen}
        currentMode={normalizedMode}
        onCancel={() => setConfirmForceDirectOpen(false)}
        onConfirm={() => {
          setConfirmForceDirectOpen(false);
          void executeSwitch("ech_force_direct");
        }}
      />
    </div>
  );
};
