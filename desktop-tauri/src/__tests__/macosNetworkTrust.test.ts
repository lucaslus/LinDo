// @vitest-environment node
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

function readDirConcat(dirUrl: URL, exts: string[]): string {
  if (!existsSync(dirUrl)) return "";
  return readdirSync(dirUrl)
    .filter((f) => exts.some((ext) => f.endsWith(ext)))
    .sort()
    .map((f) => readFileSync(new URL(`${f}`, dirUrl), "utf8"))
    .join("\n");
}

const plist = readFileSync(new URL("../../src-tauri/Info.plist", import.meta.url), "utf8");
const native = [
  readFileSync(new URL("../../src-tauri/native/macos_webkit_bridge.m", import.meta.url), "utf8"),
  readDirConcat(new URL("../../src-tauri/native/macos/", import.meta.url), [".m", ".h"]),
].join("\n");
const setup = [
  readFileSync(new URL("../../src-tauri/src/lib.rs", import.meta.url), "utf8"),
  readDirConcat(new URL("../../src-tauri/src/commands/", import.meta.url), [".rs"]),
].join("\n");

describe("macOS ECH trust boundaries", () => {
  it("limits the ATS exceptions to domains terminated by the local gateway", () => {
    const exceptions = plist.split("<key>NSExceptionDomains</key>")[1] ?? "";
    const domains = [...exceptions.matchAll(
      /<key>([^<]+)<\/key>\s*<dict>\s*<key>NSIncludesSubdomains<\/key>\s*<true\s*\/>\s*<key>NSExceptionAllowsInsecureHTTPLoads<\/key>\s*<true\s*\/>\s*<\/dict>/g,
    )].map((entry) => entry[1]);

    expect(domains.sort()).toEqual(["idcflare.com", "ldstatic.com", "linux.do"]);
    expect(plist).not.toContain("NSAllowsArbitraryLoads");
    expect(exceptions).not.toContain("challenges.cloudflare.com");
  });

  it("installs the scoped delegate on the Tauri view that loads forum images", () => {
    expect(setup).toMatch(/main_win\.with_webview\([\s\S]*?lindo_macos_protect_main_webview\(webview\.inner\(\)\)/);
    expect(native).toContain("forwardingTargetForSelector:");
    expect(native).toContain("lindo_ech_verify_leaf_der");
  });

  it("blocks cleartext on the native views before loading a remote page", () => {
    expect(native).toContain("compileContentRuleListForIdentifier:");
    expect(native).toContain("@\"^[hH][tT][tT][pP]://\"");
    expect(native).toContain("lindoLoadProtectedRequest");
  });

  it("sanitizes SCDynamicStore property lists and hashes full buffers without uncaught JSON exceptions", () => {
    expect(native).toContain("lindoSanitizePropertyListForJson");
    expect(native).toContain("lindoDigestDynamicStoreDictionary(dns)");
    expect(native).toContain("lindoFnv1a64(canonical.bytes, canonical.length)");
    expect(native).not.toContain("dnsJSON.hash");
  });
});
