package kawa

import (
	"math"
	"testing"
	"time"

	"deedles.dev/ximage/geom"
)

func TestAnimProgressClamp(t *testing.T) {
	start := time.Unix(0, 0)
	a := Anim{Start: start, Duration: 100 * time.Millisecond}

	if g := a.Progress(start.Add(-time.Second)); g != 0 {
		t.Fatalf("before start: got %v, want 0", g)
	}
	if g := a.Progress(start); g != 0 {
		t.Fatalf("at start: got %v, want 0", g)
	}
	mid := a.Progress(start.Add(50 * time.Millisecond))
	if mid <= 0 || mid >= 1 {
		t.Fatalf("mid: got %v, want in (0,1)", mid)
	}
	if g := a.Progress(start.Add(100 * time.Millisecond)); g != 1 {
		t.Fatalf("at end: got %v, want 1", g)
	}
	if g := a.Progress(start.Add(time.Second)); g != 1 {
		t.Fatalf("after end: got %v, want 1", g)
	}
}

func TestAnimDone(t *testing.T) {
	start := time.Unix(0, 0)
	a := Anim{Start: start, Duration: 100 * time.Millisecond}
	if a.Done(start.Add(99 * time.Millisecond)) {
		t.Fatal("not done before duration")
	}
	if !a.Done(start.Add(100 * time.Millisecond)) {
		t.Fatal("done at duration")
	}
	if !((Anim{}).Done(start)) {
		t.Fatal("zero Anim is done")
	}
	if !(Anim{Start: start, Duration: -time.Millisecond}).Done(start) {
		t.Fatal("negative duration is done")
	}
}

func TestAnimValueAndRect(t *testing.T) {
	start := time.Unix(0, 0)
	a := Anim{Start: start, Duration: 100 * time.Millisecond}

	if g := a.Value(start, 10, 20); g != 10 {
		t.Fatalf("value at start: got %v, want 10", g)
	}
	if g := a.Value(start.Add(100*time.Millisecond), 10, 20); g != 20 {
		t.Fatalf("value at end: got %v, want 20", g)
	}

	from := geom.Rt[float64](0, 0, 10, 20)
	to := geom.Rt[float64](10, 20, 30, 60)
	got := a.Rect(start.Add(50*time.Millisecond), from, to)
	want := geom.Rt[float64](5, 10, 20, 40)
	if !got.Eq(want) {
		t.Fatalf("rect mid: got %#v, want %#v", got, want)
	}
	got = a.Rect(start.Add(100*time.Millisecond), from, to)
	if !got.Eq(to) {
		t.Fatalf("rect end: got %#v, want %#v", got, to)
	}
}

func TestEaseEndpoints(t *testing.T) {
	for name, ease := range map[string]Ease{
		"linear":   EaseLinear,
		"outCubic": EaseOutCubic,
		"inCubic":  EaseInCubic,
		"inOut":    EaseInOutCubic,
	} {
		if g := ease(0); g != 0 {
			t.Fatalf("%s(0)=%v, want 0", name, g)
		}
		if g := ease(1); math.Abs(g-1) > 1e-12 {
			t.Fatalf("%s(1)=%v, want 1", name, g)
		}
	}
}

func TestEaseNilIsLinear(t *testing.T) {
	start := time.Unix(0, 0)
	a := Anim{Start: start, Duration: 100 * time.Millisecond}
	got := a.Progress(start.Add(25 * time.Millisecond))
	if got != 0.25 {
		t.Fatalf("nil Ease mid: got %v, want 0.25", got)
	}
}
