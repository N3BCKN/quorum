# A labelled on/off switch row (peer-checkbox toggle from the design template).
# Renders a real checkbox inside a form, named for nested params:
#   account[notification_preferences][<key>]
class ToggleComponent < ApplicationComponent
  def initialize(form:, scope:, key:, title:, description:, checked:)
    @form = form
    @scope = scope
    @key = key
    @title = title
    @description = description
    @checked = checked
  end

  def field_name
    "#{@form.object_name}[#{@scope}][#{@key}]"
  end
end
