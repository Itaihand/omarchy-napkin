.pragma library

// The note between its three forms: Markdown (what is stored and copied), the
// HTML Qt's editor shows, and a plain list of blocks that edits work on.
//
// A block is { type, runs }: type "p", "ul", "ol", "h1".."h3"; a run is a
// piece of text { t, b, i, s, c, a } with bold, italic, strike, code and a
// link address. One line of Markdown is one block, blank lines included, so a
// note keeps the exact line breaks it was typed with. Lists have one level.
//
// Positions count characters the way the editor does: one per character plus
// one between blocks.

// Which style goes around which when written out.
var NESTING = ["a", "b", "s", "i", "c"]

// ---- runs ------------------------------------------------------------------

function sameStyle(x, y) {
  return !x.b === !y.b && !x.i === !y.i && !x.s === !y.s && !x.c === !y.c && (x.a || "") === (y.a || "")
}

function withText(run, t) {
  return { t: t, b: run.b, i: run.i, s: run.s, c: run.c, a: run.a }
}

function join(runs) {
  var out = []
  for (var k = 0; k < runs.length; k++) {
    if (!runs[k].t) continue
    var last = out[out.length - 1]
    if (last && sameStyle(last, runs[k])) last.t += runs[k].t
    else out.push(withText(runs[k], runs[k].t))
  }
  return out
}

function textOf(block) {
  return block.runs.map(function(r) { return r.t }).join("")
}

function plain(blocks) {
  return blocks.map(textOf).join("\n")
}

function slice(runs, from, to) {
  var out = [], at = 0
  for (var k = 0; k < runs.length; k++) {
    var t = runs[k].t, a = Math.max(0, from - at), b = Math.min(t.length, to - at)
    if (b > a) out.push(withText(runs[k], t.slice(a, b)))
    at += t.length
  }
  return out
}

// ---- Markdown to blocks ----------------------------------------------------

function isWord(ch) {
  if (!ch) return false
  return /[0-9]/.test(ch) || ch.toLowerCase() !== ch.toUpperCase() || ch.charCodeAt(0) >= 0x590
}

function isSpace(ch) { return !ch || /\s/.test(ch) }

// Only addresses that open somewhere harmless count as links.
function safeUrl(url) {
  return /^(https?:\/\/|mailto:)[^\s<>"]+$/i.test(url)
}

function loneStars(t) {
  return (t.replace(/\\./g, "").replace(/`[^`]*`/g, "").replace(/\*\*/g, "").match(/\*/g) || []).length
}

function closing(s, mark, from) {
  for (var k = from; k <= s.length - mark.length; k++) {
    if (s[k] === "\\") { k++; continue }
    if (mark !== "`" && s[k] === "`") {
      var end = s.indexOf("`", k + 1)
      if (end > 0) { k = end; continue }
    }
    if (s.substr(k, mark.length) !== mark || k === from || isSpace(s[k - 1])) continue
    if (mark === "*" && s[k + 1] === "*") { k++; continue }
    if (mark === "_" && isWord(s[k + 1])) continue
    // In **a *b*** the first of three stars closes the inner italics.
    if (mark === "**" && s[k + 2] === "*" && s[k + 3] !== "*" && loneStars(s.slice(from, k)) % 2) return k + 1
    return k
  }
  return -1
}

