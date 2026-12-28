-- NoxFlow colorscheme engine: transparent highlights, synced lualine theme,
-- runtime palette refresh and SIGUSR1 live reload from theme-sync.sh.
local palette = require("noxflow.palette")

local M = {}

local function transparent()
  if vim.g.noxflow_transparent == nil then
    return true
  end
  return vim.g.noxflow_transparent ~= false and vim.g.noxflow_transparent ~= 0
end

local function set(groups)
  for name, spec in pairs(groups) do
    vim.api.nvim_set_hl(0, name, spec)
  end
end

local function apply()
  local c = palette.load(false)
  local clear_bg = transparent()
  local bg = clear_bg and c.none or c.canvas
  local float_bg = clear_bg and c.float or c.surface

  -- Terminal ANSI palette comes from the wallpaper-derived terminal ramp.
  for index = 0, 15 do
    vim.g["terminal_color_" .. index] = c.term[index]
  end

  local kw = c.term[5]
  local fn = c.term[4]
  local str = c.term[2]
  local num = c.term[3]
  local ty = c.term[6]
  local teal = c.term[6]
  local blue = c.term[4]

  set({
    Normal = { fg = c.text, bg = bg },
    NormalNC = { fg = c.text, bg = bg },
    NormalFloat = { fg = c.text, bg = float_bg },
    FloatBorder = { fg = c.outline, bg = float_bg },
    FloatTitle = { fg = c.accent, bg = float_bg, bold = true },
    FloatFooter = { fg = c.muted, bg = float_bg },
    Cursor = { fg = c.canvas, bg = c.accent },
    lCursor = { fg = c.canvas, bg = c.accent },
    TermCursor = { fg = c.canvas, bg = c.accent },
    TermCursorNC = { fg = c.canvas, bg = c.muted },
    CursorLine = { bg = c.surface },
    CursorColumn = { bg = c.surface },
    CursorLineNr = { fg = c.accent, bold = true },
    LineNr = { fg = c.muted },
    LineNrAbove = { fg = c.muted },
    LineNrBelow = { fg = c.muted },
    SignColumn = { bg = c.none },
    FoldColumn = { fg = c.muted, bg = c.none },
    Folded = { fg = c.muted, bg = c.surface1 },
    ColorColumn = { bg = c.surface1 },
    WinSeparator = { fg = c.outline, bg = bg },
    VertSplit = { fg = c.outline, bg = bg },
    StatusLine = { fg = c.text, bg = c.surface1 },
    StatusLineNC = { fg = c.muted, bg = clear_bg and c.none or c.surface },
    WinBar = { fg = c.text, bg = bg, bold = true },
    WinBarNC = { fg = c.muted, bg = bg },
    TabLine = { fg = c.muted, bg = c.surface },
    TabLineFill = { bg = bg },
    TabLineSel = { fg = c.text, bg = c.surface2, bold = true },
    Pmenu = { fg = c.text, bg = c.surface1 },
    PmenuSel = { fg = c.on_accent, bg = c.accent, bold = true },
    PmenuKind = { fg = c.accent2, bg = c.surface1 },
    PmenuKindSel = { fg = c.on_accent, bg = c.accent },
    PmenuExtra = { fg = c.muted, bg = c.surface1 },
    PmenuExtraSel = { fg = c.on_accent, bg = c.accent },
    PmenuSbar = { bg = c.surface },
    PmenuThumb = { bg = c.outline_strong },
    WildMenu = { fg = c.on_accent, bg = c.accent },
    Visual = { bg = c.surface2 },
    VisualNOS = { bg = c.surface1 },
    Search = { fg = c.canvas, bg = c.warning, bold = true },
    IncSearch = { fg = c.on_accent, bg = c.accent, bold = true },
    CurSearch = { fg = c.on_accent, bg = c.accent_focus, bold = true },
    Substitute = { fg = c.canvas, bg = c.danger },
    MatchParen = { fg = c.accent, bg = c.surface2, bold = true },
    NonText = { fg = c.outline_strong },
    SpecialKey = { fg = c.muted },
    Whitespace = { fg = c.outline_strong },
    EndOfBuffer = { fg = clear_bg and c.none or c.surface2 },
    Directory = { fg = c.accent2 },
    Title = { fg = c.accent, bold = true },
    Question = { fg = c.accent2 },
    ErrorMsg = { fg = c.danger, bold = true },
    WarningMsg = { fg = c.warning },
    MoreMsg = { fg = c.success },
    ModeMsg = { fg = c.text, bold = true },
    MsgArea = { fg = c.text },
    MsgSeparator = { fg = c.outline, bg = c.surface },
    Conceal = { fg = c.muted },
    QuickFixLine = { bg = c.surface2 },
    Added = { fg = c.success },
    Changed = { fg = c.warning },
    Removed = { fg = c.danger },
    DiffAdd = { fg = c.success, bg = c.surface1 },
    DiffChange = { fg = c.warning, bg = c.surface1 },
    DiffDelete = { fg = c.danger, bg = c.surface1 },
    DiffText = { fg = c.text, bg = c.surface3 },
    diffAdded = { fg = c.success },
    diffRemoved = { fg = c.danger },
    diffChanged = { fg = c.warning },
    diffFile = { fg = c.accent2 },
    diffLine = { fg = c.muted },
    diffIndexLine = { fg = c.accent2 },
    Underlined = { fg = c.accent2, underline = true },
    Ignore = { fg = c.muted },
    Error = { fg = c.danger, bold = true },
    Todo = { fg = c.on_warning, bg = c.warning, bold = true },
    CursorLineSign = { bg = c.surface },
    CursorLineFold = { bg = c.surface },
    CursorLineFloat = { bg = c.surface },
    CursorIM = { fg = c.canvas, bg = c.accent },

    -- Syntax
    Comment = { fg = c.muted, italic = true },
    Constant = { fg = c.warning },
    String = { fg = str },
    Character = { fg = str },
    Number = { fg = num },
    Boolean = { fg = num },
    Float = { fg = num },
    Identifier = { fg = c.text },
    Function = { fg = fn },
    Statement = { fg = kw },
    Conditional = { fg = kw },
    Repeat = { fg = kw },
    Label = { fg = kw },
    Operator = { fg = c.text },
    Keyword = { fg = kw },
    Exception = { fg = c.danger },
    PreProc = { fg = kw },
    Include = { fg = kw },
    Define = { fg = kw },
    Macro = { fg = kw },
    PreCondit = { fg = kw },
    Type = { fg = ty },
    StorageClass = { fg = kw },
    Structure = { fg = ty },
    Typedef = { fg = ty },
    Special = { fg = teal },
    SpecialChar = { fg = teal },
    Tag = { fg = c.accent2 },
    Delimiter = { fg = c.muted },
    SpecialComment = { fg = c.muted, italic = true },
    Debug = { fg = c.warning },

    -- Diagnostics and LSP
    DiagnosticError = { fg = c.danger },
    DiagnosticWarn = { fg = c.warning },
    DiagnosticInfo = { fg = c.accent2 },
    DiagnosticHint = { fg = c.accent3 },
    DiagnosticOk = { fg = c.success },
    DiagnosticVirtualTextError = { fg = c.danger, bg = c.surface1 },
    DiagnosticVirtualTextWarn = { fg = c.warning, bg = c.surface1 },
    DiagnosticVirtualTextInfo = { fg = c.accent2, bg = c.surface1 },
    DiagnosticVirtualTextHint = { fg = c.accent3, bg = c.surface1 },
    DiagnosticVirtualTextOk = { fg = c.success, bg = c.surface1 },
    DiagnosticUnderlineError = { sp = c.danger, undercurl = true },
    DiagnosticUnderlineWarn = { sp = c.warning, undercurl = true },
    DiagnosticUnderlineInfo = { sp = c.accent2, undercurl = true },
    DiagnosticUnderlineHint = { sp = c.accent3, undercurl = true },
    DiagnosticUnderlineOk = { sp = c.success, undercurl = true },
    DiagnosticFloatingError = { fg = c.danger, bg = float_bg },
    DiagnosticFloatingWarn = { fg = c.warning, bg = float_bg },
    DiagnosticFloatingInfo = { fg = c.accent2, bg = float_bg },
    DiagnosticFloatingHint = { fg = c.accent3, bg = float_bg },
    DiagnosticFloatingOk = { fg = c.success, bg = float_bg },
    DiagnosticSignError = { fg = c.danger },
    DiagnosticSignWarn = { fg = c.warning },
    DiagnosticSignInfo = { fg = c.accent2 },
    DiagnosticSignHint = { fg = c.accent3 },
    DiagnosticSignOk = { fg = c.success },
    DiagnosticUnnecessary = { fg = c.outline_strong },
    DiagnosticDeprecated = { sp = c.danger, strikethrough = true },
    LspReferenceText = { bg = c.surface2 },
    LspReferenceRead = { bg = c.surface2 },
    LspReferenceWrite = { bg = c.surface3, underline = true },
    LspInlayHint = { fg = c.muted, bg = c.surface1, italic = true },
    LspSignatureActiveParameter = { fg = c.accent, bold = true },
    LspCodeLens = { fg = c.muted, italic = true },
    LspInfoBorder = { fg = c.outline, bg = float_bg },

    -- Treesitter
    ["@comment"] = { link = "Comment" },
    ["@comment.documentation"] = { fg = c.muted, italic = true },
    ["@comment.error"] = { fg = c.on_danger, bg = c.danger, bold = true },
    ["@comment.warning"] = { fg = c.on_warning, bg = c.warning, bold = true },
    ["@comment.todo"] = { fg = c.on_warning, bg = c.warning, bold = true },
    ["@comment.note"] = { fg = c.on_accent2, bg = c.accent2, bold = true },
    ["@constant"] = { fg = c.warning },
    ["@constant.builtin"] = { fg = c.warning },
    ["@constant.macro"] = { fg = kw },
    ["@string"] = { fg = str },
    ["@string.documentation"] = { fg = str, italic = true },
    ["@string.regexp"] = { fg = c.term[1] or c.danger },
    ["@string.escape"] = { fg = teal, bold = true },
    ["@character"] = { fg = str },
    ["@character.special"] = { fg = teal },
    ["@number"] = { fg = num },
    ["@number.float"] = { fg = num },
    ["@boolean"] = { fg = num },
    ["@function"] = { fg = fn },
    ["@function.builtin"] = { fg = fn, italic = true },
    ["@function.call"] = { fg = fn },
    ["@function.macro"] = { fg = kw },
    ["@function.method"] = { fg = fn },
    ["@function.method.call"] = { fg = fn },
    ["@constructor"] = { fg = ty },
    ["@variable"] = { fg = c.text },
    ["@variable.builtin"] = { fg = c.danger, italic = true },
    ["@variable.parameter"] = { fg = c.text, italic = true },
    ["@variable.member"] = { fg = blue },
    ["@module"] = { fg = teal },
    ["@module.builtin"] = { fg = teal },
    ["@label"] = { fg = kw },
    ["@keyword"] = { fg = kw },
    ["@keyword.function"] = { fg = kw },
    ["@keyword.operator"] = { fg = kw },
    ["@keyword.return"] = { fg = kw },
    ["@keyword.import"] = { fg = kw },
    ["@keyword.conditional"] = { fg = kw },
    ["@keyword.repeat"] = { fg = kw },
    ["@keyword.exception"] = { fg = kw },
    ["@operator"] = { fg = c.text },
    ["@type"] = { fg = ty },
    ["@type.builtin"] = { fg = ty, italic = true },
    ["@type.definition"] = { fg = ty },
    ["@attribute"] = { fg = c.accent2 },
    ["@property"] = { fg = blue },
    ["@tag"] = { fg = c.accent2 },
    ["@tag.attribute"] = { fg = fn, italic = true },
    ["@tag.delimiter"] = { fg = c.muted },
    ["@punctuation.delimiter"] = { fg = c.muted },
    ["@punctuation.bracket"] = { fg = c.muted },
    ["@punctuation.special"] = { fg = teal },
    ["@markup.heading"] = { fg = c.accent, bold = true },
    ["@markup.strong"] = { fg = c.text, bold = true },
    ["@markup.italic"] = { fg = c.text, italic = true },
    ["@markup.strikethrough"] = { fg = c.muted, strikethrough = true },
    ["@markup.underline"] = { underline = true },
    ["@markup.link"] = { fg = blue },
    ["@markup.link.url"] = { fg = blue, underline = true },
    ["@markup.link.label"] = { fg = teal },
    ["@markup.raw"] = { fg = str },
    ["@markup.raw.block"] = { fg = str, bg = c.surface1 },
    ["@markup.list"] = { fg = kw },
    ["@markup.list.checked"] = { fg = c.success },
    ["@markup.list.unchecked"] = { fg = c.muted },
    ["@markup.quote"] = { fg = c.muted, italic = true },
    ["@diff.plus"] = { fg = c.success },
    ["@diff.minus"] = { fg = c.danger },
    ["@diff.delta"] = { fg = c.warning },
    ["@conceal"] = { fg = c.muted },
    ["@spell"] = {},
    ["@nospell"] = {},

    -- Plugins: gitsigns
    GitSignsAdd = { fg = c.success },
    GitSignsChange = { fg = c.warning },
    GitSignsDelete = { fg = c.danger },
    GitSignsTopdelete = { fg = c.danger },
    GitSignsChangedelete = { fg = c.warning },
    GitSignsUntracked = { fg = c.accent2 },
    GitSignsAddNr = { fg = c.success },
    GitSignsChangeNr = { fg = c.warning },
    GitSignsDeleteNr = { fg = c.danger },
    GitSignsAddLn = { bg = c.surface1 },
    GitSignsChangeLn = { bg = c.surface1 },
    GitSignsDeleteLn = { bg = c.surface1 },
    GitSignsCurrentLineBlame = { fg = c.muted, italic = true },
    GitSignsAddInline = { bg = c.surface2 },
    GitSignsDeleteInline = { bg = c.surface2 },
    GitSignsChangeInline = { bg = c.surface2 },

    -- Plugins: snacks
    SnacksNormal = { fg = c.text, bg = float_bg },
    SnacksNormalNC = { fg = c.text, bg = float_bg },
    SnacksBackdrop = { bg = c.canvas },
    SnacksFooter = { fg = c.muted, bg = float_bg },
    SnacksTitle = { fg = c.accent, bg = float_bg, bold = true },
    SnacksWinBar = { fg = c.text, bg = c.surface1, bold = true },
    SnacksWinBarNC = { fg = c.muted, bg = c.surface1 },
    SnacksWinKey = { fg = kw },
    SnacksWinKeyDesc = { fg = fn },
    SnacksWinSeparator = { fg = c.outline, bg = bg },
    SnacksPicker = { fg = c.text, bg = float_bg },
    SnacksPickerBorder = { fg = c.outline, bg = float_bg },
    SnacksPickerTitle = { fg = c.accent, bg = float_bg, bold = true },
    SnacksPickerBoxTitle = { fg = c.accent, bg = float_bg, bold = true },
    SnacksPickerInput = { fg = c.text, bg = c.surface1 },
    SnacksPickerInputBorder = { fg = c.outline, bg = c.surface1 },
    SnacksPickerInputTitle = { fg = c.accent, bg = c.surface1 },
    SnacksPickerList = { fg = c.text, bg = float_bg },
    SnacksPickerListBorder = { fg = c.outline, bg = float_bg },
    SnacksPickerListTitle = { fg = c.accent, bg = float_bg },
    SnacksPickerPreview = { fg = c.text, bg = bg },
    SnacksPickerPreviewBorder = { fg = c.outline, bg = bg },
    SnacksPickerPreviewTitle = { fg = c.accent, bg = bg },
    SnacksPickerMatch = { fg = c.accent, bold = true },
    SnacksPickerDir = { fg = c.muted },
    SnacksPickerFile = { fg = c.text },
    SnacksPickerPathHidden = { fg = c.muted },
    SnacksPickerPathIgnored = { fg = c.outline_strong },
    SnacksPickerDesc = { fg = c.muted },
    SnacksPickerSelected = { fg = c.text, bg = c.surface2, bold = true },
    SnacksPickerCursorLine = { bg = c.surface2 },
    SnacksPickerKeymap = { fg = fn },
    SnacksPickerKeymapLhs = { fg = kw },
    SnacksPickerKeymapDesc = { fg = c.text },
    SnacksNotifierInfo = { fg = c.accent2, bg = float_bg },
    SnacksNotifierWarn = { fg = c.warning, bg = float_bg },
    SnacksNotifierError = { fg = c.danger, bg = float_bg },
    SnacksNotifierDebug = { fg = c.muted, bg = float_bg },
    SnacksNotifierTrace = { fg = c.muted, bg = float_bg },

    -- Plugins: blink.cmp
    BlinkCmpMenu = { fg = c.text, bg = c.surface1 },
    BlinkCmpMenuBorder = { fg = c.outline, bg = c.surface1 },
    BlinkCmpMenuSelection = { fg = c.text, bg = c.surface2, bold = true },
    BlinkCmpScrollBarThumb = { bg = c.outline_strong },
    BlinkCmpScrollBarGutter = { bg = c.surface },
    BlinkCmpLabel = { fg = c.text },
    BlinkCmpLabelDeprecated = { fg = c.muted, strikethrough = true },
    BlinkCmpLabelMatch = { fg = c.accent, bold = true },
    BlinkCmpLabelDetail = { fg = c.muted },
    BlinkCmpLabelDescription = { fg = c.muted },
    BlinkCmpKind = { fg = c.accent2 },
    BlinkCmpSource = { fg = c.muted },
    BlinkCmpGhostText = { fg = c.outline_strong, italic = true },
    BlinkCmpDoc = { fg = c.text, bg = float_bg },
    BlinkCmpDocBorder = { fg = c.outline, bg = float_bg },
    BlinkCmpDocSeparator = { fg = c.outline, bg = float_bg },
    BlinkCmpDocCursorLine = { bg = c.surface2 },
    BlinkCmpSignatureHelp = { fg = c.text, bg = float_bg },
    BlinkCmpSignatureHelpBorder = { fg = c.outline, bg = float_bg },
    BlinkCmpSignatureHelpActiveParameter = { fg = c.accent, bold = true },

    -- Plugins: noice + nvim-notify
    NoicePopup = { fg = c.text, bg = float_bg },
    NoicePopupBorder = { fg = c.outline, bg = float_bg },
    NoiceCmdline = { fg = c.text, bg = float_bg },
    NoiceCmdlinePopup = { fg = c.text, bg = float_bg },
    NoiceCmdlinePopupBorder = { fg = c.outline, bg = float_bg },
    NoiceCmdlinePopupTitle = { fg = c.accent, bg = float_bg },
    NoiceCmdlineIcon = { fg = c.accent },
    NoiceCmdlinePrompt = { fg = c.accent, bold = true },
    NoiceCmdlinePopupBorderSearch = { fg = c.warning, bg = float_bg },
    NoiceCmdlinePopupBorderInput = { fg = c.outline, bg = float_bg },
    NoiceConfirm = { fg = c.text, bg = float_bg },
    NoiceConfirmBorder = { fg = c.outline, bg = float_bg },
    NoiceMini = { fg = c.text, bg = c.surface },
    NoiceVirtualText = { fg = c.muted },
    NoiceFormatTitle = { fg = c.accent, bold = true },
    NoiceFormatEvent = { fg = c.muted },
    NoiceFormatKind = { fg = c.accent2 },
    NoiceFormatProgressDone = { fg = c.success },
    NoiceFormatProgressTodo = { fg = c.outline_strong },
    NoiceLspProgressTitle = { fg = c.text },
    NoiceLspProgressClient = { fg = c.accent2 },
    NoiceLspProgressSpinner = { fg = c.accent },
    NoiceSplit = { fg = c.text, bg = float_bg },
    NoiceScrollbar = { bg = c.surface },
    NoiceScrollbarThumb = { bg = c.outline_strong },
    NotifyBackground = { fg = c.text, bg = float_bg },
    NotifyERRORBorder = { fg = c.danger, bg = float_bg },
    NotifyWARNBorder = { fg = c.warning, bg = float_bg },
    NotifyINFOBorder = { fg = c.accent2, bg = float_bg },
    NotifyDEBUGBorder = { fg = c.muted, bg = float_bg },
    NotifyTRACEBorder = { fg = c.accent3, bg = float_bg },
    NotifyERRORIcon = { fg = c.danger },
    NotifyWARNIcon = { fg = c.warning },
    NotifyINFOIcon = { fg = c.accent2 },
    NotifyDEBUGIcon = { fg = c.muted },
    NotifyTRACEIcon = { fg = c.accent3 },
    NotifyERRORTitle = { fg = c.danger, bold = true },
    NotifyWARNTitle = { fg = c.warning, bold = true },
    NotifyINFOTitle = { fg = c.accent2, bold = true },
    NotifyDEBUGTitle = { fg = c.muted, bold = true },
    NotifyTRACETitle = { fg = c.accent3, bold = true },
    NotifyERRORBody = { fg = c.text, bg = float_bg },
    NotifyWARNBody = { fg = c.text, bg = float_bg },
    NotifyINFOBody = { fg = c.text, bg = float_bg },
    NotifyDEBUGBody = { fg = c.text, bg = float_bg },
    NotifyTRACEBody = { fg = c.text, bg = float_bg },

    -- Plugins: trouble
    TroubleNormal = { fg = c.text, bg = float_bg },
    TroubleNormalNC = { fg = c.text, bg = float_bg },
    TroubleText = { fg = c.text },
    TroubleCount = { fg = c.accent, bg = c.surface2 },
    TroubleIndent = { fg = c.outline },
    TroubleFoldIcon = { fg = c.muted },
    TroubleLocation = { fg = c.muted },
    TroubleFile = { fg = c.accent2 },
    TroublePos = { fg = c.muted },
    TroubleSource = { fg = c.muted },
    TroubleCode = { fg = c.muted },
    TroublePreview = { bg = c.surface2 },
    TroubleSignError = { fg = c.danger },
    TroubleSignWarn = { fg = c.warning },
    TroubleSignInfo = { fg = c.accent2 },
    TroubleSignHint = { fg = c.accent3 },

    -- Plugins: diffview
    DiffviewNormal = { fg = c.text, bg = bg },
    DiffviewEndOfBuffer = { fg = clear_bg and c.none or c.surface2 },
    DiffviewFilePanelTitle = { fg = c.accent, bold = true },
    DiffviewFilePanelCounter = { fg = c.accent2 },
    DiffviewFilePanelFileName = { fg = c.text },
    DiffviewFilePanelPath = { fg = c.muted },
    DiffviewFilePanelRootPath = { fg = c.accent2 },
    DiffviewFilePanelSelected = { fg = c.text, bg = c.surface2, bold = true },
    DiffviewFilePanelInsertions = { fg = c.success },
    DiffviewFilePanelDeletions = { fg = c.danger },
    DiffviewStatusAdded = { fg = c.success },
    DiffviewStatusModified = { fg = c.warning },
    DiffviewStatusDeleted = { fg = c.danger },
    DiffviewStatusRenamed = { fg = c.accent2 },
    DiffviewStatusUntracked = { fg = c.accent3 },
    DiffviewStatusUnmerged = { fg = c.danger },
    DiffviewDiffAdd = { bg = c.surface1, fg = c.success },
    DiffviewDiffDelete = { bg = c.surface1, fg = c.danger },
    DiffviewDiffChange = { bg = c.surface1, fg = c.warning },
    DiffviewDiffAddAsDelete = { bg = c.surface1, fg = c.danger },
    DiffviewDiffText = { bg = c.surface3, fg = c.text },
    DiffviewDim1 = { fg = c.muted },
    DiffviewPrimary = { fg = c.accent },
    DiffviewSecondary = { fg = c.accent2 },
    DiffviewCursorLine = { bg = c.surface2 },

    -- Plugins: which-key / bufferline / neotest / dap
    WhichKey = { fg = c.accent },
    WhichKeyGroup = { fg = c.accent2 },
    WhichKeyDesc = { fg = c.text },
    WhichKeySeparator = { fg = c.outline },
    WhichKeyFloat = { bg = float_bg },
    WhichKeyBorder = { fg = c.outline, bg = float_bg },
    WhichKeyNormal = { fg = c.text, bg = float_bg },
    WhichKeyValue = { fg = c.muted },
    WhichKeyIcon = { fg = c.accent },
    WhichKeyTitle = { fg = c.accent, bold = true },
    BufferLineFill = { fg = c.muted, bg = c.surface },
    BufferLineBackground = { fg = c.muted, bg = c.surface },
    BufferLineBufferSelected = { fg = c.text, bg = c.surface2, bold = true },
    BufferLineBufferVisible = { fg = c.text, bg = c.surface1 },
    BufferLineTabSelected = { fg = c.text, bg = c.surface2, bold = true },
    BufferLineTab = { fg = c.muted, bg = c.surface },
    BufferLineTabSeparator = { fg = c.outline, bg = c.surface },
    BufferLineTabSeparatorVisible = { fg = c.outline, bg = c.surface },
    BufferLineTabSeparatorSelected = { fg = c.outline, bg = c.surface2 },
    BufferLineSeparator = { fg = c.outline, bg = c.surface },
    BufferLineSeparatorVisible = { fg = c.outline, bg = c.surface },
    BufferLineSeparatorSelected = { fg = c.outline, bg = c.surface2 },
    BufferLineCloseButton = { fg = c.muted, bg = c.surface },
    BufferLineCloseButtonVisible = { fg = c.muted, bg = c.surface1 },
    BufferLineCloseButtonSelected = { fg = c.danger, bg = c.surface2 },
    BufferLineModified = { fg = c.warning, bg = c.surface },
    BufferLineModifiedVisible = { fg = c.warning, bg = c.surface1 },
    BufferLineModifiedSelected = { fg = c.warning, bg = c.surface2 },
    BufferLineIndicatorSelected = { fg = c.accent, bg = c.surface2 },
    BufferLineIndicatorVisible = { fg = c.accent, bg = c.surface1 },
    BufferLineDiagnostic = { fg = c.muted, bg = c.surface },
    BufferLineError = { fg = c.danger, bg = c.surface },
    BufferLineErrorDiagnostic = { fg = c.danger, bg = c.surface },
    BufferLineWarning = { fg = c.warning, bg = c.surface },
    BufferLineWarningDiagnostic = { fg = c.warning, bg = c.surface },
    BufferLineInfo = { fg = c.accent2, bg = c.surface },
    BufferLineInfoDiagnostic = { fg = c.accent2, bg = c.surface },
    BufferLineHint = { fg = c.accent3, bg = c.surface },
    BufferLineHintDiagnostic = { fg = c.accent3, bg = c.surface },
    NeotestPassed = { fg = c.success },
    NeotestFailed = { fg = c.danger },
    NeotestRunning = { fg = c.warning },
    NeotestSkipped = { fg = c.muted },
    NeotestNamespace = { fg = c.accent2 },
    NeotestFile = { fg = c.accent2 },
    NeotestDir = { fg = c.accent2, bold = true },
    NeotestAdapterName = { fg = kw, bold = true },
    NeotestIndent = { fg = c.outline },
    NeotestExpandMarker = { fg = c.muted },
    NeotestMarked = { fg = c.warning, bold = true },
    NeotestTarget = { fg = c.accent },
    NeotestTest = { fg = c.text },
    NeotestFocused = { fg = c.accent, bold = true },
    DapBreakpoint = { fg = c.danger },
    DapBreakpointCondition = { fg = c.warning },
    DapBreakpointRejected = { fg = c.muted },
    DapLogPoint = { fg = c.accent2 },
    DapStopped = { fg = c.accent, bg = c.surface2 },
    DapUIVariable = { fg = c.text },
    DapUIScope = { fg = c.accent2 },
    DapUIType = { fg = ty },
    DapUIValue = { fg = c.text },
    DapUIModifiedValue = { fg = c.accent, bold = true },
    DapUIDecoration = { fg = c.accent2 },
    DapUIThread = { fg = c.success },
    DapUIStoppedThread = { fg = c.accent },
    DapUISource = { fg = c.accent3 },
    DapUILineNumber = { fg = c.accent },
    DapUIFloatBorder = { fg = c.outline, bg = float_bg },
    DapUIWatchesEmpty = { fg = c.muted },
    DapUIWatchesValue = { fg = c.success },
    DapUIWatchesError = { fg = c.danger },
    DapUIWatchExpr = { fg = c.text },
    DapUIWatchValue = { fg = c.success },
    DapUIBreakpointsPath = { fg = c.accent2 },
    DapUIBreakpointsInfo = { fg = c.accent2 },
    DapUIBreakpointsCurrentLine = { fg = c.accent, bold = true },
    DapUIBreakpointsDisabledLine = { fg = c.muted },
    DapUIStepBack = { fg = c.accent2 },
    DapUIStepInto = { fg = c.accent2 },
    DapUIStepOut = { fg = c.accent2 },
    DapUIStepOver = { fg = c.accent2 },
    DapUIPlayPause = { fg = c.success },
    DapUIRestart = { fg = c.accent },
    DapUIStop = { fg = c.danger },
    DapUIUnavailable = { fg = c.muted },
    DapUIWinSelect = { fg = c.accent, bold = true },
    DapUINormalFloat = { fg = c.text, bg = float_bg },
    MiniIndentscopeSymbol = { fg = c.outline_strong },
    MiniAnimateCursor = { fg = c.accent, bg = c.accent },
    MiniAnimateNormalFloat = { fg = c.text, bg = float_bg },
    SmearCursor = { fg = c.accent, bg = c.accent },
  })

