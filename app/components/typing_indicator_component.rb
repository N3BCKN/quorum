# The single, lightweight "X is typing…" node that sits between a Room's /
# Conversation's message list and its composer. It renders empty and hidden; the
# `typing` Stimulus controller fills its text and toggles visibility from
# ephemeral Action Cable signals (no server re-render, no persisted state).
class TypingIndicatorComponent < ApplicationComponent
end
