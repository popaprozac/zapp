import path from "node:path";
import { mkdir, readFile, writeFile } from "node:fs/promises";

export interface ZServiceFieldMetadata {
  name: string;
  type: string;
  optional?: boolean;
}

export interface ZServiceTypeMetadata {
  name: string;
  module: string;
  fields: ZServiceFieldMetadata[];
}

export interface ZServiceEnumMetadata {
  name: string;
  module: string;
  variants: {
    name: string;
    payload?: string;
  }[];
}

export interface ZServiceMethodMetadata {
  id: number;
  name: string;
  input?: string;
  inputMode?: string;
  returns: string;
  error?: string;
  asynchronous: boolean;
  executorAffinity: string | null;
  receiverMode: "in" | "inout" | "move";
}

export interface ZServiceMetadata {
  name: string;
  type: string;
  kind: "struct" | "class";
  module: string;
  lifecycle: boolean;
  registration: {
    module: string;
    offset: number;
    line: number;
    column: number;
    method: string;
  };
  methods: ZServiceMethodMetadata[];
}

export interface ZServiceManifest {
  schemaVersion: 5;
  types: ZServiceTypeMetadata[];
  enums: ZServiceEnumMetadata[];
  errors: ZServiceTypeMetadata[];
  services: ZServiceMetadata[];
}

const identifier = /^[A-Za-z_$][A-Za-z0-9_$]*$/;

function assertIdentifier(value: string, description: string): void {
  if (!identifier.test(value)) {
    throw new Error(`[zapp] ${description} ${JSON.stringify(value)} is not a valid identifier`);
  }
}

function zUnaryGenericElementType(type: string, generic: string): string | null {
  const prefix = `${generic}<`;
  if (!type.startsWith(prefix) || !type.endsWith(">")) return null;
  const element = type.slice(prefix.length, -1).trim();
  if (element.length === 0) {
    throw new Error(`[zapp] ${generic} service wire types require an element type`);
  }
  let depth = 0;
  for (const character of element) {
    if (character === "<") depth += 1;
    if (character === ">") depth -= 1;
    if (depth < 0) {
      throw new Error(`[zapp] malformed service wire type ${JSON.stringify(type)}`);
    }
  }
  if (depth !== 0) {
    throw new Error(`[zapp] malformed service wire type ${JSON.stringify(type)}`);
  }
  return element;
}

export function zArrayElementType(type: string): string | null {
  return zUnaryGenericElementType(type, "Array");
}

export function zOptionPayloadType(type: string): string | null {
  return zUnaryGenericElementType(type, "Option");
}

export function zWireCodecSuffix(type: string): string {
  const element = zArrayElementType(type);
  if (element) return `ArrayOf${zWireCodecSuffix(element)}`;
  const payload = zOptionPayloadType(type);
  if (payload) return `OptionOf${zWireCodecSuffix(payload)}`;
  assertIdentifier(type, "service type");
  return type[0].toUpperCase() + type.slice(1);
}

export function zTsWireType(type: string): string {
  const element = zArrayElementType(type);
  if (element) return `Array<${zTsWireType(element)}>`;
  const payload = zOptionPayloadType(type);
  if (payload) return `${zTsWireType(payload)} | null`;
  if (type === "String") return "string";
  if (type === "boolean") return "boolean";
  if (type === "u64" || type === "i64") return "bigint";
  if (/^[ui](8|16|32)$/.test(type) || type === "usize" || type === "f64") {
    return "number";
  }
  assertIdentifier(type, "service type");
  return type;
}

export function zWireCodecName(type: string, operation: "decode" | "encode"): string {
  if (type === "String") return `${operation}String`;
  if (type === "boolean") return `${operation}Boolean`;
  if (type === "u64") return `${operation}U64`;
  if (type === "i64") return `${operation}I64`;
  if (/^[ui](8|16|32)$/.test(type) || type === "usize" || type === "f64") {
    return `${operation}Number`;
  }
  return `${operation}${zWireCodecSuffix(type)}`;
}

function collectContainerType(type: string, selected: Set<string>): void {
  const element = zArrayElementType(type) ?? zOptionPayloadType(type);
  if (!element) return;
  collectContainerType(element, selected);
  selected.add(type);
}

