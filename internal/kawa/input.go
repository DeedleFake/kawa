package kawa

import (
	"os"
	"slices"
	"time"

	"deedles.dev/wlr"
	"deedles.dev/wlr/xkb"
	"deedles.dev/ximage/geom"
)

type CursorMover interface {
	CursorMoved(*Server, time.Time)
}

type CursorButtonPresser interface {
	CursorButtonPressed(*Server, wlr.Pointer, wlr.CursorButton, time.Time)
}

type CursorButtonReleaser interface {
	CursorButtonReleased(*Server, wlr.Pointer, wlr.CursorButton, time.Time)
}

type CursorRequester interface {
	RequestCursor(*Server, wlr.Surface, int, int)
}

// KeyPresser is implemented by modes that take every key press instead
// of the focused window.
type KeyPresser interface {
	KeyPressed(*Server, []xkb.KeySym)
}

// SuperTapper is implemented by modes that do something when a Super key
// is pressed and released without anything else being pressed.
type SuperTapper interface {
	SuperTapped(*Server)
}

type Keyboard struct {
	Device wlr.Keyboard

	// takenKeys are the keys that are down and whose press a KeyPresser
	// took instead of the focused surface. Their releases aren't sent
	// to it either.
	takenKeys []uint32

	onModifiersListener wlr.Listener
	onKeyListener       wlr.Listener
	onDestroyListener   wlr.Listener
}

func (server *Server) onNewInput(device wlr.InputDevice) {
	switch device.Type() {
	case wlr.InputDeviceTypeKeyboard:
		server.addKeyboard(device.Keyboard())
	case wlr.InputDeviceTypePointer:
		server.addPointer(device.Pointer())
	}
}

func (server *Server) onKeyboardModifiers(kb *Keyboard) {
	server.seat.SetKeyboard(kb.Device)
	server.seat.KeyboardNotifyModifiers(kb.Device.Modifiers())
}

func (server *Server) onKeyboardKey(kb *Keyboard, code uint32, update bool, state wlr.KeyState, t time.Time) {
	switch state {
	case wlr.KeyStatePressed:
		server.onKeyboardKeyPressed(kb, code, update, t)
	case wlr.KeyStateReleased:
		server.onKeyboardKeyReleased(kb, code, update, t)
	}
}

func (server *Server) onKeyboardKeyPressed(kb *Keyboard, code uint32, update bool, t time.Time) {
	syms := kb.syms(code)
	server.superTap = slices.ContainsFunc(syms, isSuper) && (len(kb.Device.Keycodes()) == 1) && (len(server.pressed) == 0)

	if m, ok := server.inputMode.(KeyPresser); ok {
		kb.takenKeys = append(kb.takenKeys, code)
		m.KeyPressed(server, syms)
		return
	}

	if server.handleKeyboardShortcut(kb, code, t) {
		return
	}

	server.seat.SetKeyboard(kb.Device)
	server.seat.KeyboardNotifyKey(t, code, wlr.KeyStatePressed)
}

func (server *Server) onKeyboardKeyReleased(kb *Keyboard, code uint32, update bool, t time.Time) {
	if i := slices.Index(kb.takenKeys, code); i >= 0 {
		kb.takenKeys = slices.Delete(kb.takenKeys, i, i+1)
	} else {
		server.seat.SetKeyboard(kb.Device)
		server.seat.KeyboardNotifyKey(t, code, wlr.KeyStateReleased)
	}

	if !server.superTap || !slices.ContainsFunc(kb.syms(code), isSuper) {
		return
	}
	server.superTap = false
	if m, ok := server.inputMode.(SuperTapper); ok {
		m.SuperTapped(server)
	}
}

func (kb *Keyboard) syms(code uint32) []xkb.KeySym {
	// xkbcommon keycodes are evdev ones plus 8.
	return kb.Device.XKBState().Syms(xkb.KeyCode(code + 8))
}

func isSuper(sym xkb.KeySym) bool {
	return (sym == xkb.KeySymSuper_L) || (sym == xkb.KeySymSuper_R)
}

func (server *Server) onCursorMotion(dev wlr.Pointer, t time.Time, dx, dy float64) {
	server.cursor.Move(dev.Base(), dx, dy)

	m, ok := server.inputMode.(CursorMover)
	if ok {
		m.CursorMoved(server, t)
	}
}

func (server *Server) onCursorMotionAbsolute(dev wlr.Pointer, t time.Time, x, y float64) {
	server.cursor.WarpAbsolute(dev.Base(), x, y)

	m, ok := server.inputMode.(CursorMover)
	if ok {
		m.CursorMoved(server, t)
	}
}

