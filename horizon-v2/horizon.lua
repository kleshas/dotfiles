--[[ horizon.lua — sun and moon travelling over the arc of the Earth, for Conky.

  Day:   the sun rides the arc from the rising side to the setting side.
  Night: the moon does the same, drawn with its real illuminated fraction and
         the real tilt of its bright limb for your latitude.

  Positions are computed here (no network needed) — good to a fraction of a
  degree, i.e. rise/set times within a couple of minutes.

  conky.conf needs:
      lua_load = '/path/to/horizon.lua',
      lua_draw_hook_pre = 'horizon',
]]

------------------------------------------------------------------ settings --
local cfg = {
  -- Your position in decimal degrees. North and EAST are positive, so the
  -- Americas have a negative longitude. Two decimals is all the accuracy that
  -- matters: 0.01 degree is about 1 km, or 2 seconds of rise/set time.
  lat = 48.428611,
  lon = -123.3656,

  scale = 1.0,            -- overall size; the design size is 680 x 664 px (680 x 384 without the data panel)
  x = 0, y = 0,           -- offset inside the conky window

  show_sky   = true,      -- soft sky dome behind the arc (blue by day, navy by night)
  show_stars = true,
  show_path  = true,      -- dotted line along the arc
  show_text  = true,      -- rise/set times and phase
  clock_24h  = true,
  show_data  = true,      -- the sun / moon figures at the bottom
  supermoon_km = 362500,  -- a full moon closer than this is flagged as a supermoon
  moon_in_daylight = true,-- pale daytime moon whenever it is up and far enough from the sun to be seen
  direction  = 'auto',    -- 'auto': left-to-right in the northern hemisphere, right-to-left in the southern
                          -- or force 'ltr' / 'rtl'
  font = 'Liberation Mono',
}
------------------------------------------------------------------------------

require 'cairo'
pcall(require, 'cairo_xlib')   -- separate module in conky >= 1.19

local rad, deg = math.rad, math.deg
local sin, cos, tan = math.sin, math.cos, math.tan
local asin, acos, sqrt, floor, pi = math.asin, math.acos, math.sqrt, math.floor, math.pi
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

local BASE = debug.getinfo(1, 'S').source:match('^@(.*/)') or './'
local DIR = BASE .. 'images/'
local DATA = dofile(BASE .. 'data.lua')   -- lunar series and constellation map

-- design geometry (pixels at scale 1)
local W, H   = 680, 664
local CX, HY = 340, 350      -- centre of the Earth / horizon line
local R_EARTH, R_ARC = 205, 272
local R_SUN, R_MOON  = 21, 23

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function wrap360(a) return a % 360 end
local function wrap180(a) a = a % 360; if a > 180 then a = a - 360 end; return a end
local function sind(a) return sin(rad(a)) end
local function cosd(a) return cos(rad(a)) end

---------------------------------------------------------------- astronomy --
-- Sun: VSOP87 planetary theory, truncated (about 1 arc-second).
-- Moon: the full Meeus ch. 47 series (about 10 arc-seconds, a few km in distance).
-- That is precise enough to predict eclipses for your own spot on the Earth.
local AU, R_EARTH_KM, R_MOON_KM, R_SUN_KM = 149597870.7, 6378.137, 1738.09, 696000

local function days2000(t) return t / 86400 + 2440587.5 - 2451545.0 end

-- TT - UT in seconds: the Earth's rotation is not a perfect clock
local function delta_t(t)
  local y = 2000 + days2000(t) / 365.25
  if y < 2020 then return 63.83 + 0.2785 * (y - 2000) end
  return 69.2
end
local function century(t) return (days2000(t) + delta_t(t) / 86400) / 36525 end

local function ecl2equ(lam, beta, T)
  local eps = rad(23.4392911 - 0.0130042 * T)
  local l, b = rad(lam), rad(beta)
  local ra = atan2(sin(l) * cos(eps) - tan(b) * sin(eps), cos(l))
  local dec = asin(sin(b) * cos(eps) + cos(b) * sin(eps) * sin(l))
  return ra, dec
end

-- Sun: ra, dec (radians), ecliptic longitude (deg), distance (AU)
local sun_memo = {}
local function sun_pos(t)
  if sun_memo.t == t then return sun_memo[1], sun_memo[2], sun_memo[3], sun_memo[4] end
  local T = century(t)
  local tau = T / 10
  local function series(tab)
    local sum, p = 0, 1
    for _, terms in ipairs(tab) do
      local x = 0
      for _, r in ipairs(terms) do x = x + r[1] * cos(r[2] + r[3] * tau) end
      sum, p = sum + x * p, p * tau
    end
    return sum
  end
  local E = DATA.earth
  local R = series(E.R)
  -- the sun is opposite the Earth; then light-time (aberration) and the FK5 frame
  local lam = wrap360(deg(series(E.L)) + 180 - 0.0056916 / R - 0.0000251)
  local beta = -deg(series(E.B))
  local ra, dec = ecl2equ(lam, beta, T)
  sun_memo.t, sun_memo[1], sun_memo[2], sun_memo[3], sun_memo[4] = t, ra, dec, lam, R
  return ra, dec, lam, R
end

