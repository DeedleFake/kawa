package kawa

import (
	"time"

	"deedles.dev/kawa/internal/anim"
)

func (server *Server) trackAnim(a anim.Anim) {
	server.anims = append(server.anims, a)
	server.scheduleAnimFrames()
}

func (server *Server) tickAnims(now time.Time) bool {
	n := 0
	for _, a := range server.anims {
		if !a.Done(now) {
			server.anims[n] = a
			n++
		}
	}
	server.anims = server.anims[:n]
	return n > 0
}

func (server *Server) scheduleAnimFrames() {
	for _, out := range server.outputs {
		out.Output.ScheduleFrame()
	}
}

func (server *Server) clearAnims() {
	server.anims = nil
}
