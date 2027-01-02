local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local FileManagerBookInfo = require("apps/filemanager/filemanagerbookinfo")
local FocusManager = require("ui/widget/focusmanager")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ImageWidget = require("ui/widget/imagewidget")
local InputDialog = require("ui/widget/inputdialog")
local InputText = require("ui/widget/inputtext")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local ProgressWidget = require("ui/widget/progresswidget")
local RenderImage = require("ui/renderimage")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local ToggleSwitch = require("ui/widget/toggleswitch")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local datetime = require("datetime")
local gettext = require("gettext")
local util = require("util")
local Screen = Device.screen
local T = require("ffi/util").template

local stats_book = {}

--[[
-- Stored in the sidecar metadata, in a dedicated table:
["summary"] = {
  ["rating"] = 5,
  ["note"] = "Some text",
  ["status"] = "Reading"
  ["modified"] = "24.01.2016"
},]]
local BookStatusWidget = FocusManager:extend({
  padding = Size.padding.fullscreen,
  star = nil, -- Button
  summary = nil, -- hash
})

function BookStatusWidget:init()
  self.updated = nil
  self.layout = {}
  self.summary = self.ui.doc_settings:readTableRef("summary")
  self.total_pages = self.ui.document:getPageCount()
  stats_book = self:getStats()

  self.small_font_face = Font:getFace("smallffont")
  self.medium_font_face = Font:getFace("ffont")
  self.large_font_face = Font:getFace("largeffont")

  self.star = Button:new({
    icon = "star.empty",
    bordersize = 0,
    radius = 0,
    margin = 0,
    enabled = not self.readonly,
    readonly = self.readonly,
  })

  self.key_events.Exit = { { Device.input.group.Back } }
  if Device:isTouchDevice() then
    self.ges_events.Swipe = {
      GestureRange:new({
        ges = "swipe",
        range = function()
          return self.dimen
        end,
      }),
    }
    self.ges_events.MultiSwipe = {
      GestureRange:new({
        ges = "multiswipe",
        range = function()
          return self.dimen
        end,
      }),
    }
  end

  local screen_size = Screen:getSize()
  self[1] = FrameContainer:new({
    width = screen_size.w,
    height = screen_size.h,
    background = Blitbuffer.COLOR_WHITE,
    bordersize = 0,
    padding = 0,
    self:getStatusContent(screen_size.w),
  })

  self.dithered = true
  self.updated = nil
end

function BookStatusWidget:getStats()
  return {}
end

function BookStatusWidget:getStatDays()
  if stats_book.days then
    return tostring(stats_book.days)
  else
    return gettext("N/A")
  end
end

function BookStatusWidget:getStatHours()
  if stats_book.time then
    local user_duration_format = G_named_settings.duration_format()
    return datetime.secondsToClockDuration(
      user_duration_format,
      stats_book.time,
      false
    )
  else
    return gettext("N/A")
  end
end

function BookStatusWidget:getStatReadPages()
  if stats_book.pages then
    return string.format("%s/%s", stats_book.pages, self.total_pages)
  else
    return gettext("N/A")
  end
end

function BookStatusWidget:getStatusContent(width)
  local title_bar = TitleBar:new({
    width = width,
    bottom_v_padding = 0,
    close_callback = not self.readonly and function()
      self:onExit()
    end,
  })
  local book_info = self:genBookInfoGroup()
  local stats_header = self:genHeader(gettext("Statistics"))
  local stats_group = self:genStatisticsGroup(width)
  local review_header = self:genHeader(gettext("Review"))
  local status_header = self:genHeader(
    self.readonly and gettext("Book Status") or gettext("Update Status")
  )
  local switch_group, switch = self:generateSwitchGroup(width)
  local fixed_height = title_bar:getSize().h
    + book_info:getSize().h
    + stats_header:getSize().h
    + stats_group:getSize().h
    + review_header:getSize().h
    + status_header:getSize().h
    + switch_group:getSize().h
  local summary_group =
    self:genSummaryGroup(width, Screen:getHeight() - fixed_height)
  self:mergeLayoutInVertical(switch)

  return VerticalGroup:new({
    align = "left",
    title_bar,
    book_info,
    stats_header,
    stats_group,
    review_header,
    summary_group,
    status_header,
    switch_group,
  })
end