function manifestContainerTypes(manifest: ZServiceManifest): string[] {
  const selected = new Set<string>();
  for (const type of [...manifest.types, ...manifest.errors]) {
    for (const field of type.fields) collectContainerType(field.type, selected);
  }
  for (const enumeration of manifest.enums) {
    for (const variant of enumeration.variants) {
      if (variant.payload) collectContainerType(variant.payload, selected);
    }
  }
  for (const service of manifest.services) {
    for (const method of service.methods) {
      if (method.input) collectContainerType(method.input, selected);
      collectContainerType(method.returns, selected);
      if (method.error) collectContainerType(method.error, selected);
    }
  }
  return [...selected];
}

export function assertZServiceCodecNames(manifest: ZServiceManifest): void {
  const owners = new Map<string, string>([
    ["String", "built-in String"],
    ["Boolean", "built-in boolean"],
    ["Number", "built-in number"],
    ["U64", "built-in u64"],
    ["I64", "built-in i64"],
  ]);
  const wireTypes = [
    ...manifest.types.map((type) => type.name),
    ...manifest.enums.map((enumeration) => enumeration.name),
    ...manifest.errors.map((type) => type.name),
    ...manifestContainerTypes(manifest),
  ];
  for (const type of wireTypes) {
    const suffix = zWireCodecSuffix(type);
    const previous = owners.get(suffix);
    if (previous && previous !== type) {
      throw new Error(
        `[zapp] service wire types ${JSON.stringify(previous)} and ${JSON.stringify(type)} `
        + `produce the same generated codec name ${JSON.stringify(suffix)}`,
      );
    }
    owners.set(suffix, type);
  }
}

export function renderZWireEnums(manifest: ZServiceManifest): string {
  return manifest.enums.map((enumeration) => {
    assertIdentifier(enumeration.name, "service enum");
    for (const variant of enumeration.variants) {
      assertIdentifier(variant.name, `${enumeration.name} variant`);
    }
    const hasPayload = enumeration.variants.some((variant) => variant.payload !== undefined);
    if (!hasPayload) {
      const variants = enumeration.variants.map((variant) => (
        `  ${variant.name}: ${JSON.stringify(variant.name)},`
      )).join("\n");
      return `export const ${enumeration.name} = {\n${variants}\n} as const;\n`
        + `export type ${enumeration.name} = `
        + `typeof ${enumeration.name}[keyof typeof ${enumeration.name}];`;
    }
    const typeVariants = enumeration.variants.map((variant) => (
      variant.payload
        ? `  | { kind: ${JSON.stringify(variant.name)}; value: ${zTsWireType(variant.payload)} }`
        : `  | { kind: ${JSON.stringify(variant.name)} }`
    )).join("\n");
    const constructors = enumeration.variants.map((variant) => (
      variant.payload
        ? `  ${variant.name}: (value: ${zTsWireType(variant.payload)}): ${enumeration.name} => (`
          + `{ kind: ${JSON.stringify(variant.name)}, value }),`
        : `  ${variant.name}: { kind: ${JSON.stringify(variant.name)} } as const,`
    )).join("\n");
    return `export type ${enumeration.name} =\n${typeVariants};\n\n`
      + `export const ${enumeration.name} = {\n${constructors}\n};`;
  }).join("\n\n");
}

export function renderZWireEnumCodecs(manifest: ZServiceManifest): string {
  return manifest.enums.map((enumeration) => {
    const hasPayload = enumeration.variants.some((variant) => variant.payload !== undefined);
    if (hasPayload) {
      const decodeCases = enumeration.variants.map((variant) => (
        variant.payload
          ? `    case ${JSON.stringify(variant.name)}:\n`
            + `      return { kind: ${JSON.stringify(variant.name)}, `
            + `value: ${zWireCodecName(variant.payload, "decode")}(record.value) };`
          : `    case ${JSON.stringify(variant.name)}:\n`
            + `      return { kind: ${JSON.stringify(variant.name)} };`
      )).join("\n");
      const encodeCases = enumeration.variants.map((variant) => (
        variant.payload
          ? `    case ${JSON.stringify(variant.name)}:\n`
            + `      return { kind: ${JSON.stringify(variant.name)}, `
            + `value: ${zWireCodecName(variant.payload, "encode")}(value.value) };`
          : `    case ${JSON.stringify(variant.name)}:\n`
            + `      return { kind: ${JSON.stringify(variant.name)} };`
      )).join("\n");
      return `function decode${enumeration.name}(value: unknown): ${enumeration.name} {
  const record = decodeRecord(value);
  switch (record.kind) {
${decodeCases}
    default:
      throw new TypeError(${JSON.stringify(`expected a ${enumeration.name} kind from Z service`)});
  }
}

function encode${enumeration.name}(value: ${enumeration.name}): unknown {
  switch (value.kind) {
${encodeCases}
    default:
      throw new TypeError(${JSON.stringify(`expected a valid ${enumeration.name} kind`)});
  }
}`;
    }
    const values = `${enumeration.name}Values`;
    return `const ${values} = new Set<string>(Object.values(${enumeration.name}));

function decode${enumeration.name}(value: unknown): ${enumeration.name} {
  if (typeof value !== "string" || !${values}.has(value)) {
    throw new TypeError(${JSON.stringify(`expected a ${enumeration.name} variant from Z service`)});
  }
  return value as ${enumeration.name};
}

function encode${enumeration.name}(value: ${enumeration.name}): string {
  if (!${values}.has(value)) {
    throw new TypeError(${JSON.stringify(`expected a valid ${enumeration.name} variant`)});
  }
  return value;
}`;
  }).join("\n\n");
}

