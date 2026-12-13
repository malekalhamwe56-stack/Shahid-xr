#!/usr/bin/env python3
"""Draws the app icon: a curved cinema screen with a play mark. Original artwork."""
import math
import pathlib

import cairocffi as cairo

SIZE = 1024
surface = cairo.ImageSurface(cairo.FORMAT_RGB24, SIZE, SIZE)
c = cairo.Context(surface)

c.set_source_rgb(0.03, 0.03, 0.05)
c.paint()
glow = cairo.RadialGradient(512, 512, 40, 512, 512, 620)
glow.add_color_stop_rgba(0, 0.36, 0.24, 0.85, 0.55)
glow.add_color_stop_rgba(1, 0.36, 0.24, 0.85, 0.0)
c.set_source(glow)
c.paint()


def screen():
    c.move_to(150, 300)
    c.curve_to(380, 380, 644, 380, 874, 300)
    c.line_to(874, 724)
    c.curve_to(644, 644, 380, 644, 150, 724)
    c.close_path()


line = cairo.LinearGradient(150, 300, 874, 724)
line.add_color_stop_rgb(0, 0.62, 0.48, 1.0)
line.add_color_stop_rgb(1, 0.32, 0.86, 0.96)
screen()
c.set_source_rgba(0.55, 0.45, 1.0, 0.14)
c.fill_preserve()
c.set_source(line)
c.set_line_width(38)
c.set_line_join(cairo.LINE_JOIN_ROUND)
c.stroke()

c.set_line_join(cairo.LINE_JOIN_ROUND)
for index in range(3):
    angle = index * 2 * math.pi / 3
    x, y = 530 + 96 * math.cos(angle), 512 + 96 * math.sin(angle)
    (c.move_to if index == 0 else c.line_to)(x, y)
c.close_path()
c.set_source_rgb(1, 1, 1)
c.set_line_width(26)
c.stroke_preserve()
c.fill()

out = pathlib.Path(__file__).resolve().parent.parent / "App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
surface.write_to_png(str(out))
