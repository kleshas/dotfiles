--[[
  orrery.lua — a live solar-system orrery for conky (Lua + Cairo)

  Planet positions are computed from JPL's approximate Keplerian elements
  (E.M. Standish, valid 1800–2050), so what you see is where the planets
  actually are right now, viewed from above the ecliptic's north pole.
  0° ecliptic longitude (the vernal equinox, ♈) points to the right and
  longitude increases counter-clockwise.
]]

require 'cairo'
pcall(require, 'cairo_xlib')   -- needed on newer conky builds, harmless otherwise

---------------------------------------------------------------- settings
local SCALE_MODE  = 'even'   -- 'even' : evenly spaced rings (everything readable)
                             -- 'sqrt' : true orbit shapes, distance sqrt-compressed
local DISC_SIZE   = 500      -- diameter of the orrery disc, px
local SHOW_ZODIAC = true     -- zodiac / ecliptic-longitude ring
local SHOW_TABLE  = true     -- data table under the disc
local SHOW_LABELS = true     -- planet names on the disc
local FONT        = 'DejaVu Sans'
local MONO        = 'DejaVu Sans Mono'
local WARP_DAYS   = 0        -- >0 animates: simulated days added per conky update
                             -- (try 2 with update_interval = 0.1)
local FG          = {0.85, 0.88, 0.95}

---------------------------------------------------------------- data
-- a (AU), e, I, L, long. of perihelion, long. of asc. node — each value
-- followed by its rate per Julian century. Angles in degrees. J2000 ecliptic.
local PLANETS = {
  {name='Mercury', col={0.75,0.73,0.70}, r=3.0, el={
     0.38709927, 0.00000037,  0.20563593, 0.00001906,  7.00497902,-0.00594749,
   252.25032350,149472.67411175, 77.45779628, 0.16047689, 48.33076593,-0.12534081}},
  {name='Venus',   col={0.96,0.86,0.58}, r=4.5, el={
     0.72333566, 0.00000390,  0.00677672,-0.00004107,  3.39467605,-0.00078890,
   181.97909950, 58517.81538729,131.60246718, 0.00268329, 76.67984255,-0.27769418}},
  {name='Earth',   col={0.35,0.62,1.00}, r=4.5, el={
     1.00000261, 0.00000562,  0.01671123,-0.00004392, -0.00001531,-0.01294668,
   100.46457166, 35999.37244981,102.93768193, 0.32327364,  0.0,        0.0}},
  {name='Mars',    col={0.93,0.42,0.26}, r=3.6, el={
     1.52371034, 0.00001847,  0.09339410, 0.00007882,  1.84969142,-0.00813131,
    -4.55343205, 19140.30268499,-23.94362959, 0.44441088, 49.55953891,-0.29257343}},
  {name='Jupiter', col={0.88,0.72,0.52}, r=8.0, el={
     5.20288700,-0.00011607,  0.04838624,-0.00013253,  1.30439695,-0.00183714,
    34.39644051,  3034.74612775, 14.72847983, 0.21252668,100.47390909, 0.20469106}},
  {name='Saturn',  col={0.92,0.82,0.58}, r=6.8, ring=true, el={
     9.53667594,-0.00125060,  0.05386179,-0.00050991,  2.48599187, 0.00193609,
    49.95424423,  1222.49362201, 92.59887831,-0.41897216,113.66242448,-0.28867794}},
  {name='Uranus',  col={0.58,0.87,0.92}, r=5.5, el={
    19.18916464,-0.00196176,  0.04725744,-0.00004397,  0.77263783,-0.00242939,
   313.23810451,   428.48202785,170.95427630, 0.40805281, 74.01692503, 0.04240589}},
  {name='Neptune', col={0.36,0.52,1.00}, r=5.5, el={
    30.06992276, 0.00026291,  0.00859048, 0.00005105,  1.77004347, 0.00035372,
   -55.12002969,   218.45945325, 44.96476227,-0.32241464,131.78422574,-0.00508664}},
}

local ZODIAC = {'♈','♉','♊','♋','♌','♍','♎','♏','♐','♑','♒','♓'}

---------------------------------------------------------------- orbital maths
local sin, cos, sqrt, floor, abs, pi = math.sin, math.cos, math.sqrt, math.floor, math.abs, math.pi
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

