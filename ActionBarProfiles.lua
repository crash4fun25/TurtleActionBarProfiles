local gfind = string.gmatch or string.gfind;  -- 1.12 ships no string.gmatch, see ../pfQuest/compat/client.lua:5

local ABP_PlayerName = nil;

-- SavedVariables schema. Version 1 is the original addon: no stamp, items stored as plain display
-- strings, spells as name+rank. Version 2 keys entries by stable IDs and stamps every profile.
local ABP_SCHEMA_VERSION = 2;

local ABP_SpellBookNameToIndex = {};
local ABP_SpellBookNameOnlyToIndex = {};
local ABP_SpellBookIDToIndex = {};
local ABP_SpellBookIndexToID = {};
local ABP_SpellBookRankToIndex = {};
local ABP_EquipNameToSlot = {};
local ABP_EquipIDToSlot = {};
local ABP_BagNameToLoc = {};
local ABP_BagIDToLoc = {};

-- A profile names its categories in plural, ClassicAPI names an action's kind in singular, so one map
-- keeps the two namespaces from comparing an "items" entry against an "item" kind and calling it a miss.
local ABP_CategoryKind = { spells = "spell", items = "item", macros = "macro" };

-- Bar geometry comes from the client. The inherited MAX_ACTIONS = 144 was never verified, and
-- GetMaxActionButtons is not defined on OctoWoW (verified in game), so nothing is called blind.
local ABP_BUTTONS_PER_BAR = 12;
-- Floor for a client that reports nothing at all. HasAction() returns nil for slots past the
-- client's limit, so overshooting is safe and undershooting loses profile data.
local ABP_FALLBACK_SLOTS = 120;

function ABP_Print( text, severity )
    if ( severity == "error" ) then
        DEFAULT_CHAT_FRAME:AddMessage( text, 1.0, 0.3, 0.3 );
    elseif ( severity == "warn" ) then
        DEFAULT_CHAT_FRAME:AddMessage( text, 1.0, 0.9, 0.2 );
    else
        DEFAULT_CHAT_FRAME:AddMessage( text, 1.0, 1.0, 1.0 );
    end
end

function ABP_Call( tab, method )
    -- ClassicAPI methods appear in 3.x dot style and colon style, so try both.
    if ( type( tab ) ~= "table" or type( tab[ method ] ) ~= "function" ) then return nil; end
    local ok, value = pcall( tab[ method ], tab );
    if ( ok ) then return value; end
    ok, value = pcall( tab[ method ] );
    return ok and value or nil;
end

function ABP_ActionSlotLimit()
    local limit = 0;
    if ( GetMaxActionButtons ) then
        limit = tonumber( GetMaxActionButtons() ) or 0;
    end
    local bars = nil;
    if ( GetNumActionBars ) then bars = tonumber( GetNumActionBars() ); end
    if ( bars == nil ) then bars = ABP_Call( C_ActionBar, "GetNumBars" ); end
    if ( bars ~= nil ) then
        local span = bars * ABP_BUTTONS_PER_BAR;
        if ( span > limit ) then limit = span; end
    end
    -- ClassicAPI's bonus bar sits past the last regular bar; absent on a stock 1.12 client.
    if ( HasBonusActionBar and HasBonusActionBar() ) then
        limit = limit + ABP_BUTTONS_PER_BAR;
    end
    if ( limit <= 0 ) then limit = ABP_FALLBACK_SLOTS; end
    return limit;
end

function ABP_ClearCursor()
    -- ClearCursor on an empty cursor is a no-op, so it is called blind. The CursorHas* probes miss a
    -- macro on the cursor (ClassicAPI adds CursorHasMacro for it), and a macro left on the cursor swaps
    -- into the next slot PickupAction touches.
    ClearCursor();
end

local function ABP_CursorState()
    -- One chat line for the cursor: all four kinds printed as presence. ClassicAPI adds CursorHasMacro,
    -- so absence is printed as a result instead of raising.
    local item = ( CursorHasItem and tostring( CursorHasItem() ) ) or "ABSENT";
    local spell = ( CursorHasSpell and tostring( CursorHasSpell() ) ) or "ABSENT";
    local money = ( CursorHasMoney and tostring( CursorHasMoney() ) ) or "ABSENT";
    local macro = ( CursorHasMacro and tostring( CursorHasMacro() ) ) or "ABSENT";
    return "item = "..item..", spell = "..spell..", money = "..money..", macro = "..macro;
end

local function ABP_CursorIsFull()
    -- Whether a Pickup actually lifted anything. A pickup from a location that went stale lifts nothing,
    -- and PlaceAction with an empty cursor changes nothing but still reads as a placement to a caller
    -- that does not look. CursorHasMacro is ClassicAPI, so with no probe present the lift is assumed to
    -- have worked rather than guessed to have failed.
    if ( CursorHasItem ~= nil and CursorHasItem() ) then return true; end
    if ( CursorHasSpell ~= nil and CursorHasSpell() ) then return true; end
    if ( CursorHasMoney ~= nil and CursorHasMoney() ) then return true; end
    if ( CursorHasMacro ~= nil and CursorHasMacro() ) then return true; end
    if ( CursorHasItem == nil and CursorHasSpell == nil ) then return true; end
    return false;
end

local function ABP_FindEmptyBagSlot()
    -- An item action leaves the bar by swapping into an empty bag slot, the same move as dragging the
    -- item off the bar onto a bag. With no free slot there is nothing to swap with.
    if ( GetContainerNumSlots == nil ) then return nil; end
    local bags = tonumber( NUM_BAG_SLOTS ) or 4;
    for bag = 0, bags do
        local count = tonumber( GetContainerNumSlots( bag ) ) or 0;
        for pos = 1, count do
            if ( GetContainerItemInfo( bag, pos ) == nil ) then return bag, pos; end
        end
    end
    return nil;
end

function ABP_EmptySlotAction( slot )
    -- The profile has nothing for this slot, so a load has to leave it empty. Which call empties the
    -- slot is client behaviour nobody documents: ClearCursor returns an item to where it came from, and
    -- the bar slot is where a bar action came from, so the plain pickup-and-clear pair may restore the
    -- slot. That restore is the inherited bug where a switched profile kept the old actions, so every
    -- attempt is checked with HasAction and a slot that will not empty is reported, not kept quietly.
    PickupAction( slot );

    if ( CursorHasItem ~= nil and CursorHasItem() ) then
        local bag, pos = ABP_FindEmptyBagSlot();
        if ( bag ~= nil ) then
            PickupContainerItem( bag, pos );
            if ( HasAction( slot ) == nil ) then return true; end
        end
    end

    ClearCursor();
    if ( HasAction( slot ) == nil ) then return true; end

    -- Second attempt, and the only destructive one. DeleteCursorItem is a 1.12 API that 1.12-era addons
    -- alias to ClearCursor (../Bagshui/Bagshui.lua:700), so it runs only when the cursor holds no item:
    -- destroying a player's item to empty a bar slot is never acceptable.
    PickupAction( slot );
    if ( DeleteCursorItem ~= nil and ( CursorHasItem == nil or not CursorHasItem() ) ) then
        pcall( DeleteCursorItem );
    end
    ClearCursor();
    return ( HasAction( slot ) == nil );
end

function ABP_SlotLabel( slot )
    -- Bar-major numbering, 12 buttons per bar frame. Players read reports as bar plus position;
    -- the raw slot number stays first so a report can be cross-checked with /dump.
    local bar = math.floor( ( slot - 1 ) / ABP_BUTTONS_PER_BAR ) + 1;
    local pos = ( ( slot - 1 ) % ABP_BUTTONS_PER_BAR ) + 1;
    return slot.." (bar "..bar..", position "..pos..")";
end

local function ABP_InventoryItemID( invSlot )
    -- ClassicAPI adds an ID getter. 3.x passes the unit, 1.12-style addons do not, so try both
    -- forms under pcall: an unknown signature must not raise inside a save.
    if ( GetInventoryItemID == nil ) then return nil; end
    local ok, id = pcall( GetInventoryItemID, "player", invSlot );
    if ( not ok ) then ok, id = pcall( GetInventoryItemID, invSlot ); end
    if ( ok ) then return tonumber( id ); end
    return nil;
end

local function ABP_ContainerItemID( bag, slot )
    if ( GetContainerItemID == nil ) then return nil; end
    local ok, id = pcall( GetContainerItemID, bag, slot );
    if ( ok ) then return tonumber( id ); end
    return nil;
end

local function ABP_ActionInfoTypeAndID( slot )
    -- ClassicAPI can report an action slot's type and ID without touching the cursor. The return
    -- shape is unverified on this client, so the result is trusted only when both values look sane.
    if ( GetActionInfo == nil ) then return nil; end
    local ok, kind, id = pcall( GetActionInfo, slot );
    if ( not ok or type( kind ) ~= "string" ) then return nil; end
    return kind, tonumber( id );
end

local function ABP_Capture( text, pattern )
    -- One capture out of a pattern. 5.0's string.find hands the captured text back; the 4.0-style call
    -- hands back the capture's two indices, so both readings are covered (see ABP_RankNumber).
    local source = tostring( text );
    local _, _, first, last = string.find( source, pattern );
    if ( type( first ) == "string" ) then return first; end
    if ( type( first ) == "number" and type( last ) == "number" ) then return string.sub( source, first, last ); end
    return nil;
end

local function ABP_ItemNameKey( text )
    -- An item has no rank, so its key is the trimmed name in one case. A name stored from a tooltip and a
    -- name read out of an item link have to land on the same key.
    return string.lower( ( tostring( text ):gsub( "^%s*(.-)%s*$", "%1" ) ) );
end

local function ABP_ItemLinkParts( link )
    -- The item link carries both the item ID and the exact name on a stock client, so the ID path stops
    -- needing ClassicAPI and the location scan stops needing a tooltip:
    -- |cff00a0ee|Hitem:6948:0:0:0:0:0:0:0|h[Hearty Petition Quiver]|h|r
    if ( type( link ) ~= "string" ) then return nil, nil; end
    return tonumber( ABP_Capture( link, "|Hitem:(%d+)" ) ), ABP_Capture( link, "|h%[(.-)%]|h" );
end

local function ABP_BaseSpellName( text )
    -- Book keys and stored keys have to agree, and the client hands the name over in three shapes:
    -- GetSpellName can return "Name\nRank" in one string, a tooltip can carry "Name: Rank 10", and a
    -- save stores name and rank as separate fields. The base name is the piece all three share.
    local base = tostring( text ):gsub( "\n.*", "" );
    base = base:gsub( "%s*:%s*Rank%s+%d+%s*$", "" );
    return ( base:gsub( "^%s*(.-)%s*$", "%1" ) );
end

