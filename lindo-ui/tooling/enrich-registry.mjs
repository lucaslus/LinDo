#!/usr/bin/env node
/**
 * Lindo UI — Component Registry Enricher & Normalizer
 *
 * Scans real source files across all 4 packages with a brace-balanced TypeScript
 * interface/type scanner (zero brittle single-line regex assumptions) to populate & verify:
 *   - Canonical normalized `tier` (`L0-Foundations` .. `L5-Patterns`)
 *   - Exact verified `sourcePath` for every component on every platform
 *   - Complete machine-readable `props` extracted from `<Symbol>Props` (including nested object types & multi-line extends)
 *   - Top-level `testIdContract` for uniform Agent/E2E automation across all 4 platforms
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "..");

function walkFiles(dir, exts) {
  const out = [];
  if (!fs.existsSync(dir)) return out;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (["node_modules", "dist", "build", ".build", "__tests__", "tokens", "Tokens"].includes(entry.name)) continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) out.push(...walkFiles(full, exts));
    else if (exts.some((ext) => entry.name.endsWith(ext))) out.push(full);
  }
  return out.sort();
}

function createPlatformRoots(rootDir) {
  return {
    webReact: {
      files: walkFiles(path.join(rootDir, "packages/web-react/src"), [".ts", ".tsx"]),
      matchSymbol: (src, sym) =>
        new RegExp(`export\\s+(?:const|function|class)\\s+${sym}\\b`).test(src),
    },
    compose: {
      files: walkFiles(path.join(rootDir, "packages/compose/src/commonMain"), [".kt"]),
      matchSymbol: (src, sym) =>
        new RegExp(`\\b(?:fun|object|class)\\s+(?:<[^>]+>\\s+)?${sym}\\b`).test(src),
    },
    harmonyArkui: {
      files: walkFiles(path.join(rootDir, "packages/harmony-arkui/src/main/ets"), [".ets"]),
      matchSymbol: (src, sym) =>
        new RegExp(`export\\s+(?:struct|class|function)\\s+${sym}\\b`).test(src),
    },
    iosSwiftui: {
      files: walkFiles(path.join(rootDir, "packages/ios-swiftui/Sources/LindoUI"), [".swift"]),
      matchSymbol: (src, sym) =>
        new RegExp(`public\\s+(?:struct|class|enum|typealias)\\s+${sym}\\b`).test(src),
    },
  };
}

function findSourcePath(rootDir, platformRoots, readCached, platform, symbol) {
  const cfg = platformRoots[platform];
  for (const file of cfg.files) {
    if (cfg.matchSymbol(readCached(file), symbol)) {
      return path.relative(rootDir, file).replace(/\\/g, "/");
    }
  }
  return null;
}

/**
 * Strips TS block and line comments while respecting string literals (`'...'`, `"..."`, `` `...` ``)
 * so URL literals like `"https://linux.do"` inside union types are never truncated.
 */
export function stripTsCommentsPreservingStringsAndLines(src) {
  let out = "";
  let i = 0;
  let quote = null;
  while (i < src.length) {
    const ch = src[i];
    const next = src[i + 1];
    if (quote) {
      out += ch;
      if (ch === "\\" && i + 1 < src.length) {
        out += next;
        i += 2;
        continue;
      }
      if (ch === quote) quote = null;
      i++;
      continue;
    }
    if (ch === '"' || ch === "'" || ch === "`") {
      quote = ch;
      out += ch;
      i++;
      continue;
    }
    if (ch === "/" && next === "/") {
      while (i < src.length && src[i] !== "\n") i++;
      continue;
    }
    if (ch === "/" && next === "*") {
      i += 2;
      while (i < src.length && !(src[i] === "*" && src[i + 1] === "/")) {
        if (src[i] === "\n") out += "\n";
        else out += " ";
        i++;
      }
      if (i < src.length) i += 2;
      continue;
    }
    out += ch;
    i++;
  }
  return out;
}

/**
 * Locate the opening `{` and matching closing `}` of an exported TypeScript interface
 * or object type alias `<Symbol>Props` using string/comment-aware balanced scanning.
 */
