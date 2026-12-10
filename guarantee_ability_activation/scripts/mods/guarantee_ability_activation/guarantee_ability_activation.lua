local mod = get_mod("guarantee_ability_activation")
local modding_tools = get_mod("modding_tools")

---------------
-- CONSTANTS --
---------------

local ALLOWED_CHARACTER_STATE = {
    dodging        = true,
    ledge_vaulting = true,
    lunging        = true,
    sliding        = true,
    sprinting      = true,
    stunned        = true,
    walking        = true,
    jumping        = true,
    falling        = true,
}

local ALLOWED_DASH_STATE = {
    sprinting = true,
    walking   = true,
}

local IS_UNASSIGNED_ABILITY = {
    [""] = true,
    dauntless_dummy_ability_resource_pool = true,
}

local IS_DASH_ABILITY = {
    zealot_targeted_dash                 = true,
    zealot_targeted_dash_improved        = true,
    zealot_targeted_dash_improved_double = true,
    ogryn_charge                         = true,
    ogryn_charge_increased_distance      = true,
    adamant_charge                       = true,
}

local IS_WEAPON_ABILITY = {
    zealot_relic                = true,
    psyker_force_field          = true,
    psyker_force_field_improved = true,
    psyker_force_field_dome     = true,
    adamant_area_buff_drone     = true,
    broker_ability_stimm_field  = true,
    cryptic_chordclaw           = true,
    dauntless_prayer            = true,
    dauntless_banner            = true,
    dauntless_buff_drone        = true,
    dauntless_holy_grenade      = true,
    dauntless_syringe           = true,
    dauntless_whip              = true,
}

local IS_IGNORED_WIELDED_ABILITY = {
    cryptic_chordclaw = true,
}

local IS_IGNORED_CAN_USE_ABILITY = {
    cryptic_chordclaw = true,
}

local IS_CANCEL_NORMAL_ABILITY = {
    zealot_relic      = true,
    cryptic_chordclaw = true,
}

local IS_CANCEL_SPRINT_ABILITY = {
    zealot_relic      = true,
}

local IS_MUST_HOLD_ABILITY = {
    cryptic_chordclaw = true,
    dauntless_whip    = true,
}

local IS_PSYKER_DISCHARGE_ABILITY = {
    psyker_discharge_shout          = true,
    psyker_discharge_shout_improved = true,
}

local INTERVAL_DO_PROMISE = 0.05

local ABILITY_PROMISE_DURATION = {
    cryptic_chordclaw = 0.65,
}

local ABILITY_PROMISE_COOLDOWN = {
    cryptic_chordclaw = 0.25,
}

local ABILITY_INPUT_MAP = {
    press = {
        combat_ability_pressed  = "combat_ability",
        grenade_ability_pressed = "grenade_ability",
    },
    release = {
        combat_ability_release  = "combat_ability",
        grenade_ability_release = "grenade_ability",
    },
    hold = {
        combat_ability_hold  = "combat_ability",
        grenade_ability_hold = "grenade_ability",
    },
}

local ABILITY_SLOT_MAP = {
    combat_ability  = "slot_combat_ability",
    grenade_ability = "slot_grenade_ability",
}

---------------
-- VARIABLES --
---------------

mod.promise_ability = false
local promised_type = nil

local last_do_promise = 0
local last_set_promise = 0
local ability_promise_expire = 0

local is_in_hub = false

local character_state = ""

local current_slot = ""

local wielded_ability = {
    combat_ability = {},
    grenade_ability = {},
}

local weapon_template_name = ""


---------------
-- UTILITIES --
---------------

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

local check_is_in_hub = function()
    local game_mode_manager = Managers.state.game_mode
    local game_mode_name = game_mode_manager and game_mode_manager:game_mode_name()
    return game_mode_name == "hub"
end

local time_now = function ()
    return Managers.time and Managers.time:time("main")
end

local elapsed = function(time)
    return time_now() - time
end

