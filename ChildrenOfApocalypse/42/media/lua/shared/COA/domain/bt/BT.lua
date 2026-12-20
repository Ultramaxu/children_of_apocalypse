-- COA/domain/bt/BT.lua
-- A small behaviour tree. A node is ticked with (c, w, intent):
--   c       the child: his orders and state (node state is kept on him,
--           under c.bt, so one tree serves any number of children)
--   w       the world snapshot
--   intent  the intent being built this tick (nodes fill it in)
-- and returns BT.RUNNING, BT.SUCCESS or BT.FAILURE. The tree is ticked from
-- the top every tick: a priority re-checks its higher branches first, so they
-- interrupt lower ones, and an interrupted node is aborted (node:abort(c)) to
-- clean up. Pure Lua.

COA = COA or {}
COA.Domain = COA.Domain or {}

local BT = {}
BT.RUNNING, BT.SUCCESS, BT.FAILURE = "running", "success", "failure"

local nextId = 0

local function node(kind, name)
  nextId = nextId + 1
  return { id = nextId, kind = kind, name = name }
end

-- This node's state on the child (created on first use).
local function state(n, c)
  c.bt = c.bt or {}
  local st = c.bt[n.id]
  if not st then
    st = {}
    c.bt[n.id] = st
  end
  return st
end

local function clear(n, c)
  if c.bt then c.bt[n.id] = nil end
end

-- Tick a tree (or any node) once.
function BT.run(root, c, w, intent)
  return root:tick(c, w, intent)
end

-- An action: tick(c, w, intent, st) returns a status; st is its own state,
-- kept while it runs and cleared when it ends or is aborted. abort(c, st),
-- optional, cleans up when it is interrupted.
function BT.action(name, tick, abort)
  local n = node("action", name)
  function n:tick(c, w, intent)
    local status = tick(c, w, intent, state(self, c))
    if status ~= BT.RUNNING then clear(self, c) end
    return status
  end
  function n:abort(c)
    local st = c.bt and c.bt[self.id]
    if not st then return end
    if abort then abort(c, st) end
    clear(self, c)
  end
  return n
end

-- A condition: fn(c, w) true means success, else failure.
function BT.condition(name, fn)
  local n = node("condition", name)
  function n:tick(c, w) return fn(c, w) and BT.SUCCESS or BT.FAILURE end
  function n:abort() end
  return n
end

-- Do the children in order; the next one starts in the same tick. Fails as
-- soon as one fails; succeeds when all have.
function BT.sequence(name, children)
  local n = node("sequence", name)
  function n:tick(c, w, intent)
    local st = state(self, c)
    local i = st.i or 1
    while i <= #children do
      local status = children[i]:tick(c, w, intent)
      if status == BT.RUNNING then
        st.i = i
        return BT.RUNNING
      end
      if status == BT.FAILURE then
        clear(self, c)
        return BT.FAILURE
      end
      i = i + 1
    end
    clear(self, c)
    return BT.SUCCESS
  end
  function n:abort(c)
    local st = c.bt and c.bt[self.id]
    if st and st.i then children[st.i]:abort(c) end
    clear(self, c)
  end
  return n
end

-- The first child that does not fail, re-checked from the top every tick. A
-- child that takes over from a running lower (or other) one aborts it.
function BT.priority(name, children)
  local n = node("priority", name)
  function n:tick(c, w, intent)
    local st = state(self, c)
    for i, child in ipairs(children) do
      local status = child:tick(c, w, intent)
      if status ~= BT.FAILURE then
        if st.running and st.running ~= i then children[st.running]:abort(c) end
        st.running = status == BT.RUNNING and i or nil
        return status
      end
    end
    if st.running then children[st.running]:abort(c) end
    st.running = nil
    return BT.FAILURE
  end
  function n:abort(c)
    local st = c.bt and c.bt[self.id]
    if st and st.running then children[st.running]:abort(c) end
    clear(self, c)
  end
  return n
end

-- Run child while cond(c, w) holds; when it stops holding, abort the child
-- and fail.
function BT.guard(name, cond, child)
  local n = node("guard", name)
  function n:tick(c, w, intent)
    local st = state(self, c)
    if not cond(c, w) then
      if st.running then child:abort(c) end
      st.running = false
      return BT.FAILURE
    end
    local status = child:tick(c, w, intent)
    st.running = status == BT.RUNNING
    return status
  end
  function n:abort(c)
    local st = c.bt and c.bt[self.id]
    if st and st.running then child:abort(c) end
    clear(self, c)
  end
  return n
end

-- One branch per key: key(c, w) picks it (e.g. the kind of orders). A new
-- key aborts the old branch. No branch for the key: failure.
function BT.switch(name, key, branches)
  local n = node("switch", name)
  function n:tick(c, w, intent)
    local st = state(self, c)
    local k = key(c, w)
    if st.key ~= nil and st.key ~= k and branches[st.key] then branches[st.key]:abort(c) end
    st.key = k
    local branch = branches[k]
    if not branch then return BT.FAILURE end
    return branch:tick(c, w, intent)
  end
  function n:abort(c)
    local st = c.bt and c.bt[self.id]
    if st and st.key ~= nil and branches[st.key] then branches[st.key]:abort(c) end
    clear(self, c)
  end
  return n
end

COA.Domain.BT = BT
return BT
