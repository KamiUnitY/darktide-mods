local mod = get_mod("enter_spectator")

local CameraHandler = require("scripts/managers/player/player_game_states/camera_handler")
local CameraModes = require("scripts/managers/player/player_game_states/utilities/camera_modes")
local HumanInputHandler = require("scripts/managers/player/player_game_states/human_input_handler")

local forced_spectator = mod._forced_spectator == true
local warned_no_target = false

local function local_player()
	local player_manager = Managers.player

	return player_manager and player_manager:local_player(1)
end

local function is_local_player(player)
	return player ~= nil and player == local_player()
end

local function can_use_spectator()
	local player = local_player()
	local state = Managers.state
	local camera_handler = player and player.camera_handler

	return player ~= nil
		and player.player_unit ~= nil
		and camera_handler ~= nil
		and not camera_handler._using_hub_camera
		and state ~= nil
		and state.player_unit_spawn ~= nil
		and state.camera ~= nil
		and state.extension ~= nil
		and state.cinematic ~= nil
end

local function set_forced_spectator(enabled, quiet)
	if enabled and not can_use_spectator() then
		if not quiet then
			mod:echo("Spectator mode is only available after entering a mission.")
		end

		return false
	end

	forced_spectator = enabled
	mod._forced_spectator = enabled
	warned_no_target = false

	if not quiet then
		mod:echo(enabled and "Spectator mode enabled." or "Spectator mode disabled.")
	end

	return true
end

mod.toggle_spectator = function()
	set_forced_spectator(not forced_spectator, false)
end

mod:command("spectate", "Toggle real mission spectator mode (not free flight).", function()
	mod.toggle_spectator()
end)

local function initialize_side(camera_handler, player)
	if camera_handler._side_id then
		return
	end

	local player_unit = player.player_unit
	local side_system = camera_handler._side_system
	local side = player_unit and side_system and side_system.side_by_unit[player_unit]

	if side then
		camera_handler._side_id = side.side_id
	end
end

local valid_follow_units = {}

local function next_follow_unit(camera_handler, except_unit)
	local side_id = camera_handler._side_id

	if not side_id then
		return nil
	end

	table.clear(valid_follow_units)

	local side = camera_handler._side_system:get_side(side_id)
	local player_units = side and side.player_units or {}
	local spawn_manager = Managers.state.player_unit_spawn

	for i = 1, #player_units do
		local player_unit = player_units[i]
		local owner = spawn_manager:owner(player_unit)

		-- Vanilla's selector requires owner:is_human_controlled(). Deliberately
		-- accept every owned player unit here so bots are valid targets too.
		if owner and ALIVE[player_unit] and player_unit ~= except_unit then
			valid_follow_units[#valid_follow_units + 1] = player_unit
		end
	end

	local num_units = #valid_follow_units

	if num_units == 0 then
		return nil
	end

	local old_unit = camera_handler._camera_follow_unit

	for i = 1, num_units do
		if valid_follow_units[i] == old_unit then
			return valid_follow_units[i % num_units + 1]
		end
	end

	return valid_follow_units[1]
end

local function choose_follow_unit(camera_handler, player, input)
	local own_unit = player.player_unit
	local old_unit = camera_handler._camera_follow_unit
	local cycle_requested = input and input:get("spectate_next")

	initialize_side(camera_handler, player)

	if cycle_requested or not old_unit or not ALIVE[old_unit] or old_unit == own_unit then
		return next_follow_unit(camera_handler, own_unit)
	end

	return old_unit
end

mod:hook(CameraHandler, "update", function(func, self, dt, t, player_orientation, input)
	local player = self._player

	if not forced_spectator or not is_local_player(player) or Managers.state.cinematic:cinematic_active() then
		return func(self, dt, t, player_orientation, input)
	end

	local old_unit = self._camera_follow_unit
	local new_unit = choose_follow_unit(self, player, input)

	if not new_unit then
		if not warned_no_target then
			warned_no_target = true
			mod:echo("No other player or bot is available to spectate.")
		end

		forced_spectator = false
		mod._forced_spectator = false

		return func(self, dt, t, player_orientation, input)
	end

	warned_no_target = false
	self._mode = CameraModes.observer

	local switched_target = old_unit ~= new_unit

	if switched_target then
		self:_switch_follow_target(new_unit)
	end

	self:_update_follow(switched_target)
	self:_update_player_mood(switched_target, new_unit)

	local weather_system = Managers.state.extension:system("weather_system")

	if weather_system then
		weather_system:update_weather(new_unit)
	end

	self:_update_camera_manager(dt, t)

	return new_unit
end)

mod:hook(HumanInputHandler, "pre_update", function(func, self, dt, t, input_service, ui_interaction_action)
	if forced_spectator and is_local_player(self._player) then
		return func(self, dt, t, input_service:null_service(), {})
	end

	return func(self, dt, t, input_service, ui_interaction_action)
end)

mod:hook(HumanInputHandler, "_parse_input", function(func, self, input_cache, input_service, index)
	if forced_spectator and is_local_player(self._player) then
		input_service = input_service:null_service()
	end

	return func(self, input_cache, input_service, index)
end)

mod.on_game_state_changed = function(status, state_name)
	if state_name == "StateGameplay" and status == "exit" then
		set_forced_spectator(false, true)
	end
end

mod.on_disabled = function()
	set_forced_spectator(false, true)
end
