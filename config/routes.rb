Rails.application.routes.draw do
  # Public API documentation: rswag-ui renders the Swagger UI and rswag-api serves
  # the generated OpenAPI document, both under /api-docs. Intentionally unauthenticated
  # — it exposes only the contract (field names, error codes, rate-limit headers), no
  # secrets or data, like Stripe/GitHub/Slack public docs. The spec at
  # swagger/v1/swagger.yaml is GENERATED from request specs (see spec/swagger_helper.rb).
  mount Rswag::Ui::Engine => "/api-docs"

  # rswag-api would otherwise serve ANY .yaml/.json/.txt under swagger/. Constrain the
  # public mount to the published versioned spec path(s) only, so a stray draft or an
  # internal-only spec accidentally dropped under swagger/ can never become public.
  # (security M1)
  constraints(->(req) { req.path.match?(%r{\A/api-docs/v\d+/swagger\.yaml\z}) }) do
    mount Rswag::Api::Engine => "/api-docs"
  end
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Authentication
  resource :session, only: [ :new, :create, :destroy ]
  resource :registration, only: [ :new, :create ]

  # OmniAuth: request phase is POST (CSRF-protected), callback is GET.
  post "/auth/:provider", to: "sessions/omniauths#passthru", as: :auth, constraints: { provider: /google_oauth2|linkedin/ }
  get "/auth/:provider/callback", to: "sessions/omniauths#create"
  get "/auth/failure", to: "sessions/omniauths#failure"

  # TOTP second-factor challenge for password login. Unauthenticated (the user has
  # passed the password step but holds no session yet) — the signed pending token in
  # the Rails session is the only authorization. Top-level like /confirm-email.
  resource :totp_challenge, only: [ :new, :create ]

  # Account profile & settings (self-service). Multi-page, one route per section.
  get "/settings", to: redirect("/settings/profile")
  namespace :settings do
    resource :profile,       only: [ :show, :update ]   # account_name, status, avatar
    resource :avatar,        only: [ :destroy ]          # remove avatar photo
    resource :banner,        only: [ :destroy ]          # remove profile banner
    resource :password,      only: [ :show, :update ]    # set/change password
    # Two-factor (TOTP) enrollment & management. show=status, new=begin enrollment
    # (QR), create=confirm first code + reveal recovery codes, activate=acknowledge
    # codes & turn on, destroy=disable (re-auth). recovery_codes#create=regenerate.
    resource :two_factor, only: [ :show, :new, :create, :destroy ] do
      patch :activate
    end
    resource :recovery_codes, only: [ :create ]
    resource :notifications, only: [ :show, :update ]    # notification toggles
    resource :appearance,    only: [ :show, :update ]    # per-device color theme (cookie-only)
    resources :identities,   only: [ :index, :destroy ]  # connected OAuth accounts
    # Personal API tokens (GitHub-PAT pattern). create = mint (re-auth gated, shown
    # once); destroy = soft-revoke (sets revoked_at, row stays with a status badge).
    resources :api_tokens,   only: [ :index, :new, :create, :destroy ]
    resources :blocked_users, only: [ :index ]           # view/unblock your block list
    # Active sessions: list own devices, revoke one, or revoke all but the current.
    resources :sessions, only: [ :index, :destroy ] do
      delete :others, on: :collection                    # sign out all OTHER sessions
    end
  end

  # Blocking another account. create/destroy operate only on current_account's own
  # list (self-only); destroy is keyed by the blocked account id (params[:id]), the
  # same key the profile card / blocked-users list already hold.
  resources :blocks, only: [ :create, :destroy ]

  # Avatar bytes are served through an authorizing controller (AccountPolicy#avatar?)
  # rather than Active Storage's bearer URLs — same pattern as message images.
  # Read-only profile: a full page (#show) and a lightweight popover fragment
  # (#card), both gated by AccountPolicy#show? (must share an active channel).
  # Addressed by the global account_name handle (readable, non-enumerable) — not the
  # sequential id. The handle alphabet allows dots (e.g. "amelia.ward"); without an
  # explicit constraint Rails strips a trailing dotted segment as :format and the
  # default middle-segment regex ([^/.]+) rejects dots, so both :id and the nested
  # :account_id need the handle pattern.
  account_handle = /[a-z0-9][a-z0-9._-]*/
  resources :accounts, only: [ :show ], constraints: { id: account_handle } do
    resource :avatar, only: :show, controller: "account_avatars", constraints: { account_id: account_handle }
    resource :banner, only: :show, controller: "account_banners", constraints: { account_id: account_handle }
    get :card, on: :member
  end

  # edit/update/destroy intentionally absent: channel settings now live in the admin
  # panel (namespace :admin below), and hard deletion is disabled (archive-only).
  resources :channels, only: [ :index, :show, :new, :create ] do
    # Channel avatar: bytes served through an authorizing controller
    # (ChannelPolicy#avatar?, same bearer-free pattern as account_avatars); the
    # photo is removed via #destroy (ChannelPolicy#manage?).
    resource :avatar, only: [ :show, :destroy ], controller: "channel_avatars"
    # :destroy = leave the channel (own active membership; owner can't leave).
    resources :memberships, only: [ :index, :create, :update, :destroy ]
    # Dismiss the one-time channel welcome — self-service, sets welcomed_at on the
    # requester's OWN membership (scoped to current_account, no cross-member access).
    resource :welcome, only: :update, controller: "channel_welcomes"
    # Invitation management panel (owner/admin issues link/email invites).
    resources :invitations, only: [ :index, :create, :destroy ]
    resources :rooms, only: [ :show, :new, :create, :edit, :update, :destroy ] do
      collection { patch :reorder }
      resources :messages, only: [ :index, :create, :update, :destroy ] do
        # Thread (THREADS-1): the flat reply panel for a ROOT message, and posting a
        # reply into it. Both keyed by the root :message_id, handled by one controller.
        resource  :thread,  only: :show,               controller: "room_threads"
        resources :replies, only: [ :index, :create ], controller: "room_threads"
      end
      # @-autocomplete suggestions for this room (RoomPolicy#show? gated).
      resources :mentionables, only: [ :index ]
      # Shared "Pinned messages" panel for this room (turbo-frame, RoomPolicy#show?).
      resource :pinned, only: :show, controller: "room_pinned_messages"
      # "Files & resources" — a read-only library of this room's message attachments
      # (a projection of the messages table, same access gate as RoomPolicy#show?).
      resource :files, only: :show, controller: "room_files"
    end

    # Channel administration (owner/admin only — gated by ChannelPolicy#manage?).
    namespace :admin do
      resources :members, only: [ :index, :update ] do
        member do
          post :ban
          delete :unban
        end
      end
      resources :rooms, only: [ :index ]
      # Channel settings tab (manage? — owner OR admin).
      resource :settings, only: [ :show, :update ]
      # Re-show the welcome banner to all members (resets welcomed_at). manage?-gated.
      patch "settings/reset_welcome", to: "settings#reset_welcome", as: :settings_reset_welcome
      # Danger zone — OWNER-ONLY, each op re-authenticated (password + channel name).
      resource :danger_zone, only: [ :show ], controller: "danger_zone"
      patch "danger_zone/rename",    to: "danger_zone#rename",    as: :danger_zone_rename
      patch "danger_zone/archive",   to: "danger_zone#archive",   as: :danger_zone_archive
      patch "danger_zone/unarchive", to: "danger_zone#unarchive", as: :danger_zone_unarchive
    end
  end

  # Direct messages. Top-level (outside any Channel). The nested messages route
  # is handled by its own controller — the room MessagesController is
  # channel/room-coupled and must not be reused here.
  resources :conversations, only: [ :index, :show, :create ] do
    resources :messages, only: [ :index, :create, :update, :destroy ], controller: "conversation_messages"
    # @-autocomplete suggestions for this conversation (ConversationPolicy#show? gated).
    resources :mentionables, only: [ :index ], controller: "conversation_mentionables"
    # Shared "Pinned messages" panel for this conversation (turbo-frame, ConversationPolicy#show?).
    resource :pinned, only: :show, controller: "conversation_pinned_messages"
  end

  # Public invitation redemption. The token IS the authorization (no channel the
  # visitor can yet access), so this lives outside the channel namespace.
  get "/join/:token", to: "invitation_redemptions#show", as: :invitation_redemption
  post "/join/:token", to: "invitation_redemptions#create"

  # Email confirmation. The token IS the authorization (a logged-out user holding a
  # valid link must be able to confirm), so this lives at top level like /join.
  # The literal pending/resend paths MUST precede the :token wildcard.
  get  "/confirm-email/pending", to: "email_confirmations#pending", as: :email_confirmation_pending
  post "/confirm-email/resend",  to: "email_confirmations#resend",  as: :email_confirmation_resend
  get  "/confirm-email/:token",  to: "email_confirmations#show",    as: :email_confirmation
  post "/confirm-email/:token",  to: "email_confirmations#confirm", as: :email_confirmation_confirm

  # Message image attachments are served through an authorizing controller
  # (RoomPolicy#show?) instead of Active Storage's bearer URLs.
  resources :messages, only: [] do
    resources :images, only: :show, controller: "message_images"
    # Voice note bytes served through the same authorizing controller (messageable
    # #show?) instead of Active Storage's bearer URLs.
    resource :voice_note, only: :show, controller: "message_voice_notes"
    # Document attachments served download-only through an authorizing controller
    # (messageable #show?), forced attachment disposition — never inline.
    resources :documents, only: :show, controller: "message_documents"
    # Toggle endpoint: POST with an :emoji adds-or-removes the caller's reaction.
    # Message-polymorphic (works for Room and Conversation messages alike).
    resources :reactions, only: [ :create ]
    # SHARED pin: POST pins, DELETE unpins (MessagePolicy#pin?). Message-polymorphic.
    resource :pin, only: [ :create, :destroy ]
    # PRIVATE bookmark: POST saves, DELETE unsaves (MessagePolicy#save?). No broadcast.
    resource :save, only: [ :create, :destroy ]
  end

  # Favorite/unfavorite one's OWN membership (per-user star). Top-level, keyed by
  # membership id — the rail and the My-channels popup both hold membership ids.
  # POST favorites, DELETE unfavorites (MembershipPolicy#favorite?).
  resources :memberships, only: [] do
    resource :favorite, only: [ :create, :destroy ], controller: "membership_favorites"
  end

  # The current account's "All my channels" panel (turbo-frame body): the full list
  # of the account's memberships with search + star + unread. Distinct from the
  # public channel catalogue (channels#index). Access is the account's own data.
  resource :my_channels, only: :show, controller: "my_channels"

  # The current account's PRIVATE "Saved messages" view (spans channels + DMs).
  # Top-level — access is the account's own saves filtered by Message.searchable_by,
  # not a route gate. The nav link is wired in by the user at integration time.
  resource :saved, only: :show, controller: "saved_messages"

  # Full-text message search across the rooms/DMs the account can read. Top-level
  # (spans channels + DMs); access is enforced by Message.searchable_by, not a route.
  resource :search, only: [ :show ]

  # Built-in slash-command autocomplete (cosmetic hint for the composer). Top-level +
  # static: the command set is the same closed, in-code list everywhere, so it needs no
  # room/conversation scoping. Recognition/enforcement is server-side (SlashCommandDispatcher).
  resources :slash_commands, only: [ :index ]

  # Versioned JSON API (PATH versioning — explicit and visible in logs, like
  # Slack/GitHub/Stripe). Bearer-token auth only; all plumbing lives in
  # Api::V1::BaseController. The wildcard returns a JSON 404 envelope for unknown
  # /api/v1 paths (instead of the HTML error page); format: false keeps a ".json"-style
  # suffix from being parsed into :path.
  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      get "me", to: "me#show"

      # Resources addressed by numeric id (matches the serializer `id`, not the web app's
      # slugs). Access is enforced by the existing policies in each action; writes
      # additionally require the "write" token scope (BaseController#require_scope).
      resources :channels, only: %i[index show] do
        member { get :rooms }
      end
      resources :rooms, only: [] do
        resources :messages, only: %i[index create]
      end
      resources :messages, only: %i[show] do
        # GET /api/v1/messages/:id/replies — the message's thread (flat, newest-first
        # keyset page). :id must be a root; see Api::V1::MessagesController#replies.
        member { get :replies }

        # POST adds an emoji, DELETE /:emoji removes it (explicit verbs, not a toggle —
        # see Api::V1::ReactionsController). The emoji is URL-encoded by the client and
        # contains no "/" or ".", so the default route segment parses it safely.
        resources :reactions, only: %i[create destroy], param: :emoji
      end

      match "*path", to: "base#not_found", via: :all, format: false
    end
  end

  # Defines the root path route ("/")
  root "home#show"

  # Custom error pages, dispatched by `config.exceptions_app = routes`. `via: :all`
  # so any verb that errors lands here. Unmatched routes (RoutingError → 404) reach
  # errors#not_found via "/404".
  match "/404", to: "errors#not_found",             via: :all
  match "/422", to: "errors#unprocessable_entity",  via: :all
  match "/500", to: "errors#internal_server_error", via: :all
end
