package kawa

import (
	"time"

	"deedles.dev/kawa/internal/anim"
	"deedles.dev/ximage/geom"
)

const defaultTweenDuration = 200 * time.Millisecond

// Tween is one in-flight presentation of a view's bounds. The zero
// value is idle; drawing then uses logical Bounds().
type Tween struct {
	anim                 anim.Anim
	fromBounds, toBounds geom.Rect[float64]
	active               bool
}

func (t *Tween) live(now time.Time) bool {
	return t.active && !t.anim.Done(now)
}

func (server *Server) beginTween(view *View, tw Tween) {
	view.tween = tw
	server.scheduleAnimFrames()
}

func (server *Server) cancelTween(view *View) {
	view.tween = Tween{}
}

func (server *Server) presentBounds(view *View, now time.Time) geom.Rect[float64] {
	tw := &view.tween
	if !tw.active {
		return view.Bounds()
	}
	if tw.anim.Done(now) {
		return tw.toBounds
	}
	return tw.anim.Rect(now, tw.fromBounds, tw.toBounds)
}

// beginBoundsTween morphs presented bounds from from to to.
func (server *Server) beginBoundsTween(view *View, from, to geom.Rect[float64], ease anim.Ease) {
	if from.Eq(to) {
		return
	}
	now := time.Now()
	if view.tween.live(now) {
		from = server.presentBounds(view, now)
	}
	server.beginTween(view, Tween{
		anim: anim.Anim{
			Start:    now,
			Duration: defaultTweenDuration,
			Ease:     ease,
		},
		fromBounds: from,
		toBounds:   to,
		active:     true,
	})
}

func (server *Server) tickTweens(now time.Time) bool {
	anyLive := false
	for _, view := range server.views {
		anyLive = server.tickViewTween(view, now) || anyLive
	}
	for _, view := range server.tiled {
		anyLive = server.tickViewTween(view, now) || anyLive
	}
	for _, view := range server.hidden {
		anyLive = server.tickViewTween(view, now) || anyLive
	}
	return anyLive
}

func (server *Server) tickViewTween(view *View, now time.Time) bool {
	if !view.tween.active {
		return false
	}
	if view.tween.anim.Done(now) {
		view.tween = Tween{}
		return false
	}
	return true
}

func (server *Server) cancelAllTweens() {
	for _, view := range server.views {
		server.cancelTween(view)
	}
	for _, view := range server.tiled {
		server.cancelTween(view)
	}
	for _, view := range server.hidden {
		server.cancelTween(view)
	}
}
