---@diagnostic disable: undefined-field

return function()
	describe("Decore Event Bus", function()
		local decore ---@type decore
		local world ---@type world
		local bus

		before(function()
			decore = require("decore.decore")
			world = decore.new_world()
			bus = world.event
		end)

		it("Should have event bus in world", function()
			assert(bus ~= nil)
			assert(world.event == bus)
			assert(world.event_bus == bus) -- deprecated alias
			assert(bus.events ~= nil)
			assert(bus.stash ~= nil)
			assert(bus.event_entities ~= nil)
			assert(bus.stash_entities ~= nil)
			assert(bus.merge_callbacks ~= nil)
		end)

		it("Should trigger event with data only", function()
			bus:trigger("test_event", nil, { value = "test" })
			local stash = bus:get_stash("test_event")
			assert(stash ~= nil)
			assert(#stash == 1)
			assert(stash[1].value == "test")
			assert(bus:get_stash_entities("test_event")[1] == bus.NO_ENTITY)
		end)

		it("Should trigger entity event without data and without alloc payload", function()
			local entity = { id = 1 }
			bus:trigger("died", entity)
			local stash = bus:get_stash("died")
			local entities = bus:get_stash_entities("died")
			assert(#stash == 1)
			assert(stash[1] == bus.NO_DATA)
			assert(entities[1] == entity)
		end)

		it("Should trigger global signal without entity or data", function()
			bus:trigger("wave_start")
			local stash = bus:get_stash("wave_start")
			assert(#stash == 1)
			assert(stash[1] == bus.NO_DATA)
			assert(bus:get_stash_entities("wave_start")[1] == bus.NO_ENTITY)
		end)

		it("Should trigger multiple events", function()
			bus:trigger("test_event", nil, 1)
			bus:trigger("test_event", nil, 2)
			bus:trigger("test_event", nil, 3)
			local stash = bus:get_stash("test_event")
			assert(#stash == 3)
			assert(stash[1] == 1)
			assert(stash[2] == 2)
			assert(stash[3] == 3)
		end)

		it("Should move stash to events", function()
			bus:trigger("test_event", nil, { value = "test" })
			assert(#bus:get_stash("test_event") == 1)

			bus:stash_to_events()
			local stash_after = bus:get_stash("test_event")
			assert(stash_after == nil or #stash_after == 0)

			local events = bus:get_events("test_event")
			assert(#events == 1)
			assert(events[1].value == "test")
		end)

		it("Should process once per event with entity and data", function()
			local entity = { id = 7 }
			bus:trigger("test_event", entity, { value = 1 })
			bus:trigger("test_event", entity, { value = 2 })
			bus:stash_to_events()

			local seen = {}
			bus:process("test_event", function(e, data)
				seen[#seen + 1] = { entity = e, value = data.value }
			end)
			assert(#seen == 2)
			assert(seen[1].entity == entity)
			assert(seen[1].value == 1)
			assert(seen[2].value == 2)
		end)

		it("Should process with context", function()
			local entity = { id = 1 }
			bus:trigger("test_event", entity, "a")
			bus:trigger("test_event", nil, "b")
			bus:stash_to_events()

			local context = { prefix = "x" }
			local seen = {}
			bus:process("test_event", function(ctx, e, data)
				seen[#seen + 1] = { ctx = ctx, entity = e, data = data }
			end, context)

			assert(#seen == 2)
			assert(seen[1].ctx == context)
			assert(seen[1].entity == entity)
			assert(seen[1].data == "a")
			assert(seen[2].entity == nil)
			assert(seen[2].data == "b")
		end)

		it("Should expose parallel entity and data arrays", function()
			local entity = { id = 1 }
			bus:trigger("test_event", entity, "one")
			bus:trigger("test_event", nil, "two")
			bus:stash_to_events()

			local datas = bus:get_events("test_event")
			local entities = bus:get_event_entities("test_event")
			assert(#datas == 2)
			assert(entities[1] == entity)
			assert(datas[1] == "one")
			assert(bus.decode_entity(entities[2]) == nil)
			assert(datas[2] == "two")
		end)

		it("Should return nil when processing non-existent event", function()
			assert(bus:process("non_existent") == nil)
		end)

		it("Should clear events", function()
			bus:trigger("test_event", nil, "test")
			bus:stash_to_events()
			bus:clear_events()
			assert(bus:get_events("test_event") == nil)
		end)

		it("Should merge events with merge policy by entity", function()
			local entity = { id = 1 }
			bus:set_merge_policy("test_event", function(e, data, datas, entity_map)
				local existing = entity_map[e]
				if existing and #existing > 0 then
					existing[#existing] = data
					datas[#datas] = data
					return true
				end
				return false
			end)

			bus:trigger("test_event", entity, "first")
			bus:trigger("test_event", entity, "second")
			local stash = bus:get_stash("test_event")
			assert(#stash == 1)
			assert(stash[1] == "second")
		end)

		it("Should not merge when merge policy returns false", function()
			bus:set_merge_policy("test_event", function()
				return false
			end)

			bus:trigger("test_event", nil, "first")
			bus:trigger("test_event", nil, "second")
			assert(#bus:get_stash("test_event") == 2)
		end)

		it("Should keep separate events for different entities", function()
			local entity1 = { id = 1 }
			local entity2 = { id = 2 }
			bus:trigger("test_event", entity1, "a")
			bus:trigger("test_event", entity2, "b")
			bus:trigger("test_event", entity1, "c")
			bus:stash_to_events()

			local entities = bus:get_event_entities("test_event")
			local datas = bus:get_events("test_event")
			assert(#datas == 3)
			assert(entities[1] == entity1)
			assert(entities[2] == entity2)
			assert(entities[3] == entity1)
		end)

		it("Should handle string and hash event names", function()
			bus:trigger("string_event", nil, "string")
			local hash_event_name = hash("hash_event")
			bus:trigger(hash_event_name, nil, "hash")
			bus:stash_to_events()

			assert(bus:get_events("string_event")[1] == "string")
			assert(bus:get_events(hash_event_name)[1] == "hash")
		end)

		it("Should expose queued events after world update postWrap", function()
			bus:trigger("world_event", nil, "world")
			world:update(0)
			local events = bus:get_events("world_event")
			assert(#events == 1)
			assert(events[1] == "world")
		end)

		it("Should clear merge policy", function()
			bus:set_merge_policy("test_event", function(e, data, datas, entity_map)
				if datas and #datas > 0 then
					datas[#datas] = data
					local key = e or "system"
					entity_map[key][#entity_map[key]] = data
					return true
				end
				return false
			end)
			bus:trigger("test_event", nil, "first")
			bus:trigger("test_event", nil, "second")
			assert(#bus:get_stash("test_event") == 1)
			assert(bus:get_stash("test_event")[1] == "second")

			bus:set_merge_policy("test_event", nil)
			bus:stash_to_events()
			bus:clear_events()
			bus:trigger("test_event", nil, "third")
			bus:trigger("test_event", nil, "fourth")
			assert(#bus:get_stash("test_event") == 2)
		end)

		it("Should keep next-frame stash separate after stash_to_events", function()
			bus:trigger("test_event", nil, "test")
			bus:stash_to_events()
			bus:trigger("test_event", nil, "test2")

			assert(#bus:get_stash("test_event") == 1)
			assert(bus:get_stash("test_event")[1] == "test2")
			assert(bus:get_events("test_event")[1] == "test")
		end)

		it("Should decode nil data in process for signal events", function()
			local entity = { id = 1 }
			bus:trigger("died", entity)
			bus:stash_to_events()

			local got_entity, got_data = nil, "unset"
			bus:process("died", function(e, data)
				got_entity = e
				got_data = data
			end)
			assert(got_entity == entity)
			assert(got_data == nil)
		end)

		it("Should keep event lists of past frames intact while the bus reuses its maps", function()
			bus:trigger("test_event", nil, "frame_1")
			bus:stash_to_events()
			local frame_1_datas = bus:get_events("test_event")
			local frame_1_entities = bus:get_event_entities("test_event")

			for frame = 2, 5 do
				bus:trigger("test_event", nil, "frame_" .. frame)
				bus:stash_to_events()
				assert(#bus:get_events("test_event") == 1)
				assert(bus:get_events("test_event")[1] == "frame_" .. frame)
				assert(bus:get_events("test_event") ~= frame_1_datas)
			end

			assert(#frame_1_datas == 1)
			assert(frame_1_datas[1] == "frame_1")
			assert(#frame_1_entities == 1)
			assert(frame_1_entities[1] == bus.NO_ENTITY)
		end)

		it("Should have no events after a frame without triggers", function()
			bus:trigger("test_event", { id = 1 }, "data")
			bus:stash_to_events()
			assert(#bus:get_events("test_event") == 1)

			bus:stash_to_events()
			assert(bus:get_events("test_event") == nil)
			assert(bus:get_event_entities("test_event") == nil)
			assert(bus:get_stash("test_event") == nil)
			assert(bus:process("test_event") == nil)
			assert(next(bus.events) == nil)
			assert(next(bus.event_entities) == nil)
			assert(next(bus.events_by_entity) == nil)

			bus:stash_to_events()
			assert(bus:get_events("test_event") == nil)
		end)

		it("Should never share a table between stash and events", function()
			for _ = 1, 4 do
				bus:stash_to_events()
				assert(bus.stash ~= bus.events)
				assert(bus.stash_entities ~= bus.event_entities)
				assert(bus.stash_by_entity ~= bus.events_by_entity)
			end
		end)

		it("Should queue events triggered during process to the next frame in order", function()
			local entity = { id = 1 }
			bus:trigger("test_event", entity, 1)
			bus:trigger("test_event", entity, 2)
			bus:stash_to_events()

			local seen = {}
			bus:process("test_event", function(e, data)
				table.insert(seen, data)
				bus:trigger("test_event", e, data + 10)
				bus:trigger("other_event", e, data + 20)
			end)
			assert(#seen == 2 and seen[1] == 1 and seen[2] == 2)

			bus:stash_to_events()
			seen = {}
			bus:process("test_event", function(e, data)
				assert(e == entity)
				table.insert(seen, data)
			end)
			assert(#seen == 2 and seen[1] == 11 and seen[2] == 12)
			assert(bus:get_events("other_event")[1] == 21)
			assert(bus:get_events("other_event")[2] == 22)
		end)

		it("Should finish the current process when stash_to_events is called from its callback", function()
			bus:trigger("test_event", nil, 1)
			bus:trigger("test_event", nil, 2)
			bus:trigger("test_event", nil, 3)
			bus:stash_to_events()

			local seen = {}
			bus:process("test_event", function(e, data)
				table.insert(seen, data)
				if data == 1 then
					bus:trigger("test_event", nil, 4)
					bus:stash_to_events()
				end
			end)

			assert(#seen == 3 and seen[1] == 1 and seen[2] == 2 and seen[3] == 3)
			assert(#bus:get_events("test_event") == 1)
			assert(bus:get_events("test_event")[1] == 4)
		end)

		it("Should not merge into payloads left from earlier frames", function()
			local entity = { id = 1 }
			bus:set_merge_policy("test_event", function(e, data, datas, entity_map)
				local entity_datas = entity_map[e]
				if entity_datas and #entity_datas > 0 then
					local last = entity_datas[#entity_datas]
					last.count = last.count + 1
					return true
				end
				return false
			end)

			for frame = 1, 4 do
				bus:trigger("test_event", entity, { count = 1, frame = frame })
				bus:trigger("test_event", entity, { count = 1, frame = frame })
				bus:stash_to_events()

				local datas = bus:get_events("test_event")
				assert(#datas == 1)
				assert(datas[1].frame == frame)
				assert(datas[1].count == 2)
			end
		end)

		it("Should process events triggered in update during the same frame postWrap", function()
			local entity = { id = 1 }
			local seen = {}
			local producer = decore.system({
				update = function(self)
					self.world.event:trigger("test_event", entity, self.frame)
				end,
			}, "test_producer")
			local consumer = decore.system({
				postWrap = function(self)
					self.world.event:process("test_event", function(e, data)
						assert(e == entity)
						table.insert(seen, data)
					end)
				end,
			}, "test_consumer")
			local test_world = decore.new_world(producer, consumer)

			for frame = 1, 3 do
				producer.frame = frame
				test_world:update(1 / 60)
				assert(#seen == frame)
				assert(seen[frame] == frame)
			end
		end)

		it("Should not allocate in frames without events", function()
			bus:trigger("test_event", nil, "data")
			world:update(1 / 60)
			world:update(1 / 60)

			-- Compiled traces and the coverage line hook allocate from the same pool
			-- the counter reports, so both are off while measuring
			local hook, hook_mask, hook_count = debug.gethook()
			debug.sethook()
			if jit then
				jit.off()
				jit.flush()
			end
			collectgarbage("collect")
			collectgarbage("stop")
			local before = collectgarbage("count")
			for _ = 1, 100 do
				world:update(1 / 60)
			end
			local allocated_kb = collectgarbage("count") - before
			collectgarbage("restart")
			if jit then
				jit.on()
			end
			debug.sethook(hook, hook_mask, hook_count)

			assert(allocated_kb == 0, "idle frames allocated " .. allocated_kb .. " KB")
		end)
	end)
end
