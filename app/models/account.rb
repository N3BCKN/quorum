class Account < ApplicationRecord
  # validations: false — OAuth-only accounts legitimately have no password.
  # Native sign-up enforces password presence in RegistrationsController.
  has_secure_password validations: false

  has_many :identities, dependent: :destroy
  has_many :sessions, dependent: :destroy
  has_many :memberships, dependent: :destroy
  has_many :channels, through: :memberships
  has_many :owned_channels, class_name: "Channel", foreign_key: :owner_id, dependent: :destroy, inverse_of: :owner
  has_many :authored_messages, class_name: "Message", foreign_key: :author_id, dependent: :destroy, inverse_of: :author

  enum :status, { online: 0, away: 1, dnd: 2, offline: 3 }, default: :offline

  normalizes :email, with: ->(e) { e.strip.downcase }
  normalizes :account_name, with: ->(n) { n.strip.downcase }

  # account_name is chosen later (post-registration onboarding), so it is optional
  # here but must stay unique once set.
  validates :account_name, uniqueness: { case_sensitive: false }, allow_nil: true
  validates :email,
            presence: true,
            uniqueness: { case_sensitive: false },
            format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :password, length: { minimum: 8 }, confirmation: true, allow_nil: true
end
