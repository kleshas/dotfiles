cairo_set_source_rgba--[[
  orrery3d.lua — a live 3D solar-system orrery for conky (Lua + Cairo)

  Same real planet positions as orrery.lua (JPL approximate Keplerian
  elements, E.M. Standish, valid 1800–2050), but drawn in 3D: a perspective
  camera tilted above the ecliptic, slowly circling the Sun. Planets are
  shaded spheres lit from the Sun, orbits pass behind and in front of it,
  drop lines show each planet's height above the ecliptic plane, and
  Saturn's rings sit at their true tilt (28° to the ecliptic).
]]

require 'cairo'
pcall(require, 'cairo_xlib')   -- needed on newer conky builds, harmless otherwise

---------------------------------------------------------------- settings
local SCALE_MODE  = 'even'   -- 'even' : evenly spaced orbits (everything readable)
                             -- 'sqrt' : true orbit shapes, distance sqrt-compressed
local SCENE_H     = 380      -- height of the 3D scene, px (table goes below)
local CAM_TILT    = 30       -- camera elevation above the ecliptic, degrees (5–90)
local CAM_DIST    = 3.2      -- camera distance; smaller = stronger perspective (≥1.8)
local CAM_AZIMUTH = -20      -- starting view direction, degrees
local ROTATE_DEG  = 0.25     -- camera turn per conky update, degrees (0 = still)
local INCL_EXAG   = 3        -- exaggerate orbital inclinations so the tilt is visible
                             -- (1 = true angles; they are only a few degrees)
local WARP_DAYS   = 0        -- >0 animates time: simulated days per update
local SHOW_STARS  = true
local SHOW_ZODIAC = true
local SHOW_DROPS  = true     -- lines from each planet down to the ecliptic plane
local SHOW_LABELS = true
local SHOW_TABLE  = true
local FONT        = 'DejaVu Sans'
local MONO        = 'DejaVu Sans Mono'
local FG          = {0.85, 0.88, 0.95}

---------------------------------------------------------------- data
-- a (AU), e, I, L, long. of perihelion, long. of asc. node — each value
-- followed by its rate per Julian century. Angles in degrees. J2000 ecliptic.
local PLANETS = {
  {name='Mercury', col={0.75,0.73,0.70}, r=3.4, el={
     0.38709927, 0.00000037,  0.20563593, 0.00001906,  7.00497902,-0.00594749,
   252.25032350,149472.67411175, 77.45779628, 0.16047689, 48.33076593,-0.12534081}},
  {name='Venus',   col={0.96,0.86,0.58}, r=5.0, el={
     0.72333566, 0.00000390,  0.00677672,-0.00004107,  3.39467605,-0.00078890,
   181.97909950, 58517.81538729,131.60246718, 0.00268329, 76.67984255,-0.27769418}},
  {name='Earth',   col={0.35,0.62,1.00}, r=5.2, atmo=true, el={
     1.00000261, 0.00000562,  0.01671123,-0.00004392, -0.00001531,-0.01294668,
   100.46457166, 35999.37244981,102.93768193, 0.32327364,  0.0,        0.0}},
  {name='Mars',    col={0.93,0.42,0.26}, r=4.2, el={
     1.52371034, 0.00001847,  0.09339410, 0.00007882,  1.84969142,-0.00813131,
    -4.55343205, 19140.30268499,-23.94362959, 0.44441088, 49.55953891,-0.29257343}},
  {name='Jupiter', col={0.88,0.72,0.52}, r=9.5, el={
     5.20288700,-0.00011607,  0.04838624,-0.00013253,  1.30439695,-0.00183714,
    34.39644051,  3034.74612775, 14.72847983, 0.21252668,100.47390909, 0.20469106}},
  {name='Saturn',  col={0.92,0.82,0.58}, r=8.0, ring=true, el={
     9.53667594,-0.00125060,  0.05386179,-0.00050991,  2.48599187, 0.00193609,
    49.95424423,  1222.49362201, 92.59887831,-0.41897216,113.66242448,-0.28867794}},
  {name='Uranus',  col={0.58,0.87,0.92}, r=6.5, el={
    19.18916464,-0.00196176,  0.04725744,-0.00004397,  0.77263783,-0.00242939,
   313.23810451,   428.48202785,170.95427630, 0.40805281, 74.01692503, 0.04240589}},
  {name='Neptune', col={0.36,0.52,1.00}, r=6.3, el={
    30.06992276, 0.00026291,  0.00859048, 0.00005105,  1.77004347, 0.00035372,
   -55.12002969,   218.45945325, 44.96476227,-0.32241464,131.78422574,-0.00508664}},
}

