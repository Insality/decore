---@diagnostic disable: undefined-field

---Tests for shape-backed system membership and dispatch-list behaviour.
return function()
	describe("ECS Membership", function()
		local decore ---@type decore
		local decore_data
		local world ---@type world

		before(function()
			decore = require("decore.decore")
			decore_data = require("decore.internal.decore_data")
			decore_data.clear()
			decore.set_logger(nil)
			decore.shape.enabled = true
			world = decore.new_world()
		end)

		after(function()
			decore.shape.enabled = true
			decore_data.clear()
		end)

		local function refresh()
			world:refresh()
			world:refresh()
		end

		local function membership_matches_filter(system)
			local expected = 0
			for index = 1, #world.entities do
				if system.filter(system, world.entities[index]) then
					expected = expected + 1
				end
			end
			return #system.entities == expected
		end

		it("Should cache shape systems for prefab entities", function()
			decore.register_component("health", { value = 100 })
			decore.register_component("mana", { value = 50 })
			decore.register_entity("mob", {
				health = { value = 100 },
				mana = { value = 50 },
			})

			local added = 0
			local system = decore.system({
				onAdd = function()
					added = added + 1
				end,
			}, "health_system", "health")
			world:addSystem(system)
			refresh()

			local a = decore.create_prefab("mob")
			local b = decore.create_prefab("mob")
			assert(a.__shape ~= nil)
			assert(a.__shape == b.__shape)

			world:addEntity(a)
			world:addEntity(b)
			refresh()

			assert(added == 2)
			assert(#system.entities == 2)
			assert(membership_matches_filter(system))
			assert(world.shapeSystems[a.__shape] ~= nil)
		end)

		it("Should refilter when component is applied and entity is re-added", function()
			decore.register_component("health", { value = 100 })
			decore.register_component("tag", { value = 1 })

			local system = decore.system({}, "tag_system", "tag")
			world:addSystem(system)
			refresh()

			local entity = decore.create({ health = {} })
			world:addEntity(entity)
			refresh()
			assert(#system.entities == 0)

			decore.apply_component(entity, "tag")
			world:addEntity(entity)
			refresh()

			assert(#system.entities == 1)
			assert(system.entities[1] == entity)
			assert(membership_matches_filter(system))
		end)

		it("Should drop membership after remove_component and re-add", function()
			decore.register_component("health", { value = 100 })

			local system = decore.system({}, "health_system", "health")
			world:addSystem(system)
			refresh()

			local entity = decore.create({ health = { value = 10 } })
			world:addEntity(entity)
			refresh()
			assert(#system.entities == 1)

			decore.remove_component(entity, "health")
			assert(entity.health == nil)
			assert(entity.__shape == nil)

			world:addEntity(entity)
			refresh()
			assert(#system.entities == 0)
			assert(membership_matches_filter(system))
		end)

		it("Should invalidate shapeSystems when systems change", function()
			decore.register_component("health", { value = 100 })
			decore.register_entity("mob", { health = { value = 1 } })

			local entity = decore.create_prefab("mob")
			world:addEntity(entity)
			refresh()

			local shape = entity.__shape
			assert(shape ~= nil)
			assert(world.shapeSystems[shape] ~= nil)

			local system = decore.system({}, "health_system", "health")
			world:addSystem(system)
			refresh()

			-- System set changed: cache is dropped and rebuilt lazily on next add
			assert(world.shapeSystems[shape] == nil)
			assert(#system.entities == 1)
			assert(membership_matches_filter(system))

			local second = decore.create_prefab("mob")
			world:addEntity(second)
			refresh()
			assert(world.shapeSystems[second.__shape] ~= nil)
			assert(#system.entities == 2)
		end)

		it("Should drop shapeSystems when parent prefab keys change", function()
			decore.register_component("health", { value = 100 })
			decore.register_component("mana", { value = 50 })

			local child_prefab = { parent_prefab_id = "parent" }
			decore.register_entity("parent", { health = { value = 1 } })
			decore.register_entity("child", child_prefab)

			local health_system = decore.system({}, "health_system", "health")
			local mana_system = decore.system({}, "mana_system", "mana")
			world:add(health_system, mana_system)
			refresh()

			local first = decore.create_prefab("child")
			assert(first.health ~= nil)
			assert(first.mana == nil)
			world:addEntity(first)
			refresh()

			local shape = first.__shape
			assert(shape == child_prefab)
			assert(world.shapeSystems[shape] ~= nil)
			assert(#health_system.entities == 1)
			assert(#mana_system.entities == 0)

			-- Same child table identity, parent gains a filter-relevant key
			decore.register_entity("parent", { health = { value = 1 }, mana = { value = 1 } })

			local second = decore.create_prefab("child")
			assert(second.mana ~= nil)
			assert(second.__shape == shape)
			world:addEntity(second)
			refresh()

			assert(world.shapeSystems[shape] ~= nil)
			assert(#health_system.entities == 2)
			assert(#mana_system.entities == 1)
			assert(mana_system.entities[1] == second)
			assert(membership_matches_filter(health_system))
			assert(membership_matches_filter(mana_system))
		end)

		it("Should keep onAdd and onRemove callbacks with shape path", function()
			decore.register_component("health", { value = 100 })
			decore.register_entity("mob", { health = { value = 1 } })

			local added = {}
			local removed = {}
			local system = decore.system({
				onAdd = function(_, entity)
					added[#added + 1] = entity
				end,
				onRemove = function(_, entity)
					removed[#removed + 1] = entity
				end,
			}, "health_system", "health")
			world:addSystem(system)
			refresh()

			local entity = decore.create_prefab("mob")
			world:addEntity(entity)
			refresh()
			assert(#added == 1)
			assert(added[1] == entity)

			world:removeEntity(entity)
			refresh()
			assert(#removed == 1)
			assert(removed[1] == entity)
			assert(#system.entities == 0)
		end)

		it("Should precompute dispatch lists for update callbacks", function()
			local updated = 0
			local fixed = 0
			local late = 0
			local wrapped = 0

			world:add(
				decore.system({
					update = function()
						updated = updated + 1
					end,
				}, "with_update", nil),
				decore.system({
					fixed_update = function()
						fixed = fixed + 1
					end,
					late_update = function()
						late = late + 1
					end,
				}, "with_fixed_late", nil),
				decore.system({
					preWrap = function()
						wrapped = wrapped + 1
					end,
					postWrap = function()
						wrapped = wrapped + 1
					end,
				}, "with_wrap", nil),
				decore.system({}, "reactive_only", nil)
			)
			refresh()

			assert(#world.systemsUpdate >= 1)
			assert(#world.systemsFixedUpdate >= 1)
			assert(#world.systemsLateUpdate >= 1)
			assert(#world.systemsPreWrap >= 1)
			assert(#world.systemsPostWrap >= 1)

			world:update(1 / 60)
			world:fixed_update(1 / 60)
			world:late_update(1 / 60)

			assert(updated == 1)
			assert(fixed == 1)
			assert(late == 1)
			assert(wrapped == 2)
		end)

		it("Should match full scan when shape validation is enabled", function()
			decore.ecs.setShapeValidation(true)
			decore.register_component("health", { value = 100 })
			decore.register_entity("mob", { health = { value = 1 } })

			local system = decore.system({}, "health_system", "health")
			world:addSystem(system)
			refresh()

			local entity = decore.create_prefab("mob")
			world:addEntity(entity)
			refresh()

			assert(membership_matches_filter(system))
			decore.ecs.setShapeValidation(false)
		end)

		it("Should add entities queued from onAdd on the next pass, across reused queues", function()
			decore.register_component("health", { value = 100 })
			decore.register_component("spawner", false)

			local system = decore.system({
				onAdd = function(self, entity)
					if entity.spawner then
						self.world:addEntity(decore.create({ health = {} }))
					end
				end,
			}, "spawn_system", "health")
			world:addSystem(system)
			refresh()

			for pass = 1, 3 do
				world:addEntity(decore.create({ health = {}, spawner = true }))
				world:refresh()
				assert(#world.entities == pass * 2 - 1)
				world:refresh()
				assert(#world.entities == pass * 2)
				assert(membership_matches_filter(system))
			end

			assert(#world.entitiesToChange == 0)
			assert(world.entitiesToChange ~= world.entitiesToChangeSpare)
			assert(world.entitiesToRemove ~= world.entitiesToRemoveSpare)
		end)

		it("Should keep every entity once when onAdd runs a nested refresh", function()
			decore.register_component("health", { value = 100 })
			decore.register_component("spawner", false)

			local added = {}
			local system = decore.system({
				onAdd = function(self, entity)
					added[entity] = (added[entity] or 0) + 1
					if entity.spawner then
						self.world:addEntity(decore.create({ health = {} }))
						self.world:refresh()
					end
				end,
			}, "nested_spawn_system", "health")
			world:addSystem(system)
			refresh()

			for _ = 1, 3 do
				world:addEntity(decore.create({ health = {}, spawner = true }))
				world:addEntity(decore.create({ health = {} }))
				world:refresh()
			end
			refresh()

			assert(#world.entities == 9)
			for index = 1, #world.entities do
				assert(added[world.entities[index]] == 1)
			end
			assert(membership_matches_filter(system))

			for index = #world.entities, 1, -1 do
				world:removeEntity(world.entities[index])
			end
			refresh()
			assert(#world.entities == 0)
			assert(#system.entities == 0)
		end)

		it("Should remove entities queued from onRemove in the same pass, across reused queues", function()
			decore.register_component("health", { value = 100 })

			local system = decore.system({
				onRemove = function(self, entity)
					if entity.linked then
						self.world:removeEntity(entity.linked)
					end
				end,
			}, "linked_system", "health")
			world:addSystem(system)
			refresh()

			for _ = 1, 3 do
				local child = decore.create({ health = {} })
				local parent = decore.create({ health = {} })
				parent.linked = child
				world:addEntity(parent)
				world:addEntity(child)
				refresh()
				assert(#world.entities == 2)

				world:removeEntity(parent)
				world:refresh()
				assert(#world.entities == 0)
				assert(#system.entities == 0)
			end
		end)

		it("Should remove a chain queued from onRemove in the same pass", function()
			decore.register_component("health", { value = 100 })

			local removed = {}
			local system = decore.system({
				onRemove = function(self, entity)
					table.insert(removed, entity)
					if entity.linked then
						self.world:removeEntity(entity.linked)
					end
				end,
			}, "linked_system", "health")
			world:addSystem(system)
			refresh()

			local grandchild = decore.create({ health = {} })
			local child = decore.create({ health = {} })
			local parent = decore.create({ health = {} })
			child.linked = grandchild
			parent.linked = child
			local other = decore.create({ health = {} })
			world:addEntity(parent)
			world:addEntity(child)
			world:addEntity(grandchild)
			world:addEntity(other)
			refresh()

			world:removeEntity(parent)
			world:refresh()
			assert(#world.entities == 1)
			assert(world.entities[1] == other)
			assert(removed[1] == parent and removed[2] == child and removed[3] == grandchild)
		end)
	end)
end
