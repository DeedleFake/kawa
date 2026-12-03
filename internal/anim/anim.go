// Package anim moves values over time.
package anim

import (
	"math"
	"time"

	"deedles.dev/ximage/geom"
)

// Ease maps linear progress in [0, 1] to eased progress. It must map 0
// to 0 and 1 to 1.
type Ease func(t float64) float64

// Linear is constant speed.
func Linear(t float64) float64 { return t }

// OutCubic starts fast and slows down into the end.
func OutCubic(t float64) float64 {
	u := 1 - t
	return 1 - u*u*u
}

// Timing is when an animation runs and how its progress curves.
type Timing struct {
	Start    time.Time
	Duration time.Duration
	Ease     Ease
}

// Done reports whether the animation has finished by now. The zero
// Timing is always done.
func (t Timing) Done(now time.Time) bool {
	return !now.Before(t.Start.Add(t.Duration))
}

// Progress returns the eased progress at now, which is 0 until Start
// and 1 once the animation is done.
func (t Timing) Progress(now time.Time) float64 {
	if t.Done(now) {
		return 1
	}
	if now.Before(t.Start) {
		return 0
	}
	return t.Ease(float64(now.Sub(t.Start)) / float64(t.Duration))
}

// Rect returns the rectangle at progress p of the way from from to to.
func Rect(from, to geom.Rect[float64], p float64) geom.Rect[float64] {
	return geom.Rect[float64]{
		Min: from.Min.Add(to.Min.Sub(from.Min).Mul(p)),
		Max: from.Max.Add(to.Max.Sub(from.Max).Mul(p)),
	}
}

// Shrink returns r at half its size around its center. It is where a
// window that is hidden is drawn at the end of hiding and at the start
// of unhiding.
func Shrink(r geom.Rect[float64]) geom.Rect[float64] {
	return r.Inset2(r.Size().Div(4))
}

// Open returns the rectangle at linear progress p of an animation that
// grows a dot into a horizontal line, then the line into r. The dot is
// thickness square and the line is thickness tall. Run with 1-p, it is
// r closing to a line and then to a dot.
func Open(r geom.Rect[float64], thickness, p float64) geom.Rect[float64] {
	c := r.Center()
	top := math.Round(c.Y - thickness/2)
	left := math.Round(c.X - thickness/2)
	dot := geom.Rt(left, top, left+thickness, top+thickness)
	line := geom.Rt(r.Min.X, top, r.Max.X, top+thickness)

	if p < 0.5 {
		return Rect(dot, line, OutCubic(2*p))
	}
	return Rect(line, r, OutCubic(2*p-1))
}
