# The rail's "All my channels" trigger + the modal that lists the account's full
# membership set (search + star + unread). The list body is a lazy turbo-frame
# (loaded on first open, reloaded on each reopen so favorites re-sort) — mirrors
# the members-panel pattern. Rendered once per rail; no per-render DB cost (the
# frame only fetches when opened).
class MyChannelsDialogComponent < ApplicationComponent
end