export function renderZWireContainerCodecs(manifest: ZServiceManifest): string {
  return manifestContainerTypes(manifest).map((type) => {
    const suffix = zWireCodecSuffix(type);
    const element = zArrayElementType(type);
    if (element) return `function decode${suffix}(value: unknown): ${zTsWireType(type)} {
  if (!Array.isArray(value)) throw new TypeError("expected an array from Z service");
  const decoded: ${zTsWireType(type)} = [];
  for (let index = 0; index < value.length; index += 1) {
    decoded.push(${zWireCodecName(element, "decode")}(value[index]));
  }
  return decoded;
}

function encode${suffix}(value: ${zTsWireType(type)}): unknown[] {
  const encoded: unknown[] = [];
  for (let index = 0; index < value.length; index += 1) {
    encoded.push(${zWireCodecName(element, "encode")}(value[index]));
  }
  return encoded;
}`;
    const payload = zOptionPayloadType(type)!;
    return `function decode${suffix}(value: unknown): ${zTsWireType(type)} {
  if (value === null) return null;
  return ${zWireCodecName(payload, "decode")}(value);
}

function encode${suffix}(value: ${zTsWireType(type)}): unknown {
  if (value === null) return null;
  return ${zWireCodecName(payload, "encode")}(value);
}`;
  }).join("\n\n");
}

export function renderZWireTypes(manifest: ZServiceManifest): string {
  return manifest.types.map((type) => {
    assertIdentifier(type.name, "service type");
    const fields = type.fields.map((field) => {
      assertIdentifier(field.name, `${type.name} field`);
      return `  ${field.name}${field.optional ? "?" : ""}: ${zTsWireType(field.type)};`;
    }).join("\n");
    return `export interface ${type.name} {\n${fields}\n}`;
  }).join("\n\n");
}

function renderErrorTypes(manifest: ZServiceManifest): string {
  return manifest.errors.map((type) => {
    assertIdentifier(type.name, "service error type");
    const details = `${type.name}Details`;
    const fields = type.fields.map((field) => {
      assertIdentifier(field.name, `${type.name} field`);
      return `  ${field.name}${field.optional ? "?" : ""}: ${zTsWireType(field.type)};`;
    }).join("\n");
    const defaultMessage = type.fields.some((field) => (
      field.name === "message" && field.type === "String"
    ))
      ? "details.message"
      : JSON.stringify(`Z service threw ${type.name}`);
    return `export interface ${details} {\n${fields}\n}\n\n`
      + `export class ${type.name} extends ZappError {\n`
      + `  readonly details: ${details};\n\n`
      + `  constructor(details: ${details}, message?: string) {\n`
      + `    super({\n`
      + `      code: "SERVICE_ERROR",\n`
      + `      message: message ?? ${defaultMessage},\n`
      + `    });\n`
      + `    this.name = ${JSON.stringify(type.name)};\n`
      + `    this.details = details;\n`
      + `  }\n`
      + `}`;
  }).join("\n\n");
}