function BookStatusWidget:genHeader(title)
  local width, height = Screen:getWidth(), Size.item.height_default

  local header_title = TextWidget:new({
    text = title,
    face = self.medium_font_face,
    fgcolor = Blitbuffer.COLOR_GRAY_9,
  })

  local padding_span = HorizontalSpan:new({ width = self.padding })
  local line_width = (width - header_title:getSize().w) / 2 - self.padding * 2
  local line_container = LeftContainer:new({
    dimen = Geom:new({ w = line_width, h = height }),
    LineWidget:new({
      background = Blitbuffer.COLOR_LIGHT_GRAY,
      dimen = Geom:new({
        w = line_width,
        h = Size.line.thick,
      }),
    }),
  })
  local span_top, span_bottom
  if Screen:getScreenMode() == "landscape" then
    span_top = VerticalSpan:new({ height = Size.span.horizontal_default })
    span_bottom = VerticalSpan:new({ height = Size.span.horizontal_default })
  else
    span_top = VerticalSpan:new({ height = Size.item.height_default })
    span_bottom = VerticalSpan:new({ height = Size.span.vertical_large })
  end

  return VerticalGroup:new({
    span_top,
    HorizontalGroup:new({
      align = "center",
      padding_span,
      line_container,
      padding_span,
      header_title,
      padding_span,
      line_container,
      padding_span,
    }),
    span_bottom,
  })
end

function BookStatusWidget:onChangeBookStatus(option_name, option_value)
  self.summary.status = option_name[option_value]
  self.summary.modified = os.date("%Y-%m-%d", os.time())
  self.updated = true
  return true
end

function BookStatusWidget:generateRateGroup(width, height, rating)
  self.stars_container = CenterContainer:new({
    dimen = Geom:new({ w = width, h = height }),
  })

  self:setStar(rating)
  return self.stars_container
end

function BookStatusWidget:setStar(num)
  -- clear previous data
  self.stars_container:clear()

  local stars_group = HorizontalGroup:new({ align = "center" })
  local row = {}
  if num then
    self.summary.rating = num
    self.updated = true

    for i = 1, num do
      local star = self.star:new({
        icon = "star.full",
        callback = function()
          self:setStar(i)
        end,
      })
      table.insert(stars_group, star)
      table.insert(row, star)
    end
  else
    num = 0
  end

  for i = num + 1, 5 do
    local star = self.star:new({
      callback = function()
        self:setStar(i)
      end,
    })
    table.insert(stars_group, star)
    table.insert(row, star)
  end
  self.layout[1] = row

  table.insert(self.stars_container, stars_group)

  -- Individual stars are Button, w/ flash_ui, they'll have their own flash.
  -- And we need to redraw the full widget, because we don't know the coordinates of stars_container :/.
  self:refocusWidget()
  self:setDirty("ui", nil, true)
  return true
end

