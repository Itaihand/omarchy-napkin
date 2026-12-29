.pragma library

var WEEK = 7 * 24 * 3600 * 1000

// Notes last a week, pinned ones until they are unpinned.
function prune(notes, now) {
  return (Array.isArray(notes) ? notes : []).filter(function(n) {
    return n && typeof n.text === "string" && n.text.trim() !== "" && (now - n.at < WEEK || !!n.pin)
  })
}

// Newest text first. Blank text removes the entry, so an emptied note leaves
// nothing. A new color or pin keeps the note's age and place.
function upsert(notes, id, text, now, color, pin) {
  var old = notes.filter(function(n) { return n.id === id })[0]
  if (text.trim() === "") return without(notes, id)
  var entry = { id: id, text: text, at: old && old.text === text ? old.at : now, color: color || "white" }
  if (pin) entry.pin = pin
  if (old && old.text === text) return notes.map(function(n) { return n.id === id ? entry : n })
  return [entry].concat(without(notes, id))
}

function without(notes, id) {
  return notes.filter(function(n) { return n.id !== id })
}

function parse(raw, now) {
  var data = {}
  try { data = JSON.parse(raw || "{}") || {} } catch (e) { data = {} }
  function size(v) { return typeof v === "number" && isFinite(v) && v > 0 ? v : 0 }
  return {
    corner: data.corner === "right" ? "right" : "left",
    color: typeof data.color === "string" ? data.color : "white",
    width: size(data.width),
    height: size(data.height),
    notes: prune(data.notes, now).map(function(n) {
      var pin = n.pin, note = { id: String(n.id), text: n.text, at: n.at, color: typeof n.color === "string" ? n.color : "white" }
      if (pin && typeof pin.screen === "string") {
        note.pin = { screen: pin.screen, workspace: Number(pin.workspace) || 0, x: Number(pin.x) || 0, y: Number(pin.y) || 0, w: size(pin.w), h: size(pin.h) }
      }
      return note
    })
  }
}

// The unit and count for a note's age; the caller words it.
function ago(at, now) {
  var m = Math.floor((now - at) / 60000)
  if (m < 1) return { unit: "now", count: 0 }
  if (m < 60) return { unit: "m", count: m }
  if (m < 1440) return { unit: "h", count: Math.floor(m / 60) }
  return { unit: "d", count: Math.floor(m / 1440) }
}

// The rectangle after dragging edges ex/ey (-1, 0 or 1) by dx/dy, kept at
// least minW x minH and inside maxW x maxH.
function resize(r, ex, ey, dx, dy, minW, minH, maxW, maxH) {
  var left = r.x, top = r.y, right = r.x + r.w, bottom = r.y + r.h
  if (ex < 0) left = Math.max(0, Math.min(right - minW, left + dx))
  if (ex > 0) right = Math.min(maxW, Math.max(left + minW, right + dx))
  if (ey < 0) top = Math.max(0, Math.min(bottom - minH, top + dy))
  if (ey > 0) bottom = Math.min(maxH, Math.max(top + minH, bottom + dy))
  return { x: Math.round(left), y: Math.round(top), w: Math.round(right - left), h: Math.round(bottom - top) }
}

// Where a new note of size `size` goes: right of `from`, left of it, above it,
// then the first free spot from the bottom up, and only then stepped off it.
function place(size, from, taken, maxW, maxH, gap, step) {
  function fits(x, y) {
    return x >= 0 && y >= 0 && x + size.w <= maxW && y + size.h <= maxH && !taken.some(function(r) {
      return x < r.x + r.w && x + size.w > r.x && y < r.y + r.h && y + size.h > r.y
    })
  }
  var bottom = from.y + from.h - size.h
  var spots = [[from.x + from.w + gap, bottom], [from.x - size.w - gap, bottom], [from.x, from.y - size.h - gap]]
  for (var y = maxH - size.h - gap; y >= gap; y -= size.h + gap)
    for (var x = gap; x + size.w <= maxW; x += size.w + gap) spots.push([x, y])
  for (var k = 0; k < spots.length; k++) if (fits(spots[k][0], spots[k][1])) return { x: spots[k][0], y: spots[k][1] }

  var at = { x: from.x, y: from.y }
  for (var n = 0; n < 12; n++) {
    at.x += at.x + step + size.w > maxW ? -step : step
    at.y += at.y - step < 0 ? step : -step
    if (!taken.some(function(r) { return Math.abs(r.x - at.x) < step / 2 && Math.abs(r.y - at.y) < step / 2 })) break
  }
  return at
}
