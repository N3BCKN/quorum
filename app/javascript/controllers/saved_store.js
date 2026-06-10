// Client-side registry of the messages the current viewer has privately SAVED.
//
// "Saved" is per-viewer state, so — unlike a reaction or a pin — it must NEVER ride
// in the viewer-agnostic broadcast fragment. Instead each message row recomputes its
// saved highlight on connect() from this module-level Set (same philosophy as
// reaction_bar_controller's .reaction-mine, but private). Because the Set lives
// outside any row, the highlight survives broadcast replaces of the row.
//
// Seeding is ADDITIVE and idempotent: a row that the server rendered as saved calls
// seedSaved(id) on connect (an add-only seed). A broadcast re-render is viewer-agnostic
// and renders NO saved flag, so it never seeds — and crucially never UN-saves, so a
// reaction/edit on a saved message keeps its highlight. The Set is only cleared for an
// id by the viewer's own explicit unsave (setSaved(id, false)).

const savedIds = new Set()

// Add-only seed from a server-rendered "this row is saved" flag.
export function seedSaved(id) {
  savedIds.add(Number(id))
}

export function isSaved(id) {
  return savedIds.has(Number(id))
}

// Explicit toggle result (the only path that may REMOVE an id).
export function setSaved(id, saved) {
  if (saved) savedIds.add(Number(id))
  else savedIds.delete(Number(id))
}