export function renderZWireNamedCodecs(types: ZServiceTypeMetadata[]): string {
  return types.map((type) => {
    const decodeFields = type.fields.map((field) => {
      const value = field.optional
        ? `(record.${field.name} === undefined ? null : record.${field.name})`
        : `record.${field.name}`;
      return `    ${field.name}: ${zWireCodecName(field.type, "decode")}(${value}),`;
    }).join("\n");
    const encodeFields = type.fields.map((field) => {
      const value = field.optional ? `(value.${field.name} ?? null)` : `value.${field.name}`;
      return `    ${field.name}: ${zWireCodecName(field.type, "encode")}(${value}),`;
    }).join("\n");
    return `function decode${type.name}(value: unknown): ${type.name} {
  const record = decodeRecord(value);
  return {
${decodeFields}
  };
}

function encode${type.name}(value: ${type.name}): unknown {
  return {
${encodeFields}
  };
}`;
  }).join("\n\n");
}

function renderErrorCodecs(manifest: ZServiceManifest): string {
  return manifest.errors.map((type) => {
    const decoded = type.fields.map((field) => {
      const fieldValue = field.optional
        ? `(record.${field.name} === undefined ? null : record.${field.name})`
        : `record.${field.name}`;
      return `    ${field.name}: ${zWireCodecName(field.type, "decode")}(${fieldValue}),`;
    }).join("\n");
    const encoded = type.fields.map((field) => {
      const fieldValue = field.optional
        ? `(value.details.${field.name} ?? null)`
        : `value.details.${field.name}`;
      return `    ${field.name}: ${zWireCodecName(field.type, "encode")}(${fieldValue}),`;
    }).join("\n");
    return `function decode${type.name}Details(value: unknown): ${type.name}Details {
  const record = decodeRecord(value);
  return {
${decoded}
  };
}

function decode${type.name}(value: unknown): ${type.name} {
  return new ${type.name}(decode${type.name}Details(value));
}

function encode${type.name}(value: ${type.name}): unknown {
  return {
${encoded}
  };
}`;
  }).join("\n\n");
}

function errorDecoderName(method: ZServiceMethodMetadata): string {
  return method.error ? `decode${method.error}Failure` : "undefined";
}

function renderMethodErrorDecoders(manifest: ZServiceManifest): string {
  const errors = new Map(manifest.errors.map((error) => [error.name, error]));
  return [...new Set(manifest.services.flatMap((service) => (
    service.methods.flatMap((method) => method.error ? [method.error] : [])
  )))].map((name) => {
    const errorType = errors.get(name);
    if (!errorType) {
      throw new Error(`[zapp] missing service error metadata for ${JSON.stringify(name)}`);
    }
    const message = errorType.fields.some((field) => (
      field.name === "message" && field.type === "String"
    )) ? "details.message" : "error.message";
    return `function decode${name}Failure(error: unknown): Error {
  if (error instanceof ZappInvocationError && error.errorType === ${JSON.stringify(name)}) {
    const details = decode${name}Details(error.details);
    return new ${name}(details, ${message});
  }
  return error instanceof Error ? error : new Error(String(error));
}`;
  }).join("\n\n");
}

function renderService(service: ZServiceMetadata): string {
  assertIdentifier(service.name, "service name");
  const methods = service.methods.map((method) => {
    assertIdentifier(method.name, `${service.name} method`);
    const parameter = method.input
      ? `input: ${zTsWireType(method.input)}, options?: InvokeOptions`
      : "options?: InvokeOptions";
    const argumentsValue = method.input
      ? `${zWireCodecName(method.input, "encode")}(input)`
      : "{}";
    return `  ${method.name}(${parameter}): CancellablePromise<${zTsWireType(method.returns)}> {
    return mapCall(
      Services.invoke<unknown, unknown>(
        ${JSON.stringify(`${service.name}.${method.name}`)},
        ${argumentsValue},
        options,
      ),
      ${zWireCodecName(method.returns, "decode")},
      ${errorDecoderName(method)},
    );
  },`;
  }).join("\n\n");
  return `export const ${service.name} = {\n${methods}\n};`;
}