local function ABP_RankNumber( text )
    -- Turtle retunes rank strings, so the rank's number is a key that survives a retune when the words
    -- do not. Non-numeric ranks (Toy, Artisan, Racial) have no number and use the word key only.
    -- Lua 5.0 has no string.match, so string.find carries the capture. A 5.0 find that returns only the
    -- indices is read back with string.sub, so the rank number works on both return conventions.
    local plain = tostring( text );
    local first, last, digits = string.find( plain, "(%d+)" );
    if ( digits == nil ) then
        if ( first == nil ) then return nil; end
        digits = string.sub( plain, first, last );
    end
    return tonumber( digits );
end

local function ABP_SpellBookAddKeys( name, rank, index )
    local base = string.lower( ABP_BaseSpellName( name ) );
    if ( ABP_SpellBookNameOnlyToIndex[ base ] == nil ) then
        ABP_SpellBookNameOnlyToIndex[ base ] = index;
    end
    if ( rank ~= nil and rank ~= "" ) then
        ABP_SpellBookNameToIndex[ base .. " " .. string.lower( tostring( rank ) ) ] = index;
        local number = ABP_RankNumber( rank );
        if ( number ~= nil ) then
            ABP_SpellBookRankToIndex[ base .. "#" .. number ] = index;
        end
    end
end

local function ABP_SpellBookIndexFromNames( name, rank )
    -- Three keys in the order they can be trusted: the exact name+rank pair, the rank's number, then
    -- the name alone. A name-only hit is reported as rank drift, never as an exact match.
    if ( name == nil ) then return nil, nil; end
    local base = string.lower( ABP_BaseSpellName( name ) );
    if ( rank ~= nil and rank ~= "" ) then
        local index = ABP_SpellBookNameToIndex[ base .. " " .. string.lower( tostring( rank ) ) ];
        if ( index ~= nil ) then return index, "exact"; end
        local number = ABP_RankNumber( rank );
        if ( number ~= nil ) then
            index = ABP_SpellBookRankToIndex[ base .. "#" .. number ];
            if ( index ~= nil ) then return index, "ranknumber"; end
        end
    end
    local index = ABP_SpellBookNameOnlyToIndex[ base ];
    if ( index ~= nil ) then return index, "name"; end
    return nil, nil;
end

local function ABP_ResolveSpellEntry( entry )
    if ( type( entry ) ~= "table" ) then return nil, nil; end
    if ( entry[ "id" ] ~= nil ) then
        local index = ABP_SpellBookIDToIndex[ entry[ "id" ] ];
        if ( index ~= nil ) then return index, "id"; end
    end
    return ABP_SpellBookIndexFromNames( entry[ "name" ], entry[ "rank" ] );
end

local function ABP_ScanSpellBook()
    -- 1.12 has no lookup by spell name, so the book is scanned. SuperWoW's third GetSpellName
    -- return is the numeric spell ID, which survives Turtle's rank retuning; the rank string stays
    -- as the fallback for a client without SuperWoW.
    ABP_SpellBookNameToIndex = {};
    ABP_SpellBookNameOnlyToIndex = {};
    ABP_SpellBookIDToIndex = {};
    ABP_SpellBookIndexToID = {};
    ABP_SpellBookRankToIndex = {};

    for tab = 1, MAX_SKILLLINE_TABS do
        local tabName, _, offset, numSpells = GetSpellTabInfo( tab );
        if ( not tabName ) then break; end
        for index = offset + 1, offset + numSpells do
            local spellName, spellRank, spellID = GetSpellName( index, BOOKTYPE_SPELL );
            if ( spellName ~= nil ) then
                ABP_SpellBookAddKeys( spellName, spellRank, index );
                local id = tonumber( spellID );
                ABP_SpellBookIndexToID[ index ] = id;
                if ( id ~= nil ) then
                    ABP_SpellBookIDToIndex[ id ] = index;
                end
            end
        end
    end
end

local function ABP_ScanItems()
    -- Locations are re-read from scratch on every call: a load moves items between the bags, the
    -- character and the bars, so a location recorded before a placement is stale and the pickup made
    -- from it lifts nothing. Item links carry both the ID and the name, so the scan touches no tooltip
    -- and shows nothing on screen.
    ABP_EquipNameToSlot = {};
    ABP_EquipIDToSlot = {};
    ABP_BagNameToLoc = {};
    ABP_BagIDToLoc = {};

    if ( GetInventoryItemLink ~= nil ) then
        for slot = 1, 19 do
            local link = GetInventoryItemLink( "player", slot );
            if ( link ~= nil ) then
                local id, name = ABP_ItemLinkParts( link );
                if ( id == nil ) then id = ABP_InventoryItemID( slot ); end
                if ( name ~= nil ) then
                    ABP_EquipNameToSlot[ ABP_ItemNameKey( name ) ] = slot;
                end
                if ( id ~= nil ) then
                    ABP_EquipIDToSlot[ id ] = slot;
                end
            end
        end
    end

    if ( GetContainerItemLink == nil ) then return; end
    local bags = tonumber( NUM_BAG_SLOTS ) or 4;
    for bag = 0, bags do
        local count = 0;
        if ( GetContainerNumSlots ~= nil ) then count = tonumber( GetContainerNumSlots( bag ) ) or 0; end
        for pos = 1, count do
            local link = GetContainerItemLink( bag, pos );
            if ( link ~= nil ) then
                local id, name = ABP_ItemLinkParts( link );
                if ( id == nil ) then id = ABP_ContainerItemID( bag, pos ); end
                if ( name ~= nil ) then
                    local key = ABP_ItemNameKey( name );
                    if ( ABP_BagNameToLoc[ key ] == nil ) then
                        ABP_BagNameToLoc[ key ] = { bag = bag, slot = pos, id = id };
                    end
                end
                if ( id ~= nil and ABP_BagIDToLoc[ id ] == nil ) then
                    ABP_BagIDToLoc[ id ] = { bag = bag, slot = pos, id = id };
                end
            end
        end
    end
end

local function ABP_SpellIDFromNames( name, rank )
    local index = ABP_SpellBookIndexFromNames( name, rank );
    if ( index == nil ) then return nil; end
    return ABP_SpellBookIndexToID[ index ];
end

local function ABP_SpellIDForSlot( slot, name, rank )
    local id = ABP_SpellIDFromNames( name, rank );
    if ( id ~= nil ) then return id; end
    -- Turtle retunes rank strings, so a tooltip name can miss the book. ClassicAPI's own slot read
    -- is the second source, accepted only when that ID is really in the book.
    local kind, actionID = ABP_ActionInfoTypeAndID( slot );
    if ( kind == "spell" and actionID ~= nil and ABP_SpellBookIDToIndex[ actionID ] ~= nil ) then
        return actionID;
    end
    return nil;
end

local function ABP_ItemIDForSlot( slot, name )
    local kind, actionID = ABP_ActionInfoTypeAndID( slot );
    if ( kind == "item" and actionID ~= nil ) then return actionID; end
    -- Nothing usable from the client: the name-matched location carries the ID read while scanning,
    -- so a stacked reagent still gets an ID even when the tooltip only shows the name.
    if ( name == nil ) then return nil; end
    local loc = ABP_BagNameToLoc[ ABP_ItemNameKey( name ) ];
    if ( loc ~= nil ) then return loc[ "id" ]; end
    local invSlot = ABP_EquipNameToSlot[ ABP_ItemNameKey( name ) ];
    if ( invSlot ~= nil ) then return ABP_InventoryItemID( invSlot ); end
    return nil;
end

local function ABP_Describe( entry )
    -- Missing-slot reports name the stored thing, so a respec is recognisable whichever path failed.
    if ( type( entry ) ~= "table" ) then return tostring( entry ); end
    local name = entry[ "name" ];
    if ( name == nil ) then name = "?"; end
    local rank = entry[ "rank" ];
    if ( rank ~= nil and rank ~= "" ) then name = name .. " " .. rank; end
    if ( entry[ "id" ] ~= nil ) then
        return name .. " (id " .. entry[ "id" ] .. ")";
    end
    return name;
end

local function ABP_EntryLabel( entry )
    -- Bar and stored labels have to be comparable, so the id suffix ABP_Describe adds stays out of it.
    if ( type( entry ) ~= "table" ) then return tostring( entry ); end
    local name = entry[ "name" ];
    if ( name == nil ) then name = "?"; end
    local rank = entry[ "rank" ];
    if ( rank ~= nil and rank ~= "" ) then name = name .. " " .. rank; end
    return name;
end

local function ABP_StoredForSlot( store, slot )
    if ( type( store ) ~= "table" ) then return nil, nil; end
    local cats = { "spells", "items", "macros" };
    for c = 1, 3 do
        local tbl = store[ cats[ c ] ];
        if ( type( tbl ) == "table" and tbl[ slot ] ~= nil ) then
            return cats[ c ], tbl[ slot ];
        end
    end
    return nil, nil;
end

local function ABP_SlotTooltip( slot )
    -- Reading the tooltip is the only state these probes touch, and it is left owned by UIParent
    -- exactly as the save path leaves it, so a probe never shows a tooltip on screen.
    if ( HasAction( slot ) == nil ) then return nil, nil; end
    ABP_Tooltip:SetOwner( UIParent, "ANCHOR_NONE" );
    ABP_Tooltip:ClearLines();
    if ( not pcall( ABP_Tooltip.SetAction, ABP_Tooltip, slot ) ) then return nil, nil; end
    local name = nil;
    local rank = nil;
    if ( ABP_TooltipTextLeft1:IsShown() ) then name = ABP_TooltipTextLeft1:GetText(); end
    if ( ABP_TooltipTextRight1:IsShown() ) then rank = ABP_TooltipTextRight1:GetText(); end
    return name, rank;
end

local function ABP_KeptActionLabel( slot )
    -- What a slot is holding right now, read without a pickup. The action a load cannot place is the
    -- action the profile being switched away from left in that slot, and that is how one spell ends up
    -- in two slots beside each other.
    local macro = GetActionText( slot );
    if ( macro ~= nil ) then return "macro "..tostring( macro ); end
    local name, rank = ABP_SlotTooltip( slot );
    if ( name == nil ) then return nil; end
    if ( rank ~= nil and rank ~= "" ) then name = name .. " " .. rank; end
    return name;
end

