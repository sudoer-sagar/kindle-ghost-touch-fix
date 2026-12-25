-- The Aa card with real taps: spacing, paragraphs, hyphenation, presets.
local T = HUSHTEST
local UIManager = require("ui/uimanager")
local function K() return require("hushkit") end
local function S() return require("hushscreens") end
local function conf() return T.rd().document.configurable end
local function tweak(id) return T.rd().styletweak:isTweakEnabled(id) and true or false end
T.run{
  { 2, function() S().openBook(T.book(1), nil) end },
  { 5, function() T.rd().rolling:onGotoPage(12); T.H():showTextPanel() end },
  { 1, function() T.eq(T.name(), "hush_text_panel", "Aa opens"); T.press("Relaxed") end },
  { 2, function() T.eq(conf().line_spacing, 130, "line spacing: relaxed"); T.press("Wide") end },
  { 2, function() T.log("margins", conf().h_page_margins[1]); T.check(conf().h_page_margins[1] > 30, "margins: wide"); T.press("Medium"); end },
  { 2, function() T.press("More options  \u{203A}") end },
  { 1, function() T.eq(T.top().tab, 2, "second page of Aa"); T.press("Spaced") end },
  { 2, function() T.check(tweak("paragraph_whitespace_half") and tweak("paragraph_no_indent"), "paragraphs: spaced"); T.press("Indented") end },
  { 2, function() T.check(tweak("paragraph_indent") and not tweak("paragraph_no_indent"), "paragraphs: indented"); T.hy = T.rd().typography.hyphenation; T.press(T.hy and "Off" or "On") end },
  { 2, function() T.eq(T.rd().typography.hyphenation, not T.hy, "hyphenation switched"); T.press("Dark") end },
  { 2, function() T.check((conf().font_gamma or 15) > 15, "contrast: dark"); T.press("Done") end },
  { 1, function() T.eq(T.name(), "ReaderUI", "Done closes the card"); T.eq(T.page() ~= nil, true, "the book is still there") end },
}
