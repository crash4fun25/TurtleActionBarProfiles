local gfind = string.gmatch or string.gfind;  -- 1.12 ships no string.gmatch, see ../pfQuest/compat/client.lua:5

local ABP_PlayerName = nil;

-- SavedVariables schema. Version 1 is the original addon: no stamp, items stored as plain display
-- strings, spells as name+rank. Version 2 keys entries by stable IDs and stamps every profile.
local ABP_SCHEMA_VERSION = 2;

local ABP_SpellBookNameToIndex = {};
local ABP_SpellBookNameOnlyToIndex = {};
local ABP_SpellBookIDToIndex = {};
local ABP_SpellBookIndexToID = {};
local ABP_EquipNameToSlot = {};
local ABP_EquipIDToSlot = {};
local ABP_BagNameToLoc = {};
local ABP_BagIDToLoc = {};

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
    -- GetCursorInfo is ClassicAPI-only; the vanilla CursorHas* probes are the fallback.
    if ( GetCursorInfo ) then
        if ( GetCursorInfo() ~= nil ) then ClearCursor(); end
        return;
    end
    if ( CursorHasItem() or CursorHasSpell() or ( CursorHasMoney and CursorHasMoney() ) ) then ClearCursor(); end
end

function ABP_ReturnSlotAction( slot )
    -- ClearCursor puts the item back where it came from, so picking a slot up and dropping
    -- the cursor leaves the bar as found. There is no API to empty a bar slot safely.
    PickupAction( slot );
    ABP_ClearCursor();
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

local function ABP_ScanSpellBook()
    -- 1.12 has no lookup by spell name, so the book is scanned. SuperWoW's third GetSpellName
    -- return is the numeric spell ID, which survives Turtle's rank retuning; the rank string stays
    -- as the fallback for a client without SuperWoW.
    ABP_SpellBookNameToIndex = {};
    ABP_SpellBookNameOnlyToIndex = {};
    ABP_SpellBookIDToIndex = {};
    ABP_SpellBookIndexToID = {};

    for tab = 1, MAX_SKILLLINE_TABS do
        local tabName, _, offset, numSpells = GetSpellTabInfo( tab );
        if ( not tabName ) then break; end
        for index = offset + 1, offset + numSpells do
            local spellName, spellRank, spellID = GetSpellName( index, BOOKTYPE_SPELL );
            if ( spellName ~= nil ) then
                local key = spellName;
                if ( spellRank ~= nil and spellRank ~= "" ) then
                    key = key .. " " .. spellRank;
                end
                ABP_SpellBookNameToIndex[ key ] = index;
                if ( ABP_SpellBookNameOnlyToIndex[ spellName ] == nil ) then
                    ABP_SpellBookNameOnlyToIndex[ spellName ] = index;
                end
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
    ABP_EquipNameToSlot = {};
    ABP_EquipIDToSlot = {};
    ABP_BagNameToLoc = {};
    ABP_BagIDToLoc = {};

    ABP_Tooltip:SetOwner( UIParent, "ANCHOR_NONE" );

    -- SetInventoryItem has no documented return in 1.12; the item link is the presence test.
    for slot = 1, 19 do
        if ( GetInventoryItemLink( "player", slot ) ~= nil ) then
            local id = ABP_InventoryItemID( slot );
            ABP_Tooltip:ClearLines();
            ABP_Tooltip:SetInventoryItem( "player", slot );
            if ( ABP_TooltipTextLeft1:IsShown() ) then
                ABP_EquipNameToSlot[ ABP_TooltipTextLeft1:GetText() ] = slot;
            end
            if ( id ~= nil ) then
                ABP_EquipIDToSlot[ id ] = slot;
            end
        end
    end

    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, GetContainerNumSlots( bag ) do
            if ( GetContainerItemLink( bag, slot ) ~= nil ) then
                local id = ABP_ContainerItemID( bag, slot );
                ABP_Tooltip:ClearLines();
                ABP_Tooltip:SetBagItem( bag, slot );
                if ( ABP_TooltipTextLeft1:IsShown() and ABP_BagNameToLoc[ ABP_TooltipTextLeft1:GetText() ] == nil ) then
                    ABP_BagNameToLoc[ ABP_TooltipTextLeft1:GetText() ] = { bag = bag, slot = slot, id = id };
                end
                if ( id ~= nil and ABP_BagIDToLoc[ id ] == nil ) then
                    ABP_BagIDToLoc[ id ] = { bag = bag, slot = slot, id = id };
                end
            end
        end
    end
end

local function ABP_SpellIDFromNames( name, rank )
    local key = name;
    if ( rank ~= nil and rank ~= "" ) then key = name .. " " .. rank; end
    local index = ABP_SpellBookNameToIndex[ key ] or ABP_SpellBookNameOnlyToIndex[ name ];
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
    local loc = ABP_BagNameToLoc[ name ];
    if ( loc ~= nil ) then return loc[ "id" ]; end
    local invSlot = ABP_EquipNameToSlot[ name ];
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
        ABP_Print( "ActionBarProfiles has not loaded its saved variables yet.", "error" );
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