end

function M.lualine()
  local c = palette.load(false)
  local clear_bg = transparent()
  local bg = clear_bg and c.none or c.canvas
  local function mode_section(accent_fg, accent_bg, secondary_fg, secondary_bg)
    return {
      a = { fg = accent_fg, bg = accent_bg, gui = "bold" },
      b = { fg = c.text, bg = c.surface2 },
      c = { fg = c.text, bg = bg },
      x = { fg = c.muted, bg = bg },
      y = { fg = c.text, bg = c.surface1 },
      z = { fg = secondary_fg, bg = secondary_bg, gui = "bold" },
    }
  end
  local normal = mode_section(c.on_accent, c.accent, c.on_accent2, c.accent2)
  local inactive = {
    a = { fg = c.muted, bg = c.surface1 },
    b = { fg = c.muted, bg = c.surface },
    c = { fg = c.muted, bg = bg },
    x = { fg = c.muted, bg = bg },
    y = { fg = c.muted, bg = c.surface },
    z = { fg = c.muted, bg = c.surface1 },
  }
  return {
    normal = normal,
    insert = mode_section(c.on_success, c.success, c.on_accent2, c.accent2),
    visual = mode_section(c.on_accent3, c.accent3, c.on_accent, c.accent),
    replace = mode_section(c.on_danger, c.danger, c.on_warning, c.warning),
    command = mode_section(c.on_warning, c.warning, c.on_accent, c.accent),
    terminal = mode_section(c.on_success, c.success, c.on_accent2, c.accent2),
    inactive = inactive,
  }