-- Moon (geocentric): ra, dec (radians), ecliptic longitude (deg),
-- horizontal parallax (deg), ecliptic latitude (deg), distance (km)
local moon_memo = {}
local function moon_pos(t)
  local m = moon_memo
  if m.t == t then return m[1], m[2], m[3], m[4], m[5], m[6] end
  local T = century(t)
  local Lp = 218.3164477 + 481267.88123421 * T - 0.0015786 * T * T
  local D  = rad(297.8501921 + 445267.1114034 * T - 0.0018819 * T * T)
  local M  = rad(357.5291092 + 35999.0502909 * T - 0.0001536 * T * T)
  local Mp = rad(134.9633964 + 477198.8675055 * T + 0.0087414 * T * T)
  local F  = rad(93.2720950 + 483202.0175233 * T - 0.0036539 * T * T)
  local A1, A2, A3 = 119.75 + 131.849 * T, 53.09 + 479264.290 * T, 313.45 + 481266.484 * T
  local E = 1 - 0.002516 * T - 0.0000074 * T * T
  local sl = 3958 * sind(A1) + 1962 * sin(rad(Lp) - F) + 318 * sind(A2)
  local sr = 0
  local sb = -2235 * sind(Lp) + 382 * sind(A3) + 175 * sin(rad(A1) - F) + 175 * sin(rad(A1) + F)
      + 127 * sin(rad(Lp) - Mp) - 115 * sin(rad(Lp) + Mp)
  for _, r in ipairs(DATA.ta) do
    local a = D * r[1] + M * r[2] + Mp * r[3] + F * r[4]
    local e = (r[2] == 0) and 1 or ((r[2] == 1 or r[2] == -1) and E or E * E)
    sl = sl + r[5] * e * sin(a)
    sr = sr + r[6] * e * cos(a)
  end
  for _, r in ipairs(DATA.tb) do
    local e = (r[2] == 0) and 1 or ((r[2] == 1 or r[2] == -1) and E or E * E)
    sb = sb + r[5] * e * sin(D * r[1] + M * r[2] + Mp * r[3] + F * r[4])
  end
  local lam, beta, dist = wrap360(Lp + sl * 1e-6), sb * 1e-6, 385000.56 + sr * 1e-3
  local ra, dec = ecl2equ(lam, beta, T)
  m.t, m[1], m[2], m[3], m[4], m[5], m[6] = t, ra, dec, lam, deg(asin(R_EARTH_KM / dist)), beta, dist
  return m[1], m[2], m[3], m[4], m[5], m[6]
end

local function moon_distance(t) return (select(6, moon_pos(t))) end

local function sidereal(t) return 280.46061837 + 360.98564736629 * days2000(t) + cfg.lon end

-- Local view of a body: hour angle H (deg, -180..180), altitude (deg, geocentric),
-- H0 = hour angle at which it crosses altitude h0 (deg; nil if it never does),
-- always = true if it never goes below h0, azimuth (deg from north through east).
local function view(t, ra, dec, h0)
  local Hd = wrap180(sidereal(t) - deg(ra))
  local phi = rad(cfg.lat)
  local alt = deg(asin(sin(phi) * sin(dec) + cos(phi) * cos(dec) * cosd(Hd)))
  local c = (sind(h0) - sin(phi) * sin(dec)) / (cos(phi) * cos(dec))
  local H0, always
  if c <= -1 then always = true elseif c < 1 then H0 = deg(acos(c)) end
  local az = wrap360(deg(atan2(sind(Hd), cosd(Hd) * sin(phi) - tan(dec) * cos(phi))) + 180)
  return Hd, alt, H0, always, az
end

local function sun_view(t, h0)
  local ra, dec = sun_pos(t)
  return view(t, ra, dec, h0 or -0.833)
end
-- the same, for the moment the sun's centre is at altitude h
local function sun_at(h) return function(t) return sun_view(t, h) end end

local function moon_view(t)
  local ra, dec, _, par = moon_pos(t)
  local Hd, alt, H0, always, az = view(t, ra, dec, 0.7275 * par - 0.5667)   -- parallax, refraction, semi-diameter
  return Hd, alt, H0, always, az, par
end

-- Time of the next crossing (dir = 1) or the previous one (dir = -1).
-- which = 'rise' or 'set'.  rate = hour-angle speed in deg/day.
local function crossing(viewfn, t0, which, dir, rate)
  local Hd, _, H0 = viewfn(t0)
  if not H0 then return nil end
  local target = (which == 'set') and H0 or -H0
  local dH = wrap360(target - Hd)
  if dir < 0 then dH = dH - 360 end
  local t = t0 + dH / rate * 86400
  for _ = 1, 6 do
    Hd, _, H0 = viewfn(t)
    if not H0 then return nil end
    target = (which == 'set') and H0 or -H0
    t = t + wrap180(target - Hd) / rate * 86400
  end
  return t
end

local SUN_RATE, MOON_RATE = 360.0, 347.81

-- Moon phase: illuminated fraction k, phase angle i (rad), elongation in
-- ecliptic longitude (deg, 0 new .. 180 full .. 360), the tilt of the bright
-- limb measured anticlockwise from "straight up" as you see it (rad), and the
-- angle between sun and moon (deg).
local function moon_phase(t)
  local sra, sdec, slam, sdist = sun_pos(t)
  local mra, mdec, mlam, _, _, Dm = moon_pos(t)
  local cpsi = sin(sdec) * sin(mdec) + cos(sdec) * cos(mdec) * cos(sra - mra)
  local psi = acos(clamp(cpsi, -1, 1))
  local Rs = sdist * AU
  local i = atan2(Rs * sin(psi), Dm - Rs * cos(psi))
  local k = (1 + cos(i)) / 2
  local chi = atan2(cos(sdec) * sin(sra - mra),
                    sin(sdec) * cos(mdec) - cos(sdec) * sin(mdec) * cos(sra - mra))
  local Hd = view(t, mra, mdec, 0)
  local phi = rad(cfg.lat)
  local q = atan2(sind(Hd), tan(phi) * cos(mdec) - sin(mdec) * cosd(Hd))
  return k, i, wrap360(mlam - slam), chi - q, deg(psi)
