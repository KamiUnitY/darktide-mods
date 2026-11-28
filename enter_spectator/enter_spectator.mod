return {
	run = function()
		fassert(rawget(_G, "new_mod"), "`enter_spectator` encountered an error loading the Darktide Mod Framework.")

		new_mod("enter_spectator", {
			mod_script = "enter_spectator/scripts/mods/enter_spectator/enter_spectator",
			mod_data = "enter_spectator/scripts/mods/enter_spectator/enter_spectator_data",
			mod_localization = "enter_spectator/scripts/mods/enter_spectator/enter_spectator_localization",
		})
	end,
	packages = {},
}
