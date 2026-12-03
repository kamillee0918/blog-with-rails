require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = admins(:one)
  end

  test "should get login page" do
    get login_url
    assert_response :success
  end

  # 로그인 화면은 content_for :title 을 설정하지 않는 유일한 뷰라
  # 레이아웃의 기본 제목 폴백이 실제로 동작하는지 확인할 수 있는 자리다.
  test "login page falls back to the default title" do
    get login_url
    assert_select "title", text: /Kamil Lee/
  end

  test "should redirect to root when already logged in" do
    post login_url, params: { email: @admin.email, password: "password" }
    get login_url
    assert_redirected_to root_path
  end

  test "should login with correct credentials" do
    post login_url, params: { email: @admin.email, password: "password" }
    assert_redirected_to root_path
    assert_equal @admin.id, session[:admin_id]
    assert_not_nil session[:admin_logged_in_at]
  end

  test "should reject incorrect password" do
    post login_url, params: { email: @admin.email, password: "wrong_password" }
    assert_response :unprocessable_entity
  end

  test "should reject incorrect email" do
    post login_url, params: { email: "unknown@example.com", password: "password" }
    assert_response :unprocessable_entity
  end

  test "should logout" do
    post login_url, params: { email: @admin.email, password: "password" }
    delete logout_url
    assert_redirected_to root_path
  end

  test "should lockout after max attempts" do
    SessionsController::MAX_LOGIN_ATTEMPTS.times do
      post login_url, params: { email: @admin.email, password: "wrong" }
    end

    # Next attempt should be locked out
    post login_url, params: { email: @admin.email, password: "wrong" }
    assert_response :too_many_requests
  end

  # 예전 잠금은 시도 횟수를 세션(=쿠키)에 뒀기 때문에 공격자가 쿠키를 버리면
  # 매번 새 세션이 되어 무제한으로 시도할 수 있었다. 이 테스트가 그 회귀를 막는다.
  test "throttling survives a client that throws its cookies away" do
    SessionsController::MAX_LOGIN_ATTEMPTS.times do
      post login_url, params: { email: @admin.email, password: "wrong" }
      reset! # 쿠키를 포함한 세션을 통째로 버리고 새 클라이언트로 시작한다
    end

    post login_url, params: { email: @admin.email, password: "wrong" }
    assert_response :too_many_requests
  end

  # 실패만 세야 한다. 모든 요청을 세면 계정이 하나뿐인 이 사이트에서
  # 소유자가 정상 로그인을 반복하는 것만으로 자기 사이트에서 잠긴다.
  test "successful sign-ins never count toward the limit" do
    (SessionsController::MAX_LOGIN_ATTEMPTS + 2).times do
      post login_url, params: { email: @admin.email, password: "password" }
      assert_response :redirect
      delete logout_url
    end
  end

  test "a successful sign-in clears the failures that came before it" do
    (SessionsController::MAX_LOGIN_ATTEMPTS - 1).times do
      post login_url, params: { email: @admin.email, password: "wrong" }
    end

    post login_url, params: { email: @admin.email, password: "password" }
    assert_redirected_to root_path
    delete logout_url

    # 카운터가 지워졌으니 한도만큼 다시 시도할 수 있어야 한다.
    (SessionsController::MAX_LOGIN_ATTEMPTS - 1).times do
      post login_url, params: { email: @admin.email, password: "wrong" }
      assert_response :unprocessable_entity
    end
  end

  # 스로틀에 걸린 뒤에도 올바른 비밀번호면 통과해 버리면 의미가 없다.
  test "throttling blocks even a valid password once the limit is hit" do
    SessionsController::MAX_LOGIN_ATTEMPTS.times do
      post login_url, params: { email: @admin.email, password: "wrong" }
    end

    post login_url, params: { email: @admin.email, password: "password" }
    assert_response :too_many_requests
    assert_nil session[:admin_id]
  end

  test "should show remaining attempts on failed login" do
    post login_url, params: { email: @admin.email, password: "wrong" }
    assert_response :unprocessable_entity
    remaining = SessionsController::MAX_LOGIN_ATTEMPTS - 1
    assert_match /#{remaining} attempt/, flash[:alert]
  end

  # Rack 3 은 기본적으로 RFC 7239 Forwarded 를 X-Forwarded-For 보다 먼저 믿고, Rails 8.1 의
  # remote_ip 가 그것을 따른다(GHSA-2gff-2mmg-m73p). 클라이언트가 Forwarded 를 실어 IP 를
  # 고를 수 있으면 실패 카운터가 IP 마다 따로 쌓여 잠금이 걸리지 않는다.
  # config/initializers/forwarded_headers.rb 가 이 헤더를 보지 않게 한다.
  test "a client-sent Forwarded header does not choose remote_ip" do
    get login_url, headers: { "Forwarded" => "for=203.0.113.9" }

    assert_equal "127.0.0.1", request.remote_ip
  end

  test "throttling cannot be dodged by rotating a Forwarded header" do
    SessionsController::MAX_LOGIN_ATTEMPTS.times do |i|
      post login_url, params: { email: @admin.email, password: "wrong" },
                      headers: { "Forwarded" => "for=203.0.113.#{i + 1}" }
    end

    post login_url, params: { email: @admin.email, password: "wrong" },
                    headers: { "Forwarded" => "for=203.0.113.99" }
    assert_response :too_many_requests
  end
end
