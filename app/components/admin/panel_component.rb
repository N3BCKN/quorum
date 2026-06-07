# The channel-admin panel shell: header (channel name + Admin), a tab nav between
# Members and Rooms, and a back link to the channel. Page content goes in the body
# slot. Standalone — does NOT use the app shell (rail/sidebar), which is wired at
# integration time.
class Admin::PanelComponent < ApplicationComponent
  renders_one :body

  def initialize(channel:, active_tab:)
    @channel = channel
    @active_tab = active_tab
  end

  def tab_classes(tab)
    base = "inline-flex items-center gap-2 h-9 px-3.5 rounded-lg text-[13.5px] font-semibold t-fast press"
    if tab == @active_tab
      "#{base} bg-accent-tint text-accent"
    else
      "#{base} text-text-2 hover:bg-surface-2 hover:text-text"
    end
  end
end