local function ABP_SlotHoldsEntry( slot, cat, entry, strict )
    -- One bar slot read against one stored entry. strict is the question a load asks before it moves
    -- anything: does this button already hold exactly what the profile wants, which needs the exact ID or
    -- the exact name and rank. The loose form only asks whether the button holds the thing that was just
    -- placed, so a name-only spell match and an item button that shows charges where the profile stores no
    -- rank still answer yes.
    if ( HasAction( slot ) == nil ) then return false; end
    if ( type( entry ) ~= "table" ) then entry = { name = entry }; end

    local macroText = GetActionText( slot );
    if ( cat == "macros" ) then
        if ( macroText == nil ) then return false; end
        return tostring( macroText ) == tostring( entry[ "name" ] );
    end
    if ( macroText ~= nil ) then return false; end

    local kind, actionID = ABP_ActionInfoTypeAndID( slot );
    if ( entry[ "id" ] ~= nil and actionID ~= nil and tonumber( actionID ) == tonumber( entry[ "id" ] ) ) then
        if ( kind == nil or kind == ABP_CategoryKind[ cat ] ) then return true; end
    end
    if ( entry[ "name" ] == nil ) then return false; end
    local name, rank = ABP_SlotTooltip( slot );
    if ( name == nil ) then return false; end
    if ( string.lower( ABP_BaseSpellName( name ) ) ~= string.lower( ABP_BaseSpellName( entry[ "name" ] ) ) ) then
        return false;
    end
    -- Items carry no rank in a profile, and the button shows charges in that place instead.
    if ( cat ~= "spells" ) then return true; end
    if ( not strict ) then return true; end

    local storedRank = entry[ "rank" ];
    if ( storedRank == nil or storedRank == "" ) then return ( rank == nil or rank == "" ); end
    if ( rank == nil ) then return false; end
    return string.lower( tostring( rank ) ) == string.lower( tostring( storedRank ) );
end

local function ABP_FindActionOnBar( cat, entry, store, limit, targetSlot )
    -- The last place an action can be lifted from is the bars themselves. When the spell is not in the
    -- book, the macro is not in the macro index and the item is neither equipped nor carried, but the
    -- profile being switched away from left that very action on a button the loaded profile has no entry
    -- for, moving the button places it. A button the loaded profile does have an entry for is never taken.
    for slot = 1, limit do
        if ( slot ~= targetSlot and HasAction( slot ) ~= nil ) then
            if ( ABP_StoredForSlot( store, slot ) == nil ) then
                if ( ABP_SlotHoldsEntry( slot, cat, entry, true ) ) then return slot; end
            end
        end
    end
    return nil;
end

local function ABP_SlotIsReadable( slot )
    -- Can the addon tell at all what this button holds? ClassicAPI's kind, a macro name or a tooltip name
    -- is enough. On a client where none of them answers, a placement cannot be confirmed, and emptying the
    -- button on that evidence would cost the player an action they did have.
    if ( HasAction( slot ) == nil ) then return false; end
    if ( GetActionText( slot ) ~= nil ) then return true; end
    local kind = ABP_ActionInfoTypeAndID( slot );
    if ( kind ~= nil ) then return true; end
    local name = ABP_SlotTooltip( slot );
    return ( name ~= nil );
end

local function ABP_ResolveMacroIndex( macroName )
    if ( macroName == nil ) then return nil, nil; end
    local index = GetMacroIndexByName( macroName );
    if ( index ~= nil and index > 0 ) then return index, "index"; end
    if ( GetSuperMacroInfo ~= nil and GetSuperMacroInfo( macroName, "texture" ) ) then
        return 0, "superwow";
    end
    return nil, nil;
end

local function ABP_ResolveItemLocation( entry )
    if ( type( entry ) ~= "table" ) then return nil, nil, nil; end
    local id = entry[ "id" ];
    if ( id ~= nil ) then
        local invSlot = ABP_EquipIDToSlot[ id ];
        if ( invSlot ~= nil ) then return "inv", invSlot, "id"; end
        local loc = ABP_BagIDToLoc[ id ];
        if ( loc ~= nil ) then return "bag", loc, "id"; end
    end
    local name = entry[ "name" ];
    if ( name ~= nil ) then
        local key = ABP_ItemNameKey( name );
        local invSlot = ABP_EquipNameToSlot[ key ];
        if ( invSlot ~= nil ) then return "inv", invSlot, "name"; end
        local loc = ABP_BagNameToLoc[ key ];
        if ( loc ~= nil ) then return "bag", loc, "name"; end
    end
    return nil, nil, nil;
end

local function ABP_ResolveEntry( cat, entry, store, limit, slot )
    -- Where a load would lift this entry from, read without touching the cursor. The bars are the last
    -- source, tried only after the book, the macro index, the character and the bags have all missed.
    if ( cat == "spells" ) then
        local bookIndex, path = ABP_ResolveSpellEntry( entry );
        if ( bookIndex ~= nil ) then
            return { kind = "book", index = bookIndex, path = path };
        end
    elseif ( cat == "macros" ) then
        local macroIndex, path = ABP_ResolveMacroIndex( entry );
        if ( macroIndex ~= nil ) then
            return { kind = "macro", index = macroIndex, path = path, name = tostring( entry ) };
        end
    else
        local placeKind, placeWhere, path = ABP_ResolveItemLocation( entry );
        if ( placeKind == "inv" ) then
            return { kind = "inv", index = placeWhere, path = path };
        elseif ( placeKind == "bag" ) then
            return { kind = "bag", where = placeWhere, path = path };
        end
    end
    local barSlot = ABP_FindActionOnBar( cat, entry, store, limit, slot );
    if ( barSlot ~= nil ) then
        return { kind = "bar", index = barSlot, path = "bar" };
    end
    return nil;
end

local function ABP_SourceLabel( source )
    if ( source[ "kind" ] == "book" ) then return "book slot "..source[ "index" ]; end
    if ( source[ "kind" ] == "macro" ) then return "macro index "..source[ "index" ]; end
    if ( source[ "kind" ] == "inv" ) then return "equipped slot "..source[ "index" ]; end
    if ( source[ "kind" ] == "bag" ) then
        return "bag "..source[ "where" ][ "bag" ]..", slot "..source[ "where" ][ "slot" ];
    end
    return ABP_SlotLabel( source[ "index" ] );
end

local function ABP_PickupFrom( source )
    -- Lift the resolved thing onto the cursor. The caller checks the cursor before placing and ends the
    -- path with PlaceAction or ClearCursor.
    if ( source[ "kind" ] == "book" ) then
        PickupSpell( source[ "index" ], BOOKTYPE_SPELL );
    elseif ( source[ "kind" ] == "macro" ) then
        if ( source[ "path" ] == "index" ) then
            PickupMacro( source[ "index" ] );
        else
            -- SuperWoW-only: pick a macro up by name when it is not in the macro index.
            PickupMacro( 0, source[ "name" ] );
        end
    elseif ( source[ "kind" ] == "inv" ) then
        PickupInventoryItem( source[ "index" ] );
    elseif ( source[ "kind" ] == "bag" ) then
        PickupContainerItem( source[ "where" ][ "bag" ], source[ "where" ][ "slot" ] );
    else
        PickupAction( source[ "index" ] );
    end
end

local function ABP_EntryNoun( cat, entry )
    if ( cat == "spells" ) then return "spell \""..ABP_Describe( entry ).."\""; end
    if ( cat == "macros" ) then return "macro \""..tostring( entry ).."\""; end
    return "item \""..ABP_Describe( entry ).."\"";
end

local function ABP_EntryInBank( entry )
    -- "neither equipped nor in the bags" is most often an item parked in the bank. The bank bags sit at
    -- negative indices and report no slots until the bank is open, so this reads state and moves nothing.
    if ( GetContainerItemLink == nil or GetContainerNumSlots == nil ) then return nil; end
    if ( type( entry ) ~= "table" ) then return nil; end
    for bag = -1, -4, -1 do
        local count = tonumber( GetContainerNumSlots( bag ) ) or 0;
        for pos = 1, count do
            local link = GetContainerItemLink( bag, pos );
            if ( link ~= nil ) then
                local id, name = ABP_ItemLinkParts( link );
                if ( entry[ "id" ] ~= nil and id ~= nil and tonumber( id ) == tonumber( entry[ "id" ] ) ) then
                    return "bank bag "..( -bag )..", slot "..pos;
                end
                if ( entry[ "name" ] ~= nil and name ~= nil
                    and ABP_ItemNameKey( name ) == ABP_ItemNameKey( entry[ "name" ] ) ) then
                    return "bank bag "..( -bag )..", slot "..pos;
                end
            end
        end
    end
    return nil;
end

local function ABP_MissingWhy( cat, entry )
    -- Why a load has nothing for this slot, in the wording a player reads. For an item the bank is named
    -- when the bank explains it: "not in the bags" and "parked in the bank" are different problems.
    if ( cat == "spells" ) then return ABP_EntryNoun( cat, entry ).." is not learnt at the moment"; end
    if ( cat == "macros" ) then return ABP_EntryNoun( cat, entry ).." does not exist"; end
    local why = ABP_EntryNoun( cat, entry ).." is neither equipped nor in the bags";
    local bank = ABP_EntryInBank( entry );
    if ( bank ~= nil ) then why = why.." (it is in "..bank..", so carry it to put it on a bar)"; end
    return why;
end

local function ABP_BagSpaceNote()
    -- An item action leaves a button by swapping into an empty bag slot, so full bags are the usual
    -- reason a slot will not empty. Naming the cause is the difference between a broken addon and a tip.
    if ( ABP_FindEmptyBagSlot() == nil ) then
        return " (no bag slot is empty, so an item on a button has nowhere to move to)";
    end
    return "";
end

local function ABP_ClearUnfilledSlot( slot, why, note )
    -- The profile wants something the client cannot supply, so the button goes empty. Keeping the action
    -- the previous profile left there is what reads as the load deciding things on its own, and the slot
    -- is only left filled when the client refuses to empty it.
    local tail = "";
    if ( note ~= nil ) then tail = " - "..note; end
    if ( HasAction( slot ) == nil ) then
        ABP_Print( "Slot "..ABP_SlotLabel( slot )..": "..why..", and the slot is already empty."..tail, "warn" );
        return true;
    end
    if ( ABP_EmptySlotAction( slot ) ) then
        ABP_Print( "Slot "..ABP_SlotLabel( slot )..": "..why..", so the slot is empty now."..tail, "warn" );
        return true;
    end
    local kept = ABP_KeptActionLabel( slot );
    if ( kept == nil ) then kept = "an action the addon cannot name"; end
    ABP_Print( "Slot "..ABP_SlotLabel( slot )..": "..why..", and the client would not empty the slot, which still holds "
        ..kept.."."..tail..ABP_BagSpaceNote(), "warn" );
    return false;
end

