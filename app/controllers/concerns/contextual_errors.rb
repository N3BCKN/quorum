# Renders contextual "not found" pages (channel / room / user / generic) as a
# 404, reusing EmptyStateComponent. For private resources (channel, room,
# account) the SAME neutral page serves both "doesn't exist" and "no access" so
# the response never reveals whether the resource exists (anti-enumeration).
#
# Handlers call these from controller-level `rescue_from` — the exception
# propagates out of the action, so the `verify_authorized` after_action is
# skipped and rendering here without `authorize!` is safe.
module ContextualErrors
  extend ActiveSupport::Concern

  private

  # context ∈ :channel | :room | :user | :generic
  # channel — an ACCESSIBLE channel to anchor the page on (room 404 keeps that
  #           channel's sidebar + offers "Back to #name"); nil otherwise.
  def render_resource_not_found(context:, channel: nil)
    @error_context = context
    @error_channel = channel

    if current_account
      @channels = RailChannels.for(current_account, current: channel)
      if channel
        @error_rooms = authorized_scope(channel.rooms, scope_options: { channel: channel })
      end
      render "errors/not_found", layout: "shell", status: :not_found
    else
      render "errors/not_found", layout: "plain", status: :not_found
    end
  end

  # Only surface a channel (its name/sidebar/"Back to" link) when the viewer may
  # actually see it — otherwise nil, so a private channel never leaks through the
  # room-not-found page.
  def accessible_channel(channel)
    channel if channel && allowed_to?(:show?, channel)
  end
end
