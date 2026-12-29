// Run with: node test/model.test.js
const fs = require("fs"), path = require("path"), assert = require("assert")
const source = fs.readFileSync(path.join(__dirname, "../Model.js"), "utf8").replace(".pragma library", "")
const M = new Function(source + "; return { prune, upsert, without, parse, ago, resize, place }")()
const now = 1e12, day = 864e5

// A note lasts seven days, and blank ones are never kept.
assert.deepStrictEqual(M.prune([{ id: 1, text: "x", at: now - 6 * day }, { id: 2, text: "y", at: now - 8 * day }, { id: 3, text: " ", at: now }], now).map(n => n.id), [1])
assert.deepStrictEqual(M.prune("junk", now), [])

// The newest edit comes first and never duplicates its note.
let notes = M.upsert(M.upsert([], "a", "one", now), "b", "two", now + 1)
notes = M.upsert(notes, "a", "one!", now + 2)
assert.deepStrictEqual(notes.map(n => n.id + n.text), ["aone!", "btwo"])
assert.deepStrictEqual(M.upsert(notes, "a", " ", now).map(n => n.id), ["b"])
assert.deepStrictEqual(M.without(notes, "b").map(n => n.id), ["a"])

// A pinned note outlasts the week, and pinning or coloring keeps its age.
const pinned = M.upsert(M.upsert([], "p", "x", now), "p", "x", now + 5, "pink", { screen: "A", workspace: 3, x: 1, y: 2, w: 0, h: 0 })
assert.deepStrictEqual([pinned[0].at, pinned[0].color, pinned[0].pin.screen], [now, "pink", "A"])
assert.strictEqual(M.prune(pinned, now + 30 * day).length, 1)
assert.strictEqual(M.prune(M.upsert(pinned, "p", "x", now, "pink", null), now + 30 * day).length, 0)
assert.deepStrictEqual(M.parse(JSON.stringify({ notes: pinned }), now + 30 * day).notes, pinned)

// A broken or older history file still loads.
assert.deepStrictEqual(M.parse("{broken", now), { corner: "left", color: "white", width: 0, height: 0, notes: [] })
assert.strictEqual(M.parse('{"corner":"right","width":-5,"height":300}', now).width, 0)
assert.strictEqual(M.parse('{"corner":"right","height":300}', now).height, 300)

assert.deepStrictEqual(M.ago(now - 90 * 60000, now), { unit: "h", count: 1 })
assert.deepStrictEqual(M.ago(now, now), { unit: "now", count: 0 })

// Resizing moves only the dragged edge, and stops at the minimum and the screen.
const r = { x: 100, y: 100, w: 300, h: 200 }
assert.deepStrictEqual(M.resize(r, 1, 0, 50, 99, 200, 100, 1000, 800), { x: 100, y: 100, w: 350, h: 200 })
assert.deepStrictEqual(M.resize(r, -1, 0, 500, 0, 200, 100, 1000, 800), { x: 200, y: 100, w: 200, h: 200 })
assert.deepStrictEqual(M.resize(r, -1, -1, -500, -500, 200, 100, 1000, 800), { x: 0, y: 0, w: 400, h: 300 })

// New notes go beside the last one, then anywhere free, and step off it at last.
const size = { w: 300, h: 200 }, taken = [{ x: 14, y: 586, w: 300, h: 200 }], put = []
for (let n = 0; n < 9; n++) {
  const at = M.place(size, taken[taken.length - 1], taken, 1000, 800, 14, 30)
  put.push(at)
  taken.push({ ...at, ...size })
}
assert.deepStrictEqual(put[0], { x: 328, y: 586 })
const clash = (a, b) => a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y
assert.ok(taken.slice(0, 9).every((a, i) => taken.slice(0, i).every(b => !clash(a, b))))
assert.ok(put.every(p => p.x >= 0 && p.y >= 0 && p.x + 300 <= 1000 && p.y + 200 <= 800))
console.log("ok")
