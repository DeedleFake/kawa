package kawa

import (
	"time"

	"deedles.dev/ximage/geom"
)

type Tween struct {
	anim                Anim
	fromAlpha, toAlpha  float64
	fromBounds          geom.Rect[float64]
	toBounds            geom.Rect[float64]
	hasAlpha, hasBounds bool
	keepAfterDone       bool
}

func (t *Tween) armed() bool {
	return t.hasAlpha || t.hasBounds
}

func (t *Tween) live(now time.Time) bool {
	return t.armed() && !t.anim.Done(now)
}

func (server *Server) animationsOn() bool {
	return server.Animate && server.AnimDuration > 0
}

func (server *Server) beginTween(view *View, tw Tween) {
	view.tween = tw
	server.scheduleAnimFrames()
}

func (server *Server) cancelTween(view *View) {
	view.tween = Tween{}
}

func (server *Server) snapTween(view *View) {
	server.cancelTween(view)
}

func (server *Server) sampleTween(view *View, now time.Time) (alpha float64, bounds geom.Rect[float64]) {
	alpha = 1
	bounds = view.Bounds()
	tw := &view.tween
	if !tw.armed() {
		return alpha, bounds
	}
	if tw.hasAlpha {
		alpha = tw.anim.Value(now, tw.fromAlpha, tw.toAlpha)
	}
	if tw.hasBounds {
		bounds = tw.anim.Rect(now, tw.fromBounds, tw.toBounds)
	}
	return alpha, bounds
}

func (server *Server) startMapTween(view *View) {
	if !server.animationsOn() {
		return
	}
	now := time.Now()
	server.beginTween(view, Tween{
		anim: Anim{
			Start:    now,
			Duration: server.AnimDuration,
			Ease:     EaseOutCubic,
		},
		fromAlpha: 0,
		toAlpha:   1,
		hasAlpha:  true,
	})
}

func (server *Server) startUnhideTween(view *View) {
	if !server.animationsOn() {
		return
	}
	now := time.Now()
	from, _ := server.sampleTween(view, now)
	server.beginTween(view, Tween{
		anim: Anim{
			Start:    now,
			Duration: server.AnimDuration,
			Ease:     EaseOutCubic,
		},
		fromAlpha: from,
		toAlpha:   1,
		hasAlpha:  true,
	})
}

func (server *Server) startHideTween(view *View) {
	if !server.animationsOn() {
		return
	}
	now := time.Now()
	from, _ := server.sampleTween(view, now)
	server.beginTween(view, Tween{
		anim: Anim{
			Start:    now,
			Duration: server.AnimDuration,
			Ease:     EaseInCubic,
		},
		fromAlpha:     from,
		toAlpha:       0,
		hasAlpha:      true,
		keepAfterDone: true,
	})
}

func (server *Server) startBoundsTween(view *View, from, to geom.Rect[float64]) {
	if !server.animationsOn() {
		return
	}
	if from.Eq(to) {
		return
	}
	if server.targetView() == view {
		server.snapTween(view)
		return
	}
	now := time.Now()
	if view.tween.live(now) && view.tween.hasBounds {
		_, from = server.sampleTween(view, now)
	}
	server.beginTween(view, Tween{
		anim: Anim{
			Start:    now,
			Duration: server.AnimDuration,
			Ease:     EaseInOutCubic,
		},
		fromBounds: from,
		toBounds:   to,
		hasBounds:  true,
	})
}

func (server *Server) animateLayoutTo(out *Output, view *View, r geom.Rect[float64]) {
	now := time.Now()
	from := server.presentBounds(view, now)
	server.resizeViewTo(out, view, r)
	if server.targetView() == view {
		server.snapTween(view)
		return
	}
	server.startBoundsTween(view, from, view.Bounds())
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
	if !view.tween.armed() {
		return false
	}
	if view.tween.anim.Done(now) {
		view.tween = Tween{}
		return false
	}
	return true
}

func (server *Server) scheduleAnimFrames() {
	for _, out := range server.outputs {
		out.Output.ScheduleFrame()
	}
}

func (server *Server) presentAlpha(view *View, now time.Time) float64 {
	alpha, _ := server.sampleTween(view, now)
	return alpha
}

func (server *Server) presentBounds(view *View, now time.Time) geom.Rect[float64] {
	_, bounds := server.sampleTween(view, now)
	return bounds
}

func (server *Server) shouldDrawView(view *View) bool {
	if !view.Mapped() {
		return false
	}
	if !server.isViewHidden(view) {
		return true
	}
	return view.tween.keepAfterDone && view.tween.armed()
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
