# One row in the "/" command autocomplete tooltip. Rendered server-side as a
# collection by SlashCommandsController and spliced into the menu by slash_controller;
# the row carries the command name in a data attribute (what selecting inserts) and a
# short description. Mirrors MentionSuggestionComponent.
class SlashCommandSuggestionComponent < ApplicationComponent
  with_collection_parameter :command

  # `command` is a { name:, description: } entry from SlashCommandDispatcher::COMMANDS.
  def initialize(command:)
    @command = command
  end

  def name
    @command[:name]
  end

  def description
    @command[:description]
  end
end
