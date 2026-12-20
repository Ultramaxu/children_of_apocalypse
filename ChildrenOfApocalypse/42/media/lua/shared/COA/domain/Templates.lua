-- COA/domain/Templates.lua
-- Behaviour templates: a personality for the child, as settings for
-- COA/domain/Child plus switches for its template rules. See docs/templates.md.

COA = COA or {}
COA.Domain = COA.Domain or {}

local Templates = {}

-- Phase 1 behaviour: no template rules.
Templates.plain = {
  name = "plain",
  config = {},
}

-- A cautious and smart child.
Templates.cautious_smart = {
  name = "cautious_smart",
  config = {
    panicThreshold = 80,   -- windows: at 80+ he does not check them
    crouchSlipChance = 0.05, -- panicked: chance he does not crouch...
    crouchRollMs = 5000,   -- ...rolled again every 5 s
  },
  crouches = true,         -- crouches unless told to sit (or panic slips)
  flees = true,            -- sprints away from close zombies
}

COA.Domain.Templates = Templates
return Templates
