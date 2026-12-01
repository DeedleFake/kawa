package kawa

import (
	"testing"
	"time"

	"deedles.dev/kawa/internal/anim"
)

func TestTickAnims(t *testing.T) {
	var server Server
	start := time.Unix(0, 0)
	server.trackAnim(anim.Anim{Start: start, Duration: 100 * time.Millisecond})

	if !server.tickAnims(start.Add(50 * time.Millisecond)) {
		t.Fatal("expected a live anim mid-duration")
	}
	if len(server.anims) != 1 {
		t.Fatalf("anims: got %d, want 1", len(server.anims))
	}
	if server.tickAnims(start.Add(200 * time.Millisecond)) {
		t.Fatal("expected no live anims after duration")
	}
	if len(server.anims) != 0 {
		t.Fatalf("anims after done: got %d, want 0", len(server.anims))
	}
}
