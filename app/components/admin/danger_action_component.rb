# One card inside the channel Danger zone: a titled, warned, re-authenticated action.
# Every critical operation is confirmed the same way (GitHub pattern): the owner
# re-enters their password AND types the channel name. Optional extra fields (e.g.
# the new-name input for rename) are passed as block content.
#
# PHASE 3 SEAM: when email confirmation (confirmable) lands, an extra confirm step
# can be wired here and verified server-side alongside the password + name check.
class Admin::DangerActionComponent < ApplicationComponent
  # Optional extra fields (e.g. the rename input) are passed as block content.
  # tone: :danger (default, red) or :warning (amber, for the reversible restore).
  def initialize(channel:, title:, description:, url:, confirm_label:, method: :patch, tone: :danger)
    @channel = channel
    @title = title
    @description = description
    @url = url
    @confirm_label = confirm_label
    @method = method
    @tone = tone
  end

  def submit_classes
    base = "h-9 px-4 rounded-lg text-[13.5px] font-semibold t-fast press cursor-pointer text-white"
    @tone == :warning ? "#{base} bg-away hover:brightness-105" : "#{base} bg-dnd hover:brightness-105"
  end
end
