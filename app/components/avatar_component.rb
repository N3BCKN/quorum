# A single avatar tile: the account's photo when present, the person's initials
# otherwise — and, crucially, initials WHENEVER the photo fails to load (missing/
# orphaned blob). The initials are always rendered as the base; the photo overlays
# them and removes itself on error (avatar_fallback_controller), so a broken blob
# degrades to initials instead of a browser broken-image icon.
#
# `name` is the text the initials come from — the caller chooses the right source
# (Membership#display_name in a Channel, Account#account_name or a DM title in DMs).
# `classes` carries the tile's look (size, rounding, background, text colour, ring,
# font) so each call site keeps its exact appearance; this component only adds the
# shared layout behaviour (relative + centered + clipped).
class AvatarComponent < ApplicationComponent
  def initialize(name:, account: nil, classes: "", variant: "thumb")
    @name = name
    @account = account
    @classes = classes
    @variant = variant
  end

  def avatar?
    @account&.avatar&.attached?
  end

  def avatar_src
    helpers.account_avatar_path(@account, variant: @variant)
  end
end