function BookStatusWidget:genBookInfoGroup()
  local screen_width = Screen:getWidth()
  local split_span_width = math.floor(screen_width * 0.05)

  local img_width, img_height
  if Screen:getScreenMode() == "landscape" then
    img_width = Screen:scaleByDPI(132)
    img_height = Screen:scaleByDPI(184)
  else
    img_width = Screen:scaleByDPI(132 * 1.5)
    img_height = Screen:scaleByDPI(184 * 1.5)
  end
  local max_img_width = math.floor(screen_width * 0.45)
  local max_img_height = math.floor(Screen:getHeight() * 0.35)
  if img_width > max_img_width or img_height > max_img_height then
    local clamp_ratio =
      math.min(max_img_width / img_width, max_img_height / img_height)
    img_width = math.floor(img_width * clamp_ratio)
    img_height = math.floor(img_height * clamp_ratio)
  end

  local height = img_height
  local width = screen_width - split_span_width - img_width

  -- Get a chance to have title and authors rendered with alternate
  -- glyphs for the book language
  local props = self.ui.doc_props
  local lang = props.language
  -- title
  local book_meta_info_group = VerticalGroup:new({
    align = "center",
    VerticalSpan:new({ height = height * 0.2 }),
    TextBoxWidget:new({
      text = props.display_title,
      lang = lang,
      width = width,
      face = self.medium_font_face,
      alignment = "center",
    }),
  })
  -- author
  local text_author = TextBoxWidget:new({
    text = props.authors,
    lang = lang,
    face = self.small_font_face,
    width = width,
    alignment = "center",
  })
  table.insert(
    book_meta_info_group,
    CenterContainer:new({
      dimen = Geom:new({ w = width, h = text_author:getSize().h }),
      text_author,
    })
  )
  -- progress bar
  local read_percentage = self.ui:getCurrentPage() / self.total_pages
  local progress_bar = ProgressWidget:new({
    width = math.floor(width * 0.7),
    height = Screen:scaleByDPI(10),
    percentage = read_percentage,
    ticks = nil,
    last = nil,
  })
  table.insert(
    book_meta_info_group,
    CenterContainer:new({
      dimen = Geom:new({ w = width, h = progress_bar:getSize().h }),
      progress_bar,
    })
  )
  -- complete text
  local text_complete = TextWidget:new({
    text = T(
      gettext("%1\xE2\x80\xAF% Completed"),
      string.format("%1.f", read_percentage * 100)
    ),
    face = self.small_font_face,
  })
  table.insert(
    book_meta_info_group,
    CenterContainer:new({
      dimen = Geom:new({ w = width, h = text_complete:getSize().h }),
      text_complete,
    })
  )
  -- rating
  table.insert(
    book_meta_info_group,
    VerticalSpan:new({ height = Screen:scaleByDPI(30) })
  )
  local rateHeight = Screen:scaleByDPI(60)
  table.insert(
    book_meta_info_group,
    self:generateRateGroup(screen_width, rateHeight, self.summary.rating)
  )

  -- build the final group
  local book_info_group = HorizontalGroup:new({
    align = "top",
    HorizontalSpan:new({ width = split_span_width }),
  })
  -- thumbnail
  local thumbnail = FileManagerBookInfo:getCoverImage(self.ui.document)
  if thumbnail then
    -- Much like BookInfoManager, honor AR here
    local cbb_w, cbb_h = thumbnail:getWidth(), thumbnail:getHeight()
    if cbb_w > img_width or cbb_h > img_height then
      local scale_factor = math.min(img_width / cbb_w, img_height / cbb_h)
      cbb_w = math.min(math.floor(cbb_w * scale_factor) + 1, img_width)
      cbb_h = math.min(math.floor(cbb_h * scale_factor) + 1, img_height)
      thumbnail = RenderImage:scaleBlitBuffer(thumbnail, cbb_w, cbb_h, true)
    end
    table.insert(
      book_info_group,
      ImageWidget:new({
        image = thumbnail,
        width = cbb_w,
        height = cbb_h,
      })
    )
  end

  table.insert(
    book_info_group,
    CenterContainer:new({
      dimen = Geom:new({ w = width, h = height }),
      book_meta_info_group,
    })
  )

  return CenterContainer:new({
    dimen = Geom:new({ w = screen_width, h = img_height }),
    book_info_group,
  })
end

function BookStatusWidget:genStatisticsGroup(width)
  local height = Screen:scaleByDPI(60)
  local statistics_container = CenterContainer:new({
    dimen = Geom:new({ w = width, h = height }),
  })

  local statistics_group = VerticalGroup:new({ align = "left" })

  local tile_width = width * (1 / 3)
  local tile_height = height * (1 / 2)

  local titles_group = HorizontalGroup:new({
    align = "center",
    CenterContainer:new({
      dimen = Geom:new({ w = tile_width, h = tile_height }),
      TextWidget:new({
        text = gettext("Days"),
        face = self.small_font_face,
      }),
    }),
    CenterContainer:new({
      dimen = Geom:new({ w = tile_width, h = tile_height }),
      TextWidget:new({
        text = gettext("Time"),
        face = self.small_font_face,
      }),
    }),
    CenterContainer:new({
      dimen = Geom:new({ w = tile_width, h = tile_height }),
      TextWidget:new({
        text = gettext("Read pages"),
        face = self.small_font_face,
      }),
    }),
  })

  local data_group = HorizontalGroup:new({
    align = "center",
    CenterContainer:new({
      dimen = Geom:new({ w = tile_width, h = tile_height }),
      TextWidget:new({
        text = self:getStatDays(),
        face = self.medium_font_face,
      }),
    }),
    CenterContainer:new({
      dimen = Geom:new({ w = tile_width, h = tile_height }),
      TextWidget:new({
        text = self:getStatHours(),
        face = self.medium_font_face,
      }),
    }),
    CenterContainer:new({
      dimen = Geom:new({ w = tile_width, h = tile_height }),
      TextWidget:new({
        text = self:getStatReadPages(),
        face = self.medium_font_face,
      }),
    }),
  })

  table.insert(statistics_group, titles_group)
  table.insert(statistics_group, data_group)

  table.insert(statistics_container, statistics_group)
  return statistics_container
end