function findPropsBody(src, symbol) {
  const declRe = new RegExp(
    `export\\s+(?:interface|type)\\s+${symbol}Props\\b`,
    "g"
  );
  const m = declRe.exec(src);
  if (!m) return null;

  // Scan forward from declaration end to the top-level `{` of the interface/type body,
  // skipping generic `<...>` balanced angle brackets (e.g. `extends Omit<Foo, "bar">`).
  let i = m.index + m[0].length;
  let angleDepth = 0;
  let parenDepth = 0;
  let openBrace = -1;

  while (i < src.length) {
    const ch = src[i];
    const next = src[i + 1];
    if (ch === "/" && next === "/") {
      i = src.indexOf("\n", i);
      if (i < 0) return null;
      continue;
    }
    if (ch === "/" && next === "*") {
      const end = src.indexOf("*/", i + 2);
      if (end < 0) return null;
      i = end + 2;
      continue;
    }
    if (ch === '"' || ch === "'" || ch === "`") {
      const q = ch;
      i++;
      while (i < src.length && src[i] !== q) {
        if (src[i] === "\\") i++;
        i++;
      }
      i++;
      continue;
    }
    if (ch === "<") angleDepth++;
    else if (ch === ">" && angleDepth > 0) angleDepth--;
    else if (ch === "(") parenDepth++;
    else if (ch === ")" && parenDepth > 0) parenDepth--;
    else if (ch === "{" && angleDepth === 0 && parenDepth === 0) {
      openBrace = i;
      break;
    } else if (ch === ";" && angleDepth === 0 && parenDepth === 0) {
      return null;
    }
    i++;
  }
  if (openBrace < 0) return null;

  // Find matching closing `}`
  let depth = 0;
  let closeBrace = -1;
  i = openBrace;
  while (i < src.length) {
    const ch = src[i];
    const next = src[i + 1];
    if (ch === "/" && next === "/") {
      i = src.indexOf("\n", i);
      if (i < 0) break;
      continue;
    }
    if (ch === "/" && next === "*") {
      const end = src.indexOf("*/", i + 2);
      if (end < 0) break;
      i = end + 2;
      continue;
    }
    if (ch === '"' || ch === "'" || ch === "`") {
      const q = ch;
      i++;
      while (i < src.length && src[i] !== q) {
        if (src[i] === "\\") i++;
        i++;
      }
      i++;
      continue;
    }
    if (ch === "{") depth++;
    else if (ch === "}") {
      depth--;
      if (depth === 0) {
        closeBrace = i;
        break;
      }
    }
    i++;
  }
  if (closeBrace < 0) return null;
  return src.slice(openBrace + 1, closeBrace);
}

/**
 * Extract top-level property signatures from a TypeScript interface/type body,
 * tracking brace/paren/bracket/angle nesting so nested object/callback types never confuse parsing.
 */
export function extractTsPropsFromSource(src, symbol) {
  const body = findPropsBody(src, symbol);
  if (body == null) return [];

  // Strip block & line comments while preserving strings and newlines
  const cleaned = stripTsCommentsPreservingStringsAndLines(body);

  const props = [];
  let braceDepth = 0;
  let parenDepth = 0;
  let bracketDepth = 0;
  let inString = null;

  for (const rawLine of cleaned.split("\n")) {
    const atTopLevel = braceDepth === 0 && parenDepth === 0 && bracketDepth === 0 && !inString;
    if (atTopLevel) {
      const line = rawLine.trim();
      const pm = /^(?:readonly\s+)?([a-zA-Z_$][a-zA-Z0-9_$]*)(\?)?\s*:/.exec(line);
      if (pm) {
        const propName = pm[1];
        if (propName !== "ref" && propName !== "className" && propName !== "style") {
          props.push(pm[2] === "?" ? `${propName}?` : propName);
        }
      }
    }
    // Update nesting depths across rawLine
    for (let i = 0; i < rawLine.length; i++) {
      const ch = rawLine[i];
      if (inString) {
        if (ch === "\\") {
          i++;
          continue;
        }
        if (ch === inString) inString = null;
        continue;
      }
      if (ch === '"' || ch === "'" || ch === "`") {
        inString = ch;
      } else if (ch === "{") braceDepth++;
      else if (ch === "}" && braceDepth > 0) braceDepth--;
      else if (ch === "(") parenDepth++;
      else if (ch === ")" && parenDepth > 0) parenDepth--;
      else if (ch === "[") bracketDepth++;
      else if (ch === "]" && bracketDepth > 0) bracketDepth--;
    }
  }
  return props;
}

