--[[
Simple answer card: hold a word, read one or two short meanings, done.
It takes the place of KOReader's dictionary window for a word held in a book; "All dictionaries" opens that window
with the very same look-up (no second search; the full one where nothing was found). require()d at the first look-up only.
]]
local Device = require("device")
local UIManager = require("ui/uimanager")
local Utf8Proc = require("ffi/utf8proc")
local VerticalGroup = require("ui/widget/verticalgroup")
local logger = require("logger")
local Kit = require("hushkit")
local Screens = require("hushscreens")
local S = Kit.S

local Word = {}

-- Forms that no spelling rule finds (the dictionaries list most others as "past tense of ...").
local IRREGULAR = {}
for form, base in ([[went go gone go came come took take taken take gave give given give got get gotten get
made make said say saw see seen see knew know known know thought think found find told tell left leave
felt feel kept keep held hold brought bring began begin begun begin stood stand heard hear meant mean
met meet ran run sat sit spoke speak spoken speak lay lie lain lie led lead grew grow grown grow lost lose
fell fall fallen fall sent send built build understood understand drew draw drawn draw broke break
broken break spent spend rose rise risen rise drove drive driven drive bought buy wore wear worn wear
chose choose chosen choose knelt kneel crept creep slept sleep swept sweep wept weep leapt leap dealt deal
sought seek taught teach caught catch fought fight flew fly flown fly threw throw thrown throw
swore swear sworn swear tore tear torn tear hid hide hidden hide bit bite bitten bite shook shake
shaken shake sang sing sung sing sank sink sunk sink swam swim swum swim clung cling flung fling
slung sling stung sting strode stride strove strive woke wake woken wake wove weave woven weave
shone shine bade bid slid slide spun spin swung swing wrung wring slew slay slain slay bound bind wound wind
ground grind hung hang shrank shrink shrunk shrink sprang spring sprung spring stank stink stole steal
stolen steal froze freeze frozen freeze forgave forgive forgiven forgive forgot forget forgotten forget
fled flee bled bleed bred breed fed feed laid lay paid pay shot shoot spat spit stuck stick struck strike
stricken strike shorn shear sewn sew shown show sown sow strung string swollen swell trod tread
trodden tread undid undo undone undo withdrew withdraw withdrawn withdraw withheld withhold
withstood withstand arose arise arisen arise awoke awake awoken awake beheld behold bore bear borne bear
betook betake blew blow blown blow rang ring rung ring rode ride ridden ride shod shoe clad clothe dug dig
foresaw foresee foretold foretell overcame overcome overtook overtake overtaken overtake partook partake
smote smite smitten smite sped speed spilt spill spoilt spoil burnt burn learnt learn smelt smell
spelt spell dreamt dream]]):gmatch("(%a+)%s+(%a+)") do
    IRREGULAR[form] = base
end
-- Old spellings that the dictionaries explain badly.
local SPELLING = { shew = "show", shewn = "show", shewed = "show" }
local PLURAL = {}
for form, base in ([[men man women woman children child mice mouse feet foot teeth tooth geese goose lice louse oxen ox
knives knife lives life wives wife leaves leaf wolves wolf halves half selves self thieves thief loaves loaf
shelves shelf calves calf hooves hoof scarves scarf sheaves sheaf dwarves dwarf wharves wharf elves elf
criteria criterion phenomena phenomenon cacti cactus fungi fungus nuclei nucleus radii radius stimuli stimulus
larvae larva formulae formula antennae antenna vertebrae vertebra nebulae nebula alumni alumnus syllabi syllabus
bacteria bacterium curricula curriculum memoranda memorandum strata stratum errata erratum millennia millennium
octopi octopus foci focus loci locus algae alga analyses analysis crises crisis theses thesis oases oasis
hypotheses hypothesis indices index appendices appendix matrices matrix vertices vertex]]):gmatch("(%a+)%s+(%a+)") do
    IRREGULAR[form], PLURAL[form] = base, true
end

local function lower(s) return Utf8Proc.lowercase(s, false) end
local function straight(s) return (s:gsub("\u{2019}", "'"):gsub("\u{2018}", "'")) end

local function capitalised(word)
    local first = word:match("^[%z\1-\127\194-\244][\128-\191]*")
    return first ~= nil and lower(first) ~= first
end