local ZODIAC = {'♈','♉','♊','♋','♌','♍','♎','♏','♐','♑','♒','♓'}

-- Saturn's ring plane relative to the ecliptic (from its pole, RA 40.59° Dec 83.54°)
local RING_NODE, RING_INCL = 169.53, 28.07

---------------------------------------------------------------- orbital maths
local sin, cos, sqrt, floor, abs, pi = math.sin, math.cos, math.sqrt, math.floor, math.abs, math.pi
local asin, max, min = math.asin, math.max, math.min
local atan2 = math.atan2 or math.atan          -- Lua 5.1 vs 5.3+
local D2R = pi / 180

local function orbit_params(p, T)
  local e  = p.el
  local a  = e[1] + e[2]*T
  local ec = e[3] + e[4]*T
  local I  = (e[5] + e[6]*T) * D2R
  local L  =  e[7] + e[8]*T
  local wb =  e[9] + e[10]*T
  local O  =  e[11] + e[12]*T
  local w  = (wb - O) * D2R                    -- argument of perihelion
  local M  = ((L - wb) % 360) * D2R            -- mean anomaly
  if M > pi then M = M - 2*pi end
  return a, ec, I, w, O * D2R, M
end

local function solve_kepler(M, e)
  local E = M + e * sin(M)
  for _ = 1, 10 do
    local dE = (E - e*sin(E) - M) / (1 - e*cos(E))
    E = E - dE
    if abs(dE) < 1e-10 then break end
  end
  return E
end

-- heliocentric ecliptic x, y, z (AU) for eccentric anomaly E
local function helio_xyz(a, e, I, w, O, E)
  local xp = a * (cos(E) - e)
  local yp = a * sqrt(1 - e*e) * sin(E)
  local cw, sw, cO, sO, cI, sI = cos(w), sin(w), cos(O), sin(O), cos(I), sin(I)
  local x = (cw*cO - sw*sO*cI)*xp + (-sw*cO - cw*sO*cI)*yp
  local y = (cw*sO + sw*cO*cI)*xp + (-sw*sO + cw*cO*cI)*yp
  local z = (sw*sI)*xp + (cw*sI)*yp
  return x, y, z
end

-- positions of every planet at Julian Day jd (global so it can be tested)
function orrery3d_compute(jd)
  local T = (jd - 2451545.0) / 36525
  local out = {}
  for i, p in ipairs(PLANETS) do
    local a, e, I, w, O, M = orbit_params(p, T)
    local x, y, z = helio_xyz(a, e, I, w, O, solve_kepler(M, e))
    local r = sqrt(x*x + y*y + z*z)
    out[i] = {x=x, y=y, z=z, r=r, lon=(atan2(y, x) / D2R) % 360,
              lat=asin(z / r) / D2R, a=a, e=e, I=I, w=w, O=O}
  end
  local E = out[3]
  for _, q in ipairs(out) do
    q.de = sqrt((q.x-E.x)^2 + (q.y-E.y)^2 + (q.z-E.z)^2)
  end
  return out
end

