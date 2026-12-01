--!strict
-- Each soul's loadout: a TAO Energy, a weapon and armour (Loadout.luau, Gear.luau), read from the
-- saved profile. A soul may change Energy or weapon at the Ferry Landing, after PHASE_SWITCH_OOC
-- seconds out of combat, or while dead (the death recap's counter-pick applies to the next spawn).
-- Spawning applies the Energy's stats plus armour health, registers the character for combat with
-- its gear power, and dresses it with its weapon, worn kit, armour, Elder's Sap and the Lily Crown.
-- Forge levels and purchases re-apply gear live, without a respawn.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Shared.Constants)
local Fighters = require(ReplicatedStorage.Shared.Fighters)
local Gear = require(ReplicatedStorage.Shared.Gear)
local Loadout = require(ReplicatedStorage.Shared.Loadout)
local Profile = require(ReplicatedStorage.Shared.Profile)
local Types = require(ReplicatedStorage.Shared.Types)
local Net = require("../Lib/Net")
local Weapons = require("../Lib/Weapons")
local DataService = require("./DataService")
local Registry = require("./Registry")
local StatsService = require("./StatsService")

type Entity = Registry.Entity

local FighterService = {}

local lastSelect: { [Player]: number } = {}

type Resolved = {
	energy: Loadout.Energy,
	fighter: Types.FighterSpec,
	weaponType: Loadout.WeaponType,
	weaponSoul: Types.FighterSpec,
	weaponItem: Gear.Item,
	armourItem: Gear.Item,
}

local function resolve(data: Profile.Data?): Resolved
	local energy = Loadout.energy(if data then data.energy else nil)
		or Loadout.energy(Loadout.DEFAULT_ENERGY) :: Loadout.Energy
	local weaponType = Loadout.weapon(if data then data.weapon else nil)
		or Loadout.weapon(Loadout.DEFAULT_WEAPON) :: Loadout.WeaponType
	local gear = if data then data.gear else {}
	return {
		energy = energy,
		fighter = Fighters.getOrDefault(energy.fighterId),
		weaponType = weaponType,
		weaponSoul = Fighters.getOrDefault(weaponType.fighterId),
		weaponItem = gear[weaponType.id] or { tier = "Common", level = 0 },
		armourItem = gear[Loadout.ARMOUR_KEY] or { tier = "Common", level = 0 },
	}
end

local function lookOf(r: Resolved): Weapons.Look
	return { weapon = r.weaponSoul, weaponTier = r.weaponItem.tier, armourTier = r.armourItem.tier }
end

-- Apply gear numbers to a live entity and its character (spawn, Forge, purchase).
local function applyGear(player: Player, entity: Entity, r: Resolved)
	local humanoid = entity.humanoid
	local maxHealth = r.fighter.maxHealth + Gear.armourHealth(r.armourItem)
	local fraction = if humanoid.MaxHealth > 0 then humanoid.Health / humanoid.MaxHealth else 1
	humanoid.MaxHealth = maxHealth
	humanoid.Health = math.max(1, maxHealth * fraction)
	entity.gearPower = Gear.weaponPower(r.weaponItem)
	entity.gearArmour = Gear.armourReduction(r.armourItem)
	local character = entity.model
	character:SetAttribute("WeaponTier", r.weaponItem.tier)
	character:SetAttribute("WeaponLevel", r.weaponItem.level)
	character:SetAttribute("ArmourTier", r.armourItem.tier)
	character:SetAttribute("GearPower", entity.gearPower)
	player:SetAttribute("WeaponTier", r.weaponItem.tier)
end