local function ABP_PlaceIntoSlot( slot, cat, entry, source )
    -- One placement attempt: empty the button, lift the entry onto the cursor, place, then read the button
    -- back. Emptying first keeps PlaceAction out of its swap path, and reading the button back is what
    -- stops an attempt that did not land from being counted as a placement. Every attempt ends with the
    -- cursor empty, so the next slot starts clean.
    if ( HasAction( slot ) ~= nil ) then ABP_EmptySlotAction( slot ); end

    ABP_PickupFrom( source );
    if ( not ABP_CursorIsFull() ) then
        ABP_ClearCursor();
        return false, "the lift found nothing at "..ABP_SourceLabel( source );
    end

    PlaceAction( slot );
    if ( ABP_CursorIsFull() ) then ABP_ClearCursor(); end

    -- A name-only spell match lands on whichever rank the book has, so that placement is checked by spell
    -- rather than by the rank string the profile stored.
    local strict = true;
    if ( cat == "spells" and source[ "path" ] == "name" ) then strict = false; end
    if ( ABP_SlotHoldsEntry( slot, cat, entry, strict ) ) then return true; end
    if ( ABP_SlotIsReadable( slot ) == false ) then
        -- The lift reported a cursor, the place ran, and the button now holds something the client will not
        -- describe. That is a placement this addon cannot disprove, so it is kept rather than cleared.
        return true;
    end
    return false, "the action lifted from "..ABP_SourceLabel( source ).." did not stay on the button";
end

local function ABP_BarSignature( slot )
    -- The key two slots are compared with, plus the label a player reads. ClassicAPI's kind+id is the
    -- exact key. When it does not answer, the tooltip name+rank is the key, normalised the same way the
    -- book keys are, so a bar slot and a stored entry compare in one namespace.
    local macro = GetActionText( slot );
    if ( macro ~= nil ) then return "macro#"..string.lower( tostring( macro ) ), "macro "..tostring( macro ); end
    local kind, id = ABP_ActionInfoTypeAndID( slot );
    if ( kind == "spell" and id ~= nil ) then return "id#spell#"..id, nil; end
    if ( kind == "item" and id ~= nil ) then return "id#item#"..id, nil; end
    local name, rank = ABP_SlotTooltip( slot );
    if ( name == nil ) then return nil, nil; end
    if ( kind == "item" ) then rank = nil; end
    local label = tostring( name );
    if ( rank ~= nil and rank ~= "" ) then label = label .. " " .. tostring( rank ); end
    return "key#"..string.lower( ABP_BaseSpellName( name ) ).." "..string.lower( rank or "" ), label;
end

local function ABP_StoredKey( cat, entry )
    -- The stored side of ABP_BarSignature. The category names the ID namespace, so a spell ID and an
    -- item ID can never compare equal.
    if ( cat == "macros" ) then return "macro#"..string.lower( tostring( entry ) ); end
    if ( type( entry ) ~= "table" ) then return "key#"..string.lower( tostring( entry ) ).." "; end
    if ( entry[ "id" ] ~= nil ) then
        if ( cat == "spells" ) then return "id#spell#"..entry[ "id" ]; end
        return "id#item#"..entry[ "id" ];
    end
    local name = entry[ "name" ];
    if ( name == nil ) then name = "?"; end
    return "key#"..string.lower( ABP_BaseSpellName( name ) ).." "..string.lower( entry[ "rank" ] or "" );
end

local function ABP_ReportDuplicateSlots( limit, store )
    -- Group the bar by signature. A group the profile wants in every slot is a planned duplicate and
    -- prints as plain text; a group with a slot the profile does not want is the stale action a load
    -- left behind, and prints as a warn. Returns the number of unplanned groups.
    local groups = {};
    local order = {};

    for slot = 1, limit do
        if ( HasAction( slot ) ~= nil ) then
            local key, label = ABP_BarSignature( slot );
            if ( key ~= nil ) then
                if ( groups[ key ] == nil ) then
                    groups[ key ] = { label = label, slots = {}, cats = {}, entries = {} };
                    order[ table.getn( order ) + 1 ] = key;
                end
                local group = groups[ key ];
                if ( group[ "label" ] == nil ) then group[ "label" ] = label; end
                local n = table.getn( group[ "slots" ] ) + 1;
                group[ "slots" ][ n ] = slot;
                local cat, entry = ABP_StoredForSlot( store, slot );
                group[ "cats" ][ n ] = cat;
                group[ "entries" ][ n ] = entry;
            end
        end
    end

    local unplanned = 0;
    for i = 1, table.getn( order ) do
        local key = order[ i ];
        local group = groups[ key ];
        local slots = group[ "slots" ];
        if ( table.getn( slots ) > 1 ) then
            local label = group[ "label" ] or ABP_KeptActionLabel( slots[ 1 ] ) or "?";
            local line = "same action ("..label..") in "..table.getn( slots ).." slots:";
            local extra = 0;
            for s = 1, table.getn( slots ) do
                local slot = slots[ s ];
                local entry = group[ "entries" ][ s ];
                if ( s > 1 ) then line = line .. ","; end
                line = line .. " slot "..ABP_SlotLabel( slot );
                if ( entry == nil ) then
                    line = line .. " (profile has nothing here)";
                    extra = extra + 1;
                elseif ( ABP_StoredKey( group[ "cats" ][ s ], entry ) ~= key ) then
                    line = line .. " (profile wants "..ABP_EntryLabel( entry )..")";
                    extra = extra + 1;
                end
            end
            if ( extra > 0 ) then
                unplanned = unplanned + 1;
                ABP_Print( line, "warn" );
            else
                ABP_Print( line );
            end
        end
    end

    return unplanned;
end

local function ABP_SaveProfileBody( store )
    local spells = {};
    local items = {};
    local macros = {};
    local counts = { spells = 0, items = 0, macros = 0 };

    -- One scan per save: the book gives spell IDs, bags and equipment give item IDs.
    ABP_ScanSpellBook();
    ABP_ScanItems();

    -- Owner is set at use time; the tooltip is never shown, only read for text.
    ABP_Tooltip:SetOwner( UIParent, "ANCHOR_NONE" );

    for slot = 1, ABP_ActionSlotLimit() do
        if ( HasAction( slot ) ~= nil ) then
            local macroName = GetActionText( slot );
            if ( macroName ~= nil ) then
                macros[ slot ] = macroName;
                counts[ "macros" ] = counts[ "macros" ] + 1;
            else
                ABP_Tooltip:ClearLines();
                ABP_Tooltip:SetAction( slot );

                PickupAction( slot );
                local isSpell = CursorHasSpell();
                PlaceAction( slot );

                local name = nil;
                local rank = nil;
                if ( ABP_TooltipTextLeft1:IsShown() ) then name = ABP_TooltipTextLeft1:GetText(); end
                if ( ABP_TooltipTextRight1:IsShown() ) then rank = ABP_TooltipTextRight1:GetText(); end

                if ( name == nil ) then
                    -- A slot the tooltip cannot name is not restorable; report it instead of storing nil.
                    ABP_Print( "Slot "..ABP_SlotLabel( slot )..": the tooltip gave no name, skipping this button.", "warn" );
                elseif ( isSpell ) then
                    spells[ slot ] = { id = ABP_SpellIDForSlot( slot, name, rank ), name = name, rank = rank };
                    counts[ "spells" ] = counts[ "spells" ] + 1;
                else
                    items[ slot ] = { id = ABP_ItemIDForSlot( slot, name ), name = name };
                    counts[ "items" ] = counts[ "items" ] + 1;
                end
            end
        end
    end

    store[ "spells" ] = spells;
    store[ "items" ] = items;
    store[ "macros" ] = macros;

    -- Stamp only after the walk finished, so a save that raised half way never claims to be the
    -- new format. ABP_Layout itself is untouched: versioning is per profile.
    store[ "version" ] = ABP_SCHEMA_VERSION;

    return counts;
end

function ABP_SaveProfile( profileName )
    if ( ABP_PlayerName == nil ) then
        ABP_Print( "Turtle ActionBarProfiles has not loaded its saved variables yet.", "error" );
        return;
    end
    if ( profileName == nil or profileName == "" ) then
        ABP_Print( "A profile name is required: /abp save [profileName]", "warn" );
        return;
    end

    if ( ABP_Layout == nil ) then ABP_Layout = {}; end
    if ( ABP_Layout[ ABP_PlayerName ] == nil ) then ABP_Layout[ ABP_PlayerName ] = {}; end

    local store = {};
    ABP_Layout[ ABP_PlayerName ][ profileName ] = store;

    -- The save reads each button by picking it up, so a cursor that already holds something from the
    -- player's own dragging would be filed into the profile as the button's action. ClearCursor puts an
    -- item back where it came from, so nothing is lost by starting clean.
    ABP_ClearCursor();

    -- Pickup* only behaves while autoSelfCast is off. Restore on every exit, pcall exit included.
    local scStatus = GetCVar( "autoSelfCast" );
    SetCVar( "autoSelfCast", 0 );

    local ok, counts = pcall( ABP_SaveProfileBody, store );

    SetCVar( "autoSelfCast", scStatus );
    ABP_ClearCursor();

    if ( not ok ) then
        ABP_Print( "Saving \""..profileName.."\" failed: "..tostring(counts), "error" );
        return;
    end
    ABP_Print( "Profile \""..profileName.."\" has been saved: "..counts[ "spells" ].." spells, "..counts[ "items" ].." items, "..counts[ "macros" ].." macros." );
end

function ABP_MigrateStore( store )
    -- Version 1 is the original addon: no stamp, items as plain display strings, spell entries that
    -- can have no name. Normalising in memory keeps an existing player's ABP_Layout readable; the
    -- caller stamps the version only after a clean round-trip, so a profile that fails to load is
    -- never recorded as a format it does not have.
    local version = tonumber( store[ "version" ] ) or 1;

    if ( type( store[ "items" ] ) == "table" ) then
        for slot, entry in pairs( store[ "items" ] ) do
            if ( type( entry ) == "string" ) then
                store[ "items" ][ slot ] = { name = entry };
            end
        end
    end

    if ( type( store[ "spells" ] ) == "table" ) then
        for slot, entry in pairs( store[ "spells" ] ) do
            if ( type( entry ) == "string" ) then
                store[ "spells" ][ slot ] = { name = entry };
            end
        end
    end

    return version;
end