local has_enough_charges = function(ability_type)
    local unit = Managers.player:local_player(1).player_unit
    if unit then
        local ability_extension = ScriptUnit.extension(unit, "ability_system")
        local equipped_ability = ability_extension._equipped_abilities[ability_type]
        if not equipped_ability then
            return false
        end

        local uses_charges = ability_extension:uses_ability_charges(ability_type)

        if uses_charges then
            if ability_extension:max_ability_charges(ability_type) <= 0 then
                return true
            end

            local min_charges_usage_cost = equipped_ability and equipped_ability.min_charges_usage_cost or 1
            local target_ability_resource_pool = ability_extension:get_target_ability_resource_pool(ability_type)
            local has_enough_charges = ability_extension:has_enough_ability_charge_percentage(target_ability_resource_pool, min_charges_usage_cost)

            if not has_enough_charges then
                return false
            end
        else
            local ability_resource_cost_per_use = ability_extension:get_ability_resource_cost_per_use(ability_type)
            local target_ability_resource_pool = ability_extension:get_target_ability_resource_pool(ability_type)
            local remaining_ability_resource = ability_extension:remaining_ability_resource(target_ability_resource_pool)
            local has_enough_resource = ability_resource_cost_per_use <= remaining_ability_resource

            if not has_enough_resource then
                return false
            end
        end

        return true
    end
    return false
end

local can_use_ability = function(ability_type)
    local unit = Managers.player:local_player(1).player_unit
    if unit then
        local ability_extension = ScriptUnit.extension(unit, "ability_system")
        if wielded_ability[ability_type].is_ignored_can_use then
            return has_enough_charges(ability_type)
        end
        if ability_extension:can_use_ability(ability_type) then
            return true
        end
    end
    return false
end

local update_wielded_ability = function(ability_type, ability)
    local ability_name = ability and ability.name or ""

    if wielded_ability[ability_type].name ~= ability_name then
        wielded_ability[ability_type].last_pressed = 0
    end

    wielded_ability[ability_type].name = ability_name
    wielded_ability[ability_type].promise_duration = ABILITY_PROMISE_DURATION[ability_name] or 1
    wielded_ability[ability_type].promise_cooldown = ABILITY_PROMISE_COOLDOWN[ability_name] or 0
    wielded_ability[ability_type].is_dash = IS_DASH_ABILITY[ability_name]
    wielded_ability[ability_type].is_weapon = IS_WEAPON_ABILITY[ability_name]
    wielded_ability[ability_type].is_cancel_sprint = IS_CANCEL_SPRINT_ABILITY[ability_name]
    wielded_ability[ability_type].is_cancel_normal = IS_CANCEL_NORMAL_ABILITY[ability_name]
    wielded_ability[ability_type].is_must_hold = IS_MUST_HOLD_ABILITY[ability_name]
    wielded_ability[ability_type].is_psyker_discharge = IS_PSYKER_DISCHARGE_ABILITY[ability_name]
    wielded_ability[ability_type].is_ignored_wielded = IS_IGNORED_WIELDED_ABILITY[ability_name]
    wielded_ability[ability_type].is_ignored_can_use = IS_IGNORED_CAN_USE_ABILITY[ability_name]
    wielded_ability[ability_type].is_assigned = not IS_UNASSIGNED_ABILITY[ability_name]
    wielded_ability[ability_type].is_supported = ability and (
        ability_type == "combat_ability" or
        ability_type == "grenade_ability" and ability.resource_pool_override == "combat_ability"
    ) or false
    wielded_ability[ability_type].is_initialized = true
end

local is_supported_ability_type = function(ability_type)
    local _wielded_ability = wielded_ability[ability_type]
    return _wielded_ability and _wielded_ability.is_assigned and _wielded_ability.is_supported
end

local is_ability_already_wielded = function(ability_type)
    local _wielded_ability = wielded_ability[ability_type]
    return current_slot == ABILITY_SLOT_MAP[ability_type] and not _wielded_ability.is_ignored_wielded
end

local is_allowed_character_state = function(ability_type)
    local _wielded_ability = wielded_ability[ability_type]
    return ALLOWED_CHARACTER_STATE[character_state] or
        (_wielded_ability and _wielded_ability.is_psyker_discharge and character_state == "exploding")
end

--------------------------
-- MOD SETTINGS CACHING --
--------------------------

mod.settings = {
    enable_prevent_relic_cancel   = mod:get("enable_prevent_relic_cancel"),
    enable_prevent_relic_sprint   = mod:get("enable_prevent_relic_sprint"),
    enable_prevent_ability_aiming = mod:get("enable_prevent_ability_aiming"),
    enable_debug_modding_tools    = mod:get("enable_debug_modding_tools"),
}

mod.on_setting_changed = function(setting_id)
    mod.settings[setting_id] = mod:get(setting_id)
end

