Rails.application.routes.draw do
  resource :session
  resources :passwords, param: :token

  resources :pipeline_sessions, only: [:index, :new, :create, :show] do
    member do
      post :start
    end
  end

  get "up" => "rails/health#show", as: :rails_health_check

  root "pipeline_sessions#index"
end