local function ABP_FillMissingIDs( store )
    -- Migration writes ids, not only the stamp. The scans the load just ran turn a legacy name+rank
    -- spell into a spell ID and a display-name item into an item ID, so the next load takes the ID
    -- path and a version 2 stamp means what it says. Entries that resolve to nothing keep names only.
    local filled = 0;

    if ( type( store[ "spells" ] ) == "table" ) then
        for slot, entry in pairs( store[ "spells" ] ) do
            if ( type( entry ) == "table" and entry[ "id" ] == nil and entry[ "name" ] ~= nil ) then
                local id = ABP_SpellIDFromNames( entry[ "name" ], entry[ "rank" ] );
                if ( id ~= nil ) then
                    entry[ "id" ] = id;
                    filled = filled + 1;
                end
            end
        end
    end

    if ( type( store[ "items" ] ) == "table" ) then
        for slot, entry in pairs( store[ "items" ] ) do
            if ( type( entry ) == "table" and entry[ "id" ] == nil and entry[ "name" ] ~= nil ) then
                local loc = ABP_BagNameToLoc[ ABP_ItemNameKey( entry[ "name" ] ) ];
                local id = ( loc ~= nil and loc[ "id" ] ) or nil;
                if ( id == nil ) then
                    local invSlot = ABP_EquipNameToSlot[ ABP_ItemNameKey( entry[ "name" ] ) ];
                    if ( invSlot ~= nil ) then id = ABP_InventoryItemID( invSlot ); end
                end
                if ( id ~= nil ) then
                    entry[ "id" ] = id;
                    filled = filled + 1;
                end
            end
        end
    end

    return filled;
end

local function ABP_LoadProfileBody( store )
    ABP_ScanSpellBook();
    ABP_ScanItems();

    -- A profile saved before IDs existed carries names only, so the scans this load just ran write the
    -- ids in. The version stamp is written by ABP_LoadProfile only after a clean round-trip, so a load
    -- that raises never records a format the profile does not have.
    local filled = ABP_FillMissingIDs( store );

    local limit = ABP_ActionSlotLimit();

    local placed = 0;
    local cleared = 0;
    local missing = 0;
    local failedKept = 0;
    local failedMissing = 0;
    local drift = 0;

    -- The lowest slot the profile wants an item in. One stack cannot sit on two buttons, so a slot that
    -- shares an item with another slot reads as that sentence instead of a resolver failure to guess at.
    local sharedItemSlot = {};
    if ( type( store[ "items" ] ) == "table" ) then
        for slot, entry in pairs( store[ "items" ] ) do
            local key = ABP_StoredKey( "items", entry );
            local seen = tonumber( sharedItemSlot[ key ] );
            if ( seen == nil or tonumber( slot ) < seen ) then sharedItemSlot[ key ] = tonumber( slot ); end
        end
    end

    for slot = 1, limit do
        local cat, entry = ABP_StoredForSlot( store, slot );

        if ( cat == nil ) then
            -- The profile has nothing for this slot, so the slot ends empty: keeping the action of the
            -- profile that was loaded before is the bug this load exists to fix.
            if ( HasAction( slot ) ~= nil ) then
                if ( ABP_EmptySlotAction( slot ) ) then
                    cleared = cleared + 1;
                else
                    failedKept = failedKept + 1;
                    ABP_Print( "Slot "..ABP_SlotLabel( slot )..": the profile has nothing for this slot and the client would not empty it, "
                        .."leaving the slot as it is."..ABP_BagSpaceNote(), "warn" );
                end
            end
        elseif ( ABP_SlotHoldsEntry( slot, cat, entry, true ) ) then
            -- The button already holds exactly what the profile wants, so nothing is picked up: loading
            -- the layout the bars are already in moves nothing and can lose nothing.
            placed = placed + 1;
        else
            -- An item is lifted from wherever it sits at this instant, and the placement before this one
            -- may have moved it between the bags, the character and the bars, so the locations are read
            -- again for every item entry.
            if ( cat == "items" ) then ABP_ScanItems(); end

            local source = ABP_ResolveEntry( cat, entry, store, limit, slot );
            if ( source == nil ) then
                missing = missing + 1;
                local note = nil;
                if ( cat == "items" ) then
                    local shared = sharedItemSlot[ ABP_StoredKey( "items", entry ) ];
                    if ( shared ~= nil and shared ~= slot ) then
                        note = "the profile wants the same item in slot "..ABP_SlotLabel( shared )..", and one stack sits on one button";
                    end
                end
                if ( not ABP_ClearUnfilledSlot( slot, ABP_MissingWhy( cat, entry ), note ) ) then
                    failedMissing = failedMissing + 1;
                end
            else
                -- The button is emptied, lifted onto and placed by one attempt that reads the button back,
                -- so a placement that did not land is never counted as one that did.
                local placedOk, why = ABP_PlaceIntoSlot( slot, cat, entry, source );
                if ( not placedOk ) then
                    -- The thing can have moved under the attempt: emptying a button pushes an item off it
                    -- into a bag, so the entry is resolved again before the slot is given up on. One retry
                    -- only, so a client that will not take the action cannot loop here.
                    if ( cat == "items" ) then ABP_ScanItems(); end
                    local again = ABP_ResolveEntry( cat, entry, store, limit, slot );
                    if ( again ~= nil ) then
                        source = again;
                        placedOk, why = ABP_PlaceIntoSlot( slot, cat, entry, source );
                    end
                end

                if ( placedOk ) then
                    placed = placed + 1;
                    if ( cat == "spells" and source[ "path" ] == "name" ) then
                        -- Rank drift is printed, not hidden: a Turtle retune moves rank words, and a
                        -- name-only match lands on whichever rank the book has, not the saved one.
                        drift = drift + 1;
                        ABP_Print( "Slot "..ABP_SlotLabel( slot )..": spell \""..ABP_Describe( entry )
                            .."\" matched the book by name only, rank \""..tostring( entry[ "rank" ] )
                            .."\" is not in the book.", "warn" );
                    elseif ( source[ "kind" ] == "bar" ) then
                        ABP_Print( "Slot "..ABP_SlotLabel( slot )..": "..ABP_EntryNoun( cat, entry )
                            .." was moved from slot "..ABP_SlotLabel( source[ "index" ] )..", the only place the client had it." );
                    end
                else
                    -- The profile wants this entry and the client would not take it, so the slot ends empty
                    -- instead of holding the action of the profile that was loaded before.
                    missing = missing + 1;
                    if ( not ABP_ClearUnfilledSlot( slot, why ) ) then failedMissing = failedMissing + 1; end
                end
            end
        end
    end

    ABP_SpellBookNameToIndex = {};
    ABP_SpellBookNameOnlyToIndex = {};
    ABP_SpellBookIDToIndex = {};
    ABP_SpellBookIndexToID = {};
    ABP_SpellBookRankToIndex = {};
    ABP_EquipNameToSlot = {};
    ABP_EquipIDToSlot = {};
    ABP_BagNameToLoc = {};
    ABP_BagIDToLoc = {};

    -- The bar is grouped after every placement, so the slot that kept an action the profile does not
    -- want shows up beside the slot that has the same action: the pair a player sees as a duplicate.
    local unplanned = ABP_ReportDuplicateSlots( limit, store );

    return placed, cleared, missing, failedKept, failedMissing, drift, filled, unplanned;
end

function ABP_LoadProfile( profileName )
    if ( ABP_PlayerName == nil ) then
        ABP_Print( "Turtle ActionBarProfiles has not loaded its saved variables yet.", "error" );
        return;
    end
    if ( profileName == nil or profileName == "" ) then
        ABP_Print( "A profile name is required: /abp load [profileName]", "warn" );
        return;
    end
    if ( ABP_Layout == nil or ABP_Layout[ ABP_PlayerName ] == nil or ABP_Layout[ ABP_PlayerName ][ profileName ] == nil ) then
        ABP_Print( "Profile \""..profileName.."\" has not been saved previously and cannot be loaded.", "warn" );
        return;
    end

    local store = ABP_Layout[ ABP_PlayerName ][ profileName ];
    local readVersion = ABP_MigrateStore( store );

    -- Every placement in the load checks the cursor, so the load starts with an empty one: an action the
    -- player was dragging when the load ran would otherwise be placed on a button of this profile.
    ABP_ClearCursor();

    local scStatus = GetCVar( "autoSelfCast" );
    SetCVar( "autoSelfCast", 0 );

    local ok, placed, cleared, missing, failedKept, failedMissing, drift, filled, unplanned = pcall( ABP_LoadProfileBody, store );

    SetCVar( "autoSelfCast", scStatus );
    ABP_ClearCursor();

    if ( not ok ) then
        ABP_Print( "Loading \""..profileName.."\" failed: "..tostring(placed), "error" );
        return;
    end

    -- Stamping is the commit point of a migration: only a load that ran to the end rewrites format.
    store[ "version" ] = ABP_SCHEMA_VERSION;
    if ( readVersion < ABP_SCHEMA_VERSION ) then
        ABP_Print( "Profile \""..profileName.."\" was saved in the old name-only format and has been migrated to the ID-based format." );
    end
    if ( filled > 0 ) then
        ABP_Print( "Profile \""..profileName.."\" gained "..filled.." stable ID(s): the next load resolves those entries by ID instead of by name." );
    end
    if ( missing > 0 ) then
        -- The load never leaves the previous profile's action in a slot it could not fill: an unexplained
        -- leftover is what reads as the addon deciding the layout itself.
        ABP_Print( "Profile \""..profileName.."\" has "..missing.." entry(s) the client cannot place; each of those slots was emptied so the bars hold only this profile." );
    end
    ABP_Print( "Profile \""..profileName.."\" has been loaded: "..placed.." slot(s) placed, "..cleared.." slot(s) emptied, "
        ..missing.." entry(s) not available ("..( missing - failedMissing ).." of those slots emptied), "
        ..( failedKept + failedMissing ).." slot(s) that would not empty, "..drift.." spell(s) matched by name only, "
        ..unplanned.." action(s) the profile does not want." );
end

local function ABP_HasElements( T )
    for _ in pairs( T ) do
        return 1;
    end
    return 0;
end

function ABP_ListProfiles()
    if ( ABP_PlayerName == nil ) then
        ABP_Print( "Turtle ActionBarProfiles has not loaded its saved variables yet.", "error" );
        return;
    end
    if ( ABP_Layout == nil or ABP_Layout[ ABP_PlayerName ] == nil or ABP_HasElements( ABP_Layout[ ABP_PlayerName ] ) == 0 ) then
        ABP_Print( "You have no profiles saved for this character." );
        return;
    end

    ABP_Print( "This character has following profiles saved:" );
    for profileName in pairs( ABP_Layout[ ABP_PlayerName ] ) do
        ABP_Print( profileName );
    end
end

function ABP_RemoveProfile( profileName )
    if ( ABP_PlayerName == nil ) then
        ABP_Print( "Turtle ActionBarProfiles has not loaded its saved variables yet.", "error" );
        return;
    end
    if ( ABP_Layout == nil or ABP_Layout[ ABP_PlayerName ] == nil or ABP_Layout[ ABP_PlayerName ][ profileName ] == nil ) then
        ABP_Print( "You have no profile '"..profileName.."' saved for this character.", "warn" );
        return;
    end

    ABP_Layout[ ABP_PlayerName ][ profileName ] = nil;
    ABP_Print( "Profile '"..profileName.."' has been removed." );
