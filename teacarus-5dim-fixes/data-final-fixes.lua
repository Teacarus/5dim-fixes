-- Teacarus' 5Dim Fixes
-- Three independent data-final-fixes bundled into one mod:
--   1. 5Dim fusion generator throughput
--   2. 5Dim main-menu simulation steering
--   3. Alien Biomes water-cane autoplace
-- The mod declares optional dependencies on 5dim_core, 5dim_space_age,
-- 5dim_enemies, 5dim_yeters and alien-biomes, so its data-final-fixes runs
-- after those mods whenever they are installed.

-- ===========================================================================
-- 1. 5Dim fusion generator throughput
-- ===========================================================================
-- 5Dim's fusion generators scale their nominal output with tier:
--
--     entity.energy_source.output_flow_limit = power .. "MW"
--
-- but leave max_fluid_usage at the vanilla 2/s. Plasma power is
--
--     watts = (units/second) * heat_capacity * temperature
--
-- and vanilla is exactly 50 MW at 2/s and 1,000,000 C:
--     2 * 25 * 1e6 = 50e6
--
-- so every 5Dim tier is stuck at the vanilla 50 MW no matter what the tooltip
-- says. A tier 10 generator needs 76.9/s to reach its 1922 MW, not 2/s.
--
-- Fix: restore the vanilla power/plasma ratio on every fusion generator by
-- deriving max_fluid_usage from output_flow_limit and the plasma's heat
-- capacity. Quality scales output_flow_limit and max_fluid_usage by the same
-- factor, so the ratio stays correct for every tier and quality, and the
-- vanilla 50 MW generator is a no-op because it already satisfies the relation.