---------------------------------------------------------------- starfield
-- fixed random stars on the celestial sphere (seeded so they never jump)
local STARS = {}
do
  local seed = 1234567
  local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
  for _ = 1, 260 do
    local zz, th = rnd()*2 - 1, rnd() * 2 * pi
    local rr = sqrt(1 - zz*zz)
    local b = rnd()
    STARS[#STARS+1] = {rr*cos(th), rr*sin(th), zz, 0.15 + 0.6*b*b*b, 0.4 + 0.9*b}
  end
end

---------------------------------------------------------------- drawing helpers
local function rgba(cr, c, a) cairo_set_source_rgba(cr, c[1], c[2], c[3], a or 1) end

local function font(cr, face, size, bold)
  cairo_select_font_face(cr, face, CAIRO_FONT_SLANT_NORMAL,
                         bold and CAIRO_FONT_WEIGHT_BOLD or CAIRO_FONT_WEIGHT_NORMAL)
  cairo_set_font_size(cr, size)
end

local function text(cr, x, y, s) cairo_move_to(cr, x, y); cairo_show_text(cr, s) end

local function text_width(cr, s)
  local ext = cairo_text_extents_t:create()
  if tolua then tolua.takeownership(ext) end   -- let Lua free it
  cairo_text_extents(cr, s, ext)
  return ext.width
end

local function glow(cr, x, y, r, c, a)
  local g = cairo_pattern_create_radial(x, y, 0, x, y, r)
  cairo_pattern_add_color_stop_rgba(g, 0, c[1], c[2], c[3], a)
  cairo_pattern_add_color_stop_rgba(g, 1, c[1], c[2], c[3], 0)
  cairo_set_source(cr, g)
  cairo_arc(cr, x, y, r, 0, 2*pi)
  cairo_fill(cr)
  cairo_pattern_destroy(g)
end

local function sign_str(lon)
  local s = floor(lon / 30)
  local d = lon - s*30
  local deg = floor(d)
  local mn = floor((d - deg) * 60 + 0.5)
  if mn == 60 then deg, mn = deg + 1, 0 end
  return string.format("%s %2d°%02d'", ZODIAC[s+1], deg, mn)
end

-- stroke the parts of a projected polyline that lie in one depth layer
-- (back = farther than the Sun). pts[i] = {sx, sy, depth}
local function stroke_layer(cr, pts, back, D, closed)
  local n = #pts
  local last = closed and n or n - 1
  local open = false
  for i = 1, last do
    local a, b = pts[i], pts[i % n + 1]
    if ((a[3] + b[3]) / 2 > D) == back then
      if not open then cairo_move_to(cr, a[1], a[2]); open = true end
      cairo_line_to(cr, b[1], b[2])
    else
      open = false
    end
  end
  cairo_stroke(cr)
end

---------------------------------------------------------------- main draw
local sim_offset, az_offset = 0, 0

local function draw(cr, W)
  local jd = os.time() / 86400 + 2440587.5 + sim_offset
  sim_offset = sim_offset + WARP_DAYS
  local az = (CAM_AZIMUTH + az_offset) * D2R
  az_offset = (az_offset + ROTATE_DEG) % 360
  local pos = orrery3d_compute(jd)

  -- camera ------------------------------------------------------------------
  local D = CAM_DIST
  local ca, sa = cos(az), sin(az)
  local ct, st = cos(CAM_TILT * D2R), sin(CAM_TILT * D2R)
  local S, ox, oy = 1, 0, 0

  -- world (x, y, z) -> screen x, y, depth, perspective factor
  local function proj(x, y, z)
    local xr = x*ca - y*sa
    local yr = x*sa + y*ca + D*ct
    local zr = z - D*st
    local sy = yr*st + zr*ct
    local sz = yr*ct - zr*st
    local k  = D / sz
    return ox + S*xr*k, oy - S*sy*k, sz, k
  end
  -- direction only (no camera offset): screen-right, screen-up, toward-camera
  local function dir(x, y, z)
    local xr = x*ca - y*sa
    local yr = x*sa + y*ca
    return xr, yr*st + z*ct, -(yr*ct - z*st)
  end

  -- fit the zodiac ring (the outermost thing) into the scene
  local top, availW, availH = 18, W - 20, SCENE_H - 30
  local umin, umax, vmin, vmax = 1e9, -1e9, 1e9, -1e9
  for d = 0, 355, 5 do
    local u, v = proj(cos(d*D2R), sin(d*D2R), 0)
    umin, umax = min(umin, u), max(umax, u)
    vmin, vmax = min(vmin, v), max(vmax, v)
  end
  S  = min(availW / (umax - umin), availH / (vmax - vmin))
  ox = W / 2 - S * (umin + umax) / 2
  oy = top + availH / 2 - S * (vmin + vmax) / 2
  local px_scale = S / 250                     -- planet sizes are tuned for S≈250

  local n, inner, outer = #PLANETS, 0.17, 0.86
  local function radius_for(i, r_au)
    if SCALE_MODE == 'sqrt' then return outer * sqrt(r_au / 30.6) end
    return inner + (i - 1) * (outer - inner) / (n - 1)
  end
  -- AU position -> world position (keeps direction, exaggerates height)
  local function world(i, x, y, z)
    local rxy = sqrt(x*x + y*y)
    local rw  = radius_for(i, sqrt(x*x + y*y + z*z))
    return rw * x / rxy, rw * y / rxy, rw * (z / rxy) * INCL_EXAG
  end

  -- stars -------------------------------------------------------------------
  if SHOW_STARS then
    local f = W * 0.9
    for _, s in ipairs(STARS) do
      local r, u, tow = dir(s[1], s[2], s[3])
      if tow < -0.2 then                         -- in front of the camera
        local sx, sy = W/2 + f * r / -tow, top + availH/2 - f * u / -tow
        if sx > 0 and sx < W and sy > 0 and sy < SCENE_H then
          rgba(cr, FG, s[4])
          cairo_arc(cr, sx, sy, s[5] * 0.8, 0, 2*pi); cairo_fill(cr)
        end
      end
    end
  end

  -- ecliptic plane: faint disc + spokes --------------------------------------
  local R1, R2 = 0.93, 1.0
  do
    for d = 0, 360, 5 do
      local sx, sy = proj(R1*cos(d*D2R), R1*sin(d*D2R), 0)
      if d == 0 then cairo_move_to(cr, sx, sy) else cairo_line_to(cr, sx, sy) end
    end
    cairo_close_path(cr)
    rgba(cr, {0.45, 0.55, 0.9}, 0.035); cairo_fill(cr)
    cairo_set_line_width(cr, 1)
    rgba(cr, FG, 0.05)
    for d = 0, 330, 30 do
      local a1, b1 = proj(0.12*cos(d*D2R), 0.12*sin(d*D2R), 0)
      local a2, b2 = proj(R1*cos(d*D2R), R1*sin(d*D2R), 0)
      cairo_move_to(cr, a1, b1); cairo_line_to(cr, a2, b2)
    end
    cairo_stroke(cr)
  end

  -- precompute projected geometry --------------------------------------------
  local ring_in, ring_out = {}, {}
  for d = 0, 355, 5 do
    local c, s = cos(d*D2R), sin(d*D2R)
    local x1, y1, z1 = proj(R1*c, R1*s, 0)
    local x2, y2, z2 = proj(R2*c, R2*s, 0)
    ring_in[#ring_in+1], ring_out[#ring_out+1] = {x1, y1, z1}, {x2, y2, z2}
  end

  local orbits, bodies, labels = {}, {}, {}
  for i, p in ipairs(PLANETS) do
    local q, pts = pos[i], {}
    for k = 0, 143 do
      local wx, wy, wz = world(i, helio_xyz(q.a, q.e, q.I, q.w, q.O, k / 144 * 2 * pi))
      local sx, sy, sz = proj(wx, wy, wz)
      pts[#pts+1] = {sx, sy, sz}
    end
    orbits[i] = pts
    local wx, wy, wz = world(i, q.x, q.y, q.z)
    local sx, sy, sz, k = proj(wx, wy, wz)
    local bx, by = proj(wx, wy, 0)
    bodies[#bodies+1] = {i=i, p=p, wx=wx, wy=wy, wz=wz, sx=sx, sy=sy,
                         sz=sz, k=k, bx=bx, by=by, rad=p.r * px_scale * k}
  end
  table.sort(bodies, function(a, b) return a.sz > b.sz end)   -- far to near

  -- one planet (drop line, rings, shaded sphere) ------------------------------
  local function draw_body(b)
    local p, r = b.p, b.rad

    if SHOW_DROPS and abs(b.sy - b.by) > 1.5 then
      cairo_set_line_width(cr, 1)
      rgba(cr, p.col, 0.4)
      local steps = max(2, floor(abs(b.sy - b.by) / 4))
      for s = 0, steps - 1, 2 do
        local t1, t2 = s / steps, (s + 1) / steps
        cairo_move_to(cr, b.bx + (b.sx - b.bx)*t1, b.by + (b.sy - b.by)*t1)
        cairo_line_to(cr, b.bx + (b.sx - b.bx)*t2, b.by + (b.sy - b.by)*t2)
      end
      cairo_stroke(cr)
      rgba(cr, p.col, 0.55)
      cairo_arc(cr, b.bx, b.by, 1.6, 0, 2*pi); cairo_fill(cr)
    end

    -- Saturn's rings: true 3D circles in the ring plane
    local ring_pts
    if p.ring then
      local Om, In = RING_NODE * D2R, RING_INCL * D2R
      local ux, uy = cos(Om), sin(Om)
      local vx, vy, vz = -sin(Om)*cos(In), cos(Om)*cos(In), sin(In)
      local wr = p.r / 250                   -- sphere radius in world units
      ring_pts = {}
      for _, f in ipairs({1.45, 1.7, 1.95, 2.2}) do
        local pts = {}
        for kk = 0, 71 do
          local ph = kk / 72 * 2 * pi
          local c, s = cos(ph) * wr * f, sin(ph) * wr * f
          local sx, sy, sz = proj(b.wx + c*ux + s*vx, b.wy + c*uy + s*vy, b.wz + s*vz)
          pts[#pts+1] = {sx, sy, sz}
        end
        ring_pts[#ring_pts+1] = pts
      end
      cairo_set_line_width(cr, 1.3)
      for j, pts in ipairs(ring_pts) do
        rgba(cr, p.col, j == 3 and 0.35 or 0.6)      -- a darker band, like Cassini's gap
        stroke_layer(cr, pts, true, b.sz, true)       -- the half behind the planet
      end
    end

    -- sphere lit from the Sun
    local lx, ly, lz = -b.wx, -b.wy, -b.wz
    local ll = sqrt(lx*lx + ly*ly + lz*lz)
    local lr, lu, lf = dir(lx/ll, ly/ll, lz/ll)      -- lf > 0: lit side faces us
    local sl = sqrt(lr*lr + lu*lu)
    local dx, dy = 0, -1
    if sl > 1e-4 then dx, dy = lr / sl, -lu / sl end
    local off = r * (1 - lf) * 0.95
    local hx, hy = b.sx + dx*off, b.sy + dy*off
    local c = p.col
    glow(cr, b.sx, b.sy, r * 2.6, c, 0.18)
    local g = cairo_pattern_create_radial(hx, hy, 0, hx, hy, r * 1.35)
    cairo_pattern_add_color_stop_rgba(g, 0,    min(1, c[1]*1.25+0.1), min(1, c[2]*1.25+0.1), min(1, c[3]*1.25+0.1), 1)
    cairo_pattern_add_color_stop_rgba(g, 0.45, c[1], c[2], c[3], 1)
    cairo_pattern_add_color_stop_rgba(g, 0.95, c[1]*0.12, c[2]*0.12, c[3]*0.14, 1)
    cairo_pattern_add_color_stop_rgba(g, 1,    c[1]*0.08, c[2]*0.08, c[3]*0.10, 1)
    cairo_set_source(cr, g)
    cairo_arc(cr, b.sx, b.sy, r, 0, 2*pi); cairo_fill(cr)
    cairo_pattern_destroy(g)
    if p.atmo then
      cairo_set_line_width(cr, 1)
      rgba(cr, {0.55, 0.8, 1}, 0.35)
      cairo_arc(cr, b.sx, b.sy, r + 0.6, 0, 2*pi); cairo_stroke(cr)
    end

    if ring_pts then
      cairo_set_line_width(cr, 1.3)
      for j, pts in ipairs(ring_pts) do
        rgba(cr, p.col, j == 3 and 0.35 or 0.65)
        stroke_layer(cr, pts, false, b.sz, true)      -- the half in front
      end
    end

    labels[#labels+1] = {b.sx, b.sy, r, p.name, b.k}
  end

  -- one depth layer (back = beyond the Sun) -----------------------------------
  local function draw_layer(back)
    if SHOW_ZODIAC then
      cairo_set_line_width(cr, 1)
      rgba(cr, FG, back and 0.16 or 0.3)
      stroke_layer(cr, ring_in,  back, D, true)
      stroke_layer(cr, ring_out, back, D, true)
      for j, a in ipairs(ring_in) do
        if (a[3] > D) == back then
          local d = (j - 1) * 5
          local b2 = ring_out[j]
          local t = (d % 30 == 0) and 1 or ((d % 10 == 0) and 0.28 or 0.16)
          rgba(cr, FG, (back and 0.14 or 0.26) + (d % 30 == 0 and 0.08 or 0))
          cairo_move_to(cr, a[1], a[2])
          cairo_line_to(cr, a[1] + (b2[1]-a[1])*t, a[2] + (b2[2]-a[2])*t)
          cairo_stroke(cr)
        end
      end
      for s = 0, 11 do
        local d = (s*30 + 15) * D2R
        local rm = (R1 + R2) / 2
        local gx, gy, gz, gk = proj(rm*cos(d), rm*sin(d), 0)
        if (gz > D) == back then
          local fs = 12 * px_scale * gk
          font(cr, FONT, fs)
          rgba(cr, FG, back and 0.4 or 0.65)
          text(cr, gx - fs*0.45, gy + fs*0.38, ZODIAC[s+1])
        end
      end
    end

    for i, p in ipairs(PLANETS) do
      rgba(cr, p.col, back and 0.13 or 0.3)
      cairo_set_line_width(cr, 1)
      stroke_layer(cr, orbits[i], back, D, true)
    end

    for _, b in ipairs(bodies) do
      if (b.sz > D) == back then draw_body(b) end
    end
  end

  draw_layer(true)

  -- the Sun --------------------------------------------------------------------
  local sx, sy = proj(0, 0, 0)
  local sr = 12 * px_scale
  glow(cr, sx, sy, sr * 4.5, {1.0, 0.7, 0.25}, 0.22)
  glow(cr, sx, sy, sr * 2.2, {1.0, 0.82, 0.4}, 0.5)
  local g = cairo_pattern_create_radial(sx - sr*0.3, sy - sr*0.3, 0, sx, sy, sr)
  cairo_pattern_add_color_stop_rgba(g, 0, 1, 1, 0.92, 1)
  cairo_pattern_add_color_stop_rgba(g, 0.7, 1, 0.88, 0.5, 1)
  cairo_pattern_add_color_stop_rgba(g, 1, 1, 0.7, 0.3, 1)
  cairo_set_source(cr, g)
  cairo_arc(cr, sx, sy, sr, 0, 2*pi); cairo_fill(cr)
  cairo_pattern_destroy(g)

  draw_layer(false)

  -- labels (on top of everything) ---------------------------------------------
  if SHOW_LABELS then
    -- try four spots around each planet; take the first that doesn't collide
    local boxes = {}
    local function hits(x, y, w, h)
      if x < 2 or x + w > W - 2 or y < 2 or y + h > SCENE_H then return true end
      for _, b in ipairs(boxes) do
        if x < b[1] + b[3] and b[1] < x + w and y < b[2] + b[4] and b[2] < y + h then
          return true
        end
      end
      return false
    end
    for _, l in ipairs(labels) do               -- planet discs block labels too
      boxes[#boxes+1] = {l[1] - l[3], l[2] - l[3], 2*l[3], 2*l[3]}
    end
    table.sort(labels, function(a, b) return a[5] > b[5] end)   -- nearest first
    for _, l in ipairs(labels) do
      local fs = min(12, 9.5 * (0.6 + 0.4 * l[5]))
      font(cr, FONT, fs)
      local w, h, x, y, r = text_width(cr, l[4]), fs, l[1], l[2], l[3]
      local spots = {{x + r + 4, y - r - 1 - h}, {x + r + 4, y + r + 1},
                     {x - r - 4 - w, y - r - 1 - h}, {x - r - 4 - w, y + r + 1},
                     {x - w/2, y - r - 3 - h}, {x - w/2, y + r + 3}}
      local pick = spots[1]
      for _, sp in ipairs(spots) do
        if not hits(sp[1], sp[2], w, h) then pick = sp; break end
      end
      boxes[#boxes+1] = {pick[1], pick[2], w, h}
      rgba(cr, FG, 0.8)
      text(cr, pick[1], pick[2] + h * 0.8, l[4])
    end
  end

  -- data table -----------------------------------------------------------------
  if SHOW_TABLE then
    local y0 = SCENE_H + 14
    local ts = floor((jd - 2440587.5) * 86400)
    font(cr, FONT, 13, true); rgba(cr, FG, 0.95)
    text(cr, 12, y0, 'Solar System')
    font(cr, FONT, 11); rgba(cr, FG, 0.6)
    text(cr, 120, y0, os.date('%a %d %b %Y  %H:%M', ts) ..
         (WARP_DAYS > 0 and '  (warp)' or ''))
    if INCL_EXAG ~= 1 then
      local note = string.format('heights ×%g', INCL_EXAG)
      rgba(cr, FG, 0.4)
      text(cr, W - 12 - text_width(cr, note), y0, note)
    end

    font(cr, MONO, 11)
    local cols = {12, 92, 158, 218, 306, 378, 460}
    local hdr  = {'Planet', 'Lon λ', 'Lat β', 'Sign', 'Sun AU', 'Earth AU', 'Light'}
    rgba(cr, FG, 0.45)
    for c = 1, #hdr do text(cr, cols[c], y0 + 22, hdr[c]) end

    for i, p in ipairs(PLANETS) do
      local q, y = pos[i], y0 + 22 + i * 17
      rgba(cr, p.col, 1)
      cairo_arc(cr, cols[1] + 3, y - 4, 3, 0, 2*pi); cairo_fill(cr)
      rgba(cr, FG, 0.9)
      text(cr, cols[1] + 12, y, p.name)
      text(cr, cols[2], y, string.format('%6.2f°', q.lon))
      text(cr, cols[3], y, string.format('%+5.2f°', abs(q.lat) < 0.005 and 0 or q.lat))
      text(cr, cols[4], y, sign_str(q.lon))
      text(cr, cols[5], y, string.format('%6.3f', q.r))
      if p.name == 'Earth' then
        rgba(cr, FG, 0.4)
        text(cr, cols[6], y, '     —'); text(cr, cols[7], y, '    —')
      else
        local lm = q.de * 8.3168                -- light-minutes per AU
        text(cr, cols[6], y, string.format('%7.3f', q.de))
        text(cr, cols[7], y, lm < 60 and string.format('%4.1f m', lm)
                                     or  string.format('%4.1f h', lm / 60))
      end
    end
  end
end

---------------------------------------------------------------- conky hook
function conky_orrery3d_main()
  if conky_window == nil then return end
  local cs = cairo_xlib_surface_create(conky_window.display, conky_window.drawable,
                                       conky_window.visual,
                                       conky_window.width, conky_window.height)
  local cr = cairo_create(cs)

    -- Paint a 100% opaque dark background (Alpha = 1.0)
    cairo_set_source_rgba(cr, 0.04, 0.05, 0.09, 1.0)
    cairo_rectangle(cr, 0, 0, conky_window.width, conky_window.height)
    cairo_fill(cr)

  if tonumber(conky_parse('${updates}')) > 1 then
    draw(cr, conky_window.width)
  end
  cairo_destroy(cr)
  cairo_surface_destroy(cs)
end