function BookStatusWidget:genSummaryGroup(width, max_height)
  assert(max_height)
  local default_height = Screen:getScreenMode() == "landscape"
      and Screen:scaleByDPI(80)
    or Screen:scaleByDPI(160)
  local top_span = Size.span.vertical_large
  local container_height = math.min(default_height, max_height - top_span)
  local text_height = math.max(
    0,
    math.min(
      math.floor(default_height * 0.75),
      container_height
        - 2 * (Size.padding.default + Size.border.default + InputText.margin)
    )
  )

  local function createInputNote(h)
    return InputText:new({
      text = self.summary.note,
      face = self.medium_font_face,
      width = width - self.padding * 3,
      height = h,
      scroll = true,
      bordersize = Size.border.default,
      focused = false,
      padding = Size.padding.default,
      parent = self,
      readonly = self.readonly,
      hint = gettext("A few words about the book"),
    })
  end

  self.input_note = createInputNote(text_height)
  local overflow = self.input_note:getSize().h - container_height
  if overflow > 0 then
    local line_height = self.input_note.text_widget:getLineHeight()
    if text_height > line_height then
      self.input_note:free(true)
      self.input_note =
        createInputNote(math.max(line_height, text_height - overflow))
    end
  end
  table.insert(self.layout, { self.input_note })

  return VerticalGroup:new({
    VerticalSpan:new({ height = top_span }),
    CenterContainer:new({
      dimen = Geom:new({
        w = width,
        h = math.max(container_height, self.input_note:getSize().h),
      }),
      self.input_note,
    }),
  })
end

function BookStatusWidget:generateSwitchGroup(width)
  local switch = ToggleSwitch:new({
    width = math.floor(width * 0.6),
    toggle = { gettext("Reading"), gettext("On hold"), gettext("Finished") },
    args = { "reading", "abandoned", "complete" },
    values = { 1, 2, 3 },
    enabled = not self.readonly,
    config = self,
    readonly = self.readonly,
  })
  local position = util.arrayContains(switch.args, self.summary.status) or 1
  switch:setPosition(position)

  local switch_group = VerticalGroup:new({
    VerticalSpan:new({ height = Screen:scaleByDPI(10) }),
    CenterContainer:new({
      dimen = Geom:new({ w = width, h = switch:getSize().h }),
      switch,
    }),
    VerticalSpan:new({ height = self.padding }),
  })
  return switch_group, switch
end

function BookStatusWidget:onConfigChoose(_values, _name, _event, args, position)
  UIManager:tickAfterNext(function()
    self:onChangeBookStatus(args, position)
    UIManager:setDirty(nil, "ui", nil, true)
  end)
end

function BookStatusWidget:onSwipe(arg, ges_ev)
  if
    ges_ev.direction == "east"
    or ges_ev.direction == "west"
    or ges_ev.direction == "north"
  then
    -- no use for now
    return false
  end
  if ges_ev.direction == "south" then
    -- Allow easier closing with swipe down
    return self:onExit()
  else -- diagonal swipe
    -- trigger full refresh
    UIManager:setDirty(nil, "full", nil, true)
    -- a long diagonal swipe may also be used for taking a screenshot,
    -- so let it propagate
    return false
  end
end

function BookStatusWidget:onMultiSwipe(arg, _ges_ev)
  -- For consistency with other fullscreen widgets where swipe south can't be
  -- used to close and where we then allow any multiswipe to close, allow any
  -- multiswipe to close this widget too.
  self:onExit()
  return true
end

function BookStatusWidget:onExit()
  if self.updated then
    self.ui.doc_settings:flush()
  end
  -- NOTE: Flash on close to avoid ghosting, since we show an image.
  UIManager:close(self, "flashpartial")
  return true
end

function BookStatusWidget:onSwitchFocus(_inputbox)
  if self.readonly then
    return
  end
  self.note_dialog = InputDialog:new({
    title = gettext("Review"),
    input = self.input_note:getText(),
    scroll = true,
    allow_newline = true,
    text_height = math.floor(Screen:getHeight() * 0.2),
    buttons = {
      {
        {
          text = gettext("Cancel"),
          id = "close",
          callback = function()
            self:closeInputDialog()
          end,
        },
        {
          text = gettext("Save review"),
          is_enter_default = true,
          callback = function()
            local note = self.note_dialog:getInputText()
            self.input_note:setText(note)
            self.summary.note = note
            self.updated = true
            self:closeInputDialog()
          end,
        },
      },
    },
  })
  self:showWidget(self.note_dialog)
end

function BookStatusWidget:closeInputDialog()
  UIManager:close(self.note_dialog)
  self.input_note:onUnfocus()
end

return BookStatusWidget
