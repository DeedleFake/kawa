package kawa

import (
	"image/color"
	"time"

	"deedles.dev/ximage/geom"
)

const (
	MinWidth  = 128
	MinHeight = 24

	WindowBorder    = 5
	StatusBarHeight = 5 * WindowBorder

	DefaultAnimDuration = 200 * time.Millisecond
)

var (
	ColorBackground          = color.NRGBA{0x77, 0x77, 0x77, 0xFF}
	ColorSelectionBox        = color.NRGBA{0xFF, 0x0, 0x0, 0xFF}
	ColorSelectionBackground = color.NRGBA{0xFF, 0xFF, 0xFF, 0xFF / 100}
	ColorActiveBorder        = color.NRGBA{0x50, 0xA1, 0xAD, 0xFF}
	ColorInactiveBorder      = color.NRGBA{0x9C, 0xE9, 0xE9, 0xFF}
	ColorMenuSelected        = color.NRGBA{0x3D, 0x7D, 0x42, 0xFF}
	ColorMenuUnselected      = color.NRGBA{0xEB, 0xFF, 0xEC, 0xFF}
	ColorMenuBorder          = color.NRGBA{0x78, 0xAD, 0x84, 0xFF}
	ColorSurface             = color.NRGBA{0xEE, 0xEE, 0xEE, 0xFF}
)

var (
	DefaultRestore = geom.Rt[float64](0, 0, 640, 480).Add(geom.Pt[float64](10, 10))
)
