local is_sway = os.getenv("SWAYSOCK") ~= nil

local base_config = {
    -- Core behavior & sampling
    background = false,
    cpu_avg_samples = 2,
    diskio_avg_samples = 10,
    double_buffer = true,
    if_up_strictness = 'address',
    net_avg_samples = 2,
    no_buffers = true,
    temperature_unit = 'celsius',
    text_buffer_size = 2048,
    update_interval = 1,
    imlib_cache_size = 0,

    -- Typography & formatting
    font = 'Liberation Mono:size=10',
    extra_newline = false,
    format_human_readable = true,
    max_text_width = 0,
    max_user_text = 16384,
    short_units = true,
    top_name_width = 15,
    top_name_verbose = false,
    uppercase = false,
    use_spacer = 'none',

    -- Borders, bars, gauges & graphs
    border_outer_margin = 1,
    border_width = 2,
    default_bar_width = 250,
    default_bar_height = 10,
    default_gauge_height = 25,
    default_gauge_width = 40,
    default_graph_height = 40,
    default_graph_width = 153,
    default_shade_color = '#000000',
    default_outline_color = '#000000',
    draw_borders = false,
    draw_graph_borders = true,
    draw_shades = false,
    draw_outline = false,
    stippled_borders = 0,

    -- X11 / XWayland backend (works on both Sway XWayland and native X11)
    out_to_x = true,
    out_to_wayland = false,
    own_window = true,
    own_window_type = is_sway and 'normal' or 'desktop',
    own_window_class = 'Conky',
    use_xft = true,
    xftalpha = 1,
    border_width = 0,
    border_outer_margin = 0,
}

return function(overrides)
    local cfg = {}
    for k, v in pairs(base_config) do cfg[k] = v end
    for k, v in pairs(overrides or {}) do cfg[k] = v end
    return cfg
end
