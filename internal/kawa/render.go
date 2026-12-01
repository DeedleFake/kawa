package kawa

import (
	"image"
	"image/color"
	"time"

	"deedles.dev/wlr"
	"deedles.dev/ximage/geom"
)

type Framer interface {
	Frame(*Server, *Output, wlr.RenderPass)
}

func (server *Server) onFrame(out *Output) {
	now := time.Now()
	live := server.tickTweens(now)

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
	server.renderViews(out, pass, now)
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

	if live {
		server.scheduleAnimFrames()
	}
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

func (server *Server) renderViews(out *Output, pass wlr.RenderPass, now time.Time) {
	for _, view := range server.tiled {
		if !server.shouldDrawView(view) {
			continue
		}
		server.renderView(out, pass, view, now)
	}

	for _, view := range server.views {
		if !server.shouldDrawView(view) {
			continue
		}
		server.renderView(out, pass, view, now)
	}

	for _, view := range server.hidden {
		if !server.shouldDrawView(view) {
			continue
		}
		server.renderView(out, pass, view, now)
	}
}

func (server *Server) renderView(out *Output, pass wlr.RenderPass, view *View, now time.Time) {
	// A window that draws its own decorations still gets a border while
	// it wants attention, or there would be nothing to show it.
	if !view.CSD || view.attention {
		server.renderViewBorder(out, pass, view, now)
	}
	server.renderViewSurfaces(out, pass, view, now)
}

func (server *Server) renderViewBorder(out *Output, pass wlr.RenderPass, view *View, now time.Time) {
	c := ColorInactiveBorder
	if view.Activated() {
		c = ColorActiveBorder
	}
	if view.attention {
		c = ColorSelectionBox
	}
	if server.targetView() == view {
		c = ColorSelectionBox
	}

	alpha := server.presentAlpha(view, now)
	r := server.presentBounds(view, now).Inset(-WindowBorder)
	server.renderRectBorder(out, pass, geom.RConv[float64](r), applyAlpha(c, alpha))
}

func (server *Server) renderViewSurfaces(out *Output, pass wlr.RenderPass, view *View, now time.Time) {
	alpha := float32(server.presentAlpha(view, now))
	pb := server.presentBounds(view, now)
	lb := view.Bounds()
	sx, sy := 1.0, 1.0
	if lb.Dx() != 0 {
		sx = pb.Dx() / lb.Dx()
	}
	if lb.Dy() != 0 {
		sy = pb.Dy() / lb.Dy()
	}
	sc := view.surfaceCoords()

	for s := range view.Surfaces() {
		sp := sc.Add(geom.Pt(float64(s.X), float64(s.Y)))
		rel := sp.Sub(view.Coords)
		dstMin := pb.Min.Add(geom.Pt(rel.X*sx, rel.Y*sy))
		sb := surfaceBounds(s.Surface)
		dst := geom.Rt(0, 0, float64(sb.Dx())*sx, float64(sb.Dy())*sy).Add(dstMin)
		server.renderSurfaceDst(out, pass, s.Surface, dst, alpha)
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

		p := geom.PConv[int](server.layerSurfaceCoords(ls))
		for s := range ls.LayerSurface.Surface().Surfaces() {
			server.renderSurface(out, pass, s.Surface, p.Add(geom.Pt(s.X, s.Y)))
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

			p := geom.PConv[int](server.layerSurfaceCoords(ls))
			for s := range ls.LayerSurface.PopupSurfaces() {
				server.renderSurface(out, pass, s.Surface, p.Add(geom.Pt(s.X, s.Y)))
			}
		}
	}
}

func (server *Server) renderRectBorder(out *Output, pass wlr.RenderPass, r geom.Rect[float64], c color.Color) {
	pass.AddRect(server.toOutputLocal(out, geom.Rt(0, 0, WindowBorder, r.Dy()).Add(r.Min)), c, wlr.BlendModePremultiplied)
	pass.AddRect(server.toOutputLocal(out, geom.Rt(0, 0, WindowBorder, r.Dy()).Add(geom.Pt(r.Max.X-WindowBorder, r.Min.Y))), c, wlr.BlendModePremultiplied)
	pass.AddRect(server.toOutputLocal(out, geom.Rt(0, 0, r.Dx(), WindowBorder).Add(r.Min)), c, wlr.BlendModePremultiplied)
	pass.AddRect(server.toOutputLocal(out, geom.Rt(0, 0, r.Dx(), WindowBorder).Add(geom.Pt(r.Min.X, r.Max.Y-WindowBorder))), c, wlr.BlendModePremultiplied)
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

func (server *Server) renderSurface(out *Output, pass wlr.RenderPass, s wlr.Surface, p geom.Point[int]) {
	r := surfaceBounds(s).Add(geom.PConv[int](p))
	dst := server.toOutputLocal(out, geom.RConv[float64](r))
	server.addSurfaceTexture(out, pass, s, dst, 1)
}

func (server *Server) renderSurfaceDst(out *Output, pass wlr.RenderPass, s wlr.Surface, dst geom.Rect[float64], alpha float32) {
	server.addSurfaceTexture(out, pass, s, server.toOutputLocal(out, dst), alpha)
}

func (server *Server) addSurfaceTexture(out *Output, pass wlr.RenderPass, s wlr.Surface, dst image.Rectangle, alpha float32) {
	texture := s.GetTexture()
	if !texture.Valid() {
		wlr.Log(wlr.Error, "invalid texture for surface")
		return
	}

	tr := s.Current().Transform().Invert()
	pass.AddTexture(
		texture,
		image.Rectangle{},
		dst,
		alpha,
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

func applyAlpha(c color.Color, alpha float64) color.Color {
	n := color.NRGBAModel.Convert(c).(color.NRGBA)
	n.A = uint8(float64(n.A) * alpha)
	return n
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