-- What the dictionaries explain badly or not at all: the small words, and old short forms. These go first.
local FIXED = {
    a = "Goes before one thing, not a particular one: \u{201C}a dog\u{201D}.",
    an = "Used for \u{201C}a\u{201D} before a vowel sound: \u{201C}an egg\u{201D}.",
    i = "The speaker\u{2019}s word for himself or herself.",
    am = "A form of \u{201C}be\u{201D}, used with I: \u{201C}I am here\u{201D}.",
    is = "A form of \u{201C}be\u{201D}, used with he, she or it.",
    are = "A form of \u{201C}be\u{201D}, used with you, we and they.",
    was = "The past of \u{201C}am\u{201D} and \u{201C}is\u{201D}.",
    were = "The past of \u{201C}are\u{201D}; also used after \u{201C}if\u{201D}: \u{201C}if I were you\u{201D}.",
    be = "To exist, or to have a certain quality or place.",
    as = "While or when; because; in the same way that.",
    ["or"] = "Joins choices: one thing, or else the other.",
    the = "Goes before a particular thing that is already known.",
    cannot = "The same as \u{201C}can not\u{201D}: is not able to.",
}
for form, long in pairs({ tis = "it is", twas = "it was", twere = "it were", twill = "it will", twould = "it would",
    ["o'er"] = "over", ["e'er"] = "ever", ["ne'er"] = "never", em = "them" }) do
    FIXED[form] = "Old or spoken short form of \u{201C}" .. long .. "\u{201D}."
end
FIXED["ma'am"] = "\u{201C}Madam\u{201D}: a polite way to speak to a woman."
FIXED["o'clock"] = "\u{201C}Of the clock\u{201D}: used in telling the time."
local NOT = { would = "would", did = "did", is = "is", does = "does", could = "could", had = "had", has = "has", was = "was",
    were = "were", are = "are", should = "should", must = "must", need = "need", might = "might", ought = "ought",
    have = "have", ["do"] = "do", ca = "can", wo = "will", sha = "shall", dare = "dare" }
local WHO = {}
for w in ([[i you he she it we they who that there what where how why when would could should must might]]):gmatch("%a+") do WHO[w] = true end

--- The card's own answer for `word`, or nil.
function Word.fixed(word)
    local w = lower(straight(word)):gsub("^'", "")
    local text = FIXED[w]
    local stem = w:match("^(%a+)n't$")
    if not text and stem and NOT[stem] then
        text = "Short for \u{201C}" .. (stem == "ca" and "cannot" or NOT[stem] .. " not") .. "\u{201D}."
    elseif w == "ain't" then
        text = "Spoken short form of \u{201C}am not\u{201D}, \u{201C}is not\u{201D}, \u{201C}are not\u{201D} or \u{201C}has not\u{201D}."
    elseif not text then
        local who, tail = w:match("^(%a+)'(%a+)$")
        local long = ({ m = "am", re = "are", ve = "have", ll = "will", d = "had" })[tail]
        -- (not "lov'd": that is an old way to write "loved")
        if long and (tail == "m" and who == "i" or tail ~= "m" and (WHO[who] or capitalised(word))) then
            who = who == "i" and "I" or who
            text = "Short for \u{201C}" .. who .. " " .. long .. "\u{201D}"
                .. (tail == "d" and " or \u{201C}" .. who .. " would\u{201D}." or ".")
        end
    end
    return text and { senses = { { text = text } } } or nil
end

-- Contractions on the page: the text engine ends a word at a curly apostrophe ("wouldn" + "t").
local TAILS = { t = {}, re = true, ve = true, ll = true, d = true, m = true, er = { o = true, e = true, ne = true },
    am = { ma = true }, clock = { o = true } }
for w in ([[wouldn didn isn doesn couldn hadn hasn wasn weren aren shouldn mustn needn shan mightn ain oughtn haven don won can]]):gmatch("%a+") do
    TAILS.t[w] = true
end
local STEMS = { o = true, e = true, ne = true, ma = true }
for w in pairs(TAILS.t) do STEMS[w] = true end

local function fits(stem, tail)
    local t = TAILS[tail]
    return t == true or t ~= nil and t[stem] == true
end

local function char(doc, a, b) return a and b and doc:getTextFromXPointers(a, b) or "" end

--- `sel` (a word or selection of the text engine) is half of a contraction: make it the whole one.
function Word.whole(doc, sel, draw)
    local text = sel.word or sel.text
    if not text or type(sel.pos0) ~= "string" or type(sel.pos1) ~= "string" then return end
    local part = lower(text)
    if not STEMS[part] and not TAILS[part] then return end
    local pos0, pos1
    -- forwards: "wouldn" + the apostrophe + "t"
    local after = STEMS[part] and doc:getNextVisibleChar(sel.pos1)
    local mark = after and char(doc, sel.pos1, after)
    if mark == "\u{2019}" or mark == "'" then
        local tail, at = "", after
        for _ = 1, 6 do
            local nxt = doc:getNextVisibleChar(at)
            local c = char(doc, at, nxt)
            if not c:match("^%a$") then break end
            tail, at = tail .. lower(c), nxt
        end
        if fits(part, tail) then pos0, pos1 = sel.pos0, at end
    end
    -- backwards: the "t" of "wouldn't"
    if not pos0 and TAILS[part] then
        local before = doc:getPrevVisibleChar(sel.pos0)
        mark = before and char(doc, before, sel.pos0)
        if mark == "\u{2019}" or mark == "'" then
            local start = doc:getPrevVisibleWordStart(before)
            local stem = start and lower(char(doc, start, before)) or ""
            if stem:match("^%a+$") and fits(stem, part) then pos0, pos1 = start, sel.pos1 end
        end
    end
    if not pos0 then return end
    local boxes = doc:getScreenBoxesFromPositions(pos0, pos1, true)
    if not boxes or #boxes == 0 then return end
    local long = doc:getTextFromXPointers(pos0, pos1, draw)
    if not long or long == "" then return end
    if sel.word then sel.word, sel.sbox = long, require("ui/geometry").boundingBox(boxes)
    else sel.text, sel.sboxes = long, boxes end
    sel.pos0, sel.pos1 = pos0, pos1