end

-- nearest moment the body is at its highest
local function transit(viewfn, t0, rate)
  local t = t0
  for _ = 1, 5 do local Hd = viewfn(t); t = t - Hd / rate * 86400 end
  return t
end

-- next (dir = 1) or previous (dir = -1) time the moon is 'target' degrees from
-- the sun in longitude: 0 = new, 180 = full
local function phase_time(t0, target, dir)
  local function elong(t)
    local _, _, sl = sun_pos(t)
    local _, _, ml = moon_pos(t)
    return wrap360(ml - sl)
  end
  local d = wrap360(target - elong(t0))
  if dir < 0 then d = d - 360 end
  local t = t0 + d / 12.1907 * 86400
  for _ = 1, 5 do t = t + wrap180(target - elong(t)) / 12.1907 * 86400 end
  return t
end

local SEASONS = { [0] = 'March equinox', 'June solstice', 'September equinox', 'December solstice' }
local function next_season(t0)
  local _, _, lam = sun_pos(t0)
  local n = (floor(lam / 90) + 1) % 4
  local t = t0 + wrap360(n * 90 - lam) / 0.98565 * 86400
  for _ = 1, 4 do
    _, _, lam = sun_pos(t)
    t = t + wrap180(n * 90 - lam) / 0.98565 * 86400
  end
  return t, SEASONS[n]
end

local function phase_name(elong)
  if elong < 6 or elong > 354 then return 'New Moon'
  elseif elong < 84 then return 'Waxing Crescent'
  elseif elong <= 96 then return 'First Quarter'
  elseif elong < 174 then return 'Waxing Gibbous'
  elseif elong <= 186 then return 'Full Moon'
  elseif elong < 264 then return 'Waning Gibbous'
  elseif elong <= 276 then return 'Last Quarter'
  else return 'Waning Crescent' end
end

