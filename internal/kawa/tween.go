package kawa

import (
	"time"

	"deedles.dev/kawa/internal/anim"
	"deedles.dev/ximage/geom"
)

// boundsTween draws a view moving from one rectangle to its logical
// bounds. It follows the logical bounds as they change, such as when
// the client commits a new size partway through. The zero value is
// finished.
type boundsTween struct {
	timing anim.Timing
	from   geom.Rect[float64]
}

// startBoundsTween makes view draw itself moving from from to its
// logical bounds. To continue from wherever the view is drawn, pass
// presentBounds.
//
//nolint:unused // Nothing animates yet.
func (server *Server) startBoundsTween(view *View, from geom.Rect[float64]) {
	view.tween = boundsTween{
		timing: anim.Timing{
			Start:    time.Now(),
			Duration: 150 * time.Millisecond,
			Ease:     anim.OutCubic,
		},
		from: from,
	}

	for _, out := range server.outputs {
		out.Output.ScheduleFrame()
	}
}

func (view *View) tweening(now time.Time) bool {
	return !view.tween.timing.Done(now)
}

// presentBounds returns where view is drawn at now.
func (view *View) presentBounds(now time.Time) geom.Rect[float64] {
	b := view.Bounds()
	if !view.tweening(now) {
		return b
	}
	return anim.Rect(view.tween.from, b, view.tween.timing.Progress(now))
}

func (server *Server) tweeningViews(now time.Time) bool {
	for _, view := range server.tiled {
		if view.tweening(now) {
			return true
		}
	}
	for _, view := range server.views {
		if view.tweening(now) {
			return true
		}
	}
	return false
}
