package kawa

import (
	"cmp"
	"iter"
	"slices"
	"time"

	"deedles.dev/kawa/internal/anim"
	"deedles.dev/wlr"
	"deedles.dev/wlr/xkb"
	"deedles.dev/ximage/geom"
)

// overviewGap is the space around each window in the overview.
const overviewGap = 4 * WindowBorder

// overviewSlot is where the overview shows a window: as large as fits
// in cell, but no larger than the window is.
type overviewSlot struct {
	view *View
	cell geom.Rect[float64]
}

func (s overviewSlot) bounds() geom.Rect[float64] {
	size := s.view.Bounds().Size()
	scale := min(1, s.cell.Dx()/size.X, s.cell.Dy()/size.Y)
	return geom.Rect[float64]{Max: size.Mul(scale)}.CenterAt(s.cell.Center())
}

// inputModeOverview shows every window, hidden ones included, side by
// side. It only changes where windows are drawn, so leaving it puts
// them all back where they are.
type inputModeOverview struct {
	slots []overviewSlot
	hover *View
}

func (server *Server) startOverview() {
	server.setCursor("left_ptr")
	server.seat.PointerNotifyClearFocus()

	server.startOverviewScrim(1)
	m := inputModeOverview{}
	server.inputMode = &m
	m.Rearrange(server)
}

// arrangeOverview gives each mapped window a cell of the usable part of
// the output under the cursor. The windows go in rows, top to bottom
// and then left to right by where they are, with however many columns
// shows them the largest.
func (server *Server) arrangeOverview() []overviewSlot {
	out := server.outputAt(server.cursorCoords())
	if out == nil {
		if len(server.outputs) == 0 {
			return nil
		}
		out = server.outputs[0]
	}
	area := server.outputUsableBounds(out).Inset(overviewGap / 2)

	var slots []overviewSlot
	for _, views := range [][]*View{server.tiled, server.views, server.hidden} {
		for _, view := range views {
			if view.Mapped() {
				slots = append(slots, overviewSlot{view: view})
			}
		}
	}

	best, bestArea := 1, -1.0
	for cols := 1; cols <= len(slots); cols++ {
		placeOverviewRows(slots, area, cols)
		var shown float64
		for _, s := range slots {
			b := s.bounds()
			shown += b.Dx() * b.Dy()
		}
		if shown > bestArea {
			best, bestArea = cols, shown
		}
	}
	placeOverviewRows(slots, area, best)
	return slots
}

// placeOverviewRows splits slots into rows of cols and gives them the
// cells of area from left to right by where their windows are.
func placeOverviewRows(slots []overviewSlot, area geom.Rect[float64], cols int) {
	slices.SortStableFunc(slots, func(s1, s2 overviewSlot) int {
		return cmp.Compare(s1.view.Bounds().Center().Y, s2.view.Bounds().Center().Y)
	})
	for row := range slices.Chunk(slots, cols) {
		slices.SortStableFunc(row, func(s1, s2 overviewSlot) int {
			return cmp.Compare(s1.view.Bounds().Center().X, s2.view.Bounds().Center().X)
		})
	}

	i := 0
	for cell := range geom.TiledRows(len(slots), area, cols) {
		slots[i].cell = cell.Inset(overviewGap / 2)
		i++
	}
}

func (m *inputModeOverview) slot(view *View) (overviewSlot, bool) {
	i := slices.IndexFunc(m.slots, func(s overviewSlot) bool { return s.view == view })
	if i < 0 {
		return overviewSlot{}, false
	}
	return m.slots[i], true
}

func (m *inputModeOverview) viewAt(p geom.Point[float64]) *View {
	for _, s := range slices.Backward(m.slots) {
		if s.view.Mapped() && p.In(s.bounds()) {
			return s.view
		}
	}
	return nil
}

// Rearrange lays the windows out again and moves each one from where it
// is drawn to its new slot. A hidden window that wasn't in the overview
// grows into its slot.
func (m *inputModeOverview) Rearrange(server *Server) {
	now := time.Now()
	prev := *m
	m.slots = server.arrangeOverview()

	for _, s := range m.slots {
		from := s.view.presentBounds(now, s.view.Bounds())
		if ps, ok := prev.slot(s.view); ok {
			from = s.view.presentBounds(now, ps.bounds())
		} else if server.isViewHidden(s.view) {
			from = anim.Shrink(s.bounds())
		}
		server.startBoundsTween(s.view, from)
	}

	m.hover = m.viewAt(server.cursorCoords())
}

func (m *inputModeOverview) ArrangedViews() iter.Seq2[*View, geom.Rect[float64]] {
	return func(yield func(*View, geom.Rect[float64]) bool) {
		for _, s := range m.slots {
			if !yield(s.view, s.bounds()) {
				return
			}
		}
	}
}

func (m *inputModeOverview) CursorMoved(server *Server, t time.Time) {
	hover := m.viewAt(server.cursorCoords())
	if hover == m.hover {
		return
	}
	m.hover = hover

	cursor := "left_ptr"
	if hover != nil {
		cursor = interactCursor
	}
	server.setCursor(cursor)
}

// CursorButtonReleased acts on the release, not the press, so that the
// window that gets focus never sees a release without its press.
func (m *inputModeOverview) CursorButtonReleased(server *Server, dev wlr.Pointer, b wlr.CursorButton, t time.Time) {
	m.exit(server, m.viewAt(server.cursorCoords()))
}

func (m *inputModeOverview) KeyPressed(server *Server, syms []xkb.KeySym) {
	if slices.Contains(syms, xkb.KeySymEscape) {
		m.exit(server, nil)
	}
}

func (m *inputModeOverview) SuperTapped(server *Server) {
	m.exit(server, nil)
}

// exit leaves the overview. A window that is hidden shrinks away, and
// every other one moves from its slot back to where it is. pick is the
// window that was clicked, if any. It is unhidden if it was hidden, and
// then it gets the focus.
func (m *inputModeOverview) exit(server *Server, pick *View) {
	now := time.Now()
	from := make([]geom.Rect[float64], len(m.slots))
	for i, s := range m.slots {
		from[i] = s.view.presentBounds(now, s.bounds())
	}

	if pick != nil {
		if server.isViewHidden(pick) {
			server.unhideView(pick)
		} else {
			server.focusView(pick, pick.Surface())
		}
	}

	for i, s := range m.slots {
		if server.isViewHidden(s.view) {
			server.startHideTween(s.view, from[i])
		} else {
			server.startBoundsTween(s.view, from[i])
		}
	}
	server.startOverviewScrim(0)
	server.startNormal()
}

func (m *inputModeOverview) Frame(server *Server, out *Output, pass wlr.RenderPass) {
	s, ok := m.slot(m.hover)
	if !ok {
		return
	}

	r := s.view.presentBounds(time.Now(), s.bounds()).Inset(-2 * WindowBorder)
	server.renderRectBorder(out, pass, r, ColorSelectionBox)
}