------------------------
-- ON ALL MODS LOADED --
------------------------

mod.on_all_mods_loaded = function()
    -- Update is_in_hub
    is_in_hub = check_is_in_hub()

    -- WATCHER
    -- modding_tools:watch("promise_ability",mod,"promise_ability")
    -- modding_tools:watch("character_state",mod,"character_state")
end

---------------------------
-- ON GAME STATE CHANGED --
---------------------------

mod.on_game_state_changed = function(status, state_name)
    -- Update is_in_hub
    is_in_hub = check_is_in_hub()
end

-----------------------
-- PROMISE FUNCTIONS --
-----------------------

local function setPromise(ability_type, from)
    local _wielded_ability = wielded_ability[ability_type]
    if not is_supported_ability_type(ability_type) then
        return
    end
    if not can_use_ability(ability_type) then
        return
    end
    if not is_allowed_character_state(ability_type) then
        return
    end
    if is_ability_already_wielded(ability_type) then
        if modding_tools then debug:print_mod("Ability already wielded") end
        return
    end
    if elapsed(last_set_promise) < _wielded_ability.promise_cooldown then
        if modding_tools then debug:print_mod("Promise on cooldown") end
        return
    end
    mod.promise_ability = true
    promised_type = ability_type
    last_set_promise = time_now()
    ability_promise_expire = last_set_promise + _wielded_ability.promise_duration
    if modding_tools then debug:print_mod("setPromiseFrom: " .. from) end
end

local function clearPromise(from)
    if mod.promise_ability then
        mod.promise_ability = false
        if modding_tools then debug:print_mod("clearPromiseFrom: " .. from) end
    end
    promised_type = nil
end

local function isPromised(t, ability_type)
    local promise = mod.promise_ability

    if promise then
        local _wielded_ability = wielded_ability[promised_type]
        if promised_type ~= ability_type then
            return false
        end
        if t > ability_promise_expire then
            clearPromise("PROMISE_TIMEOUT")
            return false
        end
        if t - last_do_promise < INTERVAL_DO_PROMISE then
            return false
        end
        if not can_use_ability(promised_type) then
            clearPromise("empty_ability_charges")
            return false
        end
        if _wielded_ability.is_dash then
            if not ALLOWED_DASH_STATE[character_state] then
                return false
            end
        end
        last_do_promise = t
        if modding_tools then debug:print_mod("Attempting to activate " .. promised_type .. " for you !!!") end
    end

    return promise
end

----------------
-- ON TRIGGER --
----------------

-- CLEAR PROMISE ON ENTER OR EXIT GAMEPLAY

mod:hook_safe("GameplayStateRun", "on_enter", function(...)
    clearPromise("ENTER_GAMEPLAY")
end)

mod:hook_safe("GameplayStateRun", "on_exit", function(...)
    clearPromise("EXIT_GAMEPLAY")
end)

-- CLEAR PROMISE ON ABILITY USED

mod:hook_safe("PlayerUnitAbilityExtension", "consume_ability_usage_cost", function(self, ability_type, ...)
    if self._player.viewport_name == "player1" then
        if ability_type == promised_type then
            clearPromise("consume_ability_usage_cost")
            if modding_tools then debug:print_mod("Game has successfully initiated the execution of consume_ability_usage_cost") end
        end
    end
end)

-- CONSTATNS FOR HANDLE PROMISE ON HOLDING ABILITY

local AIM_CANCEL_NORMAL      = "hold_input_released"
local AIM_CANCEL_WITH_SPRINT = "started_sprint"
local AIM_RELASE             = "new_interrupting_action"

local IS_AIM_CANCEL = {
    [AIM_CANCEL_NORMAL]      = true,
    [AIM_CANCEL_WITH_SPRINT] = true,
}

local PREVENT_CANCEL_DURATION = 0.25

-- HANDLE PROMISE ON START HOLDING ABILITY

mod:hook_safe("ActionBase", "start", function(self, action_settings, t, time_scale, action_start_params)
    if self._player.viewport_name == "player1" then
        if mod.promise_ability and self._ability_type == promised_type then
            if not wielded_ability[self._ability_type].is_weapon then
                clearPromise("ability_base_start")
                if modding_tools then debug:print_mod("Game has successfully initiated the execution of ActionAbilityBase:Start") end  
            end
        end
    end
end)

-- CLEAR PROMISE ON SKITARIIA PRECISION STANCE TOGGLE