function extractTsProps(rootDir, readCached, sourcePath, symbol) {
  if (!sourcePath) return [];
  return extractTsPropsFromSource(readCached(path.join(rootDir, sourcePath)), symbol);
}

function normalizeTier(tier) {
  if (tier.startsWith("L0")) return "L0-Foundations";
  if (tier.startsWith("L1")) return "L1-Primitives";
  if (tier.startsWith("L2")) return "L2-Forms";
  if (tier.startsWith("L3")) return "L3-Layout";
  if (tier.startsWith("L4")) return "L4-Overlays";
  if (tier.startsWith("L5")) return "L5-Patterns";
  return tier;
}

export function computeEnrichedRegistry(rootDir = ROOT) {
  const registryPath = path.join(rootDir, "specs/component-registry.json");
  const rawExisting = fs.readFileSync(registryPath, "utf8");
  const registry = JSON.parse(rawExisting);
  const platformRoots = createPlatformRoots(rootDir);
  const fileCache = new Map();
  const readCached = (f) => {
    if (!fileCache.has(f)) fileCache.set(f, fs.readFileSync(f, "utf8"));
    return fileCache.get(f);
  };

  registry.propsIndexNote =
    "Each component's `props` array is a Web React prop-name index extracted from exported `<Symbol>Props` (optionality marked with `?`). For full platform type signatures, read the verified `platforms.<platform>.sourcePath`.";

  registry.testIdContract = {
    pattern: "lindo.<component>.<slot>",
    webReact: "data-testid / testId",
    compose: "Modifier.testTag(...)",
    harmonyArkui: ".id(testId)",
    iosSwiftui: ".accessibilityIdentifier(...)",
  };

  let missingPaths = 0;
  let emptyProps = 0;
  for (const comp of registry.components) {
    comp.tier = normalizeTier(comp.tier);
    for (const platform of ["webReact", "compose", "harmonyArkui", "iosSwiftui"]) {
      const sym = comp.platforms[platform].symbol;
      const sp = findSourcePath(rootDir, platformRoots, readCached, platform, sym);
      if (!sp) {
        console.error(`[registry] Could not locate sourcePath for ${comp.id} (${platform}: ${sym})`);
        missingPaths++;
      } else {
        comp.platforms[platform].sourcePath = sp;
      }
    }
    const webSource = comp.platforms.webReact.sourcePath;
    const webSymbol = comp.platforms.webReact.symbol;
    const props = extractTsProps(rootDir, readCached, webSource, webSymbol);
    comp.props = props;
    if (props.length === 0) {
      console.error(`[registry] Extracted 0 props for ${comp.id} (${webSymbol} in ${webSource})`);
      emptyProps++;
    }
  }

  if (missingPaths > 0 || emptyProps > 0) {
    throw new Error(`Registry enrichment failed: missingPaths=${missingPaths}, emptyProps=${emptyProps}`);
  }

  const expectedText = JSON.stringify(registry, null, 2) + "\n";
  return {
    registryPath,
    rawExisting,
    expectedText,
    inSync: rawExisting === expectedText,
    count: registry.components.length,
  };
}

export function enrichRegistry(rootDir = ROOT, { checkOnly = false } = {}) {
  const result = computeEnrichedRegistry(rootDir);
  if (checkOnly) {
    if (!result.inSync) {
      throw new Error(
        "specs/component-registry.json is out of sync with live component sources; run `node tooling/enrich-registry.mjs`."
      );
    }
    return result.count;
  }
  fs.writeFileSync(result.registryPath, result.expectedText, "utf8");
  return result.count;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const checkOnly = process.argv.includes("--check");
  try {
    const count = enrichRegistry(ROOT, { checkOnly });
    console.log(
      checkOnly
        ? `[registry] OK — specs/component-registry.json matches all ${count}/${count} live component sources & props.`
        : `[registry] Enriched ${count}/${count} components with verified 4-platform sourcePath, non-empty props, and normalized L0-L5 tiers.`
    );
  } catch (err) {
    console.error(err.message);
    process.exit(1);
  }
}
