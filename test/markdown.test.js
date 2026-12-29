// Run with: node test/markdown.test.js
const fs = require("fs"), path = require("path"), assert = require("assert")
const source = fs.readFileSync(path.join(__dirname, "../Markdown.js"), "utf8").replace(".pragma library", "")
const M = new Function(source + "; return { parse, serialize, toHtml, fromHtml, toggleStyle, setStyle, toggleType, has, linkAt, typeAt, autoformat, paste, plain, inline, safeUrl, trimmed, rightToLeft }")()
const theme = { link: "#245", code: "#eee", size: 16 }
const same = md => assert.strictEqual(M.serialize(M.parse(md)), md)
const styles = md => M.inline(md).map(r => Object.keys(r).filter(k => k !== "t" && r[k]).join("") + ":" + r.t)

// Markdown survives a round trip, blank lines included.
;["", "plain", "a\n\n\nb", "**bold** and _italic_ and ~~gone~~ and `code`", "- one\n- two\n\n1. first\n2. second", "# Title\ntext",
  "[docs](https://example.com/a_(b)?q=1)", "**a _b_ c**", "שלום **עולם**\n- פריט", "snake_case_name and 5 * 3"].forEach(same)
assert.deepStrictEqual(styles("**a _b_**"), ["b:a ", "bi:b"])
assert.deepStrictEqual(styles("snake_case_name"), [":snake_case_name"])

// Text that only looks like formatting stays text.
;["*not*", "- not a list", "1. no", "# no", "a [b](https://c.d) e", "\\*", "`x`"].forEach(t => {
  const back = M.parse(M.serialize([{ type: "p", runs: [{ t }] }]))
  assert.deepStrictEqual([back[0].type, M.plain(back), back[0].runs.length], ["p", t, 1], t)
})

// Links open only web and mail addresses.
assert.ok(!M.safeUrl("javascript:alert(1)") && !M.safeUrl("file:///etc/passwd") && M.safeUrl("https://x.y"))
assert.deepStrictEqual(styles("[x](javascript:alert)"), [":[x](javascript:alert)"])

// Markup in a note is shown, never interpreted.
assert.ok(M.toHtml(M.parse('<img src="https://example.invalid/x">'), theme).includes("&lt;img src=&quot;"))

assert.ok(M.rightToLeft("1. שלום abc") && !M.rightToLeft("abc שלום") && !M.rightToLeft("12"))

// Selection edits.
let b = M.toggleStyle(M.parse("one two\nthree"), 4, 11, "b")
assert.strictEqual(M.serialize(b), "one **two**\n**thr**ee")
assert.ok(M.has(b, 4, 11, "b"))
assert.strictEqual(M.serialize(M.toggleStyle(b, 4, 11, "b")), "one two\nthree")
assert.strictEqual(M.serialize(M.toggleType(M.parse("a\nb\nc"), 0, 3, "ol")), "1. a\n2. b\nc")
assert.strictEqual(M.serialize(M.toggleType(M.parse("- a\n- b"), 0, 3, "ul")), "a\nb")
assert.strictEqual(M.linkAt(M.setStyle(M.parse("see docs"), 4, 8, "a", "https://x.y"), 4, 8), "https://x.y")

// Typing Markdown.
const type = (text, cursor = text.length) => { const r = M.autoformat([{ type: "p", runs: [{ t: text }] }], cursor); return r && [M.serialize(r.blocks), r.cursor] }
assert.deepStrictEqual(type("- "), ["- ", 0])
assert.deepStrictEqual(type("1. "), ["1. ", 0])
assert.deepStrictEqual(type("## "), ["## ", 0])
assert.deepStrictEqual(type("say **hi**"), ["say **hi**", 6])
assert.deepStrictEqual(type("`x y`"), ["`x y`", 3])
assert.deepStrictEqual(type("[a](https://b.c)"), ["[a](https://b.c)", 1])
assert.strictEqual(type("**hi*"), null)
assert.strictEqual(type("2*3*"), null)
assert.strictEqual(type("a_b_"), null)
assert.strictEqual(type("a - "), null)

// A marker typed inside a list item is taken as meant, not kept as text.
assert.strictEqual(M.serialize(M.autoformat([{ type: "ul", runs: [{ t: "* " }] }], 2).blocks), "- ")

// Pasting.
let p = M.paste(M.parse("- one two"), 4, 7, "X")
assert.deepStrictEqual([M.serialize(p.blocks), p.cursor], ["- one X", 5])
p = M.paste(M.parse("ab"), 1, 1, "1\n- 2")
assert.deepStrictEqual([M.serialize(p.blocks), p.cursor], ["a1\n- 2b", 4])

// Random notes: Markdown and HTML both bring back exactly the same blocks.
let seed = 7
const rnd = n => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t ^= t + Math.imul(t ^ (t >>> 7), 61 | t); return ((t ^ (t >>> 14)) >>> 0) % n }
const words = ["hey", "שלום", "2*3", "a_b", "x", "-", "1.", "#", "<b>", "&amp;", "[k]", "`", "**", "~~", "\\", " ", "  "]
let lossy = 0
for (let n = 0; n < 20000; n++) {
  const blocks = Array.from({ length: 1 + rnd(4) }, () => ({ type: ["p", "p", "ul", "ol", "h1", "h2"][rnd(6)], runs: M.trimmed(Array.from({ length: rnd(4) }, () => {
    const r = { t: words[rnd(words.length)] + (rnd(2) ? " " : "") + words[rnd(words.length)] }
    if (!rnd(4)) r.b = true; if (!rnd(4)) r.i = true; if (!rnd(5)) r.s = true
    if (!rnd(6)) r.a = "https://x.y/z"
    if (!rnd(6) && !r.t.includes("`")) r.c = true
    return r
  })) }))
  const key = bs => JSON.stringify(bs.map(b => [b.type, b.runs.map(r => [r.t, /^h/.test(b.type) && 0 || !!r.b, !!r.i, !!r.s, !!r.c, r.a || ""])]))
  const heads = bs => bs.map(b => /^h/.test(b.type) ? { type: b.type, runs: M.trimmed(b.runs.map(r => ({ ...r, b: undefined }))) } : b)
  assert.strictEqual(key(M.fromHtml(M.toHtml(heads(blocks), theme))), key(heads(blocks)))
  const back = M.parse(M.serialize(blocks))
  assert.strictEqual(back.length, blocks.length)
  if (key(back) !== key(blocks)) { lossy++; if (process.env.SHOW && lossy < 8) console.log(JSON.stringify(blocks), "\n ->", M.serialize(blocks), "\n ->", JSON.stringify(back)) }
}
// Odd half-word mixes may come back styled differently, but must stay rare.
assert.ok(lossy < 100, "inexact round trips: " + lossy)
console.log("ok, inexact Markdown round trips:", lossy, "of 20000")