end

local function ABP_BoundsBody()
    -- Field notes for docs/COMPATIBILITY.md: this is what the client reports, probed not called.
    ABP_Print( "GetNumActionBars = "..tostring( GetNumActionBars and GetNumActionBars() ) );
    ABP_Print( "GetMaxActionButtons = "..tostring( GetMaxActionButtons and GetMaxActionButtons() ) );
    ABP_Print( "HasBonusActionBar = "..tostring( HasBonusActionBar and HasBonusActionBar() ) );
    ABP_Print( "C_ActionBar GetNumBars = "..tostring( ABP_Call( C_ActionBar, "GetNumBars" ) ) );
    ABP_Print( "ABP slot limit = "..ABP_ActionSlotLimit() );
end

function ABP_Bounds()
    local ok, err = pcall( ABP_BoundsBody );
    if ( not ok ) then
        ABP_Print( "Reading the client bounds failed: "..tostring(err), "error" );
    end
end

local function ABP_DiagProbe( label, fn, ... )
    -- One field-note line per probe. Missing globals print ABSENT and raising calls print RAISED, so a
    -- client without SuperWoW or ClassicAPI still runs the whole list without a Lua error.
    if ( type( fn ) ~= "function" ) then
        ABP_Print( label.." = ABSENT", "warn" );
        return;
    end
    local args = { ... };
    local rets = { pcall( fn, unpack( args ) ) };
    if ( rets[1] ~= true ) then
        ABP_Print( label.." = RAISED "..tostring(rets[2]), "warn" );
        return;
    end
    local text = nil;
    for i = 2, table.getn( rets ) do
        local value = rets[i];
        local piece = tostring( value );
        if ( type( value ) == "number" ) then piece = piece.."[number]"; end
        if ( text == nil ) then text = piece; else text = text..", "..piece; end
    end
    ABP_Print( label.." = "..( text or "no returns" ) );
end

local function ABP_DiagTableMethod( tab, method, label )
    -- ClassicAPI tables are 3.x-style methods. A table or method this client does not have is itself
    -- the field note, so absence is printed as a result instead of treated as a failure.
    if ( type( tab ) ~= "table" ) then
        ABP_Print( label.." = table absent", "warn" );
        return;
    end
    if ( type( tab[ method ] ) ~= "function" ) then
        ABP_Print( label.." = method absent", "warn" );
        return;
    end
    local value = ABP_Call( tab, method );
    ABP_Print( label.." = "..tostring(value).." ("..type(value)..")" );
end

local function ABP_DiagSlots()
    -- Walk past the limit ABP uses: the slots between the limit and the last real action are the
    -- ClassicAPI bonus bar, which is the row no string table can answer.
    local limit = ABP_ActionSlotLimit();
    local used = 0;
    local first = nil;
    local last = nil;
    for slot = 1, limit + 24 do
        if ( HasAction( slot ) ~= nil ) then
            used = used + 1;
            if ( first == nil ) then first = slot; end
            last = slot;
        end
    end
    ABP_Print( "ABP slot limit = "..limit.." (floor "..ABP_FALLBACK_SLOTS.." when nothing reports)" );
    ABP_Print( "HasAction non-nil: "..used.." slots, "..tostring(first).." to "..tostring(last) );
end

local function ABP_DiagFrames()
    -- Bar geometry is only visible through the button frames: a family printing 0/12 is a bar the
    -- client does not draw, which is how the 12-per-bar assumption gets checked in game.
    local families = { "ActionButton", "BonusActionButton", "MultiBarRightButton", "MultiBarLeftButton", "ShapedBar_Button", "ExtraActionButtonButton" };
    for f = 1, table.getn( families ) do
        local family = families[ f ];
        local found = 0;
        for i = 1, 12 do
            if ( getglobal( family .. i ) ~= nil ) then found = found + 1; end
        end
        ABP_Print( "frame family "..family..": "..found.."/12" );
    end
end

local function ABP_DiagActionInfo()
    -- GetActionInfo's return shape has to be answered from real slots, so the probe takes one macro
    -- slot and one non-macro slot from the bar the player is looking at.
    local macroSlot = nil;
    local otherSlot = nil;
    for slot = 1, ABP_ActionSlotLimit() do
        if ( HasAction( slot ) ~= nil ) then
            if ( GetActionText( slot ) ~= nil ) then
                if ( macroSlot == nil ) then macroSlot = slot; end
            elseif ( otherSlot == nil ) then
                otherSlot = slot;
            end
        end
    end
    if ( macroSlot ~= nil ) then
        ABP_DiagProbe( "GetActionInfo(macro slot "..macroSlot..")", GetActionInfo, macroSlot );
        -- The macro row uses a name that is really on the bar, which is what SuperWoW's
        -- pickup-by-name path needs, plus a name nobody can have.
        local name = GetActionText( macroSlot );
        ABP_DiagProbe( "GetMacroIndexByName("..name..")", GetMacroIndexByName, name );
        ABP_DiagProbe( "GetSuperMacroInfo("..name..", texture)", GetSuperMacroInfo, name, "texture" );
    end
    if ( otherSlot ~= nil ) then
        ABP_DiagProbe( "GetActionInfo(non-macro slot "..otherSlot..")", GetActionInfo, otherSlot );
    end
    ABP_DiagProbe( "GetSuperMacroInfo(__abp_missing__, texture)", GetSuperMacroInfo, "__abp_missing__", "texture" );
end

local function ABP_DiagLinkParse()
    -- The item scan reads the ID and the name out of the item link, so the pattern gets a printed line
    -- rather than a silent miss: the first bag item on the bars is parsed and both halves are shown.
    if ( GetContainerItemLink == nil or GetContainerNumSlots == nil ) then
        ABP_Print( "GetContainerItemLink = ABSENT" );
        return;
    end
    local bags = tonumber( NUM_BAG_SLOTS ) or 4;
    for bag = 0, bags do
        for pos = 1, ( tonumber( GetContainerNumSlots( bag ) ) or 0 ) do
            local link = GetContainerItemLink( bag, pos );
            if ( link ~= nil ) then
                local id, name = ABP_ItemLinkParts( link );
                ABP_Print( "item link parse ("..bag..","..pos.."): id = "..tostring( id ) ..", name = "..tostring( name ) );
                return;
            end
        end
    end
    ABP_Print( "item link parse: no bag item to parse" );
end

local function ABP_DiagCursor()
    ABP_DiagProbe( "GetCursorInfo", GetCursorInfo );
    ABP_DiagProbe( "CursorHasItem", CursorHasItem );
    ABP_DiagProbe( "CursorHasSpell", CursorHasSpell );
    ABP_DiagProbe( "CursorHasMoney", CursorHasMoney );
    ABP_DiagProbe( "CursorHasMacro", CursorHasMacro );
    ABP_DiagProbe( "DeleteCursorItem", DeleteCursorItem );
end

local function ABP_DiagBody()
    -- One paste fills the field notes in docs/COMPATIBILITY.md. Read-only: nothing here picks
    -- anything up, sets a CVar, or touches SavedVariables.
    ABP_Print( "== ABP diag: "..UnitName( "player" ).." "..UnitClass( "player" ).." "..UnitLevel( "player" ).." on "..GetRealmName() );
    ABP_Print( "client build = "..tostring( GetBuildInfo() ) );
    ABP_Print( "MAX_SKILLLINE_TABS = "..tostring( MAX_SKILLLINE_TABS )..", NUM_BAG_SLOTS = "..tostring( NUM_BAG_SLOTS ) );
    ABP_DiagProbe( "GetNumActionBars", GetNumActionBars );
    ABP_DiagProbe( "GetMaxActionButtons", GetMaxActionButtons );
    ABP_DiagProbe( "HasBonusActionBar", HasBonusActionBar );
    ABP_DiagProbe( "GetActionBarPage", GetActionBarPage );
    ABP_DiagTableMethod( C_ActionBar, "GetNumBars", "C_ActionBar.GetNumBars" );
    ABP_DiagSlots();
    ABP_DiagFrames();
    ABP_DiagProbe( "GetSpellName(1,spell)", GetSpellName, 1, BOOKTYPE_SPELL );
    ABP_DiagProbe( "GetSpellTabInfo(1)", GetSpellTabInfo, 1 );
    ABP_DiagTableMethod( C_SpellBook, "GetNumSpellBookSpells", "C_SpellBook.GetNumSpellBookSpells" );
    ABP_DiagProbe( "GetInventoryItemID(player,1)", GetInventoryItemID, "player", 1 );
    ABP_DiagProbe( "GetInventoryItemID(1)", GetInventoryItemID, 1 );
    ABP_DiagProbe( "GetContainerItemID(0,1)", GetContainerItemID, 0, 1 );
    ABP_DiagLinkParse();
    ABP_DiagActionInfo();
    ABP_DiagCursor();
    ABP_Print( "autoSelfCast = "..tostring( GetCVar( "autoSelfCast" ) ) );
end

function ABP_Diag()
    local ok, err = pcall( ABP_DiagBody );
    if ( not ok ) then
        ABP_Print( "The diagnostic run stopped: "..tostring(err), "error" );
    end
end

function ABP_Cursor()
    local ok, err = pcall( ABP_DiagCursor );
    if ( not ok ) then
        ABP_Print( "Reading the cursor failed: "..tostring(err), "error" );
    end
end

local function ABP_SlotFact( slot )
    -- One slot read without touching the cursor: the texture the client draws, the tooltip text, and
    -- ClassicAPI's kind/id. Two slots showing the same icon are only visible as a texture path, so every
    -- line prints the texture, and the book index printed is the index a load would place from.
    local fact = { slot = slot, has = ( HasAction( slot ) ~= nil ) };
    fact[ "macro" ] = GetActionText( slot );
    fact[ "texture" ] = ( GetActionTexture ~= nil and tostring( GetActionTexture( slot ) ) ) or "ABSENT";
    fact[ "kind" ], fact[ "id" ] = ABP_ActionInfoTypeAndID( slot );
    fact[ "name" ] = nil;
    fact[ "rank" ] = nil;
    if ( fact[ "has" ] and fact[ "macro" ] == nil ) then
        fact[ "name" ], fact[ "rank" ] = ABP_SlotTooltip( slot );
    end
    fact[ "book" ] = nil;
    if ( fact[ "kind" ] == "spell" ) then
        -- One resolver for both probes, so inspect reports the book index a load would really place.
        fact[ "book" ] = ABP_ResolveSpellEntry( { id = fact[ "id" ], name = fact[ "name" ], rank = fact[ "rank" ] } );
    end
    return fact;
end

