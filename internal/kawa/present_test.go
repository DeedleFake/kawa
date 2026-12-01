package kawa

import (
	"testing"
	"time"

	"deedles.dev/kawa/internal/anim"
	"deedles.dev/ximage/geom"
)

func TestBeginTween(t *testing.T) {
	var server Server
	var view View
	from := geom.Rt(0.0, 0.0, 100.0, 80.0)
	to := geom.Rt(50.0, 40.0, 200.0, 160.0)
	tw := Tween{
		anim: anim.Anim{
			Start:    time.Now(),
			Duration: 100 * time.Millisecond,
			Ease:     anim.Linear,
		},
		fromBounds: from,
		toBounds:   to,
		active:     true,
	}

	server.beginTween(&view, tw)
	if !view.tween.active {
		t.Fatal("expected active tween")
	}

	server.cancelTween(&view)
	if view.tween.active {
		t.Fatal("cancelTween left an active tween")
	}
}

func TestBeginBoundsTween(t *testing.T) {
	var server Server
	var view View
	from := geom.Rt(0.0, 0.0, 100.0, 80.0)
	to := geom.Rt(50.0, 40.0, 200.0, 160.0)

	server.beginBoundsTween(&view, from, to, anim.InOutCubic)
	if !view.tween.active {
		t.Fatal("expected active bounds tween")
	}
	if view.tween.fromBounds != from || view.tween.toBounds != to {
		t.Fatalf("bounds: from %#v to %#v", view.tween.fromBounds, view.tween.toBounds)
	}
	if view.tween.anim.Duration != defaultTweenDuration {
		t.Fatalf("duration: got %v, want %v", view.tween.anim.Duration, defaultTweenDuration)
	}
}

func TestPresentBoundsSamplesMidpoint(t *testing.T) {
	var server Server
	var view View
	start := time.Unix(0, 0)
	from := geom.Rt(0.0, 0.0, 10.0, 20.0)
	to := geom.Rt(10.0, 20.0, 30.0, 60.0)
	view.tween = Tween{
		anim: anim.Anim{
			Start:    start,
			Duration: 100 * time.Millisecond,
			Ease:     anim.Linear,
		},
		fromBounds: from,
		toBounds:   to,
		active:     true,
	}
	got := server.presentBounds(&view, start.Add(50*time.Millisecond))
	want := geom.Rt(5.0, 10.0, 20.0, 40.0)
	if !got.Eq(want) {
		t.Fatalf("presentBounds mid: got %#v, want %#v", got, want)
	}
}
