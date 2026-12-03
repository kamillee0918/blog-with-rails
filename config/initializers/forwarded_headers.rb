# frozen_string_literal: true

# 클라이언트 IP·호스트·스킴을 X-Forwarded-* 로만 판정한다. RFC 7239 Forwarded 는 보지 않는다.
#
# Rack 3 의 기본 우선순위는 [:forwarded, :x_forwarded] 라 Forwarded 가 있으면 그쪽을 먼저 믿는다.
# Rails 8.1 의 ActionDispatch::RemoteIp 는 remote_ip 를 Rack 의 forwarded_for 로 계산하므로, 이
# 헤더를 클라이언트가 직접 실어 보내면 remote_ip 를 고를 수 있다(GHSA-2gff-2mmg-m73p). 로그인 실패
# 차단(SessionsController)이 remote_ip 단위로 세기 때문에, 그러면 IP 를 바꿔 가며 차단을 피하거나
# 소유자의 IP 를 사칭해 소유자를 잠글 수 있다.
#
# 이 앱의 신뢰 모델은 XFF 다. Cloudflare 와 Fly 가 홉마다 X-Forwarded-For 에 주소를 덧붙이고,
# config/initializers/cloudflare.rb 가 그 홉들을 신뢰 프록시로 등록한다. 경로에 Forwarded 를
# 덧붙이는 홉은 없다.
#
# 2026-12-03 에 확인한 바로는 Forwarded 가 Fly 프록시나 Thruster 에서 이미 제거되어 앱까지 오지
# 않는다(Cloudflare 경유·fly.dev 직결 모두). 이 설정은 그 인프라 동작에 기대지 않으려는 것이다.
# Rails 8.1.4.1 의 수정은 Forwarded 와 XFF 의 클라이언트 주소가 어긋나면 IpSpoofAttackError 를
# 내는 방식이라, 인프라가 헤더를 통과시키기 시작하면 Forwarded 를 붙이는 정상 프록시 뒤의 방문자도
# 에러를 받는다. 여기서 Forwarded 를 아예 보지 않으면 두 주소가 늘 같아 그 예외도 나지 않는다.
#
# 호스트·포트·스킴 판정도 같은 우선순위를 쓰므로 Forwarded 의 host=/proto= 도 함께 무시된다.
# 운영의 스킴은 config.assume_ssl 이 정한다.
#
# 모든 환경에 적용한다. 테스트에서 이 줄을 지우면 sessions_controller_test 의 Forwarded 두 건이
# 실패한다.
Rack::Request.forwarded_priority = [ :x_forwarded ]