end

function M.load()
  local c = palette.load(false)
  vim.cmd("hi clear")
  if vim.fn.exists("syntax_on") == 1 then
    vim.cmd("syntax reset")
  end
  vim.o.background = c.mode == "light" and "light" or "dark"
  vim.g.colors_name = "noxflow"
  apply()
end

function M.apply()
  apply()
  vim.g.colors_name = "noxflow"
end

function M.reload()
  palette.reload()
  vim.cmd("hi clear")
  vim.g.colors_name = "noxflow"
  apply()
  -- Let lualine and other ColorScheme listeners re-read the theme function.
  pcall(vim.cmd, "doautocmd ColorScheme")
  pcall(vim.cmd, "redrawstatus")
end

function M.refresh_if_changed()
  if palette.refresh() then
    M.reload()
  end
end

function M.setup()
  local signal = vim.uv.new_signal()
  if signal then
    local ok = pcall(function()
      signal:start("sigusr1", function()
        vim.schedule(function()
          M.refresh_if_changed()
        end)
      end)
    end)
    if ok then
      M._signal = signal
    else
      pcall(function()
        signal:close()
      end)
    end
  end

  local group = vim.api.nvim_create_augroup("noxflow_theme", { clear = true })
  vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter" }, {
    group = group,
    callback = function()
      M.refresh_if_changed()
    end,
  })
  vim.api.nvim_create_autocmd("VimEnter", {
    group = group,
    callback = function()
      if vim.g.colors_name ~= "noxflow" then
        pcall(vim.cmd.colorscheme, "noxflow")
      end
    end,
  })
  pcall(vim.cmd.colorscheme, "noxflow")
end

return M
