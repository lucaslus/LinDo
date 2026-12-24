#!/usr/bin/env node
/**
 * Lindo UI — Zero-Dependency JSON Schema Validator for SSOT Token, Icon & Manifest Files
 *
 * Hardened invariants:
 *   - Uses `Object.hasOwn` everywhere (zero prototype-chain lookup bypasses).
 *   - Evaluates sibling keywords alongside `$ref` (JSON Schema Draft 2020-12 semantics).
 *   - Fails closed on unknown/unsupported schema keywords so silent rule drift is impossible.
 *   - Supports standalone CLI execution (`node tooling/validate-schema.mjs`) validating all SSOT JSONs.
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "..");

const KNOWN_SCHEMA_KEYWORDS = new Set([
  "$schema",
  "$id",
  "$defs",
  "$ref",
  "title",
  "description",
  "type",
  "enum",
  "const",
  "minLength",
  "maxLength",
  "pattern",
  "minimum",
  "maximum",
  "items",
  "minItems",
  "maxItems",
  "required",
  "properties",
  "additionalProperties",
]);

function resolvePointer(rootSchema, pointer) {
  if (typeof pointer !== "string" || !pointer.startsWith("#/")) {
    throw new Error(`Unsupported external $ref in local schema validator: ${pointer}`);
  }
  const parts = pointer
    .slice(2)
    .split("/")
    .map((p) => p.replace(/~1/g, "/").replace(/~0/g, "~"));
  let cur = rootSchema;
  for (const part of parts) {
    if (cur == null || typeof cur !== "object" || !Object.hasOwn(cur, part)) {
      throw new Error(`Unresolvable schema $ref pointer: ${pointer}`);
    }
    cur = cur[part];
  }
  return cur;
}

function assertSupportedSchemaKeywords(schema, schemaPath, errors) {
  for (const key of Object.keys(schema)) {
    if (!KNOWN_SCHEMA_KEYWORDS.has(key)) {
      errors.push(`${schemaPath}: unsupported schema keyword "${key}" (fail-closed)`);
    }
  }
}

/**
 * Pre-scans the entire schema tree (including `$defs`, `properties`, `items`, and
 * object `additionalProperties`) so unvisited branches cannot silently hide unknown keywords.
 */
function prescanSchemaTree(schema, schemaPath, errors, visited = new Set()) {
  if (!schema || typeof schema !== "object" || Array.isArray(schema)) return;
  if (visited.has(schema)) return;
  visited.add(schema);
  assertSupportedSchemaKeywords(schema, schemaPath, errors);
  if (Object.hasOwn(schema, "$defs") && schema.$defs && typeof schema.$defs === "object") {
    for (const [k, defSchema] of Object.entries(schema.$defs)) {
      prescanSchemaTree(defSchema, `${schemaPath}.$defs.${k}`, errors, visited);
    }
  }
  if (Object.hasOwn(schema, "properties") && schema.properties && typeof schema.properties === "object") {
    for (const [k, propSchema] of Object.entries(schema.properties)) {
      prescanSchemaTree(propSchema, `${schemaPath}.properties.${k}`, errors, visited);
    }
  }
  if (Object.hasOwn(schema, "items") && schema.items && typeof schema.items === "object") {
    prescanSchemaTree(schema.items, `${schemaPath}.items`, errors, visited);
  }
  if (
    Object.hasOwn(schema, "additionalProperties") &&
    schema.additionalProperties &&
    typeof schema.additionalProperties === "object"
  ) {
    prescanSchemaTree(schema.additionalProperties, `${schemaPath}.additionalProperties`, errors, visited);
  }
}

