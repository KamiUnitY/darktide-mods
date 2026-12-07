local mod = get_mod("kami_utilities")
local modding_tools = get_mod("modding_tools")

--------------------------
-- MOD SETTINGS CACHING --
--------------------------

mod.settings = {
    enable_benchmark_input = mod:get("enable_benchmark_input"),
    enable_debug_modding_tools = mod:get("enable_debug_modding_tools"),
}

mod.on_setting_changed = function(setting_id)
    mod.settings[setting_id] = mod:get(setting_id)
end

------------------------
-- ON ALL MODS LOADED --
------------------------

mod.on_all_mods_loaded = function()
    -- WATCHER
    -- modding_tools:watch("benchmark_input", mod, "benchmark_input")
end

-------------------------
-- MODDING TOOLS DEBUG --
-------------------------

local debug = {
    is_enabled = function(self)
        return mod.settings["enable_debug_modding_tools"] and modding_tools and modding_tools:is_enabled()
    end,
    print = function(self, text)
        pcall(function() modding_tools:console_print(text) end)
    end,
    print_mod = function(self, text)
        if self:is_enabled() then
            self:print(mod:localize("mod_name") .. ": " .. text)
        end
    end,
}

------------
-- CHEATS --
------------

mod:hook("PlayerUnitAbilityExtension", "consume_ability_usage_cost", function(func, self, ability_type, optional_usage_cost_override, optional_usage_cost_multiplier, optional_telemetry_ability_name)
    if self._player.viewport_name == "player1" then
        local target_cost, actual_consumption, remaining_resource = func(self, ability_type, optional_usage_cost_override, 0, optional_telemetry_ability_name)

        target_cost = self:get_ability_resource_cost_per_use(ability_type, optional_usage_cost_override)

        return target_cost, actual_consumption, remaining_resource
    end

    return func(self, ability_type, optional_usage_cost_override, optional_usage_cost_multiplier, optional_telemetry_ability_name)
end)

