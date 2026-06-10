# Email confirmation.
#
# The token IS the authorization for show/confirm: a logged-out user holding a
# valid link must be able to confirm. Mirrors InvitationRedemptionsController —
# GET show is a presentational landing page (NO state change, so link prefetch /
# email scanners can't auto-confirm), and the mutation lives on POST confirm.
#
# pending/resend serve the signed-in-but-unconfirmed user (SOFT policy): the
# "check your inbox" page and a rate-limited re-send of the confirmation mail.
class EmailConfirmationsController < ApplicationController
  layout "plain" # full-bleed auth-style screen (mirrors RegistrationsController)
  allow_unauthenticated_access only: [ :show, :confirm, :pending ]
  skip_verify_authorized # token is authz (show/confirm); pending/resend act on Current.account only

  # Re-sending triggers outbound mail for the signed-in account — throttle it so a
  # user can't fan out confirmation emails. Keyed by account (falls back to IP).
  rate_limit to: 3, within: 1.hour,
             by: -> { Current.account&.id || request.remote_ip },
             with: -> { redirect_to email_confirmation_pending_path, alert: "You're requesting confirmation emails too quickly. Please wait before trying again." },
             store: Rails.application.config.x.rate_limit_store,
             only: :resend

  before_action :set_account_from_token, only: [ :show, :confirm ]

  # GET /confirm-email/:token — landing page only, never mutates (prefetch-safe).
  def show
    response.set_header("Referrer-Policy", "no-referrer") # keep the token out of Referer

    if @account.nil?
      render :invalid, status: :gone
    elsif @account.email_confirmed?
      render :confirmed # idempotent: already done
    end
    # else: implicit render of show.html.erb (the "Confirm" button -> POST)
  end

  # POST /confirm-email/:token — the actual confirmation.
  def confirm
    response.set_header("Referrer-Policy", "no-referrer") # keep the token out of Referer
    return render :invalid, status: :gone if @account.nil?

    # The token only proves ownership of THIS email and only confirms it — it grants
    # NO session. A logged-out visitor holding a (possibly leaked) link can confirm
    # the address but is not logged in as the account; they must still sign in. Under
    # the SOFT policy the confirming user is normally already signed in anyway.
    @account.confirm_email! # idempotent
    redirect_to root_path, notice: "Your email is confirmed."
  end

  # GET /confirm-email/pending — "check your inbox" page + resend button.
  def pending
  end

  # POST /confirm-email/resend — signed-in unconfirmed user asks for a fresh link.
  def resend
    account = Current.account
    EmailConfirmationMailer.with(account: account).confirm.deliver_later if account&.email_confirmed? == false
    # Same response regardless, so we never leak whether an address needs confirming.
    redirect_to email_confirmation_pending_path, notice: "If your email needs confirming, we've sent a fresh link."
  end

  private

  def set_account_from_token
    # nil when: bad signature, expired (>24h), or email_confirmed_at changed since
    # the token was minted (confirmed / email changed) — i.e. single-use.
    @account = Account.find_by_token_for(:email_confirmation, params[:token])
  end
end
