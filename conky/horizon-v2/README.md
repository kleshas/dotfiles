# Horizon — sun and moon over the arc of the Earth (Conky)

By day the sun travels the arc from the rising side to the setting side; after
sunset the moon does, drawn with its real illuminated fraction and the real
tilt of its bright limb. The Earth fades from the day view to city lights
through twilight.

## Install

    sudo apt install conky-all          # needs a conky built with Lua + Cairo
    mkdir -p ~/.config/conky
    unzip conky-horizon.zip -d ~/.config/conky/      # gives ~/.config/conky/horizon/
    conky -c ~/.config/conky/horizon/conky.conf

Then open `horizon.lua` and set `lat` and `lon` at the top (east is positive,
so the Americas have a negative longitude). The other switches are there too:
size, sky dome, stars, 12/24h clock, the daytime moon, the data panel, direction
of travel.

If you install somewhere else, change the `lua_load` path in `conky.conf`.

## How the motion works

The position on the arc is the body's real hour angle: it touches the left end
of the arc at the moment it rises, is at the top when it is highest in your sky,
and reaches the right end as it sets (mirrored in the southern hemisphere).
By day the moon is drawn pale whenever it is above your horizon and more than
about 10 degrees from the sun (closer than that it is lost in the glare).

Everything is computed in the script, no internet needed: the sun from the
VSOP87 planetary theory, the moon from the full Meeus/ELP series (`data.lua`
holds the coefficients).

## The figures at the bottom

**Sun**

- Altitude and compass direction, countdown to sunset/sunrise, daylight today
  and the change since yesterday, solar noon.
- Blue hour (sun 4 to 6 degrees below the horizon) and golden hour (from 4
  below to 6 above), morning and evening.
- Fully dark: from astronomical dusk to astronomical dawn (sun 18 degrees
  down). Says "not tonight" in high-latitude summers.
- Shadow of a 1 m pole on level ground.
- Constellation the sun is really in (IAU boundaries, so it differs from the
  astrological sign and includes Ophiuchus).

**Moon**

- Altitude and direction as seen from the surface, percent lit, age, distance.
- Constellation (the moon can stray outside the classic twelve).
- When it is highest in your sky, and how high.
- Next full and new moon. The full moon is flagged as a supermoon when it is
  closer than `supermoon_km` (362,500 km by default; there is no official
  definition).
- Next perigee (closest) and apogee (farthest).
- Next lunar and solar eclipse **visible from your latitude/longitude**, with
  the local time of the best moment and how much is covered. Lunar eclipses
  count only when the moon enters the Earth's dark shadow while it is above
  your horizon (faint penumbral eclipses are skipped). Weather not included.

Last line: the next solstice or equinox.

Accuracy against a reference ephemeris: rise, set, twilight and golden-hour
times within about 5 seconds (real horizons and air add more than that); full
and new moon within a minute or two; perigee/apogee within about 20 minutes
and 10 km; eclipse peak within a minute and 1% of coverage. Eclipse dates far
in the future drift a little because the Earth's rotation cannot be predicted
exactly.

Turn the panel off with `show_data = false` (and set `minimum_height = 384`
in `conky.conf`).

## Preview another moment

    HORIZON_TIME=$(date -d "2026-10-22 22:30" +%s) conky -c ~/.config/conky/horizon/conky.conf

## Re-centre the globe on your part of the world

The Earth picture is centred on North America. To feature another place:

    python3 tools/render_images.py --tex DIR --out images --lat 48 --lon 10

`DIR` holds the source maps (file names are listed at the top of the script).

## Images

Earth: NASA Blue Marble and Black Marble (public domain). Moon: lunar map from
the three.js examples. Sun: generated.

## Data

`data.lua`: lunar terms from Meeus, *Astronomical Algorithms* ch. 47, and
VSOP87D Earth terms, both as laid out in the MIT-licensed `astronomia` package;
constellation map sampled from the IAU boundaries.
