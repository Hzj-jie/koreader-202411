local CheckButton = require("ui/widget/checkbutton")
local ConfirmBox = require("ui/widget/confirmbox")
local DateTimeWidget = require("ui/widget/datetimewidget")
local Device = require("device")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local datetime = require("datetime")
local gettext = require("gettext")
local logger = require("logger")
local time = require("ui/time")
local T = require("ffi/util").template

local ReadTimer = WidgetContainer:extend({
  name = "readtimer",
  time = 0, -- The expected time of alarm if enabled, or 0.
  last_interval_time = 0,
})

function ReadTimer:init()
  self.timer_symbol = "\u{23F2}" -- ⏲ timer symbol
  self.timer_letter = "T"

  self.alarm_callback = function()
    -- Don't do anything if we were unscheduled
    if self.time == 0 then
      return
    end

    self.time = 0
    local tip_text = gettext("Time is up")
    -- only interval support repeat
    if self.last_interval_time > 0 then
      logger.dbg("can_repeat, show confirm_box")
      local confirm_box = ConfirmBox:new({
        text = tip_text,
        ok_text = gettext("Repeat"),
        ok_callback = function()
          logger.dbg("Schedule a new time:", self.last_interval_time)
          self:rescheduleIn(self.last_interval_time)
        end,
        cancel_text = gettext("Done"),
        cancel_callback = function()
          self.last_interval_time = 0
          self:unschedule()
        end,
      })
      UIManager:show(confirm_box)
    else
      logger.dbg("can`t_repeat, show infomessage")
      UIManager:show(InfoMessage:new({
        text = tip_text,
      }))
    end
  end

  self.additional_header_content_func = function()
    if not self:scheduled() then
      return nil
    end
    local hours, minutes = self:remainingTime(1)
    local timer_info = string.format("%02d:%02d", hours, minutes)
    if Device:isEmulator() then
      return self.timer_symbol .. timer_info
    else
      -- TODO(#151): Try to fix it.
      return self.timer_letter .. ": " .. timer_info
    end
  end

  self.additional_footer_content_func = function()
    if not self:scheduled() then
      return nil
    end
    local item_prefix = self.ui.view.footer.settings.item_prefix
    local hours, minutes = self:remainingTime(1)
    local timer_info = string.format("%02d:%02d", hours, minutes)

    if item_prefix == "icons" or item_prefix == "compact_items" then
      return self.timer_symbol .. " " .. timer_info
    else
      return self.timer_letter .. ": " .. timer_info
    end
  end

  self.show_value_in_header =
    G_reader_settings:isTrue("readtimer_show_value_in_header")
  self.show_value_in_footer =
    G_reader_settings:isTrue("readtimer_show_value_in_footer")

  self.ui.menu:registerToMainMenu(self)

  if
    self.ui.doc_settings and self.ui.doc_settings:readStr("partial_md5_checksum")
  then
    self:onPostReaderReady()
  end
end

function ReadTimer:onPostReaderReady()
  if not self:scheduled() then
    return
  end

  if self.show_value_in_header then
    self:addAdditionalHeaderContent()
  else
    self:removeAdditionalHeaderContent()
  end

  if self.show_value_in_footer then
    self:addAdditionalFooterContent()
  else
    self:removeAdditionalFooterContent()
  end
end

function ReadTimer:onTimesChange_1M()
  if not self:scheduled() then
    return
  end
  if self.show_value_in_header then
    UIManager:broadcastEvent("UpdateHeader")
  end
  if self.show_value_in_footer then
    -- This is a little bit wasteful. When time is showed, ReaderFooter listens
    -- to onTimesChange_1M and the onUpdateFooter will be called twice.
    -- It's easy to create a different event handler to avoid double-updating,
    -- but it seems not very necessary.
    UIManager:broadcastEvent("UpdateFooter")
  end
end

function ReadTimer:scheduled()
  return self.time ~= 0
end

function ReadTimer:remaining()
  if self:scheduled() then
    -- Resolution: time.monotonic() subsecond, os.time() two seconds
    local remaining_s = time.to_s(self.time - time.monotonic())
    if remaining_s > 0 then
      return remaining_s
    else
      return 0
    end
  else
    return math.huge
  end
end

-- can round
function ReadTimer:remainingTime(round)
  if self:scheduled() then
    local remainder = self:remaining()
    if round then
      if round < 0 then -- round down
        remainder = remainder - 59
      elseif round == 0 then
        remainder = remainder + 30
      else -- round up
        remainder = remainder + 59
      end
      remainder = math.floor(remainder * (1 / 60)) * 60
    end

    local hours = math.floor(remainder * (1 / 3600))
    local minutes = math.floor(remainder % 3600 * (1 / 60))
    local seconds = math.floor(remainder % 60)
    return hours, minutes, seconds
  end
end

function ReadTimer:addAdditionalHeaderContent()
  if not self.ui.crelistener then
    return
  end
  self.ui.crelistener:addAdditionalHeaderContent(
    self.additional_header_content_func
  )
end
function ReadTimer:addAdditionalFooterContent()
  if not self.ui.view then
    return
  end
  self.ui.view.footer:addAdditionalFooterContent(
    self.additional_footer_content_func
  )
end

function ReadTimer:removeAdditionalHeaderContent()
  if not self.ui.crelistener then
    return
  end
  self.ui.crelistener:removeAdditionalHeaderContent(
    self.additional_header_content_func
  )
end

function ReadTimer:removeAdditionalFooterContent()
  if not self.ui.view then
    return
  end
  self.ui.view.footer:removeAdditionalFooterContent(
    self.additional_footer_content_func
  )
end

function ReadTimer:unschedule()
  if self:scheduled() then
    UIManager:unschedule(self.alarm_callback)
    self.time = 0
  end
  self:removeAdditionalHeaderContent()
  self:removeAdditionalFooterContent()
end

function ReadTimer:rescheduleIn(seconds)
  -- Resolution: time.monotonic() subsecond, os.time() two seconds
  self.time = time.monotonic() + time.s(seconds)
  UIManager:scheduleIn(seconds, self.alarm_callback)
  self:onPostReaderReady()
end

function ReadTimer:addCheckboxes(widget)
  local checkbox_header = CheckButton:new({
    text = gettext("Show timer in alt status bar"),
    checked = self.show_value_in_header,
    parent = widget,
    callback = function()
      self.show_value_in_header = not self.show_value_in_header
      G_reader_settings:save(
        "readtimer_show_value_in_header",
        self.show_value_in_header,
        false
      )
    end,
  })
  local checkbox_footer = CheckButton:new({
    text = gettext("Show timer in status bar"),
    checked = self.show_value_in_footer,
    parent = widget,
    callback = function()
      self.show_value_in_footer = not self.show_value_in_footer
      G_reader_settings:save(
        "readtimer_show_value_in_footer",
        self.show_value_in_footer
      )
    end,
  })
  widget:addWidget(checkbox_header)
  widget:addWidget(checkbox_footer)
end

function ReadTimer:addToMainMenu(menu_items)
  menu_items.read_timer = {
    text_func = function()
      if self:scheduled() then
        local user_duration_format = G_named_settings.duration_format()
        return T(
          gettext("Read timer (%1)"),
          datetime.secondsToClockDuration(
            user_duration_format,
            self:remaining(),
            false
          )
        )
      else
        return gettext("Read timer")
      end
    end,
    checked_func = function()
      return self:scheduled()
    end,
    sub_item_table = {
      {
        text = gettext("Set time"),
        keep_menu_open = true,
        callback = function(menu)
          local now_t = os.date("*t")
          local curr_hour = now_t.hour
          local curr_min = now_t.min
          local time_widget = DateTimeWidget:new({
            hour = curr_hour,
            min = curr_min,
            ok_text = gettext("Set alarm"),
            title_text = gettext("New alarm"),
            info_text = gettext("Enter a time in hours and minutes."),
            callback = function(alarm_time)
              self.last_interval_time = 0
              self:unschedule()
              local then_t = now_t
              then_t.hour = alarm_time.hour
              then_t.min = alarm_time.min
              then_t.sec = 0
              local seconds = os.difftime(os.time(then_t), os.time())
              if seconds > 0 then
                self:rescheduleIn(seconds)
                local user_duration_format = G_named_settings.duration_format()
                UIManager:show(InfoMessage:new({
                  -- @translators %1:%2 is a clock time (HH:MM), %3 is a duration
                  text = T(
                    gettext("Timer set for %1:%2.\n\nThat's %3 from now."),
                    string.format("%02d", alarm_time.hour),
                    string.format("%02d", alarm_time.min),
                    datetime.secondsToClockDuration(
                      user_duration_format,
                      seconds,
                      false
                    )
                  ),
                  timeout = 5,
                }))
                if menu then
                  menu:updateItems()
                end
              else
                UIManager:show(InfoMessage:new({
                  text = gettext(
                    "Timer could not be set. The selected time is in the past."
                  ),
                  timeout = 5,
                }))
              end
            end,
          })
          self:addCheckboxes(time_widget)
          UIManager:show(time_widget)
        end,
      },
      {
        text = gettext("Set interval"),
        keep_menu_open = true,
        callback = function(menu)
          local remain_time = {}
          local remain_hours, remain_minutes = self:remainingTime()
          if not remain_hours and not remain_minutes then
            remain_time = G_reader_settings:readTable("reader_timer_remain_time")
            if remain_time then
              remain_hours = remain_time[1]
              remain_minutes = remain_time[2]
            end
          end
          local time_widget = DateTimeWidget:new({
            hour = remain_hours or 0,
            min = remain_minutes or 0,
            hour_max = 17,
            ok_text = gettext("Set timer"),
            title_text = gettext("Set reader timer"),
            info_text = gettext("Enter a time in hours and minutes."),
            callback = function(timer_time)
              self:unschedule()
              local seconds = timer_time.hour * 3600 + timer_time.min * 60
              if seconds > 0 then
                self.last_interval_time = seconds
                self:rescheduleIn(seconds)
                local user_duration_format = G_named_settings.duration_format()
                UIManager:show(InfoMessage:new({
                  -- @translators This is a duration
                  text = T(
                    gettext("Timer will expire in %1."),
                    datetime.secondsToClockDuration(
                      user_duration_format,
                      seconds,
                      true
                    )
                  ),
                  timeout = 5,
                }))
                remain_time = { timer_time.hour, timer_time.min }
                G_reader_settings:save("reader_timer_remain_time", remain_time)
                if menu then
                  menu:updateItems()
                end
              end
            end,
          })

          self:addCheckboxes(time_widget)
          UIManager:show(time_widget)
        end,
      },
      {
        text = gettext("Stop timer"),
        keep_menu_open = true,
        enabled_func = function()
          return self:scheduled()
        end,
        callback = function(menu)
          self.last_interval_time = 0
          self:unschedule()
          menu:updateItems()
        end,
      },
    },
  }
end

-- The UI ticks on a MONOTONIC time domain, while this plugin deals with REAL wall clock time.
function ReadTimer:onResume()
  if self:scheduled() then
    logger.dbg("ReadTimer: onResume with an active timer")
    local remaining = self:remaining()
    self:unschedule()
    -- When self:remaining() is 0, it should immediately fire the alarm.
    self:rescheduleIn(remaining)
  end
end

return ReadTimer
