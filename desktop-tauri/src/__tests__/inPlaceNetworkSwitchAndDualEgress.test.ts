import React from "react";
import { act } from "react";
import { createRoot } from "react-dom/client";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { invoke } from "@tauri-apps/api/core";
import { InPlaceNetworkSwitchBar } from "../components/InPlaceNetworkSwitchBar";
import { DualEgressOAuthBanner } from "../screens/WelcomeLoginScreen";

vi.mock("@tauri-apps/api/core", () => ({
  invoke: vi.fn(),
}));

vi.mock("@tauri-apps/api/event", () => ({
  listen: vi.fn().mockResolvedValue(() => {}),
}));

const mockedInvoke = vi.mocked(invoke);

function mount(node: React.ReactElement) {
  const host = document.createElement("div");
  document.body.appendChild(host);
  const root = createRoot(host);
  act(() => {
    root.render(node);
  });
  return {
    host,
    unmount: () => {
      act(() => root.unmount());
      host.remove();
    },
  };
}

describe("Wave 2: LD-186 InPlaceNetworkSwitchBar & LD-187 DualEgressOAuthBanner", () => {
  beforeEach(() => {
    mockedInvoke.mockReset();
  });

  it("renders Core-arbitrated switch CTA on foreground failure and triggers debounced switch + retry", async () => {
    mockedInvoke.mockImplementation(async (cmd) => {
      if (cmd === "decide_in_place_network_switch") {
        return {
          show: true,
          reason: "vpn_conflict",
          currentMode: "ech_force_direct",
          recommendedMode: "smart_auto",
          title: "当前代理或 VPN 可能影响了内置直连",
          subtitle: "切换到代理优先后通常可以立即恢复连接",
          primaryActionLabel: "切至代理优先并重试",
          availableModes: ["ech_force_direct", "smart_auto", "system_default"],
          suppressReason: "",
        };
      }
      return null;
    });

    const onSwitch = vi.fn().mockResolvedValue(undefined);
    const { host, unmount } = mount(
      React.createElement(InPlaceNetworkSwitchBar, {
        errorMessage: "站点连接超时",
        currentMode: "ech_force_direct",
        onSwitchModeAndRetry: onSwitch,
      })
    );
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });

    const bar = host.querySelector('[data-testid="in-place-network-switch-bar"]');
    expect(bar).not.toBeNull();
    expect(bar?.textContent).toContain("当前代理或 VPN 可能影响了内置直连");
    expect(bar?.textContent).toContain("切至代理优先并重试");
    expect(bar?.textContent).not.toContain("429");

    const cta = Array.from(host.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("切至代理优先并重试")
    );
    expect(cta).toBeDefined();
    await act(async () => {
      cta?.click();
      await Promise.resolve();
    });
    expect(onSwitch).toHaveBeenCalledTimes(1);
    expect(onSwitch).toHaveBeenCalledWith("smart_auto");
    unmount();
  });

  it("hides InPlaceNetworkSwitchBar when Core suppresses daily quota or auth errors", async () => {
    mockedInvoke.mockResolvedValue({
      show: false,
      reason: "none",
      currentMode: "ech_force_direct",
      recommendedMode: "",
      title: "",
      subtitle: "",
      primaryActionLabel: "",
      availableModes: ["ech_force_direct", "smart_auto", "system_default"],
      suppressReason: "daily_quota_limit",
    });

    const { host, unmount } = mount(
      React.createElement(InPlaceNetworkSwitchBar, {
        errorMessage: "今日操作次数已达上限，请 16 小时后再试",
        httpStatus: 429,
        retryAfterSecs: 60998,
        currentMode: "ech_force_direct",
        onSwitchModeAndRetry: vi.fn(),
      })
    );
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });

    expect(host.querySelector('[data-testid="in-place-network-switch-bar"]')).toBeNull();
    unmount();
  });

  it("shows LD-187 dual-egress OAuth warning under ech_force_direct + proxyOrVpnActive and offers one-click switch", async () => {
    mockedInvoke.mockImplementation(async (cmd) => {
      if (cmd === "get_ech_status") {
        return { mode: "ech_force_direct", proxyOrVpnActive: true };
      }
      return null;
    });

    const onSwitchContinue = vi.fn();
    const { host, unmount } = mount(
      React.createElement(DualEgressOAuthBanner, {
        echRoutingMode: "ech_force_direct",
        onSwitchToSmartAutoAndContinue: onSwitchContinue,
      })
    );
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });

    const warn = host.querySelector('[data-testid="dual-egress-oauth-warning"]');
    expect(warn).not.toBeNull();
    expect(warn?.textContent).toContain("切至代理优先并继续");
    const btn = warn?.querySelector("button");
    act(() => {
      btn?.click();
    });
    expect(onSwitchContinue).toHaveBeenCalledTimes(1);
    unmount();
  });
});
