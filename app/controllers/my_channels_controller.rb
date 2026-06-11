# "All my channels" panel body (turbo-frame), lazy-loaded by the rail's dialog.
# Lists the account's OWN memberships — favorites first, then alphabetical — with
# unread badges and a star toggle. Distinct from the public catalogue
# (channels#index): this is strictly "my memberships".
class MyChannelsController < ApplicationController
  layout false

  # Access is the account's own memberships, not a per-record gate — there is no
  # record to authorize. Mirrors the scope-only stance of other "own data" lists.
  skip_verify_authorized

  def show
    @memberships = current_account.memberships.status_active
                                  .includes(channel: { avatar_attachment: :blob }).to_a
    # One batched unread build for the whole set — no per-row queries (NavUnread is
    # designed for this: it restricts to the account's memberships internally).
    @unread = NavUnread.build(account: current_account, channels: @memberships.map(&:channel))
    # Favorites first, then alphabetical by channel name.
    @memberships.sort_by! { |m| [ m.favorited? ? 0 : 1, m.channel.name.downcase ] }
  end
end