mod:hook_safe("ActionPrecisionStanceToggle", "start", function(self, action_settings, t, time_scale, action_start_params)
    if self._player.viewport_name == "player1" then
        clearPromise("ActionPrecisionStanceToggle")
    end
end)

-- HANDLE PROMISE ON FINISH HOLDING ABILITY

mod:hook_safe("ActionBase", "finish", function(self, reason, data, t, time_in_action)
    if self._player.viewport_name == "player1" then
        local action_settings = self._action_settings
        if is_supported_ability_type(self._ability_type) then
            local _wielded_ability = wielded_ability[self._ability_type]
            if IS_AIM_CANCEL[reason] then
                if action_settings.start_input then
                    if reason == AIM_CANCEL_WITH_SPRINT and not _wielded_ability.is_cancel_sprint then
                        setPromise(self._ability_type, "AIM_CANCEL_WITH_SPRINT")
                        return
                    end
                    if elapsed(_wielded_ability.last_pressed) <= PREVENT_CANCEL_DURATION and not _wielded_ability.is_cancel_normal then
                        setPromise(self._ability_type, "AIM_CANCEL_NORMAL")
                        return
                    end
                end
                if modding_tools then debug:print_mod("Player pressed AIM_CANCEL by " .. reason) end
            end
        end
    end
end)

-- SET PROMISE ON ABILITY FAILING TO CHANGE CHARACTER STATE

mod:hook("ActionCharacterStateChange", "finish", function(func, self, reason, data, t, time_in_action)
    if self._player.viewport_name == "player1" then
        local action_settings = self._action_settings
        if is_supported_ability_type(self._ability_type) then
            local current_state = self._character_sate_component.state_name
            local wanted_state = self._wanted_state_name
            local is_in_wanted_state = current_state == wanted_state

            local ability_interrupted_reasons = action_settings.ability_interrupted_reasons
            local should_use_charge = (not ability_interrupted_reasons or not ability_interrupted_reasons[reason]) and is_in_wanted_state
			local consume_ability_usage_cost = action_settings.consume_ability_usage_cost

            if not (consume_ability_usage_cost and should_use_charge) then
                setPromise(self._ability_type, "state_change_failed")
            end
        end
    end
    func(self, reason, data, t, time_in_action)
end)

-- UPDATE CHARACTER STATE VARIABLE AND CLEAR PROMISE ON UNALLOWED CHARACTER STATE

local function _on_character_state_change(self)
    character_state = self._state_current.name
    if mod.promise_ability and not is_allowed_character_state(promised_type) then
        clearPromise("UNALLOWED_CHARACTER_STATE")
    end
end

mod:hook_safe("CharacterStateMachine", "fixed_update", function(self, unit, dt, t, frame, ...)
    if character_state ~= "" then
        mod:hook_disable("CharacterStateMachine", "fixed_update")
    end
    if self._unit_data_extension._player.viewport_name == 'player1' then
        _on_character_state_change(self)
    end
end)

mod:hook_safe("CharacterStateMachine", "_change_state", function(self, unit, dt, t, next_state, ...)
    if self._unit_data_extension._player.viewport_name == 'player1' then
        _on_character_state_change(self)
    end
end)

mod:hook_safe("CharacterStateMachine", "server_correction_occurred", function(self, unit)
    if self._unit_data_extension._player.viewport_name == 'player1' then
        _on_character_state_change(self)
    end
end)

-- UPDATE WEAPON TEMPLATE VARIABLE & CLEAR PROMISE ON WIELDING ABILITY

local function _on_slot_wielded(self)
    local inventory_component = self._inventory_component
    local wielded_slot = inventory_component.wielded_slot

    current_slot = wielded_slot
    local slot_weapon = self._weapons[current_slot]
    weapon_template_name = (slot_weapon and slot_weapon.weapon_template and slot_weapon.weapon_template.name) or ""
    if current_slot == ABILITY_SLOT_MAP[promised_type] then
        clearPromise("on " .. current_slot)
    end
end

mod:hook_safe("PlayerUnitWeaponExtension", "fixed_update", function(self, unit, dt, t, fixed_frame)
    if current_slot ~= "" and weapon_template_name ~= "" then
        mod:hook_disable("PlayerUnitWeaponExtension", "fixed_update")
    end
    if self._player.viewport_name == "player1" then
        _on_slot_wielded(self)
    end
end)

