package kawa

import (
	"image/color"
	"time"

	"deedles.dev/kawa/internal/anim"
	"deedles.dev/ximage/geom"
)

const (
	// tweenDuration is how long a window takes to move, hide, or unhide.
	tweenDuration = 150 * time.Millisecond
	// openDuration is how long a window takes to open or close, which
	// is two stages.
	openDuration = 240 * time.Millisecond
)

type tweenKind uint8

const (
	// tweenMove draws a view moving from a rectangle to its logical
	// bounds. Unhiding is a move from half size.
	tweenMove tweenKind = iota
	// tweenOpen draws a view growing from a dot to a line to its
	// logical bounds.
	tweenOpen
	// tweenHide draws a view shrinking to half its size, which is
	// unhiding played backward.
	tweenHide
)

// boundsTween is how a view is drawn while it animates. A move and an
// open follow the logical bounds as they change, such as when the
// client commits a new size partway through. The zero value is
// finished.
type boundsTween struct {
	kind   tweenKind
	timing anim.Timing
	from   geom.Rect[float64]
}

func (server *Server) startTween(view *View, kind tweenKind, from geom.Rect[float64], d time.Duration, ease anim.Ease) {
	view.tween = boundsTween{
		kind: kind,
		timing: anim.Timing{
			Start:    time.Now(),
			Duration: d,
			Ease:     ease,
		},
		from: from,
	}

	server.scheduleFrames()
}

func (server *Server) scheduleFrames() {
	for _, out := range server.outputs {
		out.Output.ScheduleFrame()
	}
}

// startBoundsTween makes view draw itself moving from from to where it
// rests. To continue from wherever the view is drawn, pass
// presentBounds. To unhide it, pass anim.Shrink of where it rests.
func (server *Server) startBoundsTween(view *View, from geom.Rect[float64]) {
	server.startTween(view, tweenMove, from, tweenDuration, anim.OutCubic)
}

// startOpenTween makes view grow from a dot to a line to its logical
// bounds.
func (server *Server) startOpenTween(view *View) {
	server.startTween(view, tweenOpen, geom.Rect[float64]{}, openDuration, anim.Linear)
}

// startHideTween makes view draw itself shrinking from from to half
// size. The view is drawn only until it is done, even though it is
// hidden.
func (server *Server) startHideTween(view *View, from geom.Rect[float64]) {
	server.startTween(view, tweenHide, from, tweenDuration, anim.Linear)
}

func (view *View) tweening(now time.Time) bool {
	return !view.tween.timing.Done(now)
}

// hiding reports whether view is shrinking away.
func (view *View) hiding(now time.Time) bool {
	return (view.tween.kind == tweenHide) && view.tweening(now)
}

// hasBorder reports whether view is drawn with a border at rest.
func (view *View) hasBorder() bool {
	return !view.CSD || view.attention
}

// pose is how a view is drawn at one moment.
type pose struct {
	// frame is the outside edge of the border.
	frame geom.Rect[float64]
	// content is where the surfaces are drawn.
	content geom.Rect[float64]
	// border and surfaces say which of the two to draw.
	border, surfaces bool
}

// pose returns how view is drawn at now when it rests at rest.
func (view *View) pose(now time.Time, rest geom.Rect[float64]) pose {
	if !view.tweening(now) {
		return pose{frame: rest.Inset(-WindowBorder), content: rest, border: view.hasBorder(), surfaces: true}
	}

	progress := view.tween.timing.Progress(now)
	switch view.tween.kind {
	case tweenOpen:
		return view.openPose(rest, progress)
	case tweenHide:
		pb := anim.Rect(anim.Shrink(view.tween.from), view.tween.from, anim.OutCubic(1-progress))
		return pose{frame: pb.Inset(-WindowBorder), content: pb, border: view.hasBorder(), surfaces: true}
	default:
		pb := anim.Rect(view.tween.from, rest, progress)
		return pose{frame: pb.Inset(-WindowBorder), content: pb, border: view.hasBorder(), surfaces: true}
	}
}

// openPose is the pose of a view that is progress of the way through
// opening. The line is two border edges tall, like the window's top and
// bottom borders with no window between them. The dot starts at that
// same height, so only its width changes as it grows into the line.
// Both are drawn in the border color even for a window that has no
// border. The window's contents show up once the line starts growing.
func (view *View) openPose(rest geom.Rect[float64], progress float64) pose {
	outer := rest
	if view.hasBorder() {
		outer = rest.Inset(-WindowBorder)
	}

	frame := anim.Open(outer, 2*WindowBorder, progress)
	p := pose{frame: frame, content: frame, surfaces: frame.Dy() > 2*WindowBorder}
	if view.hasBorder() {
		p.content = frame.Inset(WindowBorder)
		p.border = true
	} else {
		p.border = !p.surfaces
	}
	p.surfaces = p.surfaces && !p.content.Empty()
	return p
}

// presentBounds returns where view's contents are drawn at now when it
// rests at rest.
func (view *View) presentBounds(now time.Time, rest geom.Rect[float64]) geom.Rect[float64] {
	return view.pose(now, rest).content
}

// closingView is a window that is closing. Its surfaces are gone, so
// only its border is drawn.
type closingView struct {
	timing anim.Timing
	// frame is the outside edge of the border before it closes.
	frame geom.Rect[float64]
	color color.Color
}

// restFrame returns the outside edge of view's border when it rests.
func (view *View) restFrame() geom.Rect[float64] {
	frame := view.Bounds()
	if view.hasBorder() {
		frame = frame.Inset(-WindowBorder)
	}
	return frame
}

// startClosing draws a window that is going away closing, in the place
// that the last frame drawn had view in.
func (server *Server) startClosing(view *View) {
	server.closing = append(server.closing, closingView{
		timing: anim.Timing{
			Start:    time.Now(),
			Duration: openDuration,
			Ease:     anim.Linear,
		},
		frame: view.shownFrame,
		color: server.borderColor(view),
	})
	server.scheduleFrames()
}

func (c closingView) rect(now time.Time) geom.Rect[float64] {
	return anim.Open(c.frame, 2*WindowBorder, 1-c.timing.Progress(now))
}

func (server *Server) animating(now time.Time) bool {
	for _, c := range server.closing {
		if !c.timing.Done(now) {
			return true
		}
	}
	for view := range server.arrangedViews() {
		if view.tweening(now) {
			return true
		}
	}
	for _, view := range server.hidden {
		if view.tweening(now) {
			return true
		}
	}
	return false
}

// scrimTween fades a value from from to to. 0 is a normal desktop and 1
// is a fully shown overview. The zero value is off and finished.
type scrimTween struct {
	timing anim.Timing
	from   float64
	to     float64
}

func (s scrimTween) progress(now time.Time) float64 {
	return s.from + (s.to-s.from)*s.timing.Progress(now)
}

func (s scrimTween) running(now time.Time) bool {
	return !s.timing.Done(now)
}

// startOverviewScrim fades the overview scrim toward to, which is 0
// when the desktop should look normal and 1 when the overview is fully
// on.
func (server *Server) startOverviewScrim(to float64) {
	now := time.Now()
	from := server.overviewScrim.progress(now)
	server.overviewScrim = scrimTween{
		timing: anim.Timing{
			Start:    now,
			Duration: tweenDuration,
			Ease:     anim.OutCubic,
		},
		from: from,
		to:   to,
	}
	server.scheduleFrames()
}
