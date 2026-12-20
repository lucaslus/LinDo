import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const invokeMock = vi.fn();

vi.mock("@tauri-apps/api/core", () => ({
  invoke: (...args: unknown[]) => invokeMock(...args),
}));

import { VpnBypassAssistantPanel } from "../components/VpnBypassAssistantPanel";
import type { VpnBypassScanReport } from "../lib/types";

function makeReport(applied: boolean): VpnBypassScanReport {
  return {
    platform: "macos",
    processName: "lindo-desktop",
    bundleId: "do.linux.lindo",
    tunActive: true,
    sysProxyActive: false,
    genericClashSnippet:
      "prepend-rules:\n  - PROCESS-NAME,lindo-desktop.exe,DIRECT\n  - PROCESS-NAME,lindo-desktop,DIRECT\n  - PROCESS-NAME,do.linux.lindo,DIRECT",
    genericSingboxSnippet: '{\n  "process_name": ["lindo-desktop.exe", "lindo-desktop"],\n  "outbound": "direct"\n}',
    genericV2raynSnippet: '[{"outboundTag":"direct","process":["lindo-desktop.exe","lindo-desktop"]}]',
    clients: [
      {
        id: "flclash",
        name: "FlClash",
        detected: true,
        running: true,
        supportMode: "auto_patch",
        bypassApplied: applied,
        hasBackup: applied,
        configPath: "~/Library/Application Support/com.follow.clash/database.sqlite",
        restartRequired: true,
        ruleFormat: "clash_yaml",
        ruleSnippet: "prepend-rules:\n  - PROCESS-NAME,lindo-desktop,DIRECT",
        guideSteps: ["步骤一", "步骤二"],
        statusNote: applied
          ? "已写入 FlClash 全局直连规则（重启 FlClash 生效）"
          : "支持一键自动备份、写入全局直连规则并恢复",
      },
      {
        id: "v2rayn",
        name: "v2rayN",
        detected: true,
        running: false,
        supportMode: "clipboard_guide",
        bypassApplied: false,
        hasBackup: false,
        configPath: "~/Library/Application Support/v2rayN",
        restartRequired: false,
        ruleFormat: "v2rayn_json",
        ruleSnippet: '[{"outboundTag":"direct"}]',
        guideSteps: ["打开路由设置并置顶 direct 规则"],
        statusNote: "v2rayN 路由规则需置顶，请复制下方规则在路由设置中粘贴",
      },
    ],
  };
}

let host: HTMLDivElement;
let root: Root;

async function flush() {
  await act(async () => {
    await Promise.resolve();
    await Promise.resolve();
  });
}

describe("VpnBypassAssistantPanel", () => {
  beforeEach(() => {
    invokeMock.mockReset();
    (globalThis as unknown as { IS_REACT_ACT_ENVIRONMENT: boolean }).IS_REACT_ACT_ENVIRONMENT = true;
    Object.defineProperty(navigator, "clipboard", {
      value: { writeText: vi.fn().mockResolvedValue(undefined) },
      configurable: true,
    });
    host = document.createElement("div");
    document.body.appendChild(host);
    root = createRoot(host);
  });

  afterEach(() => {
    act(() => {
      root.unmount();
    });
    host.remove();
  });

  it("stays collapsed without invoking scan and contains no forbidden header text", async () => {
    await act(async () => {
      root.render(React.createElement(VpnBypassAssistantPanel, { tunActive: true }));
    });
    expect(host.querySelector('[data-testid="vpn-bypass-content"]')).toBeNull();
    expect(host.textContent).toContain("VPN / 代理绕过助手");
    expect(host.textContent).not.toContain("网络设置");
    expect(invokeMock).not.toHaveBeenCalled();
  });

  it("expands, scans clients, applies one-click bypass, and restores cleanly", async () => {
    invokeMock.mockImplementation(async (cmd: string, args?: Record<string, unknown>) => {
      if (cmd === "scan_vpn_bypass_clients") return makeReport(false);
      if (cmd === "apply_vpn_bypass") {
        expect(args).toEqual({ clientId: "flclash", allowRestart: true });
        return {
          ok: true,
          clientId: "flclash",
          applied: true,
          restarted: true,
          needsManualAction: false,
          message: "已添加 Lindo 直连绕过规则并已自动重启客户端生效",
          report: makeReport(true),
        };
      }
      if (cmd === "restore_vpn_bypass") {
        expect(args).toEqual({ clientId: "flclash", allowRestart: true });
        return {
          ok: true,
          clientId: "flclash",
          applied: false,
          restarted: true,
          needsManualAction: false,
          message: "已恢复原配置并移除 Lindo 规则并已自动重启客户端生效",
          report: makeReport(false),
        };
      }
      return null;
    });

    await act(async () => {
      root.render(React.createElement(VpnBypassAssistantPanel, { tunActive: true, vpnYielded: true }));
    });

    await act(async () => {
      host.querySelector<HTMLButtonElement>('[data-testid="vpn-bypass-toggle"]')?.click();
    });
    await flush();

    expect(invokeMock).toHaveBeenCalledWith("scan_vpn_bypass_clients");
    expect(host.textContent).toContain("FlClash");
    expect(host.textContent).toContain("v2rayN");
    expect(host.textContent).not.toContain("网络设置");

    const actionBtn = host.querySelector<HTMLButtonElement>('[data-testid="vpn-bypass-action-flclash"]');
    expect(actionBtn?.textContent).toContain("一键添加绕过");
    await act(async () => {
      actionBtn?.click();
    });
    await flush();

    expect(host.textContent).toContain("已开启直连绕过");
    expect(host.querySelector('[data-testid="vpn-bypass-notice"]')?.textContent).toContain("已添加 Lindo 直连绕过规则");
    expect(host.querySelector('[data-testid="vpn-bypass-action-flclash"]')?.textContent).toContain("一键恢复");

    await act(async () => {
      host.querySelector<HTMLButtonElement>('[data-testid="vpn-bypass-action-flclash"]')?.click();
    });
    await flush();

    expect(host.querySelector('[data-testid="vpn-bypass-action-flclash"]')?.textContent).toContain("一键添加绕过");
    expect(host.querySelector('[data-testid="vpn-bypass-notice"]')?.textContent).toContain("已恢复原配置");

    // Copy tailored rule for clipboard_guide client
    await act(async () => {
      host.querySelector<HTMLButtonElement>('[data-testid="vpn-bypass-copy-v2rayn"]')?.click();
    });
    await flush();
    expect(navigator.clipboard.writeText).toHaveBeenCalledWith('[{"outboundTag":"direct"}]');
  });
});