func (server *Server) onCursorButton(dev wlr.Pointer, t time.Time, b wlr.CursorButton, state wlr.ButtonState) {
	switch state {
	case wlr.ButtonPressed:
		server.superTap = false
		server.pressed[b] = struct{}{}
		m, ok := server.inputMode.(CursorButtonPresser)
		if ok {
			m.CursorButtonPressed(server, dev, b, t)
		}
	case wlr.ButtonReleased:
		delete(server.pressed, b)
		m, ok := server.inputMode.(CursorButtonReleaser)
		if ok {
			m.CursorButtonReleased(server, dev, b, t)
		}
	}
}

func (server *Server) onCursorAxis(dev wlr.Pointer, t time.Time, source wlr.AxisSource, orient wlr.AxisOrientation, delta float64, deltaDiscrete int32, relativeDirection wlr.AxisRelativeDirection) {
	server.superTap = false
	server.seat.PointerNotifyAxis(t, orient, delta, deltaDiscrete, source, relativeDirection)
}

func (server *Server) onCursorFrame() {
	// Other modes send no pointer events to clients, and a frame for
	// every motion can fill up a client's socket during a resize.
	if _, ok := server.inputMode.(*inputModeNormal); !ok {
		return
	}
	server.seat.PointerNotifyFrame()
}

func (server *Server) onRequestCursor(client wlr.SeatClient, surface wlr.Surface, serial uint32, hotspotX, hotspotY int32) {
	m, ok := server.inputMode.(CursorRequester)
	if !ok {
		return
	}

	focused := server.seat.PointerState().FocusedClient()
	if focused == client {
		m.RequestCursor(server, surface, int(hotspotX), int(hotspotY))
	}
}

func (server *Server) addKeyboard(dev wlr.Keyboard) {
	kb := Keyboard{
		Device: dev,
	}

	rules := xkb.RuleNames{
		Rules:   os.Getenv("XKB_DEFAULT_RULES"),
		Model:   os.Getenv("XKB_DEFAULT_MODEL"),
		Layout:  os.Getenv("XKB_DEFAULT_LAYOUT"),
		Variant: os.Getenv("XKB_DEFAULT_VARIANT"),
		Options: os.Getenv("XKB_DEFAULT_OPTIONS"),
	}

	ctx := xkb.NewContext(xkb.ContextNoFlags)
	defer ctx.Unref()

	keymap := xkb.NewKeymapFromNames(ctx, &rules, xkb.KeymapCompileNoFlags)
	defer keymap.Unref()

	kb.Device.SetKeymap(keymap)
	kb.Device.SetRepeatInfo(25, 600)

	kb.onModifiersListener = kb.Device.OnModifiers(func(k wlr.Keyboard) {
		server.onKeyboardModifiers(&kb)
	})
	kb.onKeyListener = kb.Device.OnKey(func(k wlr.Keyboard, t time.Time, code uint32, update bool, state wlr.KeyState) {
		server.onKeyboardKey(&kb, code, update, state, t)
	})
	kb.onDestroyListener = kb.Device.Base().OnDestroy(func(d wlr.InputDevice) {
		server.onDestroyKeyboard(&kb)
	})

	server.seat.SetKeyboard(dev)
	server.keyboards = append(server.keyboards, &kb)

	server.seat.SetCapabilities(server.seat.Capabilities() | wlr.SeatCapabilityKeyboard)
}

func (server *Server) onDestroyKeyboard(kb *Keyboard) {
	kb.onModifiersListener.Destroy()
	kb.onKeyListener.Destroy()
	kb.onDestroyListener.Destroy()

	i := slices.Index(server.keyboards, kb)
	if i >= 0 {
		server.keyboards = slices.Delete(server.keyboards, i, i+1)
	}
}

func (server *Server) addPointer(dev wlr.Pointer) {
	server.cursor.AttachInputDevice(dev.Base())
	server.seat.SetCapabilities(server.seat.Capabilities() | wlr.SeatCapabilityPointer)
	server.setCursor("left_ptr")

	server.pointers = append(server.pointers, dev)
}

func (server *Server) setCursor(name string) {
	if name == "" {
		return
	}

	xcursor := server.cursorMgr.GetXCursor(name, 1)
	if server.xwayland.Valid() && xcursor.Valid() {
		server.xwayland.SetCursor(xcursor.Image(0))
	}
	server.cursor.SetXCursor(server.cursorMgr, name)
}

func (server *Server) handleKeyboardShortcut(kb *Keyboard, code uint32, t time.Time) bool {
	// TODO
	return false
}

func (server *Server) cursorCoords() geom.Point[float64] {
	return geom.Pt(server.cursor.X(), server.cursor.Y())
}
