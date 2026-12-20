-- COA/domain/Templates.lua
-- The behaviour templates by name: a personality for the child. Each is a
-- behaviour from COA/domain/behaviors/; see docs/templates.md.

require "COA/domain/behaviors/Base"
require "COA/domain/behaviors/CautiousSmart"

COA.Domain = COA.Domain or {}

local Templates = {
  basic = COA.Domain.Behaviors.Base,                  -- the default: dead simple
  cautious_smart = COA.Domain.Behaviors.CautiousSmart,
}

COA.Domain.Templates = Templates
return Templates
