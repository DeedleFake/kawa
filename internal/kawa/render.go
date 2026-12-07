package kawa

import (
	"image"
	"image/color"
	"iter"
	"slices"
	"time"

	"deedles.dev/wlr"
	"deedles.dev/ximage/geom"
)

type Framer interface {
	Frame(*Server, *Output, wlr.RenderPass)
}

// ViewArranger is implemented by modes that draw windows somewhere
// other than where they are.
type ViewArranger interface {
	// ArrangedViews yields the windows to draw, bottom first, each with
	// the rectangle that it rests in.
	ArrangedViews() iter.Seq2[*View, geom.Rect[float64]]
	// Rearrange is called after a window maps or is destroyed.
	Rearrange(*Server)
}

func (server *Server) onFrame(out *Output) {
	now := time.Now()
	server.closing = slices.DeleteFunc(server.closing, func(c closingView) bool {
		return c.timing.Done(now)
	})

	state := wlr.NewOutputState()
	defer state.Finish()

	pass, err := out.Output.BeginRenderPass(state)
	if err != nil {
		wlr.Log(wlr.Error, "begin render pass: %v", err)
		return
	}

	pass.AddRect(
		image.Rect(0, 0, out.Output.Width(), out.Output.Height()),
		ColorBackground,
		wlr.BlendModePremultiplied,
	)
	server.renderBG(out, pass)
	server.renderLayer(out, pass, wlr.LayerShellV1LayerBackground)
	server.renderLayer(out, pass, wlr.LayerShellV1LayerBottom)
	server.renderOverviewScrim(out, pass, now)
	server.renderViews(out, pass, now)
	server.renderClosing(out, pass, now)
	server.renderNewViews(out, pass)
	server.renderLayer(out, pass, wlr.LayerShellV1LayerTop)
	server.renderLayer(out, pass, wlr.LayerShellV1LayerOverlay)
	server.renderLayerPopups(out, pass)
	if server.statusBar.Output() == out {
		server.renderStatusBar(out, pass)
	}
	server.renderMode(out, pass)
	server.renderCursor(out, pass)

	pass.Submit()
	out.Output.CommitState(state)
	server.updateShown()

	if server.animating(now) || server.overviewScrim.running(now) {
		out.Output.ScheduleFrame()
	}
}

const overviewScrimAlpha = 0.45

func (server *Server) renderOverviewScrim(out *Output, pass wlr.RenderPass, now time.Time) {
	a := server.overviewScrim.progress(now) * overviewScrimAlpha
	if a <= 0 {
		return
	}
	pass.AddRect(
		image.Rect(0, 0, out.Output.Width(), out.Output.Height()),
		color.NRGBA{A: uint8(a * 255)},
		wlr.BlendModePremultiplied,
	)
}

// toOutputLocal converts a layout-space rect to an output-local image.Rectangle.
func (server *Server) toOutputLocal(out *Output, r geom.Rect[float64]) image.Rectangle {
	ox, oy := server.outputLayout.OutputCoords(out.Output)
	return r.Sub(geom.Pt(ox, oy)).ImageRect()
}

func (server *Server) renderBG(out *Output, pass wlr.RenderPass) {
	if !server.bg.Valid() {
		return
	}

	to := server.outputVisibleBounds(out)
	r := geom.RConv[float64](geom.Rt(0, 0, server.bg.Width(), server.bg.Height()))
	dst := server.toOutputLocal(out, server.BackgroundScale.Place(to, r))
	pass.AddTexture(
		server.bg,
		image.Rectangle{},
		dst,
		1,
		wlr.OutputTransformNormal,
		wlr.FilterBilinear,
		wlr.BlendModePremultiplied,
	)
}

// arrangedViews yields the windows to draw, bottom first, each with the
// rectangle that it rests in. Unless the mode arranges them, those are
// the tiled and floating windows where they are.
func (server *Server) arrangedViews() iter.Seq2[*View, geom.Rect[float64]] {
	if m, ok := server.inputMode.(ViewArranger); ok {
		return m.ArrangedViews()
	}

	return func(yield func(*View, geom.Rect[float64]) bool) {
		for _, view := range server.tiled {
			if !yield(view, view.Bounds()) {
				return
			}
		}
		for _, view := range server.views {
			if !yield(view, view.Bounds()) {
				return
			}
		}
	}
}

