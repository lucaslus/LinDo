import { useCallback, useEffect, useRef, useState } from "react";
import {
  applyVpnBypass,
  restoreVpnBypass,
  scanVpnBypassClients,
} from "../lib/api";
import type { VpnBypassScanReport, VpnClientEntry } from "../lib/types";
import { LinDoIcons } from "./LinDoIcons";

async function copySnippet(text: string): Promise<boolean> {
  try {
    if (navigator.clipboard?.writeText) {
      await navigator.clipboard.writeText(text);
      return true;
    }
  } catch {
    // Fallback below.
  }
  try {
    const ta = document.createElement("textarea");
    ta.value = text;
    ta.style.position = "fixed";
    ta.style.opacity = "0";
    document.body.appendChild(ta);
    ta.select();
    const ok = document.execCommand("copy");
    ta.remove();
    return ok;
  } catch {
    return false;
  }
}

export function VpnBypassAssistantPanel({
  tunActive = false,
  vpnYielded = false,
  initiallyOpen = false,
}: {
  tunActive?: boolean;
  vpnYielded?: boolean;
  initiallyOpen?: boolean;
}) {
  const [open, setOpen] = useState(initiallyOpen);
  const [loading, setLoading] = useState(false);
  const [busyClientId, setBusyClientId] = useState<string | null>(null);
  const [report, setReport] = useState<VpnBypassScanReport | null>(null);
  const [notice, setNotice] = useState<{
    tone: "ok" | "warn" | "error";
    text: string;
  } | null>(null);
  const [copiedKey, setCopiedKey] = useState<string | null>(null);
  const mountedRef = useRef(true);

  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
    };
  }, []);

  useEffect(() => {
    if (!copiedKey) return;
    const t = window.setTimeout(() => setCopiedKey(null), 1800);
    return () => window.clearTimeout(t);
  }, [copiedKey]);

  const runScan = useCallback(async () => {
    setLoading(true);
    try {
      const next = await scanVpnBypassClients();
      if (mountedRef.current) {
        setReport(next);
      }
    } catch (err) {
      if (mountedRef.current) {
        setNotice({
          tone: "error",
          text: err instanceof Error ? err.message : "检测本地代理客户端失败",
        });
      }
    } finally {
      if (mountedRef.current) {
        setLoading(false);
      }
    }
  }, []);

  useEffect(() => {
    if (open && !report && !loading) {
      void runScan();
    }
  }, [open, report, loading, runScan]);

  const handleCopy = async (key: string, text: string, label: string) => {
    const ok = await copySnippet(text);
    if (!mountedRef.current) return;
    if (ok) {
      setCopiedKey(key);
      setNotice({ tone: "ok", text: `已复制${label}` });
    } else {
      setNotice({ tone: "error", text: `复制${label}失败，请手动复制` });
    }
  };

  const handleMutate = async (client: VpnClientEntry, apply: boolean) => {
    if (busyClientId) return;
    setBusyClientId(client.id);
    setNotice(null);
    try {
      const allowRestart = client.running && client.restartRequired;
      const res = apply
        ? await applyVpnBypass(client.id, allowRestart)
        : await restoreVpnBypass(client.id, allowRestart);
      if (!mountedRef.current) return;
      setReport(res.report);
      setNotice({
        tone: res.ok ? "ok" : res.needsManualAction ? "warn" : "error",
        text: res.message,
      });
    } catch (err) {
      if (!mountedRef.current) return;
      setNotice({
        tone: "error",
        text: err instanceof Error ? err.message : apply ? "添加绕过失败" : "恢复配置失败",
      });
    } finally {
      if (mountedRef.current) {
        setBusyClientId(null);
      }
    }
  };

  const hintBadge = vpnYielded
    ? "检测到 TUN 拦截"
    : tunActive
      ? "TUN 已开启"
      : report
        ? `${report.clients.length} 个客户端`
        : "";

  const noticeColor =
    notice?.tone === "ok"
      ? "var(--solved-fg)"
      : notice?.tone === "warn"
        ? "var(--accent)"
        : "var(--error-fg)";
  const noticeBg =
    notice?.tone === "ok"
      ? "var(--solved-bg)"
      : notice?.tone === "warn"
        ? "color-mix(in srgb, var(--accent) 12%, transparent)"
        : "color-mix(in srgb, var(--error-fg) 10%, transparent)";

  return (
    <div
      data-testid="vpn-bypass-panel"
      className="mt-2 rounded-xl overflow-hidden"
      style={{
        backgroundColor: "var(--subtle-surface)",
        border: "0.5px solid var(--hairline)",
      }}
    >
      <button
        type="button"
        data-testid="vpn-bypass-toggle"
        onClick={() => setOpen((v) => !v)}
        className="lindo-interactive flex w-full min-w-0 items-center justify-between gap-2 overflow-hidden px-3 py-2 text-left text-[12px] font-medium cursor-pointer"
        style={{ color: "var(--ink-primary)" }}
      >
        <span className="inline-flex min-w-0 flex-1 items-center gap-1.5 overflow-hidden">
          <LinDoIcons.ShieldCheck size={13.5} className="shrink-0" style={{ color: "var(--ink-secondary)" }} />
          <span className="truncate">VPN / 代理绕过助手</span>
          {hintBadge && (
            <span
              className="shrink-0 rounded px-1.5 py-0.5 text-[10px] font-semibold whitespace-nowrap"
              style={{
                backgroundColor: vpnYielded
                  ? "color-mix(in srgb, var(--accent) 16%, transparent)"
                  : "var(--card-surface)",
                color: vpnYielded ? "var(--accent)" : "var(--ink-tertiary)",
              }}
            >
              {hintBadge}
            </span>
          )}
        </span>
        <span className="shrink-0 text-[11px] whitespace-nowrap" style={{ color: "var(--ink-tertiary)" }}>
          {open ? "收起" : "展开"}
        </span>
      </button>

      {open && (
        <div
          data-testid="vpn-bypass-content"
          className="space-y-2.5 px-3 pb-3 pt-2 text-[11.5px] leading-relaxed"
          style={{ borderTop: "0.5px solid var(--hairline)" }}
        >
          <div className="flex min-w-0 items-center justify-between gap-2">
            <span className="min-w-0 flex-1 truncate" style={{ color: "var(--ink-secondary)" }}>
              {loading
                ? "正在检测本地代理客户端…"
                : report
                  ? `已检测到 ${report.clients.length} 个客户端 · 进程 ${report.processName}`
                  : "自动识别本机代理并添加 Lindo 直连规则"}
            </span>
            <button
              type="button"
              disabled={loading || busyClientId !== null}
              onClick={() => void runScan()}
              className="lindo-interactive inline-flex shrink-0 min-w-0 items-center gap-1 overflow-hidden rounded-md px-2 py-1 text-[11px] font-medium whitespace-nowrap cursor-pointer disabled:opacity-50"
              style={{
                backgroundColor: "var(--card-surface)",
                border: "0.5px solid var(--hairline)",
                color: "var(--ink-secondary)",
              }}
            >
              <LinDoIcons.Refresh size={11} className="shrink-0" />
              <span className="truncate">刷新检测</span>
            </button>
          </div>

          {notice && (
            <div
              role="status"
              data-testid="vpn-bypass-notice"
              className="rounded-lg px-2.5 py-1.5 text-[11.5px]"
              style={{ backgroundColor: noticeBg, color: noticeColor }}
            >
              {notice.text}
            </div>
          )}

          {!loading && report && report.clients.length === 0 && (
            <div
              className="rounded-lg px-2.5 py-2 text-[11.5px]"
              style={{
                backgroundColor: "var(--card-surface)",
                border: "0.5px solid var(--hairline)",
                color: "var(--ink-secondary)",
              }}
            >
              未检测到常见桌面代理客户端（如使用便携版或其它工具，可直接复制下方通用规则）。
            </div>
          )}

          {report && report.clients.length > 0 && (
            <div className="space-y-2">
              {report.clients.map((client) => {
                const isBusy = busyClientId === client.id;
                const isAuto = client.supportMode === "auto_patch";
                const actionLabel = isBusy
                  ? client.bypassApplied
                    ? "恢复中…"
                    : "应用中…"
                  : client.bypassApplied
                    ? "一键恢复"
                    : "一键添加绕过";
                const copyId = `client-${client.id}`;
                return (
                  <div
                    key={client.id}
                    data-testid={`vpn-client-${client.id}`}
                    className="rounded-lg p-2.5 space-y-1.5"
                    style={{
                      backgroundColor: "var(--card-surface)",
                      border: "0.5px solid var(--hairline)",
                    }}
                  >
                    <div className="flex min-w-0 flex-wrap items-center justify-between gap-1.5">
                      <div className="flex min-w-0 flex-wrap items-center gap-1.5">
                        <span className="font-semibold truncate" style={{ color: "var(--ink-primary)" }}>
                          {client.name}
                        </span>
                        {client.running && (
                          <span
                            className="shrink-0 rounded px-1.5 py-0.5 text-[10px] font-medium whitespace-nowrap"
                            style={{ backgroundColor: "var(--solved-bg)", color: "var(--solved-fg)" }}
                          >
                            运行中
                          </span>
                        )}
                        {client.bypassApplied && (
                          <span
                            className="shrink-0 rounded px-1.5 py-0.5 text-[10px] font-medium whitespace-nowrap"
                            style={{
                              backgroundColor: "color-mix(in srgb, var(--accent) 16%, transparent)",
                              color: "var(--accent)",
                            }}
                          >
                            已开启直连绕过
                          </span>
                        )}
                      </div>
                    </div>

                    <div className="text-[11px]" style={{ color: "var(--ink-secondary)" }}>
                      {client.statusNote}
                    </div>

                    {client.configPath && (
                      <div
                        className="truncate text-[10.5px] font-mono"
                        title={client.configPath}
                        style={{ color: "var(--ink-tertiary)" }}
                      >
                        {client.configPath}
                      </div>
                    )}

                    {isAuto && client.running && client.restartRequired && (
                      <div className="text-[10.5px]" style={{ color: "var(--ink-tertiary)" }}>
                        点击后将自动备份并重启该客户端（约 2 秒）生效
                      </div>
                    )}

                    {!isAuto && client.guideSteps.length > 0 && (
                      <ol className="list-decimal space-y-0.5 pl-4 text-[11px]" style={{ color: "var(--ink-secondary)" }}>
                        {client.guideSteps.map((step, idx) => (
                          <li key={idx}>{step}</li>
                        ))}
                      </ol>
                    )}

                    <div className="flex min-w-0 flex-wrap items-center gap-1.5 pt-0.5">
                      {isAuto && (
                        <button
                          type="button"
                          data-testid={`vpn-bypass-action-${client.id}`}
                          disabled={busyClientId !== null || loading}
                          onClick={() => void handleMutate(client, !client.bypassApplied)}
                          className="lindo-interactive inline-flex min-w-0 max-w-full items-center justify-center gap-1 overflow-hidden rounded-md px-2.5 py-1.5 text-[11.5px] font-medium whitespace-nowrap cursor-pointer disabled:opacity-50"
                          style={{
                            backgroundColor: client.bypassApplied
                              ? "var(--subtle-surface)"
                              : "var(--active-chip-bg)",
                            color: client.bypassApplied
                              ? "var(--ink-primary)"
                              : "var(--active-chip-text)",
                            border: client.bypassApplied ? "0.5px solid var(--hairline)" : "0.5px solid transparent",
                          }}
                        >
                          <span className="truncate">{actionLabel}</span>
                        </button>
                      )}
                      <button
                        type="button"
                        data-testid={`vpn-bypass-copy-${client.id}`}
                        onClick={() =>
                          void handleCopy(copyId, client.ruleSnippet, `${client.name} 规则`)
                        }
                        className="lindo-interactive inline-flex min-w-0 max-w-full items-center justify-center gap-1 overflow-hidden rounded-md px-2.5 py-1.5 text-[11.5px] font-medium whitespace-nowrap cursor-pointer"
                        style={{
                          backgroundColor: "var(--subtle-surface)",
                          border: "0.5px solid var(--hairline)",
                          color: "var(--ink-secondary)",
                        }}
                      >
                        <LinDoIcons.Copy size={11.5} className="shrink-0" />
                        <span className="truncate">
                          {copiedKey === copyId ? "已复制" : isAuto ? "复制规则" : "复制专属规则"}
                        </span>
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
          )}

          {report && (
            <div className="space-y-1.5 pt-1" style={{ borderTop: "0.5px solid var(--hairline)" }}>
              <div className="text-[10.5px]" style={{ color: "var(--ink-tertiary)" }}>
                通用规则快捷复制（适用于便携版或其它客户端）：
              </div>
              <div className="grid grid-cols-2 gap-1.5">
                {[
                  { key: "proc", label: `进程名`, text: report.processName },
                  { key: "clash", label: "Clash 规则", text: report.genericClashSnippet },
                  { key: "v2rayn", label: "v2rayN 规则", text: report.genericV2raynSnippet },
                  { key: "singbox", label: "Sing-box 规则", text: report.genericSingboxSnippet },
                ].map((item) => (
                  <button
                    key={item.key}
                    type="button"
                    data-testid={`vpn-bypass-generic-${item.key}`}
                    onClick={() => void handleCopy(`gen-${item.key}`, item.text, item.label)}
                    className="lindo-interactive flex min-w-0 items-center justify-center gap-1 overflow-hidden rounded-md px-2 py-1.5 text-[11px] font-medium whitespace-nowrap cursor-pointer"
                    style={{
                      backgroundColor: "var(--card-surface)",
                      border: "0.5px solid var(--hairline)",
                      color: "var(--ink-secondary)",
                    }}
                  >
                    <LinDoIcons.Copy size={11} className="shrink-0" />
                    <span className="truncate">
                      {copiedKey === `gen-${item.key}` ? "已复制" : item.label}
                    </span>
                  </button>
                ))}
              </div>
            </div>
          )}
        </div>
      )}
    </div>
  );
}
