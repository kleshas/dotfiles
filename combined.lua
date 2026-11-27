require 'cairo'

-- Load your existing scripts
dofile('/home/bhava/.dotfiles/orrery-galaxy/orrery.lua')
dofile('/home/bhava/.dotfiles/horizon-v2/horizon.lua')

-- Combined pre-draw hook (runs horizon shifted down)
function conky_combined_pre()
    if conky_window == nil then return end

    local cs = cairo_xlib_surface_create(
        conky_window.display,
        conky_window.drawable,
        conky_window.visual,
        conky_window.width,
        conky_window.height
    )
    local cr = cairo_create(cs)

    -- Shift the canvas down below the 720px orrery + 16px gap
    cairo_save(cr)
    cairo_translate(cr, 0, 736)

    -- Call horizon's original draw function
    if conky_horizon then
        conky_horizon()
    end

    cairo_restore(cr)
    cairo_destroy(cr)
    cairo_surface_destroy(cs)
end

-- Combined post-draw hook (runs orrery at the top)
function conky_combined_post()
    if conky_orrery_main then
        conky_orrery_main()
    end
end