end

--- Is `base` the word that `w` is a form of (loomed: loom, stopped: stop, cries: cry)?
local function isForm(w, base)
    if #base < 2 or w == base then return false end
    if IRREGULAR[w] == base then return true end
    for _, rule in ipairs({ { "s", "" }, { "es", "" }, { "ies", "y" }, { "ed", "" }, { "d", "" }, { "ied", "y" },
        { "ing", "" }, { "ing", "e" }, { "ying", "ie" }, { "er", "" }, { "r", "" }, { "ier", "y" },
        { "est", "" }, { "st", "" }, { "iest", "y" } }) do
        local suffix, add = rule[1], rule[2]
        if w:sub(-#suffix) == suffix then
            local stem = w:sub(1, -#suffix - 1)
            if stem .. add == base then
                -- hoping is not from hop (that is hopping), hopes neither (es only follows a hiss: boxes, wishes)
                if add == "" and suffix == "es" then
                    if stem:find("[sxzo]$") or stem:find("[cs]h$") then return true end
                elseif add ~= "" or #suffix < 2 or suffix == "st" or not stem:find("^[^aeiou]*[aeiou][^aeiouwxy]$") then
                    return true
                end
            end
            -- stopped, running, bigger
            if add == "" and #suffix > 1 and stem:sub(-1) == stem:sub(-2, -2) and stem:sub(1, -2) == base then return true end
        end
    end
    return false
end

local POS = { n = "noun", v = "verb", adj = "adjective", adv = "adverb" }

local function tidy(s)
    s = s:gsub("%b<>", ""):gsub("%s+", " ")
    -- Remarks about grammar in front of the meaning say nothing to a reader: "(intransitive)", "(usually followed by ...)".
    s = s:gsub("^%s*(%b())%s*", function(note)
        for _, x in ipairs({ "transitive", "comparative", "superlative", "colloquial", "^%(used ", "^%(usually ", "^%(often followed", "^%(followed by" }) do
            if note:find(x) then return "" end
        end
    end)
    s = s:gsub("%s*%[syn:.*$", ""):gsub("%s*%[ant:.*$", ""):gsub('[;:]%s*".*$', ""):gsub("`(.-)'", "\u{2018}%1\u{2019}")
    s = s:gsub(";%s*\u{2018}[%a%-]+\u{2019} is .*$", ""):gsub(";%s*'[%a%-]+' is .*$", "") -- ("; 'x' is an old spelling")
    s = s:gsub("&quot;", '"'):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&amp;", "&")
    s = s:gsub('^%s*%b()%s*".*$', ""):gsub("^.* e%.g%.$", "") -- (nothing but an example)
    s = s:gsub("^%s+", ""):gsub("[%s;:]+$", "")
    if select(2, s:gsub('"', "")) % 2 == 1 then s = s:gsub('"$', "") end
    return s
end

local function wordnet(def, out, word)
    local cur, pos
    local short = "{" .. word:upper() .. "}" -- ("wan" also has the meaning of WAN)
    local function flush()
        if cur then
            local text = tidy(cur)
            if text ~= "" and (#word < 2 or not cur:find(short, 1, true)) then
                -- "(chemistry) ...": for specialists
                out[#out + 1] = { pos = pos, text = text, special = text:find("^%(%l+%)") ~= nil }
            end
        end
        cur = nil
    end
    for line in def:gmatch("[^\n]+") do
        local p, text = line:match("^%s*(%a+)%s*%d*%s*:%s+(.*)")
        if p and POS[p] then
            flush(); pos, cur = POS[p], text
        else
            text = line:match("^%s*%d+:%s+(.*)")
            if text and pos then
                flush(); cur = text
            elseif cur then
                cur = cur .. " " .. line
            end
        end
    end
    flush()
end

local function wiktionary(def, out)
    for pos, list in def:gmatch("<i>([^<]-)</i>%s*<br%s*/?>%s*<ol>(.-)</ol>") do
        for item in list:gmatch("<li>(.-)</li>") do
            local text = tidy(item)
            if text ~= "" then
                out[#out + 1] = { pos = pos == "adj" and "adjective" or pos == "adv" and "adverb" or pos ~= "abbrev" and pos or nil,
                    text = text, old = text:match("^%((%a+)") == "obsolete" or text:match("^%((%a+)") == "archaic" }
            end
        end
    end
end

local function webster(def, out)
    local text = def:match("<b>1%.</b>(.-)</p>")
    if text then
        text = tidy((text:gsub("<small>.-</small>", "")))
        if text ~= "" then out[#out + 1] = { text = text } end
    end
end

local SOURCES = { { "^WordNet", wordnet }, { "Wiktionary", wiktionary }, { "Collaborative", webster } }

--- The senses of one headword, from the first dictionary that can be read: WordNet has the shortest wording.
local function sensesOf(entries, hint, titled)
    for i, src in ipairs(SOURCES) do
        local all = {}
        for _, r in ipairs(entries) do
            if tostring(r.dict):find(src[1]) then src[2](r.definition or "", all, tostring(r.word)) end
        end
        local kept = {}
        for _, s in ipairs(all) do if not s.old then kept[#kept + 1] = s end end
        if #kept == 0 then kept = all end
        if #kept > 0 then
            if hint then
                local of_pos = {}
                for _, s in ipairs(kept) do if s.pos == hint then of_pos[#of_pos + 1] = s end end
                if #of_pos > 0 then return { of_pos[1], of_pos[2] } end
            end
            -- By kind of word: how many meanings, and the first one that is not for specialists.
            local count, best, kinds = {}, {}, {}
            for _, s in ipairs(kept) do
                local k = s.pos or ""
                if not count[k] then count[k] = 0; kinds[#kinds + 1] = k end
                count[k] = count[k] + 1
                if not best[k] or best[k].special and not s.special then best[k] = s end
            end
            if #kinds > 1 then
                -- One meaning of each of the two most usual kinds. WordNet begins with the noun, whatever the word mostly
                -- is ("set", "colour"): a kind with twice as many meanings goes first. (Not for a word with a capital:
                -- that is a name or the first word of a sentence.)
                local one = kinds[1]
                for _, k in ipairs(kinds) do
                    if not titled and count[k] >= 2 * count[kinds[1]] and count[k] > count[one] then one = k end
                end
                local two
                for _, k in ipairs(kinds) do
                    if k ~= one and (not two or count[k] >= 2 * count[two]) then two = k end
                end
                return { best[one], best[two] }
            end
            local one = best[kinds[1]]
            for _, s in ipairs(kept) do
                if s ~= one and not s.special and s.text:sub(1, #one.text) ~= one.text then return { one, s } end
            end
            return { one }
        end
    end
end

--- "simple past tense of give" -> "give"
local function formOf(entries)
    for _, r in ipairs(entries or {}) do
        if tostring(r.dict):find("Wiktionary") then
            local all = {}
            wiktionary(r.definition or "", all)
            for _, s in ipairs(all) do
                local t = s.old and "" or s.text:lower()
                if t:find("past") or t:find("participle") or t:find("^plural of") or t:find("third%-person") or t:find("comparative") or t:find("superlative") then
                    local base = s.text:match(" of ([%a%-']+)%.?$")
                    if base then return lower(base), (t:find("past") or t:find("participle")) and "verb" or nil end
                end
            end
        end
    end
end

-- "in a rueful manner", "the quality of being callow": no help unless one knows the other word.
local CIRCLE = { { "^in an? ([%a%-]+) manner$" }, { "^in an? ([%a%-]+) way$" }, { "^in an? ([%a%-]+) and [%a%-]+ manner$" },
    { "^the %a+ of being ([%a%-]+)$" }, { "^the %a+ of being ([%a%-]+) [ao][nr]d? [%a%-]+$" }, { "^with ([%a%-]+)$", "noun" },
    { "^of or relating to ([%a%-]+)$", "noun" }, { "^marked by ([%a%-]+)$", "noun" }, { "^full of ([%a%-]+)$", "noun" },
    { "^like an? ([%a%-]+)$", "noun" }, { "^resembling an? ([%a%-]+)$", "noun" }, { "^%a+ with ([%a%-]+)$", "noun" } }
local function circle(w, senses)
    for i, s in ipairs(senses) do
        for _, p in ipairs(CIRCLE) do
            local x = s.text:match(p[1])
            -- (a relative of the word: "wryly" and "wry")
            if x and x ~= w and x:sub(1, 3) == w:sub(1, 3) then return x, i, p[2] or "adjective" end
        end
    end
end

local function byHeadword(word, results)
    local heads, order = {}, {}
    local small = lower(word) == word
    for _, r in ipairs(results or {}) do
        local h = tostring(r.word)
        -- (a word in small letters is not an abbreviation or a name: "wan" and WAN)
        if not r.no_result and (not small or lower(h) == h) then
            h = lower(h)
            if not heads[h] then heads[h] = {}; order[#order + 1] = h end
            table.insert(heads[h], r)
        end
    end
    return heads, order
end

local function inWordNet(entries)
    for _, r in ipairs(entries or {}) do if tostring(r.dict):find("^WordNet") then return true end end
    return false
end

local function plain(word) return (lower(word):gsub("\u{2019}", "'"):gsub("'s$", ""):gsub("s'$", "s")) end

local ACCENTS = {}
for letter, list in pairs({ a = "\u{00E0} \u{00E1} \u{00E2} \u{00E4} \u{00E3} \u{00E5}", c = "\u{00E7}", e = "\u{00E8} \u{00E9} \u{00EA} \u{00EB}",
    i = "\u{00EC} \u{00ED} \u{00EE} \u{00EF}", n = "\u{00F1}", o = "\u{00F2} \u{00F3} \u{00F4} \u{00F6} \u{00F5}", u = "\u{00F9} \u{00FA} \u{00FB} \u{00FC}" }) do
    for accented in list:gmatch("%S+") do ACCENTS[accented] = letter end
end
local function unaccented(w) return (w:gsub("[\194-\244][\128-\191]*", ACCENTS)) end

-- "rueful" for "ruefulness", when the longer word has no entry of its own
local ENDINGS = { { "ily", "y" }, { "ly", "" }, { "iness", "y" }, { "ness", "" } }

--- The headwords that `w` may be a form of, by the rules above: searched together with the word itself.
local function formsOf(w)
    local list, had = {}, { [w] = true }
    local function add(h) if h and #h > 1 and not had[h] then had[h] = true; list[#list + 1] = h end end
    add(SPELLING[w]); add(IRREGULAR[w])
    for _, rule in ipairs({ { "s", "" }, { "es", "" }, { "ies", "y" }, { "ed", "" }, { "d", "" }, { "ied", "y" }, { "ing", "" },
        { "ing", "e" }, { "ying", "ie" }, { "er", "" }, { "r", "" }, { "ier", "y" }, { "est", "" }, { "st", "" }, { "iest", "y" } }) do
        if w:sub(-#rule[1]) == rule[1] then
            local stem = w:sub(1, -#rule[1] - 1)
            if isForm(w, stem .. rule[2]) then add(stem .. rule[2]) end
            if rule[2] == "" and isForm(w, stem:sub(1, -2)) then add(stem:sub(1, -2)) end
        end
    end
    return list
end

local function candidates(word)
    local w = plain(word)
    local list = formsOf(w)
    if w ~= lower(word) then list[#list + 1] = w end -- ("father's": "father")
    local forms = #list -- (so many of them, at the front, are words it may be a form of)
    local function add(h) if h ~= "" and h ~= w then list[#list + 1] = h end end
    add("'" .. w); add((w:gsub("-", ""))); add((w:gsub("-", " ")))
    for _, e in ipairs(ENDINGS) do
        if w:sub(-#e[1]) == e[1] and #w > #e[1] + 2 then add(w:sub(1, -#e[1] - 1) .. e[2]) end
    end
    local bare = unaccented(w)
    if bare ~= w then
        add(bare)
        for _, h in ipairs(formsOf(bare)) do add(h) end
    end
    return list, forms
end

local function find(word, results, inside)
    local w = plain(word)
    local heads, order = byHeadword(word, results)
    local pointed, pointed_hint = formOf(heads[w])
    local hint = (w:match("ed$") or w:match("ing$")) and "verb" or nil
    -- "Rose" in the middle of a sentence is a name, not the past of "rise".
    local irregular = not (inside and capitalised(word)) and IRREGULAR[w] or nil
    local tries = {}
    local function try(h, pos) if heads[h] then tries[#tries + 1] = { h, pos } end end
    if SPELLING[w] then try(SPELLING[w], "verb") end
    -- A word with its own WordNet entry is a word in its own right ("tired", "evening", "wrought").
    if inWordNet(heads[w]) then try(w) end
    if irregular then try(irregular, PLURAL[w] and "noun" or "verb") end
    if pointed then try(pointed, pointed_hint) end
    for pass = 1, 2 do
        for _, h in ipairs(order) do
            if isForm(w, h) and inWordNet(heads[h]) == (pass == 1) then try(h, irregular ~= h and hint or nil) end
        end
    end
    -- Other ways to write the same word: 'tis, to-morrow, looking-glass
    local others = { "'" .. w, (w:gsub("-", "")), (w:gsub("-", " ")) }
    for _, o in ipairs(others) do if o ~= w and inWordNet(heads[o]) then try(o) end end
    try(w)
    for _, o in ipairs(others) do try(o) end
    if not capitalised(word) then
        for _, e in ipairs(ENDINGS) do
            local h = w:sub(-#e[1]) == e[1] and #w > #e[1] + 2 and w:sub(1, -#e[1] - 1) .. e[2]
            if h and inWordNet(heads[h]) then try(h) end
        end
    end
    for _, t in ipairs(tries) do
        local senses = sensesOf(heads[t[1]], t[2], lower(word) ~= word)
        if senses then
            local also = t[1] == w and (irregular or pointed ~= w and pointed) or nil
            return { base = t[1] ~= w and t[1] or nil, also = also, senses = senses }, heads
        end
    end
    local bare = unaccented(w)
    if bare ~= w then
        local answer = find(bare, results)
        if answer then
            answer.base = answer.base or bare
            -- (a "r\u{00E9}sum\u{00E9}" is a thing, not "to resume")
            if w:sub(-2) == "\u{00E9}" then answer.senses = sensesOf(byHeadword(bare, results)[bare] or {}, "noun") or answer.senses end
            return answer, heads
        end
    end
    return nil, heads
end

-- WordNet has these as words of their own, and the word they look like a form of is another one altogether.
local NOFORM = {}
for w in ([[news species means pants goods customs glasses spectacles drawers clothes contents premises bitters checkers
according sampling inning earring awning wonted raring corned nones]]):gmatch("%a+") do NOFORM[w] = true end

--- A plural, -ed or -ing word of which WordNet has one odd meaning ("hooks": hands; "stopped": "(of a nose) blocked")
--- is in a story mostly just a form of the other word. Returns the meaning of its own to show next to that one.
local function oddForm(w, entries, shown)
    local s, ed = w:find("s$") and not w:find("ss$"), w:find("ed$")
    if not (s or ed or w:find("ing$")) or w:find("ics$") or NOFORM[w] then return end
    local all = {}
    for _, r in ipairs(entries or {}) do
        if tostring(r.dict):find("^WordNet") then wordnet(r.definition or "", all, tostring(r.word)) end
    end
    if not (#all == 1 or #all > 1 and ed and shown.text:find("^%(")) then return end
    for _, x in ipairs(all) do
        -- ("alas" is no plural)
        if s and x.pos == "adverb" then return end
    end
    for _, x in ipairs(all) do
        if not x.text:find("^%(") then return x, not s end
    end
    return all[1], not s
end

--- What the card says about `word`: { base = headword if it is not the word itself, also = "see", senses = {...} },
--- or nil. Results for other words (KOReader's "fuzzy" guesses: Marta -> manta) are left out.
--- `lookup(other)` searches the dictionaries for another word; it is only asked where that makes the answer better.
function Word.answer(word, results, lookup, inside)
    local fixed = Word.fixed(word)
    if fixed then return fixed end
    local w = plain(word)
    local pointed = formOf(byHeadword(word, results)[w])
    local answer, heads = find(word, results, inside)
    if not lookup then return answer end
    local function more(other)
        local found = lookup(other)
        if not found or found.lookup_cancelled then return nil end
        for _, r in ipairs(found) do if not r.no_result then return found end end
    end
    -- "flung": the long dictionaries have an odd entry of its own, the short one has only "fling".
    if SPELLING[w] or not inWordNet(heads[w]) then
        local wanted = {}
        if SPELLING[w] or IRREGULAR[w] then wanted[1] = SPELLING[w] or IRREGULAR[w]
        elseif answer and answer.base then wanted[1] = answer.base
        elseif pointed and not heads[pointed] then wanted[1] = pointed end
        if w:find("%-") and #wanted == 0 then wanted = { (w:gsub("-", "")), (w:gsub("-", " ")) } end
        for _, other in ipairs(wanted) do
            if inWordNet(heads[other]) then break end
            local found = more(other)
            if found and inWordNet(found) then
                local all = {}
                for _, r in ipairs(found) do all[#all + 1] = r end
                for _, r in ipairs(results) do all[#all + 1] = r end
                answer, heads = find(word, all, inside)
                break
            end
        end
    end
    if not answer then return nil end
    -- The first meaning of another word, from what is there already or from a second look-up.
    local function first(other, kind)
        local entries = heads[other]
        if not inWordNet(entries) then
            local found = more(other)
            entries = found and byHeadword(other, found)[other]
        end
        local senses = entries and sensesOf(entries, kind)
        return senses and { pos = other, text = senses[1].text, kind = senses[1].pos }
    end
    -- "saw", "found", "wound": words of their own, and in a story mostly the past of another one: one meaning of each.
    if not answer.base and IRREGULAR[w] and not PLURAL[w] and not (inside and capitalised(word)) then
        local past = first(IRREGULAR[w], "verb")
        if past then answer.senses = { past, answer.senses[1] } end
        return answer
    end
    if not answer.base and lower(word) == word then
        local own, verb = oddForm(w, heads[w], answer.senses[1])
        if own then
            for _, h in ipairs(formsOf(w)) do
                if #h > 2 and isForm(w, h) then
                    local other = first(h, verb and "verb" or nil)
                    if other and (other.kind == "verb" or not verb and other.kind == "noun") then
                        answer.senses = answer.senses[1].text:find("^%(") and { other, own } or { own, other }
                        return answer
                    end
                end
            end
        end
    end
    local x, i, kind = circle(w, answer.senses)
    if x then
        local other = x:match("[^s]s$") and first(x:sub(1, -2), kind) or first(x, kind)
        if other then answer.senses = { answer.senses[i], other } end
    end
    return answer
end

--- Has a dictionary that this card cannot read (one the owner added) something to say about the word?
function Word.unread(word, results)
    local w = plain(word)
    for _, r in ipairs(results) do
        if not r.no_result and lower(tostring(r.word)) == w then
            local known = false
            for _, src in ipairs(SOURCES) do if tostring(r.dict):find(src[1]) then known = true end end
            if not known then return true end
        end
    end
    return false
end

local Card = Screens.Panel:extend{ name = "hush_word", word = nil, answer = nil, seen = false, on_top = false,
    on_all = nil, on_who = nil }

function Card:build()
    local W = self.inner_w
    local vg = VerticalGroup:new{ align = "left" }
    local function add(widget, gap)
        if gap then table.insert(vg, Kit.vspace(gap)) end
        table.insert(vg, widget)
    end
    local a = self.answer
    if a then
        add(Kit.text{ text = self.word, kind = "serifbold", size = 26, max_width = W })
        local note
        if a.base then note = string.format("From \u{201C}%s\u{201D}", a.base)
        elseif a.also then note = string.format("Also a form of \u{201C}%s\u{201D}", a.also) end
        if self.seen then note = note and (note .. "  \u{00B7}  Seen before") or "Seen before" end
        if note then add(Kit.text{ text = note, size = 15, gray = true, max_width = W }) end
        -- No meaning is cut off in the middle: the second one makes room for the first, or stays away.
        local function meaning(sense, lines)
            local text = sense.pos and string.format("%s  \u{00B7}  %s", sense.pos, sense.text) or sense.text
            local box = Kit.text{ text = text, size = 18, width = W, lines = lines }
            local n = box.vertical_string_list and #box.vertical_string_list or 1
            return box, n, n > (box.lines_per_page or lines)
        end
        local one, n, cut = meaning(a.senses[1], 4)
        if cut then one:free(); one, n = meaning(a.senses[1], 7) end
        add(one, 16)
        if a.senses[2] then
            local two, m, cut2 = meaning(a.senses[2], 4)
            -- (six lines in all keep the card low enough)
            if cut or cut2 or n + m > 6 then two:free() else add(two, 12) end
        end
    else
        add(Kit.text{ text = string.format("No meaning found for \u{201C}%s\u{201D}.", self.word), size = 19, width = W, lines = 2 })
        if self.seen then add(Kit.text{ text = "Seen before", size = 15, gray = true }, 6) end
    end
    local items = { { text = "All dictionaries", size = 17, callback = function() self:pick(self.on_all) end } }
    if self.on_who then items[#items + 1] = { text = "Who is this?", size = 17, callback = function() self:pick(self.on_who) end } end
    items[#items + 1] = { text = "Close", size = 17, callback = function() self:close() end }
    add(Kit.buttonRow(items, W, S(18), S(100), self), 22)
    if self.on_top then return vg end
    return nil, vg
end

function Card:pick(action)
    if self._closed then return end
    self.picked = action
    self:close()
    action()
end

--- Is the held word in the middle of a sentence? (false where that cannot be told: a PDF)
local function midSentence(ui, highlight)
    local sel = highlight and highlight.selected_text
    if not ui.rolling or not sel or type(sel.pos0) ~= "string" then return false end
    local doc, at = ui.document, sel.pos0
    for _ = 1, 4 do
        local prev = doc:getPrevVisibleChar(at)
        if not prev then return false end
        local c = char(doc, prev, at)
        c = c:gsub("\u{201C}", ""):gsub("\u{2018}", ""):gsub("[\"'%(%s]", ""):gsub("\u{00A0}", "")
        if c ~= "" then return not (c:find("[%.!%?:]$") or c:find("\u{2026}$")) end
        at = prev
    end
    return false
end

--- The search for a held word: exact, for the word and for every word it may be a form of, in one go. The slow "fuzzy"
--- search of KOReader only brings guesses that this card leaves out. nil: KOReader's own search as usual.
function Word.search(dict, word, dict_names)
    -- (CJK words are for KOReader's language plugins)
    if #require("ui/widget/dictquicklookup").window_list > 0 or require("util").hasCJKChar(word) then return nil end
    local words, own = { word }, 1
    if lower(word) ~= word then words[2], own = lower(word), 2 end
    local list, forms = candidates(word)
    for _, w in ipairs(list) do words[#words + 1] = w end
    local cancelled, all = dict:rawSdcv(words, dict_names, false, dict.lookup_progress_msg or false)
    if all == nil then return nil end -- no dictionaries
    local function flat(from, to, list, seen)
        for i = from, to do
            for _, r in ipairs(all[i] or {}) do
                local h = r.dict .. r.word .. r.definition
                if not seen[h] then seen[h] = true; list[#list + 1] = r end
            end
        end
        return list
    end
    local function none()
        return { dict = require("gettext")("Not available"), word = word, no_result = true, lookup_cancelled = cancelled,
            definition = require("gettext")("No results.") }
    end
    local seen = {}
    local results = flat(1, own, {}, seen)
    local cache = {}
    for i = own + 1, #words do
        local found = flat(i, i, {}, {})
        cache[words[i]] = #found > 0 and found or { none() }
    end
    if #results == 0 then
        -- only other words were found, or nothing: "All dictionaries" then searches in full
        results = flat(own + 1, #words, {}, {})
        results.partial = true
        if #results == 0 then results[1] = none() end
    else
        -- As KOReader's own search does: a dictionary that lacks the word ("loomed") shows what it is a form of.
        local has = {}
        for _, r in ipairs(results) do has[r.dict] = true end
        for i = own + 1, own + forms do
            for _, r in ipairs(all[i] or {}) do
                local h = r.dict .. r.word .. r.definition
                if not has[r.dict] and not seen[h] then seen[h] = true; results[#results + 1] = r end
            end
        end
    end
    if cancelled then results.lookup_cancelled = true end
    dict.hush_found = { results = results, cache = cache }
    return results
end

--- Called in place of ReaderDictionary:showDict. Returns true if the card was shown; false: KOReader's own window.
function Word.show(plugin, dict, orig, word, results, boxes, link, dict_close_callback)
    local ui = plugin.ui
    local found = dict.hush_found
    dict.hush_found = nil
    if found and found.results ~= results then found = nil end
    if dict.hush_full then -- the full search that "All dictionaries" asked for
        dict.hush_full = nil
        return false
    end
    local first = results and results[1]
    -- Only for a word held on the page: not Wikipedia, not a link, not a typed search, not a word held inside the
    -- dictionary window, not "no dictionaries" and not a search that was stopped.
    if not first or dict.is_wiki or link or not boxes or not boxes[1] or results.lookup_cancelled or first.lookup_cancelled
        or first.dict == "" or (first.no_result and tostring(first.definition):find("dictionaries", 1, true))
        or #require("ui/widget/dictquicklookup").window_list > 0 then
        return false
    end
    local highlight = dict.highlight
    local answer = Word.fixed(word)
    if not answer and not first.no_result then
        answer = Word.answer(word, results, function(other)
            return found and found.cache[other] or dict:startSdcv(other, dict.enabled_dict_names, false)
        end, midSentence(ui, highlight))
        if not answer and Word.unread(word, results) then return false end
    end
    local box = boxes[1]
    local who
    if capitalised(word) then
        local ok, mod = pcall(require, "hushwho")
        if ok and type(mod) == "table" and mod.show and (not mod.available or mod.available(ui)) then
            who = mod
        end
    end
    -- What closing KOReader's window does; the mark on the word goes at once, together with the card (one refresh).
    local function done()
        if highlight and ui.document then highlight:clear(highlight:getClearId()) end
        if dict_close_callback then dict_close_callback() end
    end
    local card
    card = Card:new{
        word = word, answer = answer, seen = plugin.hush_seen == word,
        on_top = box.y + box.h / 2 > Kit.H() / 2,
        on_all = function()
            dict.highlight = highlight
            dict._lookup_start_time = nil
            if not (found and results.partial) then
                orig(dict, word, results, boxes, link, dict_close_callback)
                return
            end
            -- KOReader's own search after all. The word was counted and kept in the history the first time.
            local Event, history = ui.handleEvent, dict.disable_lookup_history
            local own = rawget(ui, "handleEvent")
            dict.disable_lookup_history = true
            ui.handleEvent = function(u, event, ...)
                if event.handler ~= "onWordLookedUp" then return Event(u, event, ...) end
            end
            dict.hush_quiet = function() -- (called as soon as the search starts)
                dict.hush_quiet = nil
                ui.handleEvent, dict.disable_lookup_history = own, history
            end
            dict.hush_full = true
            require("ui/trapper"):wrap(function()
                local ok, err = pcall(dict.stardictLookup, dict, word, dict.enabled_dict_names,
                    not dict.disable_fuzzy_search, boxes, link, dict_close_callback)
                if dict.hush_quiet then dict.hush_quiet() end
                if not ok then logger.warn("Hush: all dictionaries:", err) end
            end)
        end,
        on_who = who and function()
            done()
            local ok, err = pcall(who.show, ui, (word:gsub("'s$", ""):gsub("\u{2019}s$", "")))
            if not ok then logger.warn("Hush: who is this:", err) end
        end or nil,
    }
    card.close_callback = function() if not card.picked then done() end end
    dict:dismissLookupInfo()
    card:show()
    -- After a slow search, a tap made while waiting must not close the answer unread (as KOReader does).
    if dict._lookup_start_time and require("ui/time").now() - dict._lookup_start_time > dict.quick_dismiss_before_delay then
        Device.input:inhibitInputUntil(true)
    end
    return true
end

return Word