-- heliocentric ecliptic x, y (AU) for eccentric anomaly E
local function helio_xy(a, e, I, w, O, E)
  local xp = a * (cos(E) - e)
  local yp = a * sqrt(1 - e*e) * sin(E)
  local cw, sw, cO, sO, cI = cos(w), sin(w), cos(O), sin(O), cos(I)
  local x = (cw*cO - sw*sO*cI)*xp + (-sw*cO - cw*sO*cI)*yp
  local y = (cw*sO + sw*cO*cI)*xp + (-sw*sO + cw*cO*cI)*yp
  return x, y
end

-- positions of every planet at Julian Day jd (global so it can be tested)
function orrery_compute(jd)
  local T = (jd - 2451545.0) / 36525
  local out = {}
  for i, p in ipairs(PLANETS) do
    local a, e, I, w, O, M = orbit_params(p, T)
    local x, y = helio_xy(a, e, I, w, O, solve_kepler(M, e))
    out[i] = {x=x, y=y, r=sqrt(x*x + y*y), lon=(atan2(y, x) / D2R) % 360,
              a=a, e=e, I=I, w=w, O=O}
  end
  local earth = out[3]
  for _, q in ipairs(out) do
    q.de = sqrt((q.x-earth.x)^2 + (q.y-earth.y)^2)
  end
  return out
end

---------------------------------------------------------------- drawing helpers
local function rgba(cr, c, a) cairo_set_source_rgba(cr, c[1], c[2], c[3], a or 1) end

local function font(cr, face, size, bold)
  cairo_select_font_face(cr, face, CAIRO_FONT_SLANT_NORMAL,
                         bold and CAIRO_FONT_WEIGHT_BOLD or CAIRO_FONT_WEIGHT_NORMAL)
  cairo_set_font_size(cr, size)
end

local function text(cr, x, y, s) cairo_move_to(cr, x, y); cairo_show_text(cr, s) end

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
  local min = floor((d - deg) * 60 + 0.5)
  if min == 60 then deg, min = deg + 1, 0 end
  return string.format("%s %2d°%02d'", ZODIAC[s+1], deg, min)
end

---------------------------------------------------------------- main draw
local sim_offset = 0

