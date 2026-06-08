class ApplicationComponent < ViewComponent::Base
  # dom_id/dom_class for Turbo Stream targets that must match controller-side ids.
  include ActionView::RecordIdentifier
  # highlight_mentions for message bodies (MessageComponent / DmMessageComponent).
  include MentionsHelper

  # Initials for avatar/icon tiles — single implementation lives in ApplicationHelper
  # so plain ERB views and components agree.
  def initials_for(name)
    helpers.initials_for(name)
  end
end