function inline(s, style) {
  var out = [], pending = ""
  style = style || {}
  function flush() { if (pending) out.push(withText(style, pending)); pending = "" }
  function nested(text, key, value) {
    var inner = withText(style, "")
    inner[key] = value
    flush()
    out = out.concat(key === "c" ? [withText(inner, text)] : inline(text, inner))
  }
  var marks = [["**", "b"], ["~~", "s"], ["*", "i"], ["_", "i"]]
  for (var k = 0; k < s.length; k++) {
    var ch = s[k]
    if (ch === "\\" && /[\\*_~`\[\]()#+\-.>]/.test(s[k + 1] || "")) { pending += s[++k]; continue }
    if (ch === "`") {
      var end = s.indexOf("`", k + 1)
      if (end > k + 1) { nested(s.slice(k + 1, end), "c", true); k = end; continue }
    }
    if (ch === "[" && !style.a) {
      var m = /^\[((?:\\.|`[^`]*`|[^\[\]\\`])+)\]\(([^\s()]*(?:\([^\s()]*\)[^\s()]*)*)\)/.exec(s.slice(k))
      if (m && safeUrl(m[2])) { nested(m[1], "a", m[2]); k += m[0].length - 1; continue }
    }
    var hit = false
    for (var n = 0; n < marks.length && !hit; n++) {
      var mark = marks[n][0]
      if (s.substr(k, mark.length) !== mark || isSpace(s[k + mark.length]) || style[marks[n][1]]) continue
      if (mark === "_" && isWord(s[k - 1])) continue
      var close = closing(s, mark, k + mark.length)
      if (close < 0) continue
      nested(s.slice(k + mark.length, close), marks[n][1], true)
      k = close + mark.length - 1
      hit = true
    }
    if (!hit) pending += ch
  }
  flush()
  return join(out)
}