local function draw(cr, W)
  local jd = os.time() / 86400 + 2440587.5 + sim_offset
  sim_offset = sim_offset + WARP_DAYS
  local pos = orrery_compute(jd)
  local T = (jd - 2451545.0) / 36525

  local cx, cy = W / 2, DISC_SIZE / 2 + 10
  local R      = DISC_SIZE / 2 - (SHOW_ZODIAC and 30 or 8)
  local n      = #PLANETS
  local inner  = R * 0.17

  local function radius_for(i, r_au)
    if SCALE_MODE == 'sqrt' then return R * sqrt(r_au / 30.6) end
    return inner + (i - 1) * (R - inner) / (n - 1)
  end
  local function to_screen(i, x, y)
    local rr, th = radius_for(i, sqrt(x*x + y*y)), atan2(y, x)
    return cx + rr*cos(th), cy - rr*sin(th)        -- screen y points down
  end

  -- zodiac ring ------------------------------------------------------------
  if SHOW_ZODIAC then
    local r1, r2 = R + 8, R + 28
    rgba(cr, FG, 0.25); cairo_set_line_width(cr, 1)
    cairo_arc(cr, cx, cy, r1, 0, 2*pi); cairo_stroke(cr)
    cairo_arc(cr, cx, cy, r2, 0, 2*pi); cairo_stroke(cr)
    for d = 0, 355, 5 do
      local t   = d * D2R
      local len = (d % 30 == 0) and (r2 - r1) or ((d % 10 == 0) and 5 or 3)
      rgba(cr, FG, (d % 30 == 0) and 0.35 or 0.22)
      cairo_move_to(cr, cx + r1*cos(t),         cy - r1*sin(t))
      cairo_line_to(cr, cx + (r1+len)*cos(t),   cy - (r1+len)*sin(t))
      cairo_stroke(cr)
    end
    font(cr, FONT, 12)
    for s = 0, 11 do
      local t = (s*30 + 15) * D2R
      local rm = (r1 + r2) / 2
      rgba(cr, FG, 0.55)
      text(cr, cx + rm*cos(t) - 6, cy - rm*sin(t) + 5, ZODIAC[s+1])
    end
  end

  -- orbits -----------------------------------------------------------------
  cairo_set_line_width(cr, 1)
  for i, p in ipairs(PLANETS) do
    local q = pos[i]
    rgba(cr, p.col, 0.22)
    for k = 0, 180 do
      local E = k / 180 * 2 * pi
      local sx, sy = to_screen(i, helio_xy(q.a, q.e, q.I, q.w, q.O, E))
      if k == 0 then cairo_move_to(cr, sx, sy) else cairo_line_to(cr, sx, sy) end
    end
    cairo_close_path(cr); cairo_stroke(cr)
  end

  -- the Sun ----------------------------------------------------------------
  local sun = {1.0, 0.82, 0.35}
  glow(cr, cx, cy, 30, sun, 0.45)
  glow(cr, cx, cy, 11, {1, 0.95, 0.75}, 1)

  -- planets ----------------------------------------------------------------
  for i, p in ipairs(PLANETS) do
    local q = pos[i]
    local px, py = to_screen(i, q.x, q.y)
    glow(cr, px, py, p.r * 3, p.col, 0.35)
    rgba(cr, p.col, 1)
    cairo_arc(cr, px, py, p.r, 0, 2*pi); cairo_fill(cr)
    if p.ring then
      cairo_save(cr)
      cairo_translate(cr, px, py); cairo_rotate(cr, -0.35); cairo_scale(cr, 1, 0.35)
      cairo_arc(cr, 0, 0, p.r * 1.9, 0, 2*pi)
      cairo_restore(cr)
      rgba(cr, p.col, 0.8); cairo_set_line_width(cr, 1.4); cairo_stroke(cr)
    end
    if SHOW_LABELS then
      font(cr, FONT, 10)
      rgba(cr, FG, 0.75)
      local ext = cairo_text_extents_t:create()
      if tolua then tolua.takeownership(ext) end   -- let Lua free it
      cairo_text_extents(cr, p.name, ext)
      local lx = px + p.r + 5
      if lx + ext.width > W - 4 then lx = px - p.r - 5 - ext.width end
      text(cr, lx, py - p.r - 2, p.name)
    end
  end

  -- data table -------------------------------------------------------------
  if SHOW_TABLE then
    local y0 = DISC_SIZE + 30
    local ts = floor((jd - 2440587.5) * 86400)
    font(cr, FONT, 13, true); rgba(cr, FG, 0.95)
    text(cr, 12, y0, 'Solar System')
    font(cr, FONT, 11); rgba(cr, FG, 0.6)
    text(cr, 120, y0, os.date('%a %d %b %Y  %H:%M', ts) ..
         (WARP_DAYS > 0 and '  (warp)' or ''))

    font(cr, MONO, 11)
    local cols = {12, 92, 170, 260, 340, 420}
    local hdr  = {'Planet', 'Helio λ', 'Sign', 'Sun AU', 'Earth AU', 'Light'}
    rgba(cr, FG, 0.45)
    for c = 1, #hdr do text(cr, cols[c], y0 + 22, hdr[c]) end

    for i, p in ipairs(PLANETS) do
      local q, y = pos[i], y0 + 22 + i * 17
      rgba(cr, p.col, 1)
      cairo_arc(cr, cols[1] + 3, y - 4, 3, 0, 2*pi); cairo_fill(cr)
      rgba(cr, FG, 0.9)
      text(cr, cols[1] + 12, y, p.name)
      text(cr, cols[2], y, string.format('%6.2f°', q.lon))
      text(cr, cols[3], y, sign_str(q.lon))
      text(cr, cols[4], y, string.format('%6.3f', q.r))
      if p.name == 'Earth' then
        rgba(cr, FG, 0.4)
        text(cr, cols[5], y, '     —'); text(cr, cols[6], y, '    —')
      else
        local lm = q.de * 8.3168                -- light-minutes per AU
        text(cr, cols[5], y, string.format('%7.3f', q.de))
        text(cr, cols[6], y, lm < 60 and string.format('%4.1f m', lm)
                                     or  string.format('%4.1f h', lm / 60))
      end
    end
  end
end

---------------------------------------------------------------- conky hook
function conky_orrery_main()
  if conky_window == nil then return end
  local updates = tonumber(conky_parse('${updates}')) or 0
  if updates < 1 then return end

  local cs = cairo_xlib_surface_create(conky_window.display, conky_window.drawable,
                                       conky_window.visual,
                                       conky_window.width, conky_window.height)
  local cr = cairo_create(cs)
  cairo_save(cr)
  local ok, err = pcall(draw, cr, conky_window.width)
  cairo_restore(cr)
  if not ok then
    print("orrery draw error: " .. tostring(err))
  end
  cairo_destroy(cr)
  cairo_surface_destroy(cs)
end
