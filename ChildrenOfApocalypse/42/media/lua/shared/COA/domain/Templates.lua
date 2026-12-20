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
    crouchSlipChance = 0.05, -- panicked, the player crouching: chance he does not follow...
    crouchRollMs = 5000,   -- ...rolled again every 5 s
  },
  crouchLead = true,       -- follows the player's lead on crouching; hides crouched when staying
  flees = true,            -- sprints away from close zombies
  hides = true,            -- "stay here": hides near the point, with activities
}

COA.Domain.Templates = Templates
return Templates
