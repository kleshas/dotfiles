dofile('/home/bhava/.dotfiles/orrery-galaxy/orrery.lua')
dofile('/home/bhava/.dotfiles/horizon-v2/horizon.lua')

function conky_combined_pre()
    if conky_window == nil then return end
    if conky_horizon then
        conky_horizon()
    end
end

function conky_combined_post()
    if conky_orrery_main then
        conky_orrery_main()
    end
end