function parseLine(line) {
  var m
  // One space belongs to the marker; any more are the note's own.
  if ((m = /^(#{1,3}) (.*)$/.exec(line))) return { type: "h" + m[1].length, runs: inline(m[2]) }
  if ((m = /^\s*[-*+] (.*)$/.exec(line))) return { type: "ul", runs: inline(m[1]) }
  if ((m = /^\s*\d{1,9}[.)] (.*)$/.exec(line))) return { type: "ol", runs: inline(m[1]) }
  return { type: "p", runs: inline(line) }
}

function parse(md) {
  return String(md).replace(/\r\n?|\u2028|\u2029/g, "\n").split("\n").map(parseLine)
}

// ---- blocks to Markdown ----------------------------------------------------

function escape(t) { return t.replace(/([\\*_~`\[\]])/g, "\\$1") }

// Markers can't touch spaces from the inside, so styling is dropped from
// spaces at the ends of a styled stretch.
function trimmed(runs) {
  var out = runs.map(function(r) { return withText(r, r.t) })
  NESTING.forEach(function(key, depth) {
    // A stretch also ends where a style wrapped around it does.
    function continues(x, y) {
      return !!x && !!y && NESTING.slice(0, depth + 1).every(function(k) { return (x[k] || "") === (y[k] || "") })
    }
    var split = []
    for (var k = 0; k < out.length; k++) {
      var r = out[k]
      if (!r[key] || key === "c") { split.push(r); continue }
      var before = continues(out[k - 1], r), after = continues(r, out[k + 1])
      var lead = before ? "" : /^\s*/.exec(r.t)[0]
      var rest = r.t.slice(lead.length)
      var tail = after ? "" : /\s*$/.exec(rest)[0]
      var bare = function(t) { var x = withText(r, t); x[key] = undefined; return x }
      split.push(bare(lead), withText(r, rest.slice(0, rest.length - tail.length)), bare(tail))
    }
    out = join(split)
  })
  return out
}

// What stands right after a stretch: the next letter, or a marker when the next
// stretch opens with one, which counts as no letter.
function neighbour(run, next, key) {
  return !run[key] || next.c ? "" : next.t[0]
}

function wrap(runs, keys, literal, prev, next) {
  if (!keys.length) return runs.map(function(r) { return r.c || !literal ? r.t : escape(r.t) }).join("")
  var key = keys[0], out = ""
  for (var k = 0; k < runs.length;) {
    var end = k + 1
    while (end < runs.length && (runs[end][key] || "") === (runs[k][key] || "")) end++
    var before = out ? out[out.length - 1] : prev, after = end < runs.length ? neighbour(runs[k], runs[end], key) : next
    var inner = wrap(runs.slice(k, end), keys.slice(1), literal, runs[k][key] ? "" : before, runs[k][key] ? "" : after)
    if (!runs[k][key]) out += inner
    else if (key === "a") out += "[" + inner + "](" + runs[k].a + ")"
    else {
      var mark = { b: "**", s: "~~", c: "`", i: isWord(before) || isWord(after) ? "*" : "_" }[key]
      out += mark + inner + mark
    }
    k = end
  }
  return out
}

function sameRuns(x, y) {
  return x.length === y.length && x.every(function(r, k) { return r.t === y[k].t && sameStyle(r, y[k]) })
}

function lineOf(block, number) {
  var runs = trimmed(block.runs), keys = NESTING
  var body = wrap(runs, keys, false, "", "")
  // Escape only where the text would otherwise read as formatting.
  if (!sameRuns(inline(body), runs)) body = wrap(runs, keys, true, "", "")
  if (block.type === "ul") return "- " + body
  if (block.type === "ol") return number + ". " + body
  if (block.type !== "p") return "######".slice(0, Number(block.type[1])) + " " + body
  if (parseLine(body).type !== "p") body = body.replace(/^(\s*)(\d*)([-*+#.)])/, "$1$2\\$3")
  return body
}

function serialize(blocks) {
  var number = 0
  return blocks.map(function(block) {
    number = block.type === "ol" ? number + 1 : 0
    return lineOf(block, number)
  }).join("\n")
}

// ---- blocks to the editor's HTML -------------------------------------------

function escapeHtml(t) {
  return t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
}

// theme: { link, code } colors and { size }, the text size in pixels
function runHtml(r, theme) {
  var css = ""
  if (r.b) css += "font-weight:700;"
  if (r.i) css += "font-style:italic;"
  if (r.s) css += "text-decoration:line-through;"
  if (r.c) css += "font-family:'monospace';background-color:" + theme.code + ";"
  var html = escapeHtml(r.t).replace(/\u2028/g, "<br />")
  if (css) html = '<span style="' + css + '">' + html + "</span>"
  if (r.a) html = '<a href="' + escapeHtml(r.a) + '" style="color:' + theme.link + ';">' + html + "</a>"
  return html
}

// Whether a line reads right to left: its first letter decides.
function rightToLeft(text) {
  for (var k = 0; k < text.length; k++) {
    var code = text.charCodeAt(k)
    if ((code >= 0x590 && code <= 0x8ff) || (code >= 0xfb1d && code <= 0xfefc)) return true
    if (text[k].toLowerCase() !== text[k].toUpperCase() || code >= 0x900) return false
  }
  return false
}

var HEADINGS = { h1: 1.4, h2: 1.22, h3: 1.08 }

function toHtml(blocks, theme) {
  var out = "", open = "", flat = "margin-top:0px;margin-bottom:0px;"
  for (var k = 0; k < blocks.length; k++) {
    var b = blocks[k], list = b.type === "ul" || b.type === "ol" ? b.type : ""
    if (open && open !== list) { out += "</" + open + ">"; open = "" }
    if (list && !open) { out += "<" + list + ' style="' + flat + '-qt-list-indent:1;">'; open = list }
    var tag = list ? "li" : b.type
    var body = b.runs.map(function(r) { return runHtml(r, theme) }).join("")
    var rtl = rightToLeft(textOf(b))
    var heading = HEADINGS[b.type] ? "font-weight:700;font-size:" + Math.round(theme.size * HEADINGS[b.type]) + "px;" : ""
    out += "<" + tag + (rtl ? ' dir="rtl" align="right"' : "") + ' style="' + heading + (body ? "" : "-qt-paragraph-type:empty;") + flat + (list ? "margin-" + (rtl ? "right" : "left") + ":-18px;" : "") + '">' + (body || "<br />") + "</" + tag + ">"
  }
  if (open) out += "</" + open + ">"
  return '<body style="white-space:pre-wrap;">' + out + "</body>"
}

// ---- the editor's HTML to blocks -------------------------------------------

function unescapeHtml(t) {
  return t.replace(/&(#x?[0-9a-f]+|[a-z]+);/gi, function(all, name) {
    if (name[0] === "#") return String.fromCodePoint(/^#x/i.test(name) ? parseInt(name.slice(2), 16) : Number(name.slice(1)))
    return { lt: "<", gt: ">", amp: "&", quot: '"', nbsp: " ", apos: "'" }[name] || all
  })
}

function fromHtml(html) {
  var body = String(html).replace(/^[\s\S]*?<body[^>]*>/i, "").replace(/<\/body>[\s\S]*$/i, "").replace(/<!--[\s\S]*?-->/g, "")
  var blocks = [], block = null, lists = [], stack = [], m
  var tokens = /<(\/?)([a-z][a-z0-9]*)([^>]*)>|([^<]+)/gi
  while ((m = tokens.exec(body))) {
    if (m[4] !== undefined) {
      if (block) block.runs.push(withText(stack[stack.length - 1] || {}, unescapeHtml(m[4]).replace(/\u00a0/g, " ")))
      continue
    }
    var shut = m[1] === "/", tag = m[2].toLowerCase(), attrs = m[3]
    if (tag === "ul" || tag === "ol") {
      if (shut) lists.pop()
      else lists.push(tag)
      block = null
    } else if (tag === "p" || tag === "li" || /^h[1-6]$/.test(tag)) {
      if (shut) { block = null; continue }
      var type = tag === "li" ? lists[lists.length - 1] || "ul" : tag === "p" ? "p" : "h" + Math.min(3, Number(tag[1]))
      block = { type: type, runs: [], empty: /-qt-paragraph-type:\s*empty/.test(attrs) }
      stack = []
      blocks.push(block)
    } else if (tag === "br") {
      if (block && !block.empty) block.runs.push(withText(stack[stack.length - 1] || {}, "\u2028"))
    } else if (tag === "span" || tag === "a") {
      if (shut) { stack.pop(); continue }
      var s = withText(stack[stack.length - 1] || {}, "")
      if (tag === "a") {
        var href = /href="([^"]*)"/.exec(attrs)
        if (href && safeUrl(unescapeHtml(href[1]))) s.a = unescapeHtml(href[1])
      } else {
        var weight = /font-weight:\s*(\d+)/.exec(attrs)
        if (weight) s.b = Number(weight[1]) >= 600 && !/^h/.test(block ? block.type : "") || undefined
        if (/font-style:\s*italic/.test(attrs)) s.i = true
        if (/line-through/.test(attrs)) s.s = true
        if (/font-family:\s*'monospace'/.test(attrs)) s.c = true
      }
      stack.push(s)
    }
  }
  if (!blocks.length) blocks.push({ type: "p", runs: [] })
  return blocks.map(function(b) { return { type: b.type, runs: join(b.runs) } })
}

// ---- edits -----------------------------------------------------------------

// Calls fn(block, from, to, index) for each block the selection touches.
function touched(blocks, start, end, fn) {
  var at = 0
  for (var k = 0; k < blocks.length; k++) {
    var length = textOf(blocks[k]).length
    if (start <= at + length && end >= at) fn(blocks[k], Math.max(0, start - at), Math.min(length, end - at), k)
    at += length + 1
  }
}

function copy(blocks) {
  return blocks.map(function(b) { return { type: b.type, runs: b.runs.slice() } })
}

// Whether every selected character has the style.
function has(blocks, start, end, key) {
  var some = false, all = true
  touched(blocks, start, end, function(b, from, to) {
    slice(b.runs, from, to).forEach(function(r) { some = true; if (!r[key]) all = false })
  })
  return some && all
}

function setStyle(blocks, start, end, key, value) {
  var out = copy(blocks)
  touched(out, start, end, function(b, from, to) {
    var length = textOf(b).length
    var middle = slice(b.runs, from, to).map(function(r) { r[key] = value || undefined; return r })
    b.runs = join(slice(b.runs, 0, from).concat(middle, slice(b.runs, to, length)))
  })
  return out
}

function toggleStyle(blocks, start, end, key) {
  return setStyle(blocks, start, end, key, !has(blocks, start, end, key))
}

function linkAt(blocks, start, end) {
  var found = ""
  touched(blocks, start, end, function(b, from, to) {
    slice(b.runs, from, to).forEach(function(r) { if (!found && r.a) found = r.a })
  })
  return found
}

function typeAt(blocks, start, end) {
  var type = null
  touched(blocks, start, end, function(b) { type = type === null || type === b.type ? b.type : "" })
  return type || ""
}

function toggleType(blocks, start, end, type) {
  var out = copy(blocks), next = typeAt(blocks, start, end) === type ? "p" : type
  touched(out, start, end, function(b) { b.type = next })
  return out
}

function removeText(blocks, index, from, to) {
  var b = blocks[index], length = textOf(b).length
  b.runs = join(slice(b.runs, 0, from).concat(slice(b.runs, to, length)))
}

// Formatting typed as Markdown, applied when its last character lands.
// Returns { blocks, cursor, inline } or null when there is nothing to do.
function autoformat(blocks, cursor) {
  var result = null
  touched(blocks, cursor, cursor, function(b, from, to, index) {
    if (result) return
    var before = textOf(b).slice(0, from), out = copy(blocks), m
    if (!/^h/.test(b.type) && (m = /^([-*+]|\d{1,9}[.)]|#{1,3}) $/.exec(before))) {
      removeText(out, index, 0, from)
      out[index].type = /^[-*+]$/.test(m[1]) ? "ul" : m[1][0] === "#" ? "h" + m[1].length : "ol"
      result = { blocks: out, cursor: cursor - from, inline: false }
      return
    }
    if (slice(b.runs, Math.max(0, from - 1), from).some(function(r) { return r.c })) return
    if ((m = /\[([^\[\]]+)\]\(([^\s()]+)\)$/.exec(before)) && safeUrl(m[2])) {
      var at = from - m[0].length
      removeText(out, index, at + 1 + m[1].length, from)
      removeText(out, index, at, at + 1)
      var base = cursor - from + at
      result = { blocks: setStyle(out, base, base + m[1].length, "a", m[2]), cursor: base + m[1].length, inline: true }
      return
    }
    var marks = [["**", "b"], ["~~", "s"], ["`", "c"], ["*", "i"], ["_", "i"]]
    for (var n = 0; n < marks.length; n++) {
      var mark = marks[n][0], size = mark.length
      if (before.slice(-size) !== mark) continue
      var open = before.lastIndexOf(mark, from - size - 1)
      var inner = before.slice(open + size, from - size)
      if (open < 0 || !inner || isSpace(inner[0]) || isSpace(inner[inner.length - 1])) continue
      // Not in the middle of a word, so 2*3*4 and snake_case_name stay as typed;
      // and a single star that is half of a double one waits for the other half.
      if (isWord(before[open - 1]) || (size === 1 && before[open - 1] === mark)) continue
      removeText(out, index, from - size, from)
      removeText(out, index, open, open + size)
      var start = cursor - from + open
      result = { blocks: setStyle(out, start, start + inner.length, marks[n][1], true), cursor: start + inner.length, inline: true }
      return
    }
  })
  return result
}

// Replaces the selection with pasted Markdown, keeping line types sensible:
// a single line joins the line it lands in.
function paste(blocks, start, end, md) {
  var added = parse(md), out = copy(blocks), first = -1, last = -1, head = [], tail = [], type = "p"
  touched(blocks, start, end, function(b, from, to, index) {
    if (first < 0) { first = index; head = slice(b.runs, 0, from); type = b.type }
    last = index
    tail = slice(b.runs, to, textOf(b).length)
  })
  if (head.length || (type !== "p" && added.length === 1)) added[0].type = type
  added[0].runs = join(head.concat(added[0].runs))
  var end_ = added[added.length - 1], cursor = 0
  for (var k = 0; k < first; k++) cursor += textOf(blocks[k]).length + 1
  cursor += plain(added).length
  end_.runs = join(end_.runs.concat(tail))
  Array.prototype.splice.apply(out, [first, last - first + 1].concat(added))
  return { blocks: out, cursor: cursor }
}
