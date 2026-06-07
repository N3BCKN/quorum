class ApplicationMailer < ActionMailer::Base
  default from: "no-reply@quorum.app"
  layout "mailer"
end