func (server *Server) renderViews(out *Output, pass wlr.RenderPass, now time.Time) {
	for view, rest := range server.arrangedViews() {
		if !view.Mapped() {
			continue
		}

		server.renderView(out, pass, view, view.pose(now, rest))
	}

	for _, view := range server.hidden {
		if !view.Mapped() || !view.hiding(now) {
			continue
		}

		server.renderView(out, pass, view, view.pose(now, view.Bounds()))
	}
}

func (server *Server) renderView(out *Output, pass wlr.RenderPass, view *View, p pose) {
	// A window that draws its own decorations still gets a border while
	// it wants attention, or there would be nothing to show it.
	if p.border {
		server.renderRectBorder(out, pass, p.frame, server.borderColor(view))
	}
	if p.surfaces {
		server.renderViewSurfaces(out, pass, view, p.content)
	}
}

func (server *Server) borderColor(view *View) color.Color {
	color := ColorInactiveBorder
	if view.Activated() {
		color = ColorActiveBorder
	}
	if view.attention {
		color = ColorSelectionBox
	}
	if server.targetView() == view {
		color = ColorSelectionBox
	}
	return color
}

func (server *Server) renderViewSurfaces(out *Output, pass wlr.RenderPass, view *View, pb geom.Rect[float64]) {
	b := view.Bounds()
	for s := range view.Surfaces() {
		r := surfaceBounds(s, view.surfaceCoords())
		if pb != b && !b.Empty() {
			r = r.PropShift(pb, b)
		}
		server.renderSurface(out, pass, s.Surface, r)
	}
}

func (server *Server) renderClosing(out *Output, pass wlr.RenderPass, now time.Time) {
	for _, c := range server.closing {
		if !c.timing.Done(now) {
			server.renderRectBorder(out, pass, c.rect(now), c.color)
		}
	}
}

func (server *Server) renderNewViews(out *Output, pass wlr.RenderPass) {
	for _, nv := range server.newViews {
		server.renderSelectionBox(out, pass, *nv)
	}
}

func (server *Server) renderLayer(out *Output, pass wlr.RenderPass, layer wlr.LayerShellV1Layer) {
	for _, ls := range out.Layers[layer] {
		if !ls.Mapped() {
			continue
		}

		p := server.layerSurfaceCoords(ls)
		for s := range ls.LayerSurface.Surface().Surfaces() {
			server.renderSurface(out, pass, s.Surface, surfaceBounds(s, p))
		}
	}
}

// renderLayerPopups draws the popups of every layer surface on out above
// all of the layers, so that a menu from a panel in the bottom layer
// isn't hidden under windows.
func (server *Server) renderLayerPopups(out *Output, pass wlr.RenderPass) {
	for _, layer := range out.Layers {
		for _, ls := range layer {
			if !ls.Mapped() {
				continue
			}

			p := server.layerSurfaceCoords(ls)
			for s := range ls.LayerSurface.PopupSurfaces() {
				server.renderSurface(out, pass, s.Surface, surfaceBounds(s, p))
			}
		}
	}
}

func (server *Server) renderRectBorder(out *Output, pass wlr.RenderPass, r geom.Rect[float64], color color.Color) {
	pass.AddRect(server.toOutputLocal(out, geom.Rt(0, 0, WindowBorder, r.Dy()).Add(r.Min)), color, wlr.BlendModePremultiplied)
	pass.AddRect(server.toOutputLocal(out, geom.Rt(0, 0, WindowBorder, r.Dy()).Add(geom.Pt(r.Max.X-WindowBorder, r.Min.Y))), color, wlr.BlendModePremultiplied)
	pass.AddRect(server.toOutputLocal(out, geom.Rt(0, 0, r.Dx(), WindowBorder).Add(r.Min)), color, wlr.BlendModePremultiplied)
	pass.AddRect(server.toOutputLocal(out, geom.Rt(0, 0, r.Dx(), WindowBorder).Add(geom.Pt(r.Min.X, r.Max.Y-WindowBorder))), color, wlr.BlendModePremultiplied)
}