local function ABP_LoadProfileBody( store )
    ABP_ScanSpellBook();
    ABP_ScanItems();

    local spells = store[ "spells" ] or {};
    local items = store[ "items" ] or {};
    local macros = store[ "macros" ] or {};

    local placed = 0;
    local missing = 0;

    for slot = 1, ABP_ActionSlotLimit() do
        local spell = spells[ slot ];
        local macro = macros[ slot ];
        local item = items[ slot ];

        if ( spell ~= nil ) then
            -- ID first: Turtle retunes ranks, so a name+rank key is the fallback, and a name-only
            -- key catches a rank string that drifted from the book.
            local bookIndex = nil;
            if ( spell[ "id" ] ~= nil ) then
                bookIndex = ABP_SpellBookIDToIndex[ spell[ "id" ] ];
            end
            local name = spell[ "name" ];
            if ( bookIndex == nil and name ~= nil ) then
                local key = name;
                if ( spell[ "rank" ] ~= nil and spell[ "rank" ] ~= "" ) then
                    key = key .. " " .. spell[ "rank" ];
                end
                bookIndex = ABP_SpellBookNameToIndex[ key ];
                if ( bookIndex == nil ) then
                    bookIndex = ABP_SpellBookNameOnlyToIndex[ name ];
                end
            end
            if ( bookIndex == nil ) then
                ABP_Print( "Slot "..ABP_SlotLabel( slot )..": spell \""..ABP_Describe( spell ).."\" is not learnt at the moment, leaving the slot as it is.", "warn" );
                missing = missing + 1;
                ABP_ReturnSlotAction( slot );
            else
                PickupSpell( bookIndex, BOOKTYPE_SPELL );
                PlaceAction( slot );
                placed = placed + 1;
            end
        elseif ( macro ~= nil ) then
            local macroIndex = GetMacroIndexByName( macro );
            if ( macroIndex ~= nil and macroIndex > 0 ) then
                PickupMacro( macroIndex );
                PlaceAction( slot );
                placed = placed + 1;
            elseif ( GetSuperMacroInfo and GetSuperMacroInfo( macro, "texture" ) ) then
                -- SuperWoW-only: pick a macro up by name when it is not in the macro index.
                PickupMacro( 0, macro );
                PlaceAction( slot );
                placed = placed + 1;
            else
                ABP_Print( "Slot "..ABP_SlotLabel( slot )..": macro \""..macro.."\" does not exist, leaving the slot as it is.", "warn" );
                missing = missing + 1;
            end
        elseif ( item ~= nil ) then
            local name = item[ "name" ];
            local id = item[ "id" ];
            local invSlot = nil;
            local bagLoc = nil;
            if ( id ~= nil ) then
                invSlot = ABP_EquipIDToSlot[ id ];
                bagLoc = ABP_BagIDToLoc[ id ];
            end
            if ( invSlot == nil and bagLoc == nil and name ~= nil ) then
                invSlot = ABP_EquipNameToSlot[ name ];
                bagLoc = ABP_BagNameToLoc[ name ];
            end
            if ( invSlot ~= nil ) then
                PickupInventoryItem( invSlot );
                PlaceAction( slot );
                placed = placed + 1;
            elseif ( bagLoc ~= nil ) then
                PickupContainerItem( bagLoc[ "bag" ], bagLoc[ "slot" ] );
                PlaceAction( slot );
                placed = placed + 1;
            else
                ABP_Print( "Slot "..ABP_SlotLabel( slot )..": item \""..ABP_Describe( item ).."\" is neither equipped nor in the bags, leaving the slot as it is.", "warn" );
                missing = missing + 1;
            end
        elseif ( HasAction( slot ) ~= nil ) then
            ABP_ReturnSlotAction( slot );
        end
    end

    ABP_SpellBookNameToIndex = {};
    ABP_SpellBookNameOnlyToIndex = {};
    ABP_SpellBookIDToIndex = {};
    ABP_SpellBookIndexToID = {};
    ABP_EquipNameToSlot = {};
    ABP_EquipIDToSlot = {};
    ABP_BagNameToLoc = {};
    ABP_BagIDToLoc = {};

    return placed, missing;
end

function ABP_LoadProfile( profileName )
    if ( ABP_PlayerName == nil ) then
        ABP_Print( "ActionBarProfiles has not loaded its saved variables yet.", "error" );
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

    local scStatus = GetCVar( "autoSelfCast" );
    SetCVar( "autoSelfCast", 0 );

    local ok, placed, missing = pcall( ABP_LoadProfileBody, store );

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
    ABP_Print( "Profile \""..profileName.."\" has been loaded: "..placed.." slot(s) placed, "..missing.." slot(s) left as they were." );
end

local function ABP_HasElements( T )
    for _ in pairs( T ) do
        return 1;
    end
    return 0;
end

function ABP_ListProfiles()
    if ( ABP_PlayerName == nil ) then
        ABP_Print( "ActionBarProfiles has not loaded its saved variables yet.", "error" );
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
        ABP_Print( "ActionBarProfiles has not loaded its saved variables yet.", "error" );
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

local function ABP_DiagCursor()
    ABP_DiagProbe( "GetCursorInfo", GetCursorInfo );
    ABP_DiagProbe( "CursorHasItem", CursorHasItem );
    ABP_DiagProbe( "CursorHasSpell", CursorHasSpell );
    ABP_DiagProbe( "CursorHasMoney", CursorHasMoney );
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
        ABP_Print( "ActionBarProfiles has not loaded its saved variables yet.", "error" );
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
        ABP_Print( "ActionBarProfiles, by <Vanguard> of Kronos and Emerald Dream" );
        ABP_Print( "/abp save [profileName]" );
        ABP_Print( "/abp load [profileName]" );
        ABP_Print( "/abp remove [profileName]" );
        ABP_Print( "/abp list" );
        ABP_Print( "/abp bounds" );
        ABP_Print( "/abp diag - prints the client facts recorded in docs/COMPATIBILITY.md" );
        ABP_Print( "/abp dump [profileName] - counts what a saved profile holds" );
        ABP_Print( "/abp cursor - prints the cursor state after a save or load" );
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
    for _ in gfind( msg, "cursor" ) do
        ABP_Cursor();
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