-- Constellation (real IAU boundaries, so Ophiuchus is one of them and the moon
-- can stray into Orion, Cetus, Sextans...) for an ecliptic position of date.
local zodiac
local function constellation(t, lam, beta)
  if not zodiac then
    zodiac = {}
    for b, runs in pairs(DATA.zodiac) do
      local row = {}
      for lon, ab in runs:gmatch('([%d.]+)=(%a+)') do row[#row + 1] = { tonumber(lon), ab } end
      zodiac[b] = row
    end
  end
  lam = wrap360(lam - 1.396971 * century(t))          -- precession back to the J2000 grid
  local row = zodiac[clamp(floor(beta * 2 + 0.5) / 2, -8, 8)]
  local ab = row[1][2]
  for _, r in ipairs(row) do if r[1] <= lam then ab = r[2] else break end end
  return DATA.names[ab] or ab
end

-- Next perigee and apogee: returns t_perigee, km, t_apogee, km
local function apsides(t0)
  local step = 4 * 3600
  local function refine(a, b, sign)       -- ternary search for the extremum
    for _ = 1, 40 do
      local m1, m2 = a + (b - a) / 3, b - (b - a) / 3
      if sign * moon_distance(m1) < sign * moon_distance(m2) then b = m2 else a = m1 end
    end
    return (a + b) / 2
  end
  local tp, ta
  local d0, d1 = moon_distance(t0), moon_distance(t0 + step)
  for i = 2, 400 do
    local d2 = moon_distance(t0 + i * step)
    if not tp and d1 < d0 and d1 <= d2 then tp = refine(t0 + (i - 2) * step, t0 + i * step, 1) end
    if not ta and d1 > d0 and d1 >= d2 then ta = refine(t0 + (i - 2) * step, t0 + i * step, -1) end
    if tp and ta then break end
    d0, d1 = d1, d2
  end
  return tp, tp and moon_distance(tp), ta, ta and moon_distance(ta)
end

-- Sun and moon as seen from your spot on the surface (not the Earth's centre):
-- angle between them, their apparent radii, and the sun's altitude. Degrees.
local function topocentric(t)
  local sra, sdec, _, sR = sun_pos(t)
  local mra, mdec, _, _, _, md = moon_pos(t)
  local lst, phi = rad(sidereal(t)), rad(cfg.lat)
  local u = math.atan(0.99664719 * tan(phi))
  local rc, rs = cos(u) * R_EARTH_KM, 0.99664719 * sin(u) * R_EARTH_KM
  local ox, oy, oz = rc * cos(lst), rc * sin(lst), rs
  local sd = sR * AU
  local sx, sy, sz = sd * cos(sdec) * cos(sra) - ox, sd * cos(sdec) * sin(sra) - oy, sd * sin(sdec) - oz
  local mx, my, mz = md * cos(mdec) * cos(mra) - ox, md * cos(mdec) * sin(mra) - oy, md * sin(mdec) - oz
  local sn, mn = sqrt(sx * sx + sy * sy + sz * sz), sqrt(mx * mx + my * my + mz * mz)
  local sep = deg(acos(clamp((sx * mx + sy * my + sz * mz) / (sn * mn), -1, 1)))
  local alt = deg(asin((sx * cos(phi) * cos(lst) + sy * cos(phi) * sin(lst) + sz * sin(phi)) / sn))
  return sep, deg(asin(R_SUN_KM / sn)), deg(asin(R_MOON_KM / mn)), alt
end

-- Is the new moon at tn a solar eclipse from here?  Returns nil or
-- { t = moment of greatest eclipse while the sun is up, mag = fraction of the
--   sun's diameter covered, kind = 'partial' | 'annular' | 'total' }
local function solar_eclipse_at(tn)
  local _, _, _, _, beta = moon_pos(tn)
  if math.abs(beta) > 1.6 then return nil end
  local best, bt
  local function try(t)
    local _, salt = sun_view(t)
    if salt < -1.5 then return end
    local sep, ss, ms, alt = topocentric(t)
    if alt < -0.3 then return end
    local mag = (ss + ms - sep) / (2 * ss)
    if mag > 0 and (not best or mag > best) then best, bt = mag, t end
  end
  for t = tn - 4 * 3600, tn + 4 * 3600, 180 do try(t) end
  if not best then return nil end
  for t = bt - 180, bt + 180, 10 do try(t) end
  if best < 0.005 then return nil end                 -- a graze too small to trust or notice
  local sep, ss, ms = topocentric(bt)
  local kind = 'partial'
  if sep < math.abs(ms - ss) then kind = (ms > ss) and 'total' or 'annular' end
  return { t = bt, mag = best, kind = kind }
end

-- Is the full moon at tf a lunar eclipse you can see?  The moon has to be in
-- the Earth's dark shadow (umbra) while it is above your horizon.
local function lunar_eclipse_at(tf)
  local _, _, _, _, beta = moon_pos(tf)
  if math.abs(beta) > 1.2 then return nil end
  local best, bt
  for t = tf - 3.5 * 3600, tf + 3.5 * 3600, 120 do
    local _, _, _, sR = sun_pos(t)
    local _, _, _, par = moon_pos(t)
    local _, _, _, _, psi = moon_phase(t)
    local sm = 0.2725076 * par
    local umbra = 1.02 * (0.99834 * par - 0.26657 / sR + 0.002443 / sR)
    local mag = (umbra + sm - (180 - psi)) / (2 * sm)
    if mag > 0 and (not best or mag > best) then
      local _, malt = moon_view(t)
      if malt - par * cosd(malt) > 0 then best, bt = mag, t end
    end
  end
  if not best or best < 0.005 then return nil end
  return { t = bt, mag = best, kind = (best >= 1) and 'total' or 'partial' }
end

-- Walk forward new moon by new moon (or full moon by full moon) until one of
-- them is an eclipse here.
local function next_eclipse(t0, target, test, max_months)
  local ts = phase_time(t0 - 5 * 3600, target, 1)
  for _ = 1, max_months do
    local e = test(ts)
    if e and e.t > t0 - 3 * 3600 then return e end
    ts = phase_time(ts + 25 * 86400, target, 1)
  end
  return nil
end

------------------------------------------------------------------- drawing --
local img = {}
local function image(name)
  if img[name] == nil then
    local s = cairo_image_surface_create_from_png(DIR .. name)
    if cairo_surface_status(s) ~= 0 then
      print('horizon.lua: cannot load ' .. DIR .. name)
      cairo_surface_destroy(s)
      img[name] = false
    else
      img[name] = { s = s, w = cairo_image_surface_get_width(s), h = cairo_image_surface_get_height(s) }
    end
  end
  return img[name]
end

-- paint image centred on (x, y), scaled, rotated, with alpha
local function put(cr, im, x, y, scale, alpha, rot)
  if not im then return end
  cairo_save(cr)
  cairo_translate(cr, x, y)
  if rot then cairo_rotate(cr, rot) end
  cairo_scale(cr, scale, scale)
  cairo_set_source_surface(cr, im.s, -im.w / 2, -im.h / 2)
  cairo_paint_with_alpha(cr, alpha or 1)
  cairo_restore(cr)
end

local function mix(a, b, f) return a + (b - a) * f end

local function radial(cr, x, y, r0, r1, stops)
  local p = cairo_pattern_create_radial(x, y, r0, x, y, r1)
  for _, s in ipairs(stops) do cairo_pattern_add_color_stop_rgba(p, s[1], s[2], s[3], s[4], s[5]) end
  cairo_set_source(cr, p)
  cairo_pattern_destroy(p)
end

-- position on the arc for progress f (0 = rising, 0.5 = highest, 1 = setting)
local function arc_xy(f)
  local rtl = cfg.direction == 'rtl' or (cfg.direction ~= 'ltr' and cfg.lat < 0)
  if rtl then f = 1 - f end
  local a = pi * f
  return CX - R_ARC * cos(a), HY - R_ARC * sin(a)
end

-- progress along the arc from the hour angle; nil when the body is well below
local function progress(Hd, H0, always)
  local f
  if always then f = (Hd + 180) / 360
  elseif H0 then f = (Hd + H0) / (2 * H0)
  else return nil end
  if f < -0.12 or f > 1.12 then return nil end
  return f
end

local stars
local function make_stars()
  stars = {}
  local seed = 20261
  local function rnd() seed = (seed * 16807) % 2147483647; return seed / 2147483647 end
  local n = 0
  while n < 150 do
    local x, y = rnd() * W, rnd() * HY
    local d = sqrt((x - CX) ^ 2 + (y - HY) ^ 2)
    if d > R_EARTH + 8 and d < R_ARC + 62 then
      n = n + 1
      stars[n] = { x, y, 0.35 + rnd() ^ 3 * 1.1, 0.35 + rnd() * 0.65, rnd() * 6.28, 0.3 + rnd() }
    end
  end
end

local function draw_sky(cr, night, sunalt, t)
  local Ro = R_ARC + 66
  if cfg.show_sky then
    -- day blue -> navy, with a little warmth around sunrise and sunset
    local warm = clamp(1 - math.abs(sunalt + 2) / 9, 0, 1)
    local r = mix(mix(0.36, 0.03, night), 0.95, warm * 0.45)
    local g = mix(mix(0.62, 0.05, night), 0.55, warm * 0.40)
    local b = mix(mix(0.95, 0.14, night), 0.45, warm * 0.30)
    local a = mix(0.55, 0.80, night)
    cairo_save(cr)
    cairo_rectangle(cr, 0, 0, W, HY)
    cairo_clip(cr)
    radial(cr, CX, HY, R_EARTH * 0.9, Ro, {
      { 0.00, mix(r, 1, 0.25), mix(g, 1, 0.25), mix(b, 1, 0.20), a },
      { 0.45, r, g, b, a * 0.85 },
      { 0.85, r, g, b, a * 0.30 },
      { 1.00, r, g, b, 0 } })
    cairo_arc(cr, CX, HY, Ro, pi, 2 * pi)
    cairo_fill(cr)
    cairo_restore(cr)
  end
  if cfg.show_stars and night > 0.05 then
    if not stars then make_stars() end
    for _, s in ipairs(stars) do
      local d = sqrt((s[1] - CX) ^ 2 + (s[2] - HY) ^ 2)
      local edge = clamp((Ro - 8 - d) / 40, 0, 1)
      local tw = 0.75 + 0.25 * sin(t * s[6] + s[5])
      cairo_set_source_rgba(cr, 1, 1, 1, s[4] * tw * night * edge)
      cairo_arc(cr, s[1], s[2], s[3], 0, 2 * pi)
      cairo_fill(cr)
    end
  end
end

local function draw_path(cr, night)
  if not cfg.show_path then return end
  cairo_save(cr)
  cairo_set_source_rgba(cr, 1, 1, 1, mix(0.38, 0.22, night))
  cairo_set_line_width(cr, 1.3)
  cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND)
  cairo_set_dash(cr, { 0.1, 7 }, 2, 0)
  cairo_arc(cr, CX, HY, R_ARC, pi, 2 * pi)
  cairo_stroke(cr)
  cairo_restore(cr)
end

local function draw_sun(cr, f, alt)
  local x, y = arc_xy(f)
  local low = clamp(1 - alt / 10, 0, 1)            -- warm glow near the horizon
  if low > 0 then
    radial(cr, x, y, R_SUN * 0.8, R_SUN * 3.2, {
      { 0, 1.0, 0.45, 0.12, 0.55 * low }, { 0.4, 1.0, 0.40, 0.10, 0.22 * low }, { 1, 1.0, 0.35, 0.1, 0 } })
    cairo_arc(cr, x, y, R_SUN * 3.2, 0, 2 * pi)
    cairo_fill(cr)
  end
  put(cr, image('sun.png'), x, y, R_SUN / 62, 1)
  if low > 0 then                                   -- redden the disc itself
    cairo_set_source_rgba(cr, 1.0, 0.42, 0.10, 0.42 * low)
    cairo_arc(cr, x, y, R_SUN, 0, 2 * pi)
    cairo_fill(cr)
  end
end

local function draw_moon(cr, f, alpha, t, night)
  local im = image('moon.png')
  if not im or alpha <= 0.01 then return end
  local x, y = arc_xy(f)
  local k, i, elong, zen = moon_phase(t)
  local r = R_MOON
  -- screen angle of the bright limb: 'zen' is anticlockwise from straight up
  local a = atan2(-cos(zen), -sin(zen))
  local waxing = elong < 180

  -- glow, stronger the fuller the moon
  radial(cr, x, y, r * 0.9, r * 3.2, {
    { 0, 0.80, 0.86, 1.0, 0.34 * k * alpha * night }, { 0.35, 0.75, 0.82, 1.0, 0.12 * k * alpha * night }, { 1, 0.7, 0.8, 1.0, 0 } })
  cairo_arc(cr, x, y, r * 3.2, 0, 2 * pi)
  cairo_fill(cr)

  cairo_save(cr)
  cairo_rectangle(cr, x - r - 3, y - r - 3, 2 * r + 6, 2 * r + 6)
  cairo_clip(cr)
  cairo_push_group(cr)
  -- the lit limb is the right-hand side of the picture when waxing, the left when waning
  put(cr, im, x, y, r / 150, 1, waxing and a or (a + pi))
  -- wipe out the unlit part, leaving a trace of earthshine at night
  cairo_translate(cr, x, y)
  cairo_rotate(cr, a)
  cairo_set_operator(cr, CAIRO_OPERATOR_DEST_OUT)
  local n, ro, ci = 40, r + 2, cos(i)
  cairo_move_to(cr, 0, -ro)
  for j = 1, n do local u = pi * j / n; cairo_line_to(cr, -ro * sin(u), -ro * cos(u)) end
  for j = 0, n do local u = pi * j / n; cairo_line_to(cr, -ci * r * sin(u), r * cos(u)) end
  cairo_close_path(cr)
  cairo_set_source_rgba(cr, 0, 0, 0, mix(1.0, 0.90, night))
  cairo_fill(cr)
  cairo_pop_group_to_source(cr)
  cairo_paint_with_alpha(cr, alpha)
  cairo_restore(cr)
  return k, elong
end

local function text(cr, s, x, y, size, align, alpha)
  cairo_set_font_size(cr, size)
  local te = cairo_text_extents_t:create()
  tolua.takeownership(te)
  cairo_text_extents(cr, s, te)
  if align == 'c' then x = x - te.width / 2 - te.x_bearing
  elseif align == 'r' then x = x - te.width - te.x_bearing end
  cairo_set_source_rgba(cr, 0, 0, 0, 0.55 * alpha)
  cairo_move_to(cr, x + 1, y + 1)
  cairo_show_text(cr, s)
  cairo_set_source_rgba(cr, 1, 1, 1, alpha)
  cairo_move_to(cr, x, y)
  cairo_show_text(cr, s)
end

local function clock(t)
  if not t then return '--:--' end
  if cfg.clock_24h then return os.date('%H:%M', floor(t + 0.5)) end
  return (os.date('%I:%M %p', floor(t + 0.5)):gsub('^0', ''))
end

-- rise/set times change slowly: refresh once a minute
local cache = { at = 0 }
local function times(t, sun_up, moon_up)
  if math.abs(t - cache.at) > 60 or cache.sun_up ~= sun_up or cache.moon_up ~= moon_up then
    cache.at, cache.sun_up, cache.moon_up = t, sun_up, moon_up
    cache.sunrise  = crossing(sun_view, t, 'rise', sun_up and -1 or 1, SUN_RATE)
    cache.sunset   = crossing(sun_view, t, 'set', sun_up and 1 or -1, SUN_RATE)
    cache.moonrise = crossing(moon_view, t, 'rise', moon_up and -1 or 1, MOON_RATE)
    cache.moonset  = crossing(moon_view, t, 'set', 1, MOON_RATE)
    if cache.moonset and cache.moonrise and cache.moonset < cache.moonrise then
      cache.moonset = crossing(moon_view, cache.moonrise + 600, 'set', 1, MOON_RATE)
    end
    -- today's daylight, measured around the nearest solar noon
    local noon = transit(sun_view, t, SUN_RATE)
    local function daylight(n)
      local r = crossing(sun_view, n, 'rise', -1, SUN_RATE)
      local s = crossing(sun_view, n, 'set', 1, SUN_RATE)
      if r and s then return s - r end
      local _, _, _, always = sun_view(n)
      return always and 86400 or 0
    end
    cache.noon = noon
    cache.daylen = daylight(noon)
    cache.daydiff = cache.daylen - daylight(noon - 86400)
    -- golden hour: sun between +6 and -4 degrees; blue hour: -4 to -6
    local function am(h) return crossing(sun_at(h), noon, 'rise', -1, SUN_RATE) end
    local function pm(h) return crossing(sun_at(h), noon, 'set', 1, SUN_RATE) end
    cache.blue_am   = { am(-6), am(-4) }
    cache.golden_am = { am(-4), am(6) }
    cache.golden_pm = { pm(6), pm(-4) }
    cache.blue_pm   = { pm(-4), pm(-6) }
    -- fully dark: sun more than 18 degrees down. Before dawn, show the night we are in.
    local dawn = am(-18)
    if dawn and t < dawn then
      cache.dark = { crossing(sun_at(-18), transit(sun_view, noon - 86400, SUN_RATE), 'set', 1, SUN_RATE), dawn }
    else
      cache.dark = { pm(-18), crossing(sun_at(-18), transit(sun_view, noon + 86400, SUN_RATE), 'rise', -1, SUN_RATE) }
    end
    -- when the moon is highest: this pass if it is up, the next one if not
    local mt = transit(moon_view, t, MOON_RATE)
    if not moon_up and mt < t then mt = transit(moon_view, mt + 24.84 * 3600, MOON_RATE) end
    local _, mta, _, _, _, mtp = moon_view(mt)
    cache.moon_high, cache.moon_high_alt = mt, mta - mtp * cosd(mta)
    cache.full = phase_time(t, 180, 1)
    cache.super = moon_distance(cache.full) < cfg.supermoon_km
    cache.new = phase_time(t, 0, 1)
    cache.age = (t - phase_time(t, 0, -1)) / 86400
    cache.season_t, cache.season = next_season(t)
  end
  -- the rare events take longer to work out: refresh them only when one has passed
  local s = cache.slow
  if not s or t > s.expires or t < s.made - 60 then
    s = { made = t }
    s.perigee, s.perigee_km, s.apogee, s.apogee_km = apsides(t)
    s.lunar = next_eclipse(t, 180, lunar_eclipse_at, 150)
    s.solar = next_eclipse(t, 0, solar_eclipse_at, 600)
    s.expires = math.min(s.perigee or t + 86400, s.apogee or t + 86400,
                         s.lunar and s.lunar.t + 3 * 3600 or t + 86400, s.solar and s.solar.t + 3 * 3600 or t + 86400)
    if s.expires <= t then s.expires = t + 600 end
    cache.slow = s
  end
  return cache
end

local function dur(sec)
  local m = floor(math.abs(sec) / 60 + 0.5)
  return string.format('%dh %02dm', floor(m / 60), m % 60)
end

local function compass(az)
  local names = { 'N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW' }
  return names[floor(az / 22.5 + 0.5) % 16 + 1]
end

local function altaz(alt, az)
  local a = floor(alt + 0.5)
  return string.format('%s%d° / %d° %s', a < 0 and '−' or '', math.abs(a), floor(az + 0.5) % 360, compass(az))
end

local function thousands(n)
  local s = tostring(floor(n + 0.5))
  local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse()
  return (out:gsub('^,', ''))
end

local function day(t) return (os.date('%a %d %b', floor(t)):gsub(' 0', ' ')) end
local function date(t) return (os.date('%d %b %Y', floor(t)):gsub('^0', '')) end

local function span(p)
  if not (p[1] and p[2]) then return '—' end
  return clock(p[1]) .. ' – ' .. clock(p[2])
end

local function eclipse(e)
  if not e then return 'none in the coming decades' end
  local what = e.kind
  if what == 'partial' then what = string.format('partial %d%%', math.max(1, floor(e.mag * 100 + 0.5))) end
  return date(e.t) .. ' ' .. clock(e.t) .. ' · ' .. what
end

local function km(d) return thousands(floor(d / 10 + 0.5) * 10) .. ' km' end

local function draw_data(cr, t, c, d)
  local y0 = HY + 54
  local s = c.slow
  -- shadow of a 1 m pole, using the sun's apparent (refracted) altitude
  local shadow = '—'
  if d.salt > 0.2 then
    local app = d.salt + 1.02 / tan(rad(d.salt + 10.3 / (d.salt + 5.11))) / 60
    local len = 1 / tan(rad(app))
    shadow = len > 99 and 'over 99 m' or string.format('%.2f m', len)
  end
  local dark = (c.dark[1] and c.dark[2]) and span(c.dark) or 'not tonight'
  local apsis = {
    { 'Next perigee', s.perigee and (day(s.perigee) .. ' · ' .. km(s.perigee_km)) or '—', s.perigee or 0 },
    { 'Next apogee', s.apogee and (day(s.apogee) .. ' · ' .. km(s.apogee_km)) or '—', s.apogee or 0 } }
  if apsis[2][3] < apsis[1][3] then apsis[1], apsis[2] = apsis[2], apsis[1] end
  local cols = {
    { 30, 326, 'SUN', {
      { 'Altitude / direction', altaz(d.salt, d.saz) },
      { d.sun_up and 'Sunset in' or 'Sunrise in',
        (d.sun_up and c.sunset or c.sunrise) and dur((d.sun_up and c.sunset or c.sunrise) - t) or '—' },
      { 'Daylight today', string.format('%s  (%s%dm %02ds)', dur(c.daylen), c.daydiff < 0 and '−' or '+',
          floor(floor(math.abs(c.daydiff) + 0.5) / 60), floor(math.abs(c.daydiff) + 0.5) % 60) },
      { 'Solar noon', clock(c.noon) },
      { 'Morning blue hour', span(c.blue_am) },
      { 'Morning golden hour', span(c.golden_am) },
      { 'Evening golden hour', span(c.golden_pm) },
      { 'Evening blue hour', span(c.blue_pm) },
      { 'Fully dark', dark },
      { 'Shadow of a 1 m pole', shadow },
      { 'Constellation', constellation(t, d.slam, 0) } } },
    { 354, 650, 'MOON', {
      { 'Altitude / direction', altaz(d.malt, d.maz) },
      { 'Lit / age', string.format('%d%%  /  %.1f days', floor(d.k * 100 + 0.5), c.age) },
      { 'Distance', km(d.dist) },
      { 'Constellation', constellation(t, d.mlam, d.mbeta) },
      { c.moon_high < t and 'Was highest' or 'Highest',
        string.format('%s · %d° up', clock(c.moon_high), floor(c.moon_high_alt + 0.5)) },
      { c.super and 'Next full (supermoon)' or 'Next full moon', day(c.full) .. ' ' .. clock(c.full) },
      { 'Next new moon', day(c.new) .. ' ' .. clock(c.new) },
      apsis[1], apsis[2],
      { 'Lunar eclipse', eclipse(s.lunar) },
      { 'Solar eclipse', eclipse(s.solar) } } },
  }
  for _, col in ipairs(cols) do
    local x0, x1 = col[1], col[2]
    text(cr, col[3], x0, y0, 10.5, 'l', 0.6)
    cairo_set_source_rgba(cr, 1, 1, 1, 0.22)
    cairo_rectangle(cr, x0, y0 + 6, x1 - x0, 1)
    cairo_fill(cr)
    for i, row in ipairs(col[4]) do
      local y = y0 + 6 + i * 19
      text(cr, row[1], x0, y, 12, 'l', 0.62)
      text(cr, row[2], x1, y, 12, 'r', 0.96)
    end
  end
  local function noon_of(x) local d = os.date('*t', floor(x)); return os.time({ year = d.year, month = d.month, day = d.day, hour = 12 }) end
  local days = floor((noon_of(c.season_t) - noon_of(t)) / 86400 + 0.5)       -- calendar days
  local when = days <= 0 and 'today' or (days == 1 and 'tomorrow' or string.format('in %d days', days))
  text(cr, c.season .. ' ' .. when .. '  ·  ' .. day(c.season_t), CX, y0 + 6 + 12 * 19 + 8, 12, 'c', 0.7)
end

local function draw(cr, t)
  local sH, salt, sH0, salways, saz = sun_view(t)
  local mH, malt, mH0, malways, maz, mpar = moon_view(t)
  local sf = progress(sH, sH0, salways)
  local mf = progress(mH, mH0, malways)
  local sun_up = sf ~= nil and sf >= 0 and sf <= 1
  local moon_up = mf ~= nil and mf >= 0 and mf <= 1
  local night = clamp(-salt / 7, 0, 1)             -- 0 by day, 1 once twilight has faded

  draw_sky(cr, night, salt, t)
  draw_path(cr, night)

  -- sun and moon slide behind the horizon line
  cairo_save(cr)
  cairo_rectangle(cr, 0, 0, W, HY)
  cairo_clip(cr)
  local k, _, elong, _, sep = moon_phase(t)
  if mf then
    -- by day the moon is pale, and lost in the glare when it is close to the sun
    local by_day = cfg.moon_in_daylight and 0.85 * clamp((sep - 10) / 15, 0, 1) or 0
    draw_moon(cr, mf, mix(by_day, 1, clamp(-salt / 5, 0, 1)), t, night)
  end
  if sf then draw_sun(cr, sf, salt) end
  cairo_restore(cr)

  -- the Earth: day picture, with the night picture faded in over it
  local s = R_EARTH / 400
  local day, ngt = image('earth_day.png'), image('earth_night.png')
  if day and night < 1 then put(cr, day, CX, HY - day.h * s / 2, s, 1) end
  if ngt and night > 0 then put(cr, ngt, CX, HY - ngt.h * s / 2, s, night) end

  if cfg.show_text then
    cairo_select_font_face(cr, cfg.font, CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL)
    local c = times(t, sun_up, moon_up)
    local rtl = cfg.direction == 'rtl' or (cfg.direction ~= 'ltr' and cfg.lat < 0)
    local lx, rx, la, ra = CX - R_ARC, CX + R_ARC, 'c', 'c'
    if rtl then lx, rx = rx, lx end
    local ty = HY + 22
    if night < 0.5 then
      text(cr, 'Sunrise ' .. clock(c.sunrise), lx, ty, 12, la, 0.9)
      text(cr, 'Sunset ' .. clock(c.sunset), rx, ty, 12, ra, 0.9)
      text(cr, sun_up and string.format('Sun  %d° above the horizon', floor(salt + 0.5)) or 'Twilight',
           CX, ty, 13, 'c', 1)
    else
      text(cr, 'Moonrise ' .. clock(c.moonrise), lx, ty, 12, la, 0.9)
      text(cr, 'Moonset ' .. clock(c.moonset), rx, ty, 12, ra, 0.9)
      local label = string.format('%s  %d%%', phase_name(elong), floor(k * 100 + 0.5))
      if not moon_up then label = label .. '  (below the horizon)' end
      text(cr, label, CX, ty, 13, 'c', 1)
    end
    if cfg.show_data then
      local _, _, slam = sun_pos(t)
      local _, _, mlam, _, mbeta, dist = moon_pos(t)
      draw_data(cr, t, c, { salt = salt, saz = saz, sun_up = sun_up, maz = maz, k = k, dist = dist,
                            slam = slam, mlam = mlam, mbeta = mbeta,
                            malt = malt - mpar * cosd(malt) })   -- moon as seen from the surface
    end
  end
end

function conky_horizon()
  if conky_window == nil then return end
  local cs = cairo_xlib_surface_create(conky_window.display, conky_window.drawable,
                                       conky_window.visual, conky_window.width, conky_window.height)
  local cr = cairo_create(cs)

-- ADD THIS LINE to push the horizon down below the 720px orrery + gap
    cairo_translate(cr, 0, 736)

    -- (Your existing horizon drawing code continues below...)

  -- Force a solid opaque black background
cairo_set_source_rgba(cr, 0.0, 0.0, 0.0, 1.0)
cairo_paint(cr)

  cairo_translate(cr, cfg.x, cfg.y)
  cairo_scale(cr, cfg.scale, cfg.scale)
  -- HORIZON_TIME=<unix time> previews another moment (see README)
  local t = tonumber(os.getenv('HORIZON_TIME') or '') or os.time()
  local ok, err = pcall(draw, cr, t)
  if not ok then print('horizon.lua: ' .. tostring(err)) end
  cairo_destroy(cr)
  cairo_surface_destroy(cs)
end

-- exported for testing outside conky
return { cfg = cfg, sun_view = sun_view, moon_view = moon_view, moon_phase = moon_phase, sun_at = sun_at,
         crossing = crossing, phase_time = phase_time, moon_distance = moon_distance,
         next_season = next_season, transit = transit, sun_pos = sun_pos, moon_pos = moon_pos,
         phase_name = phase_name, constellation = constellation, apsides = apsides,
         topocentric = topocentric, next_eclipse = next_eclipse, solar_eclipse_at = solar_eclipse_at,
         lunar_eclipse_at = lunar_eclipse_at, times = times }
