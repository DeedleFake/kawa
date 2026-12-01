package anim

import (
	"time"

	"deedles.dev/ximage/geom"
)

// Ease maps progress in [0,1] to a curved value in [0,1].
type Ease func(t float64) float64

func Linear(t float64) float64 {
	return t
}

func OutCubic(t float64) float64 {
	u := 1 - t
	return 1 - u*u*u
}

func InCubic(t float64) float64 {
	return t * t * t
}

func InOutCubic(t float64) float64 {
	if t < 0.5 {
		return 4 * t * t * t
	}
	u := -2*t + 2
	return 1 - u*u*u/2
}

// Anim is a time window plus an optional easing curve.
type Anim struct {
	Start    time.Time
	Duration time.Duration
	Ease     Ease // nil means Linear
}

func (a Anim) Progress(now time.Time) float64 {
	if a.Duration <= 0 {
		return 1
	}
	t := float64(now.Sub(a.Start)) / float64(a.Duration)
	if t <= 0 {
		return 0
	}
	if t >= 1 {
		return 1
	}
	ease := a.Ease
	if ease == nil {
		ease = Linear
	}
	return ease(t)
}

func (a Anim) Done(now time.Time) bool {
	return a.Duration <= 0 || !now.Before(a.Start.Add(a.Duration))
}

func (a Anim) Value(now time.Time, from, to float64) float64 {
	return from + (to-from)*a.Progress(now)
}

func (a Anim) Rect(now time.Time, from, to geom.Rect[float64]) geom.Rect[float64] {
	t := a.Progress(now)
	return geom.Rt(
		from.Min.X+(to.Min.X-from.Min.X)*t,
		from.Min.Y+(to.Min.Y-from.Min.Y)*t,
		from.Max.X+(to.Max.X-from.Max.X)*t,
		from.Max.Y+(to.Max.Y-from.Max.Y)*t,
	)
}