export function renderZServiceBindings(manifest: ZServiceManifest): string {
  if (manifest.schemaVersion !== 5) {
    throw new Error(`[zapp] unsupported Z service metadata schema ${manifest.schemaVersion}`);
  }
  assertZServiceCodecNames(manifest);
  const source = `// AUTO-GENERATED from Z service metadata. Do not edit.
import {
  Services,
  ZappError,
  ZappInvocationError,
  type CancellablePromise,
  type InvokeOptions,
} from "@zappdev/runtime/service";

${renderZWireTypes(manifest)}

${renderZWireEnums(manifest)}

${renderErrorTypes(manifest)}

function decodeRecord(value: unknown): Record<string, unknown> {
  if (value === null || typeof value !== "object" || Array.isArray(value)) {
    throw new TypeError("Z service returned an object with an invalid wire shape");
  }
  return value as Record<string, unknown>;
}

function decodeString(value: unknown): string {
  if (typeof value !== "string") throw new TypeError("expected a string from Z service");
  return value;
}

function encodeString(value: string): string { return value; }
function decodeBoolean(value: unknown): boolean {
  if (typeof value !== "boolean") throw new TypeError("expected a boolean from Z service");
  return value;
}
function encodeBoolean(value: boolean): boolean { return value; }
function decodeNumber(value: unknown): number {
  if (typeof value !== "number" || !Number.isFinite(value)) {
    throw new TypeError("expected a finite number from Z service");
  }
  return value;
}
function encodeNumber(value: number): number {
  if (!Number.isFinite(value)) throw new TypeError("Z service numbers must be finite");
  return value;
}
function decodeU64(value: unknown): bigint {
  if (typeof value !== "string" || !/^(0|[1-9][0-9]*)$/.test(value)) {
    throw new TypeError("expected an exact u64 string from Z service");
  }
  return BigInt(value);
}
function encodeU64(value: bigint): string { return value.toString(); }
function decodeI64(value: unknown): bigint {
  if (typeof value !== "string" || !/^-?(0|[1-9][0-9]*)$/.test(value)) {
    throw new TypeError("expected an exact i64 string from Z service");
  }
  return BigInt(value);
}
function encodeI64(value: bigint): string { return value.toString(); }

function mapCall<T>(
  source: CancellablePromise<unknown>,
  decode: (value: unknown) => T,
  decodeError?: (error: unknown) => Error,
): CancellablePromise<T> {
  const mapped = source.then(
    decode,
    (error) => { throw decodeError ? decodeError(error) : error; },
  ) as CancellablePromise<T>;
  mapped.cancel = () => source.cancel();
  return mapped;
}

${renderZWireNamedCodecs(manifest.types)}

${renderZWireEnumCodecs(manifest)}

${renderZWireContainerCodecs(manifest)}

${renderErrorCodecs(manifest)}

${renderMethodErrorDecoders(manifest)}

${manifest.services.map(renderService).join("\n\n")}
`;
  assertUniqueGeneratedNames(source);
  return source;
}

// Generated declarations (types, decode*, *Details, *Failure, *Values,
// services) share one module scope with the runtime imports and the globals
// the codecs use. A clash is a confusing parse or type error in the frontend
// build, so reject it here with the names involved.
const generatedModuleNames = new Set([
  "Services", "ZappError", "ZappInvocationError", "CancellablePromise", "InvokeOptions",
  "Array", "BigInt", "Error", "Number", "Object", "Promise", "Record", "String", "Boolean", "JSON",
]);

export function assertUniqueGeneratedNames(source: string): void {
  // TypeScript keeps values and types in separate namespaces; a class is both.
  const values = new Set<string>();
  const types = new Set<string>();
  for (const match of source.matchAll(/^(?:export\s+)?(const|let|function|class|type|interface)\s+([A-Za-z_$][\w$]*)/gm)) {
    const [, kind, name] = match;
    if (generatedModuleNames.has(name)) {
      throw new Error(`[zapp] generated service binding ${JSON.stringify(name)} collides with a name the generated module imports or uses; rename the Z type or service`);
    }
    const isValue = kind !== "type" && kind !== "interface";
    const isType = kind === "type" || kind === "interface" || kind === "class";
    if ((isValue && values.has(name)) || (isType && types.has(name))) {
      throw new Error(`[zapp] generated service bindings declare ${JSON.stringify(name)} twice; rename the Z type or service that produces it`);
    }
    if (isValue) values.add(name);
    if (isType) types.add(name);
  }
}

export async function generateZServiceBindings(
  manifest: ZServiceManifest,
  outputDirectory: string,
): Promise<string> {
  await mkdir(outputDirectory, { recursive: true });
  const output = path.join(outputDirectory, "services.ts");
  const source = renderZServiceBindings(manifest);
  let current: string | undefined;
  try {
    current = await readFile(output, "utf8");
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
  }
  if (current !== source) await writeFile(output, source, "utf8");
  return output;
}
