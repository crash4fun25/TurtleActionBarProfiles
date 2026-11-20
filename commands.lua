-- Slash-command layer. Loaded after core.lua: the parser only dispatches, the work lives in core.
local gfind = string.gmatch or string.gfind;  -- 1.12 ships no string.gmatch, see ../pfQuest/compat/client.lua:5

local function ABP_Trim( text )
    -- 1.12 has no strtrim (neighbouring addons define their own, e.g. ../AtlasLoot/Core/Search.lua:17),
    -- so trim here. gsub returns the string and a match count; the parens drop the count.
    return ( tostring( text ):gsub( "^%s*(.-)%s*$", "%1" ) );
end

local function ABP_Unquote( name )
    -- Quotes in "/abp save \"frost mage\"" are syntax: spaces inside the name survive, the quotes do not.
    if ( string.len( name ) > 1 and string.byte( name, 1 ) == 34 and string.byte( name, string.len( name ) ) == 34 ) then
        return string.sub( name, 2, string.len( name ) - 2 );
    end
    return name;
end

local function ABP_RefreshGUI()
    -- gui.lua defines this; commands.lua loads first, so a missing refresh is not an error.
    if ( ABP_RefreshDropDown ~= nil ) then ABP_RefreshDropDown(); end
end

local function ABP_PrintHelp()
    ABP_Print( "Turtle ActionBarProfiles, by <Vanguard> of Kronos and Emerald Dream, co-authored by Guthlaf of N'Zoth" );
    ABP_Print( "/abp save [profileName] - saves the current action bars" );
    ABP_Print( "/abp load [profileName] - loads a saved profile" );
    ABP_Print( "/abp remove [profileName] - deletes a saved profile" );
    ABP_Print( "/abp list - lists this character's profiles, sorted" );
    ABP_Print( "/abp bounds - prints the action-bar limits the client reports" );
    ABP_Print( "/abp diag - prints the client facts recorded in docs/COMPATIBILITY.md" );
    ABP_Print( "/abp dump [profileName] - counts what a saved profile holds" );
    ABP_Print( "/abp check [profileName] - prints what a load would place and what it cannot, plus the bars as they stand. Read-only" );
    ABP_Print( "/abp inspect [profileName] [slot] - compares the bars with a profile, slot by slot. Read-only" );
    ABP_Print( "/abp cursor - prints the cursor state after a save or load" );
    ABP_Print( "/abp cleartest [slot] - probes which call empties a bar slot, and removes that slot's action" );
    ABP_Print( "Quote a name to keep spaces: /abp save \"frost mage\"" );
end

function ABP_SlashCommand( msg )
    -- One command per line. The inherited parser ran save, load, remove, list and bounds over the same
    -- string, so "/abp load saves" both loaded and saved, and any word containing "list" listed.
    local command = ABP_Trim( msg );
    local word = nil;
    local rest = nil;
    for first, tail in gfind( command, "^(%S+)%s*(.*)$" ) do
        word = first;
        rest = ABP_Unquote( ABP_Trim( tail ) );
    end

    if ( word == nil ) then
        ABP_PrintHelp();
        return;
    end

    local lower = string.lower( word );
    if ( lower == "help" ) then
        ABP_PrintHelp();
    elseif ( lower == "save" ) then
        ABP_SaveProfile( rest );
        ABP_RefreshGUI();
    elseif ( lower == "load" ) then
        ABP_LoadProfile( rest );
    elseif ( lower == "remove" ) then
        ABP_RemoveProfile( rest );
        ABP_RefreshGUI();
    elseif ( lower == "list" ) then
        ABP_ListProfiles();
    elseif ( lower == "bounds" ) then
        ABP_Bounds();
    elseif ( lower == "diag" ) then
        ABP_Diag();
    elseif ( lower == "dump" ) then
        ABP_DumpProfile( rest );
    elseif ( lower == "check" ) then
        ABP_CheckProfile( rest );
    elseif ( lower == "inspect" ) then
        ABP_Inspect( rest );
    elseif ( lower == "cursor" ) then
        ABP_Cursor();
    elseif ( lower == "cleartest" ) then
        ABP_ClearTest( rest );
    else
        ABP_Print( "Unknown command \""..word.."\": /abp help lists the commands.", "warn" );
    end
end

function ABP_Commands_OnLoad()
    SLASH_ABP1 = "/ABP";
    SlashCmdList["ABP"] = function( msg )
        ABP_SlashCommand( msg );
    end;
end
