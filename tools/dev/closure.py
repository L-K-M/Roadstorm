#!/usr/bin/env python3
"""Turtle-track closure helper (no smoothing; the game smooths curvature,
which preserves the total turn and moves points only slightly).

  closure.py 'S 300, R 60 220, ...'           report the end error
  closure.py 'S 300, R 60 220, ...' --close R 150
        solve a final 'S a, <dir> theta r, S b' that returns to the start
        with the start heading, and print the completed list.
"""
import math, sys

def walk(spec):
    h = x = z = 0.0
    total = 0.0
    turn = 0.0
    for part in spec.split(','):
        bits = part.split()
        if not bits:
            continue
        kind = bits[0]
        if kind == 'S':
            L = float(bits[1]); k = 0.0
        else:
            ang = math.radians(float(bits[1])); r = float(bits[2])
            L = ang * r; k = (1 if kind == 'R' else -1) / r
            turn += math.degrees(ang) * (1 if kind == 'R' else -1)
        n = max(1, round(L / 2.0))
        ds = L / n
        for _ in range(n):
            hm = h + k * ds * 0.5
            x += math.sin(hm) * ds
            z += -math.cos(hm) * ds
            h += k * ds
        total += L
    return x, z, h, turn, total

def main():
    spec = sys.argv[1]
    x, z, h, turn, total = walk(spec)
    print(f"turn {turn:.1f} deg  end ({x:.1f}, {z:.1f})  error {math.hypot(x, z):.1f} m  length {total:.0f} m")
    if len(sys.argv) >= 5 and sys.argv[2] == '--close':
        d = sys.argv[3]; r = float(sys.argv[4])
        target = 2 * math.pi if d == 'R' else -2 * math.pi
        theta = target - h
        if d == 'L':
            theta = -theta
        if theta < 0:
            print("closing turn would be negative; change direction"); return
        # Arc displacement from heading h turning by theta.
        sgn = 1 if d == 'R' else -1
        k = sgn / r
        L = theta * r
        ax = az = 0.0
        hh = h
        n = max(1, round(L / 0.5)); ds = L / n
        for _ in range(n):
            hm = hh + k * ds * 0.5
            ax += math.sin(hm) * ds; az += -math.cos(hm) * ds; hh += k * ds
        # Solve x + a*sin(h) + ax + b*sin(0) = 0 ; z - a*cos(h) + az - b*cos(0) = 0
        # b along heading 0 -> (0,-1).
        sx, sz = math.sin(h), -math.cos(h)
        # a*sx + 0*b = -(x+ax);  a*sz - b = -(z+az)
        if abs(sx) < 1e-6:
            print("degenerate: heading parallel to start"); return
        a = -(x + ax) / sx
        b = a * sz + (z + az)
        print(f"close with: S {a:.0f}, {d} {math.degrees(theta):.1f} {r:.0f}, S {b:.0f}")
        if a < 0 or b < 0:
            print("  (negative straight: adjust the prefix or the radius)")

main()
