package kawa

import (
	"testing"
	"time"

	"deedles.dev/ximage/geom"
)

func TestBeginTweenRespectsAnimateGate(t *testing.T) {
	var server Server
	var view View
	tw := Tween{
		anim: Anim{
			Start:    time.Now(),
			Duration: 100 * time.Millisecond,
			Ease:     EaseLinear,
		},
		fromAlpha: 1,
		toAlpha:   0,
		hasAlpha:  true,
	}

	server.beginTween(&view, tw)
	if view.tween.armed() {
		t.Fatal("tween armed while Animate is false")
	}

	server.Animate = true
	server.AnimDuration = 100 * time.Millisecond
	server.beginTween(&view, tw)
	if !view.tween.armed() || !view.tween.hasAlpha {
		t.Fatal("expected alpha tween when animations are on")
	}

	server.cancelTween(&view)
	if view.tween.armed() {
		t.Fatal("cancelTween left a live tween")
	}
}

func TestBeginAlphaTween(t *testing.T) {
	var server Server
	server.Animate = true
	server.AnimDuration = 100 * time.Millisecond
	var view View

	server.beginAlphaTween(&view, 0, EaseOutCubic, false)
	if !view.tween.hasAlpha || view.tween.fromAlpha != 1 || view.tween.toAlpha != 0 {
		t.Fatalf("alpha tween: %#v", view.tween)
	}
}

func TestBeginBoundsTween(t *testing.T) {
	var server Server
	server.Animate = true
	server.AnimDuration = 100 * time.Millisecond
	var view View
	from := geom.Rt(0.0, 0.0, 100.0, 80.0)
	to := geom.Rt(50.0, 40.0, 200.0, 160.0)

	server.beginBoundsTween(&view, from, to, EaseInOutCubic)
	if !view.tween.hasBounds || view.tween.hasAlpha {
		t.Fatal("expected bounds-only tween")
	}
	if view.tween.fromBounds != from || view.tween.toBounds != to {
		t.Fatalf("bounds: from %#v to %#v", view.tween.fromBounds, view.tween.toBounds)
	}
}