do
    local enabled = settings.startup["5dim-fusion-flow-fix-enabled"].value
    local multiplier = settings.startup["5dim-fusion-flow-fix-multiplier"].value

    local function parse_power(value)
        if type(value) == "number" then
            return value
        end
        if type(value) ~= "string" then
            return nil
        end

        local amount, unit = value:match("^%s*([%d%.eE%+%-]+)%s*([kKmMgGtT]?)")
        local number = tonumber(amount)
        if not number then
            return nil
        end

        local scale = ({ k = 1e3, m = 1e6, g = 1e9, t = 1e12 })[(unit or ""):lower()] or 1
        return number * scale
    end

    local function get_thermal_params(fluid_box)
        local name = fluid_box and fluid_box.filter
        local fluid = name and data.raw.fluid and data.raw.fluid[name]
        if not fluid then
            return nil
        end

        local heat_capacity = parse_power(fluid.heat_capacity)
        local temperature = fluid.default_temperature

        if not heat_capacity or heat_capacity <= 0 then
            return nil
        end
        if not temperature or temperature <= 0 then
            return nil
        end

        return heat_capacity, temperature
    end

    if enabled then
        local fixed, names = 0, {}

        for name, generator in pairs(data.raw["fusion-generator"] or {}) do
            local energy_source = generator.energy_source
            local nominal_watts = energy_source and parse_power(energy_source.output_flow_limit)
            local heat_capacity, temperature = get_thermal_params(generator.input_fluid_box)

            if nominal_watts and nominal_watts > 0 and heat_capacity then
                -- units per second needed to reach the nominal output at the fluid's base temperature
                local units_per_second = nominal_watts / (heat_capacity * temperature)

                -- max_fluid_usage is measured per tick
                local new_usage = units_per_second / 60 * multiplier

                if new_usage ~= generator.max_fluid_usage then
                    generator.max_fluid_usage = new_usage
                    fixed = fixed + 1
                    names[#names + 1] = string.format("%s=%.4f/s", name, units_per_second * multiplier)
                end
            end
        end

        if fixed > 0 then
            log(string.format("teacarus-5dim-fixes (fusion): rescaled %d fusion generator(s): %s",
                fixed, table.concat(names, ", ")))
        end
    end
end

-- ===========================================================================
-- 2. 5Dim main-menu simulation steering
-- ===========================================================================
-- Fix for: "Cannot execute command. Error: LuaMapSettings: unknown path steering"
--
-- In Factorio 2.1 the MapSettings::steering field was removed; steering data
-- now lives on each unit prototype (see base/prototypes/entity/enemies.lua,
-- where units define `steering = { move = ..., stay = ... }`).
--
-- 5dim_enemies still builds extra main-menu simulations whose `init` script
-- contains these two obsolete lines:
--
--     game.map_settings.steering.moving.force_unit_fuzzy_goto_behavior = true
--     game.map_settings.steering.moving.radius = 2
--
-- Assigning to an unknown path throws at runtime, the whole simulation aborts,
-- and the main menu shows the error instead of the animated background.
--
-- This block runs in data-final-fixes, after 5dim_core has registered those
-- simulations, and drops the obsolete lines from every menu simulation script.
-- Units then just use their prototype steering values, which is exactly how
-- vanilla 2.1 menu simulations behave.

do
    local OBSOLETE = "map_settings.steering"

    -- Drop every line that touches the removed map_settings.steering field.
    -- Line based on purpose: Lua patterns have no \r or \n character escapes, so a
    -- pattern like "[^\r\n]*" would silently match nothing.
    local function strip_obsolete_steering(script)
        if type(script) ~= "string" then
            return script, 0
        end

        local removed = 0
        local kept = {}

        for line in (script:gsub("[\r\n]+$", "") .. "\n"):gmatch("([^\n]*)\n") do
            if line:find(OBSOLETE, 1, true) then
                removed = removed + 1
            else
                kept[#kept + 1] = line
            end
        end

        if removed == 0 then
            return script, 0
        end

        return table.concat(kept, "\n"), removed
    end

    local SCRIPT_FIELDS = { "init", "update", "update_effects" }

    local utility_constants = data.raw["utility-constants"]
    local constants = utility_constants and utility_constants["default"]
    local simulations = constants and constants.main_menu_simulations

    if simulations then
        local patched, total_removed = 0, 0

        for name, simulation in pairs(simulations) do
            if type(simulation) == "table" then
                for _, field in ipairs(SCRIPT_FIELDS) do
                    local cleaned, removed = strip_obsolete_steering(simulation[field])
                    if removed > 0 then
                        simulation[field] = cleaned
                        total_removed = total_removed + removed
                        patched = patched + 1
                        log(string.format(
                            "teacarus-5dim-fixes (menu): %s.%s - removed %d obsolete map_settings.steering line(s)",
                            tostring(name), field, removed))
                    end
                end
            end
        end

        log(string.format(
            "teacarus-5dim-fixes (menu): done - %d script(s) patched, %d line(s) removed",
            patched, total_removed))
    else
        log("teacarus-5dim-fixes (menu): no main_menu_simulations found, nothing to do")
    end
end

-- ===========================================================================
-- 3. Alien Biomes water-cane autoplace
-- ===========================================================================
-- Fix for: "Error while running setup for space-location prototype "yeters"
--           (planet): water-cane (entity) does not have an autoplace
--           specification."
--
-- Alien Biomes 0.8.x removes the autoplace specification from every "tree"
-- prototype whose name is not in its whitelist (prototypes/entity/trees.lua,
-- the "Disabling tree ..." loop). Its Space Age whitelist covers the Gleba
-- trees cuttlepop, slipstack, funneltrunk, hairyclubnub, teflilly, lickmaw,
-- stingfrond, boompuff and sunnycomb -- but not "water-cane", so this vanilla
-- Space Age tree loses its autoplace and silently stops generating on Gleba.
--
-- 5Dim Yeters builds the map generation settings of planet "yeters" from the
-- Gleba name lists (5dim_yeters/prototypes/yeters-map-gen.lua,
-- glebaCollectableTreeNames), which do include water-cane, and marks that
-- autoplace group with treat_missing_as_default = false. A name listed there
-- without a specification is therefore a hard data-stage error, and the whole
-- mod set fails to load.
--
-- This block runs in data-final-fixes, i.e. after Alien Biomes has done its
-- stripping, and puts the vanilla specification back. The values below are
-- copied verbatim from data/space-age/prototypes/entity/plants.lua, so Gleba
-- generation is restored exactly as Wube shipped it.
--
-- It only acts when the specification is actually missing, so it stays
-- harmless if Alien Biomes fixes the whitelist later, and if either mod is not
-- installed.

do
    local water_cane = data.raw.tree and data.raw.tree["water-cane"]

    if water_cane and not water_cane.autoplace then
        water_cane.autoplace = {
            control = "gleba_plants",
            order = "a[tree]-d[decorative]-a[water-cane]",
            probability_expression = "min(0.8, (min(1, 1.5 * gleba_water_plant_ramp) + 0.5 * gleba_decal_noise - gleba_plants_noise - 0.5 * gleba_select(gleba_aux, 0.45, 0.55, 0.2, 0, 1) - 0.7) * control:gleba_plants:size)",
            richness_expression = 1
        }

        log("teacarus-5dim-fixes (water-cane): autoplace specification restored")
    end
end
