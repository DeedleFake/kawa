package anim_test

import (
	"math"
	"testing"
	"time"

	"deedles.dev/kawa/internal/anim"
	"deedles.dev/ximage/geom"
)

func TestTiming(t *testing.T) {
	start := time.Unix(100, 0)
	timing := anim.Timing{
		Start:    start,
		Duration: 100 * time.Millisecond,
		Ease:     func(t float64) float64 { return t * t },
	}

	tests := []struct {
		at       time.Duration
		progress float64
		done     bool
	}{
		{at: -time.Second, progress: 0},
		{at: 0, progress: 0},
		{at: 50 * time.Millisecond, progress: 0.25},
		{at: 100 * time.Millisecond, progress: 1, done: true},
		{at: time.Second, progress: 1, done: true},
	}
	for _, test := range tests {
		now := start.Add(test.at)
		if p := timing.Progress(now); p != test.progress {
			t.Errorf("Progress at %v = %v, want %v", test.at, p, test.progress)
		}
		if done := timing.Done(now); done != test.done {
			t.Errorf("Done at %v = %v, want %v", test.at, done, test.done)
		}
	}
}

func TestZeroTimingIsDone(t *testing.T) {
	var timing anim.Timing
	now := time.Now()
	if !timing.Done(now) {
		t.Error("zero Timing is not done")
	}
	if p := timing.Progress(now); p != 1 {
		t.Errorf("zero Timing Progress = %v, want 1", p)
	}
}

func TestOutCubic(t *testing.T) {
	if p := anim.OutCubic(0); p != 0 {
		t.Errorf("OutCubic(0) = %v, want 0", p)
	}
	if p := anim.OutCubic(1); p != 1 {
		t.Errorf("OutCubic(1) = %v, want 1", p)
	}
	if p := anim.OutCubic(0.5); p != 0.875 {
		t.Errorf("OutCubic(0.5) = %v, want 0.875", p)
	}
}

func TestRect(t *testing.T) {
	from := geom.Rt[float64](0, 0, 10, 20)
	to := geom.Rt[float64](10, 20, 30, 60)

	tests := []struct {
		p    float64
		want geom.Rect[float64]
	}{
		{p: 0, want: from},
		{p: 0.5, want: geom.Rt[float64](5, 10, 20, 40)},
		{p: 1, want: to},
	}
	for _, test := range tests {
		if got := anim.Rect(from, to, test.p); got != test.want {
			t.Errorf("Rect at %v = %v, want %v", test.p, got, test.want)
		}
	}
}

func TestShrink(t *testing.T) {
	r := geom.Rt[float64](10, 20, 110, 220)
	want := geom.Rt[float64](35, 70, 85, 170)
	if got := anim.Shrink(r); got != want {
		t.Errorf("Shrink(%v) = %v, want %v", r, got, want)
	}
}

func TestOpen(t *testing.T) {
	r := geom.Rt[float64](100, 200, 300, 400)
	const thickness = 5

	// The thickness is snapped to whole pixels, so a center can be half
	// a pixel off.
	near := func(a, b float64) bool { return math.Abs(a-b) <= 0.5 }

	dot := anim.Open(r, thickness, 0)
	if dot.Dx() != thickness || dot.Dy() != thickness || !near(dot.Center().X, r.Center().X) || !near(dot.Center().Y, r.Center().Y) {
		t.Errorf("Open at 0 = %v, want a %v dot at %v", dot, thickness, r.Center())
	}

	line := anim.Open(r, thickness, 0.5)
	if line.Dx() != r.Dx() || line.Dy() != thickness || !near(line.Center().Y, r.Center().Y) {
		t.Errorf("Open at 0.5 = %v, want a line as wide as %v and %v tall", line, r, thickness)
	}

	if got := anim.Open(r, thickness, 1); got != r {
		t.Errorf("Open at 1 = %v, want %v", got, r)
	}

	// Between the dot and the line only the width changes, and between
	// the line and the window only the height does.
	if got := anim.Open(r, thickness, 0.25); got.Dy() != thickness || got.Dx() <= thickness || got.Dx() >= r.Dx() {
		t.Errorf("Open at 0.25 = %v, want a line of height %v that is between a dot and full width", got, thickness)
	}
	if got := anim.Open(r, thickness, 0.75); got.Dx() != r.Dx() || got.Dy() <= thickness || got.Dy() >= r.Dy() {
		t.Errorf("Open at 0.75 = %v, want full width and a height between a line and %v", got, r.Dy())
	}
}