local function setupCharacter(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not humanoid or not humanoid:IsA("Humanoid") or not root or not root:IsA("BasePart") then
		return
	end
	if not character.Parent then
		character.AncestryChanged:Wait()
	end
	if character.Parent == nil then
		return
	end
	local r = resolve(DataService.waitFor(player, 15))
	if not character:IsDescendantOf(game) then
		return
	end
	local fighter = r.fighter
	humanoid.MaxHealth = fighter.maxHealth
	humanoid.Health = fighter.maxHealth
	humanoid.WalkSpeed = fighter.walkSpeed
	humanoid.BreakJointsOnDeath = false
	-- design/map.json volume.slideSlope: cliff faces over the mist are a slide
	-- into the ring-out, never a ledge to be stranded on (roblox-map T4).
	humanoid.MaxSlopeAngle = 45
	character:SetAttribute("Fighter", fighter.id)
	character:SetAttribute("WeaponStyle", r.weaponSoul.id)
	character:SetAttribute("Phase", fighter.phase)
	player:SetAttribute("Phase", fighter.phase)
	player:SetAttribute("Fighter", fighter.id)

	local entity = Registry.register(character, humanoid, root, "Player", player)
	entity.fighterId = fighter.id
	entity.weaponStyle = r.weaponSoul.id
	entity.phase = fighter.phase
	entity.baseWalkSpeed = fighter.walkSpeed
	applyGear(player, entity, r)
	humanoid.Health = humanoid.MaxHealth

	local sap = player:GetAttribute("SapUntil")
	if type(sap) == "number" then
		entity.sapUntil = sap
	end

	Weapons.equip(character, humanoid, fighter, lookOf(r))
	if player:GetAttribute("LilyCrown") == true then
		Weapons.crown(character)
	end
end

local function onPlayerAdded(player: Player)
	player:SetAttribute("Ki", 0)
	player.CharacterAdded:Connect(function(character)
		setupCharacter(player, character)
	end)
	if player.Character then
		task.spawn(setupCharacter, player, player.Character)
	end
end

local function respawn(player: Player)
	task.spawn(function()
		local ok, err = pcall(function()
			player:LoadCharacterAsync()
		end)
		if not ok then
			warn(`[Fighters] respawn failed for {player.Name}: {err}`)
		end
	end)
end

-- May the player change loadout now? Toasts the reason when not.
local function maySwitch(player: Player): (boolean, boolean)
	local clock = os.clock()
	if clock - (lastSelect[player] or 0) < Constants.SELECT_COOLDOWN then
		return false, false
	end
	local entity = Registry.forPlayer(player)
	local alive = entity ~= nil and Registry.isAlive(entity)
	if entity and alive then
		local outOfCombat = Registry.now() - entity.lastCombatAt >= Constants.PHASE_SWITCH_OOC
		if not entity.safe and not outOfCombat then
			StatsService.toast(
				player,
				`Reach the Ferry Landing or stay out of combat for {Constants.PHASE_SWITCH_OOC} s to change your loadout.`
			)
			return false, alive
		end
	end
	lastSelect[player] = clock
	return true, alive
end

local function switchTo(player: Player, energyId: string?, weaponId: string?)
	local ok, alive = maySwitch(player)
	if not ok then
		return
	end
	local changed = false
	DataService.update(player, function(data)
		if energyId and data.energy ~= energyId then
			data.energy = energyId
			changed = true
		end
		if weaponId and data.weapon ~= weaponId then
			data.weapon = weaponId
			changed = true
		end
	end)
	local r = resolve(DataService.get(player))
	player:SetAttribute("Fighter", r.fighter.id)
	if not changed then
		return
	end
	if alive then
		respawn(player)
	else
		StatsService.toast(player, `You will return with {r.energy.name} and the {r.weaponType.name}.`)
	end
end

-- Phase Select (SelectController) still picks by soul id: the soul's phase is the Energy.
local function onSelect(player: Player, fighterId: unknown)
	if type(fighterId) ~= "string" or #fighterId > 32 then
		return
	end
	local fighter = Fighters.get(fighterId)
	if not fighter then
		return
	end
	switchTo(player, fighter.phase, nil)
end

local function onRequest(player: Player, action: unknown, a: unknown)
	if action == "equipEnergy" then
		local energy = Loadout.energy(a)
		if energy then
			switchTo(player, energy.id, nil)
		end
	elseif action == "equipWeapon" then
		local weapon = Loadout.weapon(a)
		if weapon then
			switchTo(player, nil, weapon.id)
		end
	end
end

-- Re-apply gear to a live character (after the Forge, a purchase or an equip of armour).
function FighterService.refreshGear(player: Player)
	local entity = Registry.forPlayer(player)
	if not entity or not Registry.isAlive(entity) then
		return
	end
	local r = resolve(DataService.get(player))
	-- a weapon type change needs a respawn (the chain and stance change); tiers apply live
	if entity.weaponStyle ~= r.weaponSoul.id or entity.fighterId ~= r.fighter.id then
		return
	end
	applyGear(player, entity, r)
	Weapons.retier(entity.model, entity.humanoid, r.fighter, lookOf(r))
	if player:GetAttribute("LilyCrown") == true then
		Weapons.crown(entity.model)
	end
end

function FighterService.start(_self: any)
	Net.SelectFighter.OnServerEvent:Connect(onSelect)
	Net.Request.OnServerEvent:Connect(function(player, action, a)
		if action ~= "equipEnergy" and action ~= "equipWeapon" then
			return
		end
		if not Net.allowRequest(player, 2) then
			return
		end
		onRequest(player, action, a)
	end)
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastSelect[player] = nil
	end)
	StatsService.onCrown(function(holder)
		for _, player in Players:GetPlayers() do
			local character = player.Character
			if character then
				if player == holder then
					Weapons.crown(character)
				else
					Weapons.uncrown(character)
				end
			end
		end
	end)
end

return FighterService
