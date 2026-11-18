local gfind = string.gmatch or string.gfind;  -- 1.12 ships no string.gmatch, see ../pfQuest/compat/client.lua:5

local ABP_PlayerName = nil;
local ABP_SpellBookNameToId = {};
local ABP_InventoryItemNameToId = {};
local ABP_BagItemNameToId = {};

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

local function ABP_SaveProfileBody( store )
    local spells = {};
    local items = {};
    local macros = {};

    -- Owner is set at use time; the tooltip is never shown, only read for text.
    ABP_Tooltip:SetOwner( UIParent, "ANCHOR_NONE" );

    for slot = 1, ABP_ActionSlotLimit() do
        if ( HasAction( slot ) ~= nil ) then
            local macroName = GetActionText( slot );
            if ( macroName ~= nil ) then
                macros[ slot ] = macroName;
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
                    ABP_Print( "Slot "..slot..": the tooltip gave no name, skipping this button.", "warn" );
                elseif ( isSpell ) then
                    spells[ slot ] = { name = name, rank = rank };
                else
                    items[ slot ] = name;
                end
            end
        end
    end

    store[ "spells" ] = spells;
    store[ "items" ] = items;
    store[ "macros" ] = macros;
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

    local ok, err = pcall( ABP_SaveProfileBody, store );

    SetCVar( "autoSelfCast", scStatus );
    ABP_ClearCursor();

    if ( not ok ) then
        ABP_Print( "Saving \""..profileName.."\" failed: "..tostring(err), "error" );
        return;
    end
    ABP_Print( "Profile \""..profileName.."\" has been saved." );
end

local function ABP_ScanSpellBook()
    -- 1.12 has no lookup by spell name, so the book is scanned and keyed by "name rank".
    ABP_SpellBookNameToId = {};
    for tab = 1, MAX_SKILLLINE_TABS do
        local name, _, offset, numSpells = GetSpellTabInfo( tab );
        if ( not name ) then break; end
        for index = offset + 1, offset + numSpells do
            local spellName, spellRank = GetSpellName( index, BOOKTYPE_SPELL );
            if ( spellRank ~= nil and spellRank ~= "" ) then
                spellName = spellName.." "..spellRank;
            end
            ABP_SpellBookNameToId[ spellName ] = index;
        end
    end
end

local function ABP_ScanItems()
    ABP_InventoryItemNameToId = {};
    ABP_BagItemNameToId = {};

    ABP_Tooltip:SetOwner( UIParent, "ANCHOR_NONE" );

    -- SetInventoryItem has no documented return in 1.12; the item link is the presence test.
    for slot = 1, 19 do
        if ( GetInventoryItemLink( "player", slot ) ~= nil ) then
            ABP_Tooltip:ClearLines();
            ABP_Tooltip:SetInventoryItem( "player", slot );
            if ( ABP_TooltipTextLeft1:IsShown() ) then
                ABP_InventoryItemNameToId[ ABP_TooltipTextLeft1:GetText() ] = slot;
            end
        end
    end

    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, GetContainerNumSlots( bag ) do
            if ( GetContainerItemLink( bag, slot ) ~= nil ) then
                ABP_Tooltip:ClearLines();
                ABP_Tooltip:SetBagItem( bag, slot );
                if ( ABP_TooltipTextLeft1:IsShown() ) then
                    ABP_BagItemNameToId[ ABP_TooltipTextLeft1:GetText() ] = { bag = bag, slot = slot };
                end
            end
        end
    end
end

local function ABP_LoadProfileBody( store )
    ABP_ScanSpellBook();
    ABP_ScanItems();

    local spells = store[ "spells" ] or {};
    local items = store[ "items" ] or {};
    local macros = store[ "macros" ] or {};

    for slot = 1, ABP_ActionSlotLimit() do
        local spell = spells[ slot ];
        local macro = macros[ slot ];
        local item = items[ slot ];

        if ( spell ~= nil ) then
            local key = spell[ "name" ];
            if ( key == nil ) then
                ABP_Print( "Slot "..slot..": saved spell has no name, leaving the slot as it is.", "warn" );
            else
                if ( spell[ "rank" ] ~= nil and spell[ "rank" ] ~= "" ) then
                    key = key .. " " .. spell[ "rank" ];
                end
                local bookIndex = ABP_SpellBookNameToId[ key ];
                if ( bookIndex == nil ) then
                    ABP_Print( "Slot "..slot..": spell \""..key.."\" is not learnt at the moment.", "warn" );
                    ABP_ReturnSlotAction( slot );
                else
                    PickupSpell( bookIndex, BOOKTYPE_SPELL );
                    PlaceAction( slot );
                end
            end
        elseif ( macro ~= nil ) then
            local macroIndex = GetMacroIndexByName( macro );
            if ( macroIndex ~= nil and macroIndex > 0 ) then
                PickupMacro( macroIndex );
                PlaceAction( slot );
            elseif ( GetSuperMacroInfo and GetSuperMacroInfo( macro, "texture" ) ) then
                -- SuperWoW-only: pick a macro up by name when it is not in the macro index.
                PickupMacro( 0, macro );
                PlaceAction( slot );
            else
                ABP_Print( "Slot "..slot..": macro \""..macro.."\" does not exist, leaving the slot as it is.", "warn" );
            end
        elseif ( item ~= nil ) then
            local equipped = ABP_InventoryItemNameToId[ item ];
            local bagSlot = ABP_BagItemNameToId[ item ];
            if ( equipped ~= nil ) then
                PickupInventoryItem( equipped );
                PlaceAction( slot );
            elseif ( bagSlot ~= nil ) then
                PickupContainerItem( bagSlot[ "bag" ], bagSlot[ "slot" ] );
                PlaceAction( slot );
            else
                ABP_Print( "Slot "..slot..": item \""..item.."\" is neither equipped nor in the bags.", "warn" );
            end
        elseif ( HasAction( slot ) ~= nil ) then
            ABP_ReturnSlotAction( slot );
        end
    end

    ABP_SpellBookNameToId = {};
    ABP_InventoryItemNameToId = {};
    ABP_BagItemNameToId = {};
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

    local scStatus = GetCVar( "autoSelfCast" );
    SetCVar( "autoSelfCast", 0 );

    local ok, err = pcall( ABP_LoadProfileBody, store );

    SetCVar( "autoSelfCast", scStatus );
    ABP_ClearCursor();

    if ( not ok ) then
        ABP_Print( "Loading \""..profileName.."\" failed: "..tostring(err), "error" );
        return;
    end
    ABP_Print( "Profile \""..profileName.."\" has been loaded." );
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
