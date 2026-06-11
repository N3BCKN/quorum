# The favorite star toggle for one membership row. POST favorites, DELETE
# unfavorites (button_to → Turbo). Its id is the live-replace target the
# favorite-toggle response swaps (so only the star changes — the row does NOT
# re-sort under the cursor; order is restored on the next dialog open).
class MyChannelStarComponent < ApplicationComponent
  def initialize(membership:)
    @membership = membership
  end

  def star_id = dom_id(@membership, :star)

  def favorited? = @membership.favorited?
end