mod:hook_safe("PlayerUnitWeaponExtension", "on_slot_wielded", function(self, slot_name, t, skip_wield_action)
    if self._player.viewport_name == "player1" then
        _on_slot_wielded(self)
    end
end)

mod:hook_safe("PlayerUnitWeaponExtension", "server_correction_occurred", function(self, unit)
    if self._player.viewport_name == "player1" then
        _on_slot_wielded(self)
    end
end)

-- UPDATE CHARACTER ABILITY VARIABLE

local _on_ability_equip = function (self)
    local _equipped_abilities = self._equipped_abilities
    if _equipped_abilities then
        local equipped_combat_ability = _equipped_abilities.combat_ability
        local equipped_grenade_ability = _equipped_abilities.grenade_ability

        update_wielded_ability("combat_ability", equipped_combat_ability)
        update_wielded_ability("grenade_ability", equipped_grenade_ability)

        if mod.promise_ability and not is_supported_ability_type(promised_type) then
            clearPromise("ability_changed")
        end
    end
end

mod:hook_safe("PlayerUnitAbilityExtension", "fixed_update", function(self, unit, dt, t, fixed_frame)
    if wielded_ability.combat_ability.is_initialized and wielded_ability.grenade_ability.is_initialized then
        mod:hook_disable("PlayerUnitAbilityExtension", "fixed_update")
    end
    if self._player.viewport_name == "player1" then
        _on_ability_equip(self)
    end
end)

mod:hook_safe("PlayerUnitAbilityExtension", "_equip_ability", function(self, ability_type, ability, fixed_t, from_server_correction)
    if self._player.viewport_name == "player1" then
        _on_ability_equip(self)
    end
end)

--------------------
-- ON EVERY FRAME --
--------------------

----------------
-- INPUT HOOK --
----------------

local _input_hook = function(func, self, action_name)
    local out = func(self, action_name)
    local pressed = (out == true) or (type(out) == "number" and out > 0)

    if is_in_hub then
        return out
    end

    local press_ability_type = ABILITY_INPUT_MAP.press[action_name]
    if press_ability_type and is_supported_ability_type(press_ability_type) then
        local _wielded_ability = wielded_ability[press_ability_type]
        if pressed then
            _wielded_ability.last_pressed = self._last_time
            if mod.settings["enable_prevent_relic_cancel"] and _wielded_ability.name == "zealot_relic" and current_slot == ABILITY_SLOT_MAP[press_ability_type] then
                return false
            end
            if _wielded_ability.is_dash and character_state == "lunging" then
                return false
            end
            setPromise(press_ability_type, "pressed")
            if modding_tools then debug:print_mod("Player pressed " .. action_name) end
        end
        return out or isPromised(self._last_time, press_ability_type)
    end

    local release_ability_type = ABILITY_INPUT_MAP.release[action_name]
    if release_ability_type and is_supported_ability_type(release_ability_type) then
        if pressed then
            local _wielded_ability = wielded_ability[release_ability_type]
            if _wielded_ability.is_psyker_discharge and character_state == "exploding" then
                setPromise(release_ability_type, "exploding")
            end
            if modding_tools then debug:print_mod("Player pressed " .. action_name) end
        end
        return out
    end

    local hold_ability_type = ABILITY_INPUT_MAP.hold[action_name]
    if hold_ability_type and is_supported_ability_type(hold_ability_type) then
        if pressed then
            local _wielded_ability = wielded_ability[hold_ability_type]
            if mod.settings["enable_prevent_ability_aiming"] and not _wielded_ability.is_must_hold then
                return false
            end
        end
        return out
    end

    if action_name == "sprint" then
        if pressed then
            if mod.settings["enable_prevent_relic_sprint"] and wielded_ability.combat_ability.name == "zealot_relic" and current_slot == "slot_combat_ability" then
                return false
            end
        end
        return out
    end

    -- Release Mouse on using Weapon Ability
    if mod.promise_ability and wielded_ability[promised_type].is_weapon then
        if action_name == "action_one_pressed" or action_name == "action_one_hold" then
            return false
        end
        if action_name == "weapon_extra_pressed" or action_name == "weapon_extra_hold" then
            return false
        end
        if action_name == "action_two_pressed" or action_name == "action_two_hold" then
            return false
        end
    end

    return out
end

mod:hook("InputService", "_get", _input_hook)
mod:hook("InputService", "_get_simulate", _input_hook)
