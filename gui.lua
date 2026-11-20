-- Interface layer: minimap icon, dropdown, save popup. Loaded after core.lua and commands.lua.

local ABP_ButtonRadius = 78;

local function ABP_DropDownCapacity()
    -- The dropdown reuses a fixed pool of button frames per level, sized by a FrameXML global. Asking
    -- for more rows than the pool has leaves buttons off the screen, so the list is capped to the pool.
    local capacity = tonumber( UIDROPDOWNMENU_MAXBUTTONS );
    if ( capacity == nil ) then capacity = 30; end
    return capacity;
end

local function ABP_AddTitle( text, owner )
    UIDropDownMenu_AddButton( {
        text        = text,
        isTitle     = true,
        justifyH    = "CENTER",
        owner       = owner,
    }, UIDROPDOWNMENU_MENU_LEVEL );
end

function ABP_RefreshDropDown()
    -- A "MENU" init function runs once: ToggleDropDownMenu clears the frame's init function after the
    -- first open, so saving or deleting a profile leaves the menu showing the old set. Re-arming the
    -- init at every content change is the vanilla way to keep a menu live.
    if ( UIDropDownMenu_Initialize == nil or ABP_DropDownMenu == nil ) then return; end
    UIDropDownMenu_Initialize( ABP_DropDownMenu, ABP_DropDownMenu_OnLoad, "MENU" );
end

function ABP_DropDownMenu_OnLoad()
    if ( ABP_PlayerName == nil ) then
        return;
    end

    local owner = this:GetParent();
    local names, count = ABP_SortedProfileNames();
    local capacity = ABP_DropDownCapacity();

    if ( UIDROPDOWNMENU_MENU_VALUE == "Delete menu" ) then
        ABP_AddTitle( "Select a layout to delete", owner );

        -- One row for this title, one reserved for the overflow note when the list is truncated.
        local shown = count;
        if ( shown > capacity - 2 ) then shown = capacity - 2; end

        for i = 1, shown do
            UIDropDownMenu_AddButton( {
                text            = names[ i ],
                value           = names[ i ],
                func            = function()
                    ABP_RemoveProfile( this:GetText() );
                    ABP_RefreshDropDown();
                end,
                notCheckable    = 1,
                owner           = owner,
            }, UIDROPDOWNMENU_MENU_LEVEL );
        end

        if ( count > shown ) then
            ABP_AddTitle( "and "..(count - shown).." more, see /abp list", owner );
        end
        return;
    end

    ABP_AddTitle( UnitName("player") .. "'s action bars", owner );

    -- Rows spent on this title, the Options block (title, save, delete) and the overflow note.
    local shown = count;
    if ( shown > capacity - 5 ) then shown = capacity - 5; end

    for i = 1, shown do
        UIDropDownMenu_AddButton( {
            text            = names[ i ],
            func            = function()
                ABP_LoadProfile( this:GetText() );
            end,
            notCheckable    = 1,
            owner           = owner,
        }, UIDROPDOWNMENU_MENU_LEVEL );
    end

    if ( count > shown ) then
        ABP_AddTitle( "and "..(count - shown).." more, see /abp list", owner );
    end

    ABP_AddTitle( "Options", owner );

    UIDropDownMenu_AddButton( {
        text            = "Save current layout",
        func            = function()
            StaticPopup_Show("ABP_NewProfile");
        end,
        notCheckable    = 1,
        owner           = owner,
    }, UIDROPDOWNMENU_MENU_LEVEL );

    UIDropDownMenu_AddButton( {
        text            = "Delete a layout",
        value           = "Delete menu",
        notCheckable    = 1,
        hasArrow        = true,
    }, UIDROPDOWNMENU_MENU_LEVEL );
end

function ABP_OnClick()
    if ( ABP_DropDownMenu == nil ) then return; end
    ToggleDropDownMenu( 1, nil, ABP_DropDownMenu, ActionBarProfiles_IconFrame, 0, 0 );
end

StaticPopupDialogs["ABP_NewProfile"] = {
    text = "Enter a name under which to save the current action bars layout",
    button1 = SAVE,
    button2 = CANCEL,
    OnShow = function()
        -- The popup is reused between shows, so a name left from a cancelled save must not be there.
        getglobal( this:GetParent():GetName() .. "EditBox" ):SetText("");
    end,
    OnAccept = function()
        local editBox = getglobal( this:GetParent():GetName() .. "EditBox" );
        ABP_SaveProfile( ABP_Trim( editBox:GetText() ) );
        editBox:SetText("");
        ABP_RefreshDropDown();
    end,
    EditBoxOnEnterPressed = function()
        ABP_SaveProfile( ABP_Trim( this:GetText() ) );
        this:SetText("");
        this:GetParent():Hide();
        ABP_RefreshDropDown();
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    hasEditBox  = true,
    preferredIndex = 3,
}

function ABP_GUI_OnLoad()
    -- The icon button is the addon's only event frame. The dropdown lives inside it, so OnHide closes
    -- the menu: disabling the addon cannot leave an open menu on screen.
    this:RegisterEvent("VARIABLES_LOADED");
end

function ABP_OnEvent()
    if ( event ~= "VARIABLES_LOADED" ) then return; end

    local ok, err = pcall( function()
        ABP_InitPersistence();
        if ( ABP_ButtonPosition == nil ) then ABP_ButtonPosition = 60; end
        ABP_RefreshDropDown();
        ABPButton_UpdatePosition();
    end );

    if ( not ok ) then
        ABP_Print( "Turtle ActionBarProfiles could not finish loading its saved variables: "..tostring(err), "error" );
    end
end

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
