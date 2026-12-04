--!strict
-- The in-game "How to play" book (Balance/Manual): every chapter renders and its rich text is
-- balanced, so a typo can never blank a page in game.

local Harness = require("./harness")
local Manual = require("../src/shared/Manual")

local describe, it, expect = Harness.describe, Harness.it, Harness.expect

local function balanced(s: string): boolean
	for _, tag in { "b", "i" } do
		local _, opens = string.gsub(s, `<{tag}>`, "")
		local _, closes = string.gsub(s, `</{tag}>`, "")
		if opens ~= closes then
			return false
		end
	end
	return true
end

describe("Manual", function()
	it("has chapters with unique ids and at least one section each", function()
		local seen = {}
		expect(#Manual.CHAPTERS):toBeAtLeast(5)
		for _, chapter in Manual.CHAPTERS do
			expect(seen[chapter.id], chapter.id):toBeFalsy()
			seen[chapter.id] = true
			expect(#chapter.sections, chapter.id):toBeAtLeast(1)
		end
	end)
	it("gives every section some content and balanced rich text", function()
		for _, chapter in Manual.CHAPTERS do
			for _, section in chapter.sections do
				local label = `{chapter.id} / {section.heading}`
				local parts = { section.heading, section.text or "" }
				for _, b in section.bullets or {} do
					table.insert(parts, b)
				end
				local filled = section.text ~= nil or section.bullets ~= nil or section.rows ~= nil
				expect(filled, label):toBe(true)
				for _, part in parts do
					expect(balanced(part), label):toBe(true)
					expect(#part, label):toBeAtMost(400)
				end
				for _, row in section.rows or {} do
					expect(#row.action > 0 and #row.pc > 0 and #row.pad > 0 and #row.touch > 0, label):toBe(true)
				end
			end
		end
	end)
end)
