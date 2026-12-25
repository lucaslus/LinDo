import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";

function parsePlistDict(dictEl: Element): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  const children = Array.from(dictEl.children);
  for (let i = 0; i < children.length; i += 2) {
    const keyEl = children[i];
    const valEl = children[i + 1];
    if (!keyEl || keyEl.tagName !== "key" || !valEl) continue;
    const key = (keyEl.textContent || "").trim();
    if (valEl.tagName === "dict") {
      out[key] = parsePlistDict(valEl);
    } else if (valEl.tagName === "true") {
      out[key] = true;
    } else if (valEl.tagName === "false") {
      out[key] = false;
    } else if (valEl.tagName === "string") {
      out[key] = (valEl.textContent || "").trim();
    } else if (valEl.tagName === "array") {
      out[key] = Array.from(valEl.children).map((c) =>
        c.tagName === "dict" ? parsePlistDict(c) : (c.textContent || "").trim()
      );
    }
  }
  return out;
}

describe("macOS Info.plist App Transport Security (ATS) invariants", () => {
  it("disallows global NSAllowsArbitraryLoads and keeps insecure-HTTP exceptions strictly scoped to Lindo domains", () => {
    const plistPath = resolve(__dirname, "../../src-tauri/Info.plist");
    const xml = readFileSync(plistPath, "utf8");
    const doc = new DOMParser().parseFromString(xml, "application/xml");
    const parseErrors = doc.getElementsByTagName("parsererror");
    expect(parseErrors.length).toBe(0);

    const rootDict = doc.querySelector("plist > dict");
    expect(rootDict).not.toBeNull();
    const parsed = parsePlistDict(rootDict!);
    const ats = parsed.NSAppTransportSecurity as Record<string, unknown> | undefined;
    expect(ats).toBeDefined();

    // Global arbitrary cleartext HTTP loads must NEVER be enabled.
    expect(ats?.NSAllowsArbitraryLoads).not.toBe(true);
    expect(ats?.NSAllowsArbitraryLoadsInWebContent).not.toBe(true);

    // Exception domains stay strictly scoped to the forum/CDN ECH loopback whitelist,
    // never including challenges.cloudflare.com or wildcard domains.
    const exceptions = (ats?.NSExceptionDomains ?? {}) as Record<string, Record<string, unknown>>;
    const domains = Object.keys(exceptions).sort();
    expect(domains).toEqual(["idcflare.com", "ldstatic.com", "linux.do"]);
    expect(exceptions["challenges.cloudflare.com"]).toBeUndefined();
    for (const domain of domains) {
      expect(exceptions[domain]?.NSIncludesSubdomains).toBe(true);
      expect(exceptions[domain]?.NSExceptionAllowsInsecureHTTPLoads).toBe(true);
    }
  });
});