local function ABP_InspectBody( rest )
    -- Tokens are a profile name and slot numbers, so "/abp inspect frost 51 52" reads two slots and
    -- compares them with the profile. No numbers walks every slot with an action, which is the set a
    -- load touches. Nothing is picked up: this probe cannot move an action.
    local profile = nil;
    local from = nil;
    local to = nil;
    for token in gfind( rest, "%S+" ) do
        local number = tonumber( token );
        if ( number ~= nil ) then
            if ( from == nil ) then
                from = number;
                to = number;
            else
                to = number;
            end
        elseif ( profile == nil ) then
            profile = token;
        end
    end

    local store = nil;
    if ( profile ~= nil ) then
        if ( ABP_Layout[ ABP_PlayerName ] ~= nil and ABP_Layout[ ABP_PlayerName ][ profile ] ~= nil ) then
            store = ABP_Layout[ ABP_PlayerName ][ profile ];
        else
            ABP_Print( "There is no profile \""..profile.."\" to compare the bars with.", "warn" );
            profile = nil;
        end
    end

    ABP_ScanSpellBook();

    local limit = ABP_ActionSlotLimit();
    if ( from == nil ) then
        from = 1;
        to = limit;
    end
    if ( from > to ) then
        local swap = from;
        from = to;
        to = swap;
    end
    if ( to > limit ) then to = limit; end

    local reported = 0;
    local textures = {};
    for slot = from, to do
        local fact = ABP_SlotFact( slot );
        local cat, entry = ABP_StoredForSlot( store, slot );
        if ( fact[ "has" ] or entry ~= nil ) then
            reported = reported + 1;
            local barLabel = ABP_EntryLabel( { name = fact[ "name" ], rank = fact[ "rank" ] } );
            if ( not fact[ "has" ] ) then
                barLabel = "empty";
            elseif ( fact[ "macro" ] ~= nil ) then
                barLabel = "macro "..tostring( fact[ "macro" ] );
            end
            ABP_Print( "slot "..ABP_SlotLabel( slot )..": texture = "..tostring( fact[ "texture" ] ).." | bar = "..barLabel.." | kind = "..tostring( fact[ "kind" ] ).." id = "..tostring( fact[ "id" ] ).." book = "..tostring( fact[ "book" ] ) );
            if ( entry ~= nil ) then
                local storedLabel = ABP_EntryLabel( entry );
                local storedText = storedLabel;
                if ( type( entry ) == "table" and entry[ "id" ] ~= nil ) then
                    storedText = storedText .. " (id " .. entry[ "id" ] .. ")";
                end
                ABP_Print( "    profile "..tostring( profile ).." stores "..cat.." "..storedText );
                if ( fact[ "has" ] and storedLabel ~= barLabel ) then
                    ABP_Print( "    slot "..ABP_SlotLabel( slot ).." differs: bar "..barLabel..", profile "..storedLabel, "warn" );
                end
            end
            local tex = tostring( fact[ "texture" ] );
            if ( textures[ tex ] == nil ) then
                textures[ tex ] = "slot "..slot.." "..barLabel;
            else
                textures[ tex ] = textures[ tex ].." | slot "..slot.." "..barLabel;
            end
        end
    end

    local shared = 0;
    for tex, line in pairs( textures ) do
        if ( string.find( line, "|" ) ~= nil ) then
            shared = shared + 1;
            ABP_Print( "shared texture "..tex..": "..line, "warn" );
        end
    end
    ABP_Print( "inspect: "..reported.." slot(s) reported, "..shared.." texture(s) shared between slots." );

    ABP_SpellBookNameToIndex = {};
    ABP_SpellBookNameOnlyToIndex = {};
    ABP_SpellBookIDToIndex = {};
    ABP_SpellBookIndexToID = {};
    ABP_SpellBookRankToIndex = {};
end

function ABP_Inspect( rest )
    -- Read-only: no pickup, no CVar, no SavedVariables write. The tooltip is the only state touched,
    -- and it is left owned by UIParent exactly as the save path leaves it.
    if ( ABP_PlayerName == nil ) then
        ABP_Print( "Turtle ActionBarProfiles has not loaded its saved variables yet.", "error" );
        return;
    end
    local ok, err = pcall( ABP_InspectBody, rest );
    if ( not ok ) then
        ABP_Print( "The inspect run stopped: "..tostring(err), "error" );
    end
end

local function ABP_CheckBody( profileName )
    -- Read-only plan for one profile: what a load would place, what it cannot place, and what the bars
    -- are holding right now. No pickup, no CVar, no SavedVariables write, so the check runs on the
    -- character the duplicates are on without moving anything.
    local store = ABP_Layout[ ABP_PlayerName ][ profileName ];
    local limit = ABP_ActionSlotLimit();

    ABP_ScanSpellBook();
    ABP_ScanItems();

    local placeable = 0;
    local unplaceable = 0;

    for slot = 1, limit do
        local cat, entry = ABP_StoredForSlot( store, slot );
        if ( entry ~= nil ) then
            -- One resolver for the plan and the load, so the plan is the load's decision printed before
            -- anything moves. The load re-reads the item locations per entry, so a bag slot printed here
            -- can move during the load; the source it printed is the source at the time of the check.
            local source = ABP_ResolveEntry( cat, entry, store, limit, slot );
            if ( source == nil ) then
                unplaceable = unplaceable + 1;
                local kept = ABP_KeptActionLabel( slot );
                local keptNote = "";
                if ( kept ~= nil ) then keptNote = ", which keeps "..kept.." until then"; end
                ABP_Print( "slot "..ABP_SlotLabel( slot )..": profile stores "..ABP_Describe( entry ).." | "..ABP_MissingWhy( cat, entry )
                    ..", so the load empties the slot"..keptNote, "warn" );
            else
                placeable = placeable + 1;
                local note = "";
                if ( source[ "path" ] == "bar" ) then
                    note = " - moved from a button the profile has no entry for";
                elseif ( ABP_SlotHoldsEntry( slot, cat, entry, true ) ) then
                    note = " - already on the button, nothing is lifted";
                end
                ABP_Print( "slot "..ABP_SlotLabel( slot )..": profile stores "..ABP_Describe( entry ).." | a load places from "
                    ..ABP_SourceLabel( source ).." (path "..tostring( source[ "path" ] )..")"..note );
            end
        end
    end

    local unplanned = ABP_ReportDuplicateSlots( limit, store );
    ABP_Print( "check \""..profileName.."\": "..placeable.." entry(s) placeable, "..unplaceable.." entry(s) a load cannot place (those slots get emptied), "
        ..unplanned.." action(s) on the bars the profile does not want." );

    ABP_SpellBookNameToIndex = {};
    ABP_SpellBookNameOnlyToIndex = {};
    ABP_SpellBookIDToIndex = {};
    ABP_SpellBookIndexToID = {};
    ABP_SpellBookRankToIndex = {};
    ABP_EquipNameToSlot = {};
    ABP_EquipIDToSlot = {};
    ABP_BagNameToLoc = {};
    ABP_BagIDToLoc = {};
end

function ABP_CheckProfile( profileName )
    -- The investigation tool for a switch that left duplicates: the plan a load would run and the bar as
    -- it stands, printed before anything is moved, so the slot that kept an action gets named.
    if ( ABP_PlayerName == nil ) then
        ABP_Print( "Turtle ActionBarProfiles has not loaded its saved variables yet.", "error" );
        return;
    end
    if ( profileName == nil or profileName == "" ) then
        ABP_Print( "A profile name is required: /abp check [profileName]", "warn" );
        return;
    end
    if ( ABP_Layout == nil or ABP_Layout[ ABP_PlayerName ] == nil or ABP_Layout[ ABP_PlayerName ][ profileName ] == nil ) then
        ABP_Print( "There is no profile \""..profileName.."\" to check.", "warn" );
        return;
    end
    local ok, err = pcall( ABP_CheckBody, profileName );
    if ( not ok ) then
        ABP_Print( "The check run stopped: "..tostring(err), "error" );
    end
end

local function ABP_ClearTestBody( slot )
    -- Field notes for the slot-clearing rows in docs/COMPATIBILITY.md: one slot, every technique, printed
    -- in the order the load uses them. Destructive, so the warning prints before anything is moved.
    ABP_Print( "cleartest slot "..slot..": this removes the action in that slot if any attempt works.", "warn" );

    local scStatus = GetCVar( "autoSelfCast" );
    SetCVar( "autoSelfCast", 0 );

    ABP_Print( "slot "..slot.." before: HasAction = "..tostring( HasAction( slot ) ) );

    PickupAction( slot );
    ABP_Print( "after PickupAction: HasAction = "..tostring( HasAction( slot ) ).." cursor "..ABP_CursorState() );

    ClearCursor();
    ABP_Print( "attempt 1 (ClearCursor): HasAction = "..tostring( HasAction( slot ) ).." cursor "..ABP_CursorState() );

    if ( HasAction( slot ) ~= nil ) then
        PickupAction( slot );
        local bag, pos = ABP_FindEmptyBagSlot();
        if ( bag ~= nil ) then
            PickupContainerItem( bag, pos );
            ABP_Print( "attempt 2 (swap into bag "..bag..", slot "..pos.."): HasAction = "..tostring( HasAction( slot ) ).." cursor "..ABP_CursorState() );
        else
            ABP_Print( "attempt 2 skipped: no empty bag slot", "warn" );
        end
        ClearCursor();
    end

    if ( HasAction( slot ) ~= nil ) then
        PickupAction( slot );
        local canDelete = ( DeleteCursorItem ~= nil and ( CursorHasItem == nil or not CursorHasItem() ) );
        ABP_Print( "attempt 3 (DeleteCursorItem): API = "..tostring( DeleteCursorItem ~= nil ).." item-guarded = "..tostring( canDelete ) );
        if ( canDelete ) then pcall( DeleteCursorItem ); end
        ClearCursor();
        ABP_Print( "attempt 3 result: HasAction = "..tostring( HasAction( slot ) ).." cursor "..ABP_CursorState() );
    end

    if ( HasAction( slot ) ~= nil ) then
        -- Probe-only attempt: swap the picked-up action with a book spell. If the client lets the
        -- swap take the bar action off the bar, a spell slot has a clearing path; if it refuses a
        -- non-empty cursor, nothing happens. Only measured here, never run by a load, because a
        -- client that accepts the swap would write the bar action into the spellbook.
        PickupAction( slot );
        local bookIndex = 1;
        if ( GetSpellTabInfo ~= nil ) then
            local tabName, tabTip, offset, numSpells = GetSpellTabInfo( 1 );
            if ( numSpells ~= nil and numSpells > 0 ) then bookIndex = offset + 1; end
        end
        if ( PickupSpell ~= nil ) then
            pcall( PickupSpell, bookIndex, BOOKTYPE_SPELL );
            ABP_Print( "attempt 4 (PickupSpell swap with book slot "..bookIndex.."): HasAction = "..tostring( HasAction( slot ) ).." cursor "..ABP_CursorState() );
            ClearCursor();
            ABP_Print( "attempt 4 result: HasAction = "..tostring( HasAction( slot ) ).." cursor "..ABP_CursorState() );
        else
            ABP_Print( "attempt 4 skipped: PickupSpell absent", "warn" );
        end
    end

    SetCVar( "autoSelfCast", scStatus );
    ClearCursor();
    ABP_Print( "cleartest slot "..slot.." final: HasAction = "..tostring( HasAction( slot ) ).." cursor "..ABP_CursorState() );
