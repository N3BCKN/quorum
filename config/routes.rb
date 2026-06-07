Rails.application.routes.draw do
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

  resources :channels do
    resources :memberships, only: [ :create, :update ]
    # Invitation management panel (owner/admin issues link/email invites).
    resources :invitations, only: [ :index, :create, :destroy ]
    resources :rooms, only: [ :show, :new, :create, :edit, :update, :destroy ] do
      collection { patch :reorder }
      resources :messages, only: [ :index, :create, :destroy ]
    end
  end

  # Public invitation redemption. The token IS the authorization (no channel the
  # visitor can yet access), so this lives outside the channel namespace.
  get "/join/:token", to: "invitation_redemptions#show", as: :invitation_redemption
  post "/join/:token", to: "invitation_redemptions#create"

  # Message image attachments are served through an authorizing controller
  # (RoomPolicy#show?) instead of Active Storage's bearer URLs.
  resources :messages, only: [] do
    resources :images, only: :show, controller: "message_images"
  end

  # Defines the root path route ("/")
  root "home#show"
end