func (server *Server) renderSelectionBox(out *Output, pass wlr.RenderPass, r geom.Rect[float64]) {
	// wlroots fills the whole output for an empty rect, so empty boxes
	// have to be skipped instead of drawn.
	r = r.Canon()
	if server.toOutputLocal(out, r).Empty() {
		return
	}
	server.renderRectBorder(out, pass, r, ColorSelectionBox)

	inner := server.toOutputLocal(out, r.Inset(WindowBorder))
	if inner.Empty() {
		return
	}
	pass.AddRect(inner, ColorSelectionBackground, wlr.BlendModePremultiplied)
}

// renderSurface draws s stretched over r, which is in layout
// coordinates.
func (server *Server) renderSurface(out *Output, pass wlr.RenderPass, s wlr.Surface, r geom.Rect[float64]) {
	texture := s.GetTexture()
	if !texture.Valid() {
		wlr.Log(wlr.Error, "invalid texture for surface")
		return
	}

	dst := server.toOutputLocal(out, r)
	tr := s.Current().Transform().Invert()
	pass.AddTexture(
		texture,
		image.Rectangle{},
		dst,
		1,
		tr,
		wlr.FilterBilinear,
		wlr.BlendModePremultiplied,
	)
	s.SendFrameDone(time.Now())

	// Every output draws every surface, so only the one that the
	// surface is actually on gets to present it.
	if dst.Overlaps(image.Rect(0, 0, out.Output.Width(), out.Output.Height())) {
		wlr.PresentationSurfaceTexturedOnOutput(s, out.Output)
	}
}

func (server *Server) renderStatusBar(out *Output, pass wlr.RenderPass) {
	b := server.statusBarBounds()
	pass.AddRect(server.toOutputLocal(out, b), ColorMenuBorder, wlr.BlendModePremultiplied)

	if title := server.statusBar.Title(); title.Valid() {
		tb := geom.Rt(0, 0, float64(title.Width()), float64(title.Height()))
		tb = geom.Align(b, tb, geom.EdgeLeft)
		tb = tb.Add(geom.Pt[float64](WindowBorder, 0))
		pass.AddTexture(
			title,
			image.Rectangle{},
			server.toOutputLocal(out, tb),
			1,
			wlr.OutputTransformNormal,
			wlr.FilterBilinear,
			wlr.BlendModePremultiplied,
		)
	}
}

func (server *Server) renderMode(out *Output, pass wlr.RenderPass) {
	m, ok := server.inputMode.(Framer)
	if !ok {
		return
	}

	m.Frame(server, out, pass)
}

func (server *Server) renderCursor(out *Output, pass wlr.RenderPass) {
	out.Output.AddSoftwareCursorsToRenderPass(pass, image.Rectangle{})
}

func (server *Server) renderMenu(out *Output, pass wlr.RenderPass, m *Menu, p geom.Point[float64], sel *MenuItem) {
	r := m.Bounds().Add(p)
	pass.AddRect(server.toOutputLocal(out, r.Inset(-WindowBorder/2)), ColorMenuBorder, wlr.BlendModePremultiplied)
	pass.AddRect(server.toOutputLocal(out, r), ColorMenuUnselected, wlr.BlendModePremultiplied)

	for item, bounds := range m.Items() {
		ar := bounds.Add(p)
		tr := geom.Rt(0, 0, float64(item.active.Width()), float64(item.active.Height())).CenterAt(ar.Center())

		t := item.inactive
		if item == sel {
			t = item.active
			pass.AddRect(server.toOutputLocal(out, ar), ColorMenuSelected, wlr.BlendModePremultiplied)
		}

		pass.AddTexture(
			t,
			image.Rectangle{},
			server.toOutputLocal(out, tr),
			1,
			wlr.OutputTransformNormal,
			wlr.FilterBilinear,
			wlr.BlendModePremultiplied,
		)
	}
}