end

function ABP_ClearTest( slotText )
    -- Which call empties a bar slot is the open row in the field notes, and the load path depends on the
    -- answer, so the probe is permanent. It is destructive on one slot: the slot number is required, and
    -- an empty slot is refused so a stray number cannot pick an action up from a slot nobody means.
    local slot = tonumber( slotText );
    if ( slot == nil ) then
        ABP_Print( "A slot number is required: /abp cleartest 12", "warn" );
        return;
    end
    if ( HasAction( slot ) == nil ) then
        ABP_Print( "Slot "..ABP_SlotLabel( slot ).." is already empty, nothing to test.", "warn" );
        return;
    end

    local ok, err = pcall( ABP_ClearTestBody, slot );
    if ( not ok ) then
        ABP_Print( "The cleartest run stopped: "..tostring(err), "error" );
    end
end

local function ABP_SummarizeCategory( store, cat )
    local tbl = store[ cat ];
    if ( type( tbl ) ~= "table" ) then return cat..": no table"; end
    local n = 0;
    local withID = 0;
    local plain = 0;
    local first = nil;
    local last = nil;
    for slot, entry in pairs( tbl ) do
        if ( type( slot ) == "number" ) then
            n = n + 1;
            if ( type( entry ) == "string" ) then plain = plain + 1; end
            if ( type( entry ) == "table" and entry[ "id" ] ~= nil ) then withID = withID + 1; end
            if ( first == nil or slot < first ) then first = slot; end
            if ( last == nil or slot > last ) then last = slot; end
        end
    end
    return cat..": "..n.." entries, "..withID.." with id, "..plain.." plain strings, slots "..tostring(first).."-"..tostring(last);
end

function ABP_DumpProfile( profileName )
    -- Field-note evidence for M2: what a stored profile looks like, counted instead of dumped raw.
    if ( ABP_PlayerName == nil ) then
        ABP_Print( "Turtle ActionBarProfiles has not loaded its saved variables yet.", "error" );
        return;
    end
    if ( ABP_Layout == nil or ABP_Layout[ ABP_PlayerName ] == nil or ABP_Layout[ ABP_PlayerName ][ profileName ] == nil ) then
        ABP_Print( "There is no profile \""..profileName.."\" to dump.", "warn" );
        return;
    end
    local store = ABP_Layout[ ABP_PlayerName ][ profileName ];
    ABP_Print( "dump \""..profileName.."\": version = "..tostring( store[ "version" ] ) );
    ABP_Print( ABP_SummarizeCategory( store, "spells" ) );
    ABP_Print( ABP_SummarizeCategory( store, "items" ) );
    ABP_Print( ABP_SummarizeCategory( store, "macros" ) );
end

function ABP_OnLoad()
    this:RegisterEvent("VARIABLES_LOADED");

    SLASH_ABP1 = "/ABP";
    SlashCmdList["ABP"] = function(msg)
        ABP_SlashCommand(msg);
    end
end

function ABP_OnEvent()
    if ( event == "VARIABLES_LOADED" ) then
        ABP_PlayerName = UnitName("player") .. " of " .. GetCVar("realmName");

        if ( ABP_Layout == nil ) then
            ABP_Layout = {};
        end
        if ( ABP_Layout[ ABP_PlayerName ] == nil ) then
            ABP_Layout[ ABP_PlayerName ] = {};
        end

        if ( ABP_ButtonPosition == nil ) then
            ABP_ButtonPosition = 60;
        end

        UIDropDownMenu_Initialize( getglobal("ABP_DropDownMenu"), ABP_DropDownMenu_OnLoad, "MENU" );
        ABPButton_UpdatePosition();
    end
end

function ABP_SlashCommand( msg )
    if ( msg == "" ) then
        ABP_Print( "Turtle ActionBarProfiles, by <Vanguard> of Kronos and Emerald Dream, co-authored by Guthlaf of N'Zoth" );
        ABP_Print( "/abp save [profileName]" );
        ABP_Print( "/abp load [profileName]" );
        ABP_Print( "/abp remove [profileName]" );
        ABP_Print( "/abp list" );
        ABP_Print( "/abp bounds" );
        ABP_Print( "/abp diag - prints the client facts recorded in docs/COMPATIBILITY.md" );
        ABP_Print( "/abp dump [profileName] - counts what a saved profile holds" );
        ABP_Print( "/abp check [profileName] - prints what a load would place and what it cannot, plus the bars as they stand. Read-only" );
        ABP_Print( "/abp inspect [profileName] [slot] - compares the bars with a profile, slot by slot. Read-only" );
        ABP_Print( "/abp cursor - prints the cursor state after a save or load" );
        ABP_Print( "/abp cleartest [slot] - probes which call empties a bar slot, and removes that slot's action" );
    end
    for profileName in gfind( msg, "save (.*)" ) do
        ABP_SaveProfile( profileName );
    end
    for profileName in gfind( msg, "load (.*)" ) do
        ABP_LoadProfile( profileName );
    end
    for profileName in gfind( msg, "remove (.*)" ) do
        ABP_RemoveProfile( profileName );
    end
    for profileName in gfind( msg, "list" ) do
        ABP_ListProfiles();
    end
    for _ in gfind( msg, "bounds" ) do
        ABP_Bounds();
    end
    for _ in gfind( msg, "diag" ) do
        ABP_Diag();
    end
    for profileName in gfind( msg, "dump (.*)" ) do
        ABP_DumpProfile( profileName );
    end
    for profileName in gfind( msg, "check (.*)" ) do
        ABP_CheckProfile( profileName );
    end
    for rest in gfind( msg, "inspect (.*)" ) do
        ABP_Inspect( rest );
    end
    for _ in gfind( msg, "cursor" ) do
        ABP_Cursor();
    end
    for slotText in gfind( msg, "cleartest (.*)" ) do
        ABP_ClearTest( slotText );
    end
end

-- GUI --
function ABP_DropDownMenu_OnLoad()
    if ( ABP_Layout == nil or ABP_Layout[ ABP_PlayerName ] == nil ) then
        return;
    end

    if ( UIDROPDOWNMENU_MENU_VALUE == "Delete menu" ) then
        local title = {
            text        = "Select a layout to delete",
            isTitle     = true,
            owner       = this:GetParent(),
            justifyH    = "CENTER",
        };
        UIDropDownMenu_AddButton( title, UIDROPDOWNMENU_MENU_LEVEL );

        for profileName in pairs( ABP_Layout[ ABP_PlayerName ] ) do
            local entry = {
                text            = profileName,
                value           = profileName,
                func            = function()
                    ABP_RemoveProfile( this:GetText() );
                end,
                notCheckable    = 1,
                owner           = this:GetParent()
            };
            UIDropDownMenu_AddButton( entry, UIDROPDOWNMENU_MENU_LEVEL );
        end
        return;
    end

    local title = {
        text        = UnitName("player") .. "'s action bars",
        isTitle     = true,
        owner       = this:GetParent(),
        justifyH    = "CENTER",
    };
    UIDropDownMenu_AddButton( title, UIDROPDOWNMENU_MENU_LEVEL );

    for profileName in pairs( ABP_Layout[ ABP_PlayerName ] ) do
        local entry = {
            text            = profileName,
            func            = function()
                ABP_LoadProfile( this:GetText() );
            end,
            notCheckable    = 1,
            owner           = this:GetParent()
        };
        UIDropDownMenu_AddButton( entry, UIDROPDOWNMENU_MENU_LEVEL );
    end

    title = {
        text        = "Options",
        isTitle     = true,
        justifyH    = "CENTER"
    };
    UIDropDownMenu_AddButton( title, UIDROPDOWNMENU_MENU_LEVEL );

    local info = {
        text            = "Save current layout",
        func            = function()
            StaticPopup_Show("ABP_NewProfile");
        end,
        notCheckable    = 1,
        owner           = this:GetParent()
    };
    UIDropDownMenu_AddButton( info, UIDROPDOWNMENU_MENU_LEVEL );

    info = {
        text            = "Delete a layout",
        value           = "Delete menu",
        notCheckable    = 1,
        hasArrow        = true
    };
    UIDropDownMenu_AddButton( info, UIDROPDOWNMENU_MENU_LEVEL );
end

function ABP_OnClick()
    ToggleDropDownMenu( 1, nil, ABP_DropDownMenu, ActionBarProfiles_IconFrame, 0, 0 );
end

StaticPopupDialogs["ABP_NewProfile"] = {
    text = "Enter a name under which to save the current action bars layout",
    button1 = SAVE,
    button2 = CANCEL,
    OnAccept = function()
        local profileName = getglobal( this:GetParent():GetName().."EditBox" ):GetText();
        ABP_SaveProfile( profileName );
        getglobal( this:GetParent():GetName().."EditBox" ):SetText("");
    end,
    EditBoxOnEnterPressed = function()
        local profileName = this:GetText();
        ABP_SaveProfile( profileName );
        this:SetText("");
        local parent = this:GetParent();
        parent:Hide();
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    hasEditBox  = true,
    preferredIndex = 3
}

-- Positioning (Stole this part of code from Atlas addon) --
local ABP_ButtonRadius = 78;

function ABPButton_UpdatePosition()
    ActionBarProfiles_IconFrame:SetPoint(
        "TOPLEFT",
        "Minimap",
        "TOPLEFT",
        54 - ( ABP_ButtonRadius * cos( ABP_ButtonPosition ) ),
        ( ABP_ButtonRadius * sin( ABP_ButtonPosition ) ) - 55
    );
end

function ABPButton_BeingDragged()
    local xpos, ypos = GetCursorPosition();
    local xmin, ymin = Minimap:GetLeft(), Minimap:GetBottom();

    xpos = xmin - xpos/UIParent:GetScale() + 70;
    ypos = ypos/UIParent:GetScale() - ymin - 70;

    ABPButton_SetPosition( math.deg( math.atan2( ypos, xpos ) ) );
end

function ABPButton_SetPosition( v )
    if ( v < 0 ) then
        v = v + 360;
    end

    ABP_ButtonPosition = v;
    ABPButton_UpdatePosition();
end
