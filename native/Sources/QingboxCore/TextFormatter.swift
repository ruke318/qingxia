import Foundation
import JavaScriptCore

public enum TextFormatter {
    /// 复用旧版词法校验与解包规则，保留数字、字符串、重复键及原有转义。
    public static func json(_ input:String,compact:Bool=false) throws -> String {
        try run(jsonSource,function:"qingboxFormatJSON",arguments:[input,compact])
    }
    public static func format(_ input:String,type:String) throws -> String {
        if type == "JSON" { return try json(input) }
        return try run(markupSource,function:"qingboxFormatMarkup",arguments:[input,type == "HTML" ? "html":"xml",false])
    }
    /// 压缩只移除结构间空白，脚本、样式、预格式文本及标签词法保持旧版规则。
    public static func compactMarkup(_ input:String,type:String) throws -> String {
        try run(markupSource,function:"qingboxFormatMarkup",arguments:[input,type == "HTML" ? "html":"xml",true])
    }
    /// 粘贴不完整 JSON 时只排版，不把容错结果当作合法 JSON。
    public static func looseJson(_ input:String) throws -> String {
        try run(jsonSource,function:"qingboxLooseJSON",arguments:[input])
    }
    private static func run(_ source:String,function:String,arguments:[Any]) throws -> String {
        try autoreleasepool {
            guard let context=JSContext() else { throw NativeError("无法创建格式化计算环境") }
            context.evaluateScript(source)
            let result=context.objectForKeyedSubscript(function)?.call(withArguments:arguments)
            if let exception=context.exception {
                throw NativeError(exception.objectForKeyedSubscript("message")?.toString() ?? "格式化失败")
            }
            guard let result,!result.isUndefined,!result.isNull,let text=result.toString() else { throw NativeError("格式化结果不可用") }
            return text
        }
    }
    // 来源：旧版 plugins/json-tools/src/format-json.ts，仅擦除 TypeScript 类型与模块导出。
    // 每次调用创建临时 JavaScriptCore 上下文，不创建网页或持有常驻计算环境。
    private static let jsonSource = #"""
(()=>{
class JsonFormatError extends Error {
           offset        ;
           line        ;
           column        ;

  constructor(message        , source        , offset        ) {
    const preceding = source.slice(0, offset);
    const lines = preceding.split(/\r\n|\r|\n/);
    const line = lines.length;
    const column = lines[lines.length - 1].length + 1;
    super(`${message}（第 ${line} 行，第 ${column} 列）`);
    this.name = "JsonFormatError";
    this.offset = offset;
    this.line = line;
    this.column = column;
  }
}



function tokenize(source        )          {
  const tokens          = [];
  const number = /-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?/y;
  let offset = 0;
  const fail = (message        , position = offset)        => { throw new JsonFormatError(message, source, position); };
  while (offset < source.length) {
    const character = source[offset];
    if (/[ \t\r\n]/.test(character)) { offset += 1; continue; }
    const start = offset;
    if ("{}[]:,".includes(character)) offset += 1;
    else if (character === '"') {
      offset += 1;
      let closed = false;
      while (offset < source.length) {
        const next = source[offset++];
        if (next === '"') { closed = true; break; }
        if (next.charCodeAt(0) < 32) fail("字符串中含有未转义的控制字符", offset - 1);
        if (next !== "\\") continue;
        const escaped = source[offset++];
        if (escaped === "u") {
          if (!/^[0-9a-fA-F]{4}$/.test(source.slice(offset, offset + 4))) fail("Unicode 转义需要四位十六进制数字", offset);
          offset += 4;
        } else if (!escaped || !'"\\/bfnrt'.includes(escaped)) fail("无效的字符串转义", Math.min(offset - 1, source.length));
      }
      if (!closed) fail("字符串缺少结束引号", source.length);
    } else if (character === "-" || /\d/.test(character)) {
      number.lastIndex = offset;
      const match = number.exec(source);
      if (!match) fail("数字格式不正确");
      offset = number.lastIndex;
    } else {
      const literal = ["true", "false", "null"].find((value) => source.startsWith(value, offset));
      if (!literal) return fail("此处不是有效的 JSON 内容");
      offset += literal.length;
    }
    tokens.push({ value: source.slice(start, offset), offset: start });
  }
  return tokens;
}




function validate(source        )          {
  const tokens = tokenize(source);
  const stack            = [];
  let rootRead = false;
  const fail = (message        , offset        )        => { throw new JsonFormatError(message, source, offset); };

  for (const token of tokens) {
    const context = stack.at(-1);
    const value = token.value;
    if (context?.kind === "object" && (context.step === "first-key" || context.step === "key")) {
      if (value === "}" && context.step === "first-key") { stack.pop(); continue; }
      if (!value.startsWith('"')) fail("对象的键需要使用双引号", token.offset);
      context.step = "colon";
      continue;
    }
    if (context?.kind === "object" && context.step === "colon") {
      if (value !== ":") fail("对象的键后缺少冒号", token.offset);
      context.step = "value";
      continue;
    }
    if (context?.step === "separator") {
      if (value === (context.kind === "object" ? "}" : "]")) { stack.pop(); continue; }
      if (value !== ",") fail("此处需要逗号或结束括号", token.offset);
      context.step = context.kind === "object" ? "key" : "value";
      continue;
    }
    if (context?.kind === "array" && context.step === "first-value" && value === "]") { stack.pop(); continue; }
    if (!context && rootRead) fail("JSON 值后存在多余内容", token.offset);
    if (!value.startsWith('"') && !/^-?\d/.test(value) && !["true", "false", "null", "{", "["].includes(value)) {
      fail("此处需要一个 JSON 值", token.offset);
    }
    if (context) context.step = "separator";
    else rootRead = true;
    if (value === "{") stack.push({ kind: "object", step: "first-key" });
    if (value === "[") stack.push({ kind: "array", step: "first-value" });
  }
  if (!rootRead) fail("请先输入 JSON", 0);
  if (stack.length) fail("JSON 内容尚未结束", source.length);
  return tokens;
}

function pretty(tokens         )         {
  const output           = [];
  let depth = 0;
  const newline = () => output.push("\n", "  ".repeat(depth));
  tokens.forEach(({ value }, index) => {
    if (value === "{" || value === "[") {
      output.push(value);
      depth += 1;
      if (tokens[index + 1]?.value !== (value === "{" ? "}" : "]")) newline();
    } else if (value === "}" || value === "]") {
      depth -= 1;
      if (tokens[index - 1]?.value !== (value === "}" ? "{" : "[")) newline();
      output.push(value);
    } else if (value === ",") { output.push(value); newline(); }
    else if (value === ":") output.push(": ");
    else output.push(value);
  });
  return output.join("");
}

function unwrap(source        )                                            {
  let candidate = source.trim();
  let layers = 0;
  while (candidate.length) {
    let decoded         ;
    try { decoded = JSON.parse(candidate.startsWith('"') ? candidate : `"${candidate}"`); }
    catch { return null; }
    if (typeof decoded !== "string" || decoded === candidate) return null;
    candidate = decoded.trim();
    layers += 1;
    try {
      const tokens = validate(candidate);
      // 只解包完整对象或数组，保留正常 JSON 字符串的类型与内部转义。
      if (tokens[0]?.value === "{" || tokens[0]?.value === "[") return { source: candidate, layers };
      if (!tokens[0]?.value.startsWith('"')) return null;
    } catch {
      if (!candidate.startsWith('"')) return null;
    }
  }
  return null;
}







function formatJson(source        , unescape = true)               {
  let tokens         ;
  let originalError         ;
  try { tokens = validate(source); }
  catch (error) { originalError = error; tokens = []; }
  const decoded = unescape && (!tokens.length || tokens[0]?.value.startsWith('"')) ? unwrap(source) : null;
  if (decoded) tokens = validate(decoded.source);
  else if (originalError) throw originalError;
  return { formatted: pretty(tokens), compact: tokens.map((token) => token.value).join(""), unwrappedLayers: decoded?.layers ?? 0 };
}

function copyJson(source        , mode                                     )         {
  const document = formatJson(source);
  if (mode === "formatted") return document.formatted;
  if (mode === "compact") return document.compact;
  return JSON.stringify(document.compact);
}

/**
 * 容错排版：内容不是合法 JSON 时，只按括号与逗号调整缩进和换行。
 * 字符串（单双引号）、注释与其余字符原样保留，仅规整结构之间的空白；括号不配对时缩进不低于零。
 */
function looseFormatJson(source        )         {
  const tokens           = [];
  let offset = 0;
  while (offset < source.length) {
    const character = source[offset];
    if (/\s/.test(character)) { offset += 1; continue; }
    const start = offset;
    if ("{}[]:,".includes(character)) offset += 1;
    else if (character === '"' || character === "'") {
      offset += 1;
      // 未闭合的字符串在行尾截止，避免吞掉后续全部内容。
      while (offset < source.length && source[offset] !== character && source[offset] !== "\n") offset += source[offset] === "\\" ? 2 : 1;
      if (source[offset] === character) offset += 1;
      offset = Math.min(offset, source.length);
    } else if (source.startsWith("//", offset)) {
      const end = source.indexOf("\n", offset);
      offset = end < 0 ? source.length : end;
    } else if (source.startsWith("/*", offset)) {
      const end = source.indexOf("*/", offset + 2);
      offset = end < 0 ? source.length : end + 2;
    } else {
      while (offset < source.length && !/[\s{}[\]:,"']/.test(source[offset]) && !source.startsWith("//", offset) && !source.startsWith("/*", offset)) offset += 1;
    }
    tokens.push(source.slice(start, offset));
  }

  let output = "";
  let depth = 0;
  let pendingNewline = false;
  let previous                    ;
  const emit = (text        , gap         ) => {
    if (pendingNewline) { output += `\n${"  ".repeat(depth)}`; pendingNewline = false; }
    else if (gap && output) output += " ";
    output += text;
  };
  for (const token of tokens) {
    const gap = previous !== undefined && !"{[:,".includes(previous);
    if (token === "{" || token === "[") { emit(token, gap); depth += 1; pendingNewline = true; }
    else if (token === "}" || token === "]") {
      depth = Math.max(0, depth - 1);
      pendingNewline = previous !== "{" && previous !== "[";
      emit(token, false);
    } else if (token === ",") { pendingNewline = false; emit(token, false); pendingNewline = true; }
    else if (token === ":") emit(": ", false);
    else if (token.startsWith("//")) { emit(token, gap); pendingNewline = true; }
    else emit(token, gap);
    previous = token;
  }
  return output;
}
globalThis.qingboxFormatJSON=(source,compact)=>{const document=formatJson(source);return compact?document.compact:document.formatted};
globalThis.qingboxLooseJSON=looseFormatJson;
})();
"""#
    // 来源：旧版 plugins/json-tools/src/format-markup.ts，保留标签和原始内容的词法处理。
    private static let markupSource = #"""
(()=>{


const VOID_ELEMENTS = new Set(["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"]);
// 这些元素的内容不按标签解析；pre、textarea 的空白有含义，整体原样保留。
const RAW_ELEMENTS = new Set(["script", "style", "pre", "textarea"]);
function tokenize(source        , kind            )          {
  const tokens          = [];
  let offset = 0;
  const pushText = (end        ) => {
    const text = source.slice(offset, end);
    const last = tokens.at(-1);
    if (last?.type === "text") last.text += text;
    else tokens.push({ type: "text", text });
    offset = end;
  };
  while (offset < source.length) {
    if (source[offset] !== "<") {
      const next = source.indexOf("<", offset + 1);
      pushText(next < 0 ? source.length : next);
      continue;
    }
    const block = [["<!--", "-->"], ["<![CDATA[", "]]>"], ["<?", "?>"]].find(([open]) => source.startsWith(open, offset));
    if (block) {
      const end = source.indexOf(block[1], offset + block[0].length);
      const stop = end < 0 ? source.length : end + block[1].length;
      tokens.push({ type: "other", text: source.slice(offset, stop) });
      offset = stop;
      continue;
    }
    // `<` 后不是标签名（如 `a < b`）时按普通文本处理。
    if (!/^<(?:\/?[A-Za-z_:]|!)/.test(source.slice(offset, offset + 3))) { pushText(offset + 1); continue; }
    let end = offset + 1;
    let quote                = null;
    while (end < source.length && (quote || source[end] !== ">")) {
      if (quote) { if (source[end] === quote) quote = null; }
      else if (source[end] === '"' || source[end] === "'") quote = source[end];
      end += 1;
    }
    const text = source.slice(offset, Math.min(end + 1, source.length));
    offset = Math.min(end + 1, source.length);
    if (text.startsWith("<!")) { tokens.push({ type: "other", text }); continue; }
    const name = /^<\/?\s*([^\s/>]+)/.exec(text)?.[1] ?? "";
    if (text.startsWith("</")) { tokens.push({ type: "close", name, text }); continue; }
    const lower = name.toLowerCase();
    const selfClosing = /\/\s*>$/.test(text) || (kind === "html" && VOID_ELEMENTS.has(lower));
    tokens.push({ type: "open", name, text, selfClosing });
    if (kind === "html" && !selfClosing && RAW_ELEMENTS.has(lower)) {
      const close = source.slice(offset).search(new RegExp(`</${lower}\\s*>`, "i"));
      const stop = close < 0 ? source.length : offset + close;
      tokens.push({ type: "raw", text: source.slice(offset, stop) });
      offset = stop;
    }
  }
  return tokens;
}

const lines = (text        ) => text.split(/\r\n|\r|\n/);

/** 去掉公共缩进后按新层级重新缩进，用于 script、style 的内容。 */
function reindent(text        , indent        )           {
  const content = lines(text).filter((line) => line.trim());
  const common = Math.min(...content.map((line) => /^[ \t]*/.exec(line) [0].length));
  return content.map((line) => indent + line.slice(common).trimEnd());
}

/** 按标签层级缩进；标签不配对时缩进不低于零，内容本身不做修正。 */
function formatMarkup(source        , kind            )         {
  const tokens = tokenize(source, kind);
  const output           = [];
  let depth = 0;
  const indent = () => "  ".repeat(depth);
  for (let index = 0; index < tokens.length; index += 1) {
    const token = tokens[index];
    if (token.type === "text") {
      for (const line of lines(token.text)) if (line.trim()) output.push(indent() + line.trim());
      continue;
    }
    if (token.type === "close") {
      depth = Math.max(0, depth - 1);
      output.push(indent() + token.text);
      continue;
    }
    if (token.type !== "open") {
      output.push(indent() + token.text.trim());
      continue;
    }
    if (token.selfClosing) { output.push(indent() + token.text); continue; }
    const next = tokens[index + 1];
    const raw = next?.type === "raw" ? next : null;
    const afterContent = tokens[index + (next?.type === "text" || raw ? 2 : 1)];
    const closesHere = afterContent?.type === "close" && afterContent.name.toLowerCase() === token.name.toLowerCase();
    // pre、textarea 整体原样输出，保留其中所有空白。
    if (raw && /^(pre|textarea)$/i.test(token.name)) {
      output.push(indent() + token.text + raw.text + (closesHere ? afterContent.text : ""));
      index += closesHere ? 2 : 1;
      continue;
    }
    // 空元素或单行短文本与开闭标签放在同一行。
    const inline = next?.type === "text" ? next.text.trim() : raw ? raw.text.trim() : "";
    if (closesHere && !inline.includes("\n") && inline.length <= 80) {
      output.push(indent() + token.text + inline + afterContent.text);
      index += next === afterContent ? 1 : 2;
      continue;
    }
    output.push(indent() + token.text);
    depth += 1;
    if (raw) {
      output.push(...reindent(raw.text, indent()));
      index += 1;
    }
  }
  return output.join("\n");
}

/** 去掉标签之间的空白与换行；script、style 等原始内容保持不变。 */
function compactMarkup(source        , kind            )         {
  return tokenize(source, kind).map((token) => token.type === "text" ? token.text.trim() : token.text).join("");
}
globalThis.qingboxFormatMarkup=(source,kind,compact)=>compact?compactMarkup(source,kind):formatMarkup(source,kind);
})();
"""#
}
