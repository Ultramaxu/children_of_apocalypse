-- COA/domain/senses/Broadcast.lua
-- A sense (COA/domain/Senses): what he hears on a TV or a radio near him, on
-- his floor. News every cfg.broadcastLines lines; the last ones are kept for
-- the mind (Senses.heard).
--   w.heard = { { text, x, y, z, source = "tv" | "radio", channel, volume = 0..1 }, ... }  -- since the last tick
--   data: { source, channel, lines = the last ones, oldest first }

require "COA/domain/Geo"
local Geo = COA.Domain.Geo

COA.Domain.SenseTypes = COA.Domain.SenseTypes or {}

local Broadcast = { type = "heard_broadcast", line = "heardBroadcast", variant = "source", variants = { "tv", "radio" } }

-- fresh: how many he has not remarked on; at: when he heard the last one (ms).
function Broadcast.new()
  return { source = nil, channel = nil, lines = {}, fresh = 0, at = nil }
end

-- Is he (w.child) near enough to that one to hear it?
function Broadcast.near(ch, line, cfg)
  return math.floor(line.z) == math.floor(ch.z) and Geo.dist(line.x, line.y, ch.x, ch.y) <= cfg.hearBroadcastTiles
end

local function hears(ch, line, cfg)
  return Broadcast.near(ch, line, cfg)
    and not line.text:find("^<.*>$") -- static: "<bzzt>"
end

local function last(seen)
  local lines = {}
  for i, text in ipairs(seen.lines) do lines[i] = text end
  return { source = seen.source, channel = seen.channel, lines = lines }
end

function Broadcast.notice(seen, w, cfg)
  for _, line in ipairs(w.heard or {}) do
    if hears(w.child, line, cfg) then
      if line.source ~= seen.source or line.channel ~= seen.channel then
        seen.source, seen.channel, seen.lines, seen.fresh = line.source, line.channel, {}, 0
      end
      table.insert(seen.lines, line.text)
      if #seen.lines > cfg.broadcastKeepLines then table.remove(seen.lines, 1) end
      seen.fresh, seen.at = seen.fresh + 1, w.now
    end
  end
  if seen.fresh < cfg.broadcastLines then return nil end
  return last(seen), "heard"
end

function Broadcast.accept(seen) seen.fresh = 0 end

-- What he heard in the last cfg.broadcastKeepMs, or nil.
function Broadcast.lately(seen, now, cfg)
  if not seen.at or now - seen.at >= cfg.broadcastKeepMs then return nil end
  return last(seen)
end

COA.Domain.SenseTypes.Broadcast = Broadcast
return Broadcast
