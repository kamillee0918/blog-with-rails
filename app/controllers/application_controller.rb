class ApplicationController < ActionController::Base
  # Note: :modern requires Safari 17.2+ which excludes iOS 16 and earlier
  allow_browser versions: { ie: false }

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  helper_method :admin_signed_in?

  around_action :switch_locale
  after_action :set_no_transform_cache_control

  # ActionDispatch::Http::Cache::Response::DEFAULT_CACHE_CONTROL 과 같은 값이다.
  # Rails 는 커밋 직전 handle_conditional_get! 에서 Cache-Control 이 아직 비어 있을 때만
  # 이 기본값을 채운다. after_action 은 그보다 먼저 돌기 때문에 여기서 헤더에 손을 대면
  # (raw 헤더든 cache_control[:extras] 든) 기본값이 영영 적용되지 않는다.
  # 그러면 공개 HTML 이 max-age·must-revalidate 없이 나가고, 캐시는 RFC 9111 의
  # 휴리스틱 신선도로 떨어져 오래된 글일수록 오래 재검증 없이 캐시된다.
  # 그래서 기본 지시자를 직접 포함시킨다.
  CONDITIONAL_GET_CACHE_CONTROL = "max-age=0, private, must-revalidate"

  # 글·검색 라우트는 scope "(:locale)" 안에 있어 경로 맨 앞이 선택 세그먼트 :locale 이다.
  # url_options 에 :locale 키가 없으면 post_path(post) 처럼 위치 인자로 넘긴 글이 그
  # 앞자리 :locale 로 들어가 "missing required keys: [:id]" 가 난다. 그래서 한국어(기본)도
  # nil 값으로 키를 둔다 — nil 은 URL 에 나타나지 않는다(/posts/x). 일본어 요청이면 "ja".
  #
  # 이 값은 locale 세그먼트가 없는 라우트에는 쿼리스트링으로 붙는다. Active Storage 경로가
  # 그렇게 ?locale=ja 를 달면 같은 표지가 언어마다 다른 URL 이 되어 CDN 캐시가 갈리므로,
  # ImageHelper 는 storage_path_for/storage_url_for 로 locale 을 지운다.
  def default_url_options
    { locale: (I18n.locale == I18n.default_locale ? nil : I18n.locale) }
  end

  private

  # 언어는 경로의 :locale(/ja/...)만 본다. 라우트 제약이 ja 만 통과시키므로 여기 오는
  # 값은 항상 유효하다. params[:locale] 을 쓰면 /login?locale=fr 같은 쿼리스트링도
  # 들어와 I18n::InvalidLocale 로 500 이 나고, /posts?locale=ja 처럼 같은 내용에
  # 주소가 하나 더 생긴다.
  def switch_locale(&action)
    I18n.with_locale(request.path_parameters[:locale] || I18n.default_locale, &action)
  end

  def set_no_transform_cache_control
    return unless response.media_type == "text/html"

    directives = response.headers["Cache-Control"].to_s.split(",").map(&:strip).reject(&:blank?)
    directives = CONDITIONAL_GET_CACHE_CONTROL.split(",").map(&:strip) if directives.empty?
    return if directives.include?("no-transform")

    response.headers["Cache-Control"] = (directives + [ "no-transform" ]).join(", ")
  end

  SESSION_TIMEOUT = 12.hours

  def admin_signed_in?
    return false unless session[:admin_id]

    # 세션 타임아웃 확인
    if session[:admin_logged_in_at] &&
       Time.current.to_i - session[:admin_logged_in_at] > SESSION_TIMEOUT.to_i
      reset_session
      return false
    end

    Admin.exists?(id: session[:admin_id])
  end

  def authenticate_admin!
    unless admin_signed_in?
      redirect_to login_path, alert: "You must be logged in to access this section."
    end
  end
end
