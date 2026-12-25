---Event bus benchmarks: the per frame cost of world.event inside world:update.
---Payloads are built in setup, so the allocation column shows only what the
---bus itself allocates per frame.

local decore = require("decore.decore")
local benchmark = require("test.benchmark.benchmark")
local fixture = require("test.benchmark.bench_fixture")

local DT = 1 / 60
local FRAMES = 1000
local ENTITY_COUNT = 20


---@param entities entity[]
---@param datas table[]
local function create_producer(entities, datas)
	return decore.system({
		update = function(self, dt)
			local event = self.world.event
			for index = 1, #entities do
				local entity = entities[index]
				event:trigger("bench_died", entity)
				event:trigger("bench_hit", entity, datas[index])
				event:trigger("bench_moved", entity, datas[index])
				event:trigger("bench_moved", entity, datas[index])
			end
			event:trigger("bench_wave")
		end,
	}, "bench_event_producer")
end


local function create_consumer()
	return decore.system({
		postWrap = function(self, dt)
			local event = self.world.event
			event:process("bench_died", self.count_event, self)
			event:process("bench_hit", self.count_event, self)
			event:process("bench_moved", self.count_event, self)
			event:process("bench_wave", self.count_event, self)
		end,
		count_event = function(self, entity, data)
			self.processed = (self.processed or 0) + 1
		end,
	}, "bench_event_consumer")
end


---Merges every repeated trigger of the same entity into its first payload, like
---the transform system does.
local function merge_by_entity(entity, data, datas, entity_map)
	local entity_datas = entity_map[entity]
	return entity_datas ~= nil and #entity_datas > 0
end


---Frames where nothing triggers an event: the bus should cost nothing.
benchmark.add({
	group = "event bus",
	name = "event_bus.update.idle.1000f",
	ops = FRAMES,
	setup = function()
		local world = decore.new_world(create_consumer())
		return { world = world }
	end,
	run = function(ctx)
		local world = ctx.world
		for _ = 1, FRAMES do
			world:update(DT)
		end
	end,
	teardown = function(ctx)
		fixture.destroy_world(ctx.world)
	end,
})


---Every frame: 20 entities trigger an entity event, an event with data and a
---merged event twice, plus one system event. A consumer processes all of them.
benchmark.add({
	group = "event bus",
	name = "event_bus.update.20ent_4events.1000f",
	ops = FRAMES,
	setup = function()
		local entities = {}
		local datas = {}
		for index = 1, ENTITY_COUNT do
			entities[index] = decore.create({ bench_event_target = true })
			datas[index] = { value = index }
		end

		local consumer = create_consumer()
		local world = decore.new_world(create_producer(entities, datas), consumer)
		world.event:set_merge_policy("bench_moved", merge_by_entity)
		return { world = world, consumer = consumer }
	end,
	run = function(ctx)
		local world = ctx.world
		for _ = 1, FRAMES do
			world:update(DT)
		end
	end,
	check = function(ctx)
		-- The bus promotes the stash before the consumer postWrap, so each frame
		-- processes its own triggers
		local expected = FRAMES * (ENTITY_COUNT * 3 + 1)
		assert(ctx.consumer.processed == expected, "consumer did not process every event")
	end,
	teardown = function(ctx)
		fixture.destroy_world(ctx.world)
	end,
})
