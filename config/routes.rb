Rails.application.routes.draw do
  # 자유 입력·분류 값을 받는 세그먼트는 점을 형식(.js, .json …)으로 떼지 않는다.
  # 기본 라우트는 "node.js" 를 keyword "node" + format "js" 로 읽어, 점이 든 검색어가
  # 조용히 잘린 채 검색됐고, js 형식이라 레이아웃 없이 본문 조각만 나갔다. 폼 검색도
  # 이 경로로 리다이렉트되므로 피할 길이 없었다.
  # format: false 만으로는 모자란다 — format 파라미터가 없으면 Rails 는 경로 확장자로
  # 다시 형식을 고르고, 브라우저의 Accept(*/* 포함)는 무시한다. defaults 로 html 을 박는다.
  free_segment = %r{[^/]+}

  # === 언어 ===
  # 한국어 글은 접두사 없이(/posts/x), 일본어 글은 /ja 아래(/ja/posts/x)에 둔다. 기존 한국어
  # 주소와 검색 색인을 그대로 두기 위해서다. 제약을 /ja/ 로 두어 ja 만 접두사로 인정하므로
  # /posts 같은 경로가 locale 로 읽히지 않는다. 로그인·업로드·헬스체크·에러 페이지는 언어가
  # 없으므로 스코프 밖에 둔다.
  #
  # 이 스코프 안에서 만든 URL 에는 현재 요청의 :locale 이 자동으로 이어진다(Journey 의
  # recall — 스코프 옵션에 locale 이 있으면 경로 앞쪽의 선택 세그먼트도 이어 받는다).
  # 그래서 default_url_options 로 locale 을 넣지 않는다. 그렇게 하면 locale 세그먼트가
  # 없는 Active Storage 경로에 ?locale=ja 가 붙어 /ja 페이지의 표지 URL 이 달라지고
  # CDN 캐시가 둘로 갈린다. 다른 언어로 가는 링크만 locale: 을 명시한다(Post#url_locale).
  scope "(:locale)", locale: /ja/ do
    # === Posts ===
    get "posts/page/:page", to: "posts#index", as: :posts_page, constraints: { page: /\d+/ }

    resources :posts do
      collection do
        get "category/:category", action: :index, as: :category, constraints: { category: free_segment }, format: false, defaults: { format: "html" }
        get "tag/:tag", action: :tag, as: :tag, constraints: { tag: free_segment }, format: false, defaults: { format: "html" }
        get "archive/:year", action: :archive, as: :archive, constraints: { year: /\d{4}/ }
      end
    end
    # 정식 검색 URL 은 경로형이다. 다만 HTML 의 GET 폼은 입력을 항상 쿼리스트링으로만
    # 직렬화하므로 /search/?keyword=x 밖에 만들지 못한다. 쿼리형을 받아 경로형으로
    # 넘겨주지 않으면 폼 검색이 전부 404 가 된다 (JS 로 경로를 조립하던 헤더만 예외였다).
    get "search", to: "posts#search_redirect", as: :search_query
    get "search/:keyword", to: "posts#search", as: :search, constraints: { keyword: free_segment }, format: false, defaults: { format: "html" }

    # Defines the root path route ("/" 와 "/ja")
    root "posts#index"
  end

  # === Admin Session ===
  get "login", to: "sessions#new"
  post "login", to: "sessions#create"
  delete "logout", to: "sessions#destroy"

  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # TinyMCE Editor image upload (Active Storage)
  post "uploads/image", to: "uploads#image"
  delete "uploads/image", to: "uploads#destroy_image"

  # === Error Pages ===
  get "/404", to: "errors#not_found"
  get "/422", to: "errors#unprocessable"
  get "/500", to: "errors#internal_server"
end
