// Package anim moves values over time.
package anim

import (
	"time"

	"deedles.dev/ximage/geom"
)

// Ease maps linear progress in [0, 1] to eased progress. It must map 0
// to 0 and 1 to 1.
type Ease func(t float64) float64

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
