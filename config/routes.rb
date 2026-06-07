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
    resources :rooms, only: [ :show, :new, :create, :edit, :update, :destroy ] do
      collection { patch :reorder }
      resources :messages, only: [ :index, :create, :destroy ]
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
    end
  end

  # Message image attachments are served through an authorizing controller
  # (RoomPolicy#show?) instead of Active Storage's bearer URLs.
  resources :messages, only: [] do
    resources :images, only: :show, controller: "message_images"
  end

  # Defines the root path route ("/")
  root "home#show"
end