function validateNode(value, schema, rootSchema, dataPath, errors, activeRefs = new Set()) {
  if (!schema || typeof schema !== "object") return;
  assertSupportedSchemaKeywords(schema, `schema(${dataPath})`, errors);

  // JSON Schema 2020-12: evaluate $ref target (with cycle detection) AND continue validating sibling keywords
  if (Object.hasOwn(schema, "$ref")) {
    const refPtr = schema.$ref;
    if (activeRefs.has(refPtr)) {
      errors.push(`${dataPath}: circular schema $ref detected: ${refPtr}`);
      return;
    }
    const target = resolvePointer(rootSchema, refPtr);
    activeRefs.add(refPtr);
    validateNode(value, target, rootSchema, dataPath, errors, activeRefs);
    activeRefs.delete(refPtr);
  }

  if (Object.hasOwn(schema, "const") && value !== schema.const) {
    errors.push(`${dataPath}: expected const ${JSON.stringify(schema.const)}, got ${JSON.stringify(value)}`);
  }

  if (Object.hasOwn(schema, "type")) {
    const actual = Array.isArray(value) ? "array" : value === null ? "null" : typeof value;
    const allowed = Array.isArray(schema.type) ? schema.type : [schema.type];
    if (!allowed.includes(actual)) {
      errors.push(`${dataPath}: expected type ${allowed.join("|")}, got ${actual}`);
      return;
    }
  }

  if (Object.hasOwn(schema, "enum") && !schema.enum.includes(value)) {
    errors.push(
      `${dataPath}: value ${JSON.stringify(value)} not in enum [${schema.enum.map((v) => JSON.stringify(v)).join(", ")}]`
    );
  }

  if (typeof value === "string") {
    if (typeof schema.minLength === "number" && value.length < schema.minLength) {
      errors.push(`${dataPath}: string length ${value.length} < minLength ${schema.minLength}`);
    }
    if (typeof schema.maxLength === "number" && value.length > schema.maxLength) {
      errors.push(`${dataPath}: string length ${value.length} > maxLength ${schema.maxLength}`);
    }
    if (typeof schema.pattern === "string") {
      const re = new RegExp(schema.pattern);
      if (!re.test(value)) {
        errors.push(`${dataPath}: string ${JSON.stringify(value)} does not match pattern ${schema.pattern}`);
      }
    }
  }

  if (typeof value === "number") {
    if (!Number.isFinite(value)) {
      errors.push(`${dataPath}: number must be finite`);
    }
    if (typeof schema.minimum === "number" && value < schema.minimum) {
      errors.push(`${dataPath}: number ${value} < minimum ${schema.minimum}`);
    }
    if (typeof schema.maximum === "number" && value > schema.maximum) {
      errors.push(`${dataPath}: number ${value} > maximum ${schema.maximum}`);
    }
  }

  if (Array.isArray(value)) {
    if (typeof schema.minItems === "number" && value.length < schema.minItems) {
      errors.push(`${dataPath}: array length ${value.length} < minItems ${schema.minItems}`);
    }
    if (typeof schema.maxItems === "number" && value.length > schema.maxItems) {
      errors.push(`${dataPath}: array length ${value.length} > maxItems ${schema.maxItems}`);
    }
    if (Object.hasOwn(schema, "items")) {
      for (let i = 0; i < value.length; i++) {
        validateNode(value[i], schema.items, rootSchema, `${dataPath}[${i}]`, errors, activeRefs);
      }
    }
  }

  if (value !== null && typeof value === "object" && !Array.isArray(value)) {
    if (Array.isArray(schema.required)) {
      for (const reqKey of schema.required) {
        if (!Object.hasOwn(value, reqKey)) {
          errors.push(`${dataPath}: missing required property "${reqKey}"`);
        }
      }
    }
    const props = Object.hasOwn(schema, "properties") && schema.properties ? schema.properties : {};
    for (const [k, v] of Object.entries(value)) {
      if (Object.hasOwn(props, k)) {
        validateNode(v, props[k], rootSchema, `${dataPath}.${k}`, errors, activeRefs);
      } else if (schema.additionalProperties === false) {
        errors.push(`${dataPath}: unexpected additional property "${k}"`);
      } else if (schema.additionalProperties && typeof schema.additionalProperties === "object") {
        validateNode(v, schema.additionalProperties, rootSchema, `${dataPath}.${k}`, errors, activeRefs);
      }
    }
  }
}

/**
 * Validates a JSON document file against its `$schema` (or an explicit `schemaPath`).
 * Throws an Error with detailed diagnostics if the schema file is missing or validation fails.
 */
export function validateJsonFileWithSchema(jsonPath, explicitSchemaPath = null) {
  const raw = fs.readFileSync(jsonPath, "utf8");
  const data = JSON.parse(raw);

  let schemaPath = explicitSchemaPath;
  if (!schemaPath) {
    if (!Object.hasOwn(data, "$schema") || typeof data.$schema !== "string") {
      throw new Error(`Missing "$schema" property in ${jsonPath}`);
    }
    schemaPath = path.resolve(path.dirname(jsonPath), data.$schema);
  }
  if (!fs.existsSync(schemaPath)) {
    throw new Error(`Referenced $schema does not exist: ${schemaPath} (from ${jsonPath})`);
  }
  const schema = JSON.parse(fs.readFileSync(schemaPath, "utf8"));
  const errors = [];
  prescanSchemaTree(schema, path.basename(schemaPath), errors);
  validateNode(data, schema, schema, "$", errors, new Set());
  if (errors.length > 0) {
    throw new Error(
      `Schema validation failed for ${jsonPath} against ${path.basename(schemaPath)}:\n  - ${errors.join("\n  - ")}`
    );
  }
  return data;
}

export function validateDataWithSchema(data, schema, label = "data") {
  const errors = [];
  prescanSchemaTree(schema, `schema(${label})`, errors);
  validateNode(data, schema, schema, "$", errors, new Set());
  if (errors.length > 0) {
    throw new Error(`Schema validation failed for ${label}:\n  - ${errors.join("\n  - ")}`);
  }
  return true;
}

export function validateAllSsotSchemas(rootDir = ROOT) {
  const targets = [
    { rel: "tokens/palette.tokens.json", schema: null },
    { rel: "tokens/semantic.tokens.json", schema: null },
    { rel: "tokens/foundation.tokens.json", schema: null },
    { rel: "tokens/community.tokens.json", schema: null },
    { rel: "tokens/icons.source.json", schema: null },
    { rel: "tokens/icons.catalog.json", schema: path.join(rootDir, "tokens/schemas/icons.catalog.schema.json") },
    { rel: "specs/manifest.json", schema: null },
  ];
  const packsDir = path.join(rootDir, "tokens/packs");
  const packSchemaPath = path.join(rootDir, "tokens/schemas/theme-pack.schema.json");
  if (fs.existsSync(packsDir)) {
    for (const f of fs.readdirSync(packsDir).filter((x) => x.endsWith(".pack.json")).sort()) {
      targets.push({ rel: `tokens/packs/${f}`, schema: packSchemaPath });
    }
  }
  const validated = [];
  for (const t of targets) {
    validateJsonFileWithSchema(path.join(rootDir, t.rel), t.schema);
    validated.push(t.rel);
  }
  return validated;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    const validated = validateAllSsotSchemas(ROOT);
    console.log(`[lindo-ui schema] PASS (${validated.length} JSON files validated against strict schemas)`);
  } catch (err) {
    console.error(`[lindo-ui schema] FAIL: ${err.message}`);
    process.exit(1);
  }
}
