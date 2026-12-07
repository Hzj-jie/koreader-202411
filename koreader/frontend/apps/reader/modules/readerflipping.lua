local BD = require("ui/bidi")
local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local IconWidget = require("ui/widget/iconwidget")
local LeftContainer = require("ui/widget/container/leftcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Screen = require("device").screen
local gettext = require("gettext")

local ReaderFlipping = WidgetContainer:extend({})

function ReaderFlipping:init()
  local icon_size = Screen:scaleBySize(32)
  self.flipping_widget = IconWidget:new({
    icon = "book.opened",
    width = icon_size,
    height = icon_size,
  })
  self.bookmark_flipping_widget = IconWidget:new({
    icon = "bookmark",
    width = icon_size,
    height = icon_size,
  })
  self.long_hold_widget = IconWidget:new({
    icon = "appbar.pokeball",
    width = icon_size,
    height = icon_size,
    alpha = true,
  })
  icon_size = Screen:scaleBySize(36)
  self.select_mode_widget = IconWidget:new({
    icon = "texture-box",
    width = icon_size,
    height = icon_size,
    alpha = true,
  })
  self[1] = LeftContainer:new({
    dimen = Geom:new({
      w = Screen:getWidth(),
      h = self.flipping_widget:getSize().h,
    }),
    self.flipping_widget,
  })
end

function ReaderFlipping:resetLayout()
  -- NOTE: LeftContainer aligns to the left of its *own* width (and will handle RTL mirroring, so we can't cheat)...
  self[1].dimen.w = Screen:getWidth()
  self._last_painted_dimen = nil
end

function ReaderFlipping:getActiveWidget()
  if self.ui.paging and self.ui.view.flipping_visible then
    -- pdf page flipping or bookmark browsing mode
    return self.ui.paging.bookmark_flipping_mode
        and self.bookmark_flipping_widget
      or self.flipping_widget
  elseif self.ui.highlight.select_mode then
    -- highlight select mode
    return self.select_mode_widget
  elseif self.ui.highlight.long_hold_reached then
    return self.long_hold_widget
  elseif self.ui.rolling and self.ui.rolling.rendering_state then
    -- epub rerendering
    return self:getRollingRenderingStateIconWidget()
  end
end

function ReaderFlipping:getRefreshRegion()
  local prev = self._last_painted_dimen
  local widget = self:getActiveWidget()
  local next_rect
  if widget then
    local size = widget:getSize()
    next_rect = Geom:new({
      x = self[1].dimen.x
        + (
          (BD.mirroredUILayout() and self[1].allow_mirroring)
            and (self[1].dimen.w - size.w)
          or 0
        ),
      y = self[1].dimen.y
        + math.floor(
          (math.max(self.flipping_widget:getSize().h, size.h) - size.h) / 2
        ),
      w = size.w,
      h = size.h,
    })
  end
  if prev and next_rect then
    return prev:combine(next_rect)
  end
  return prev or next_rect or self[1][1].dimen
end

function ReaderFlipping:getRollingRenderingStateIconWidget()
  if not self.rolling_rendering_state_widgets then
    self.rolling_rendering_state_widgets = {}
  end
  local widget =
    self.rolling_rendering_state_widgets[self.ui.rolling.rendering_state]
  if widget == nil then -- not met yet
    local state_labels = {
      PARTIALLY_RERENDERED = gettext("Partial"),
      FULL_RENDERING_IN_BACKGROUND = gettext("Updating…"),
      FULL_RENDERING_READY = gettext("Ready"),
      RELOADING_DOCUMENT = gettext("Reloading…"),
    }
    for k, v in pairs(self.ui.rolling.RENDERING_STATE) do -- known states
      if v == self.ui.rolling.rendering_state then -- current state
        local label = state_labels[k]
        if label then
          self.rolling_rendering_state_widgets[v] = FrameContainer:new({
            background = Blitbuffer.COLOR_WHITE,
            bordersize = self.ui.rolling.cre_top_bar_enabled and 0
              or Size.border.thin,
            radius = Size.radius.default,
            padding_top = Size.padding.tiny,
            padding_bottom = Size.padding.tiny,
            padding_left = Size.padding.small,
            padding_right = Size.padding.small,
            TextWidget:new({
              text = label,
              face = Font:getFace("smallffont"),
            }),
          })
        else
          self.rolling_rendering_state_widgets[v] = false
        end
        break
      end
    end
    widget =
      self.rolling_rendering_state_widgets[self.ui.rolling.rendering_state]
  end
  return widget or nil -- return nil if cached widget is false
end

function ReaderFlipping:freeRollingRenderingStateWidgets()
  if not self.rolling_rendering_state_widgets then
    return
  end
  for _, widget in pairs(self.rolling_rendering_state_widgets) do
    if widget then
      if self[1][1] == widget then
        self[1][1] = self.flipping_widget
      end
      widget:free()
    end
  end
  self.rolling_rendering_state_widgets = nil
end

function ReaderFlipping:onSetStatusLine()
  -- Reset these widgets: we want new ones with updated border styling
  self:freeRollingRenderingStateWidgets()
end

function ReaderFlipping:onClose()
  self:freeRollingRenderingStateWidgets()
  self._last_painted_dimen = nil
end

function ReaderFlipping:free(full)
  self:freeRollingRenderingStateWidgets()
  WidgetContainer.free(self, full)
end

function ReaderFlipping:paintTo(bb, x, y)
  local widget = self:getActiveWidget()
  if widget then
    if self[1][1] ~= widget then
      self[1][1] = widget
    end
    self[1].dimen.h =
      math.max(self.flipping_widget:getSize().h, widget:getSize().h)
    WidgetContainer.paintTo(self, bb, x, y)
    self._last_painted_dimen = widget.dimen:copy()
  else
    self._last_painted_dimen = nil
  end
end

return ReaderFlipping
